import AppKit
import RemoteHostContracts
import ServerViewers
import Combine
import Composition
import CompositionUI
import ReaderViews
import ReaderKit
import PreviewSupport
import ReaderCore
import HouseStyle

/// The services RelayBar's features exchange. A key is a type, so a feature can only name what exists.
enum RelayServices {
    enum Tunnels: ServiceKey { typealias Value = TunnelStore }
    enum Updates: ServiceKey { typealias Value = UpdateModel }
    enum UpdateService: ServiceKey { typealias Value = any UpdateServicing }
    enum Login: ServiceKey { typealias Value = LaunchAtLoginModel }
    enum Broker: ServiceKey { typealias Value = RemoteFileBroker }
    enum ServiceLabels: ServiceKey { typealias Value = ServiceLabelBoard }
    enum Reader: ServiceKey { typealias Value = ReaderSession }
}

/// Values the composition root hands to features: stores that never unload, factories, and test doubles.
@MainActor
final class RelayBarEnvironment {
    let defaults: UserDefaults
    let catalog: RemoteServerCatalog
    let makeTunnels: @MainActor () -> TunnelStore
    /// The SSH work behind the reader's remote files; nil uses the broker's own SFTP service.
    let makeFileService: (() -> any RemoteFileServing)?
    let makeUpdates: @MainActor (TunnelStore) -> any UpdateServicing
    let loginService: any LoginItemServicing
    let showsWindows: Bool
    let recoveryEvents: any RecoveryEvents
    /// Waits out the debounce of wake and network events; two seconds outside tests.
    let recoveryDebounce: @Sendable () async throws -> Void
    let serviceProbe: any ServiceProbing
    /// AppKit requests made on the reader's behalf and around quitting.
    let shell: AppShell
    /// Where the reader keeps what it saves.
    let readerStorage: ReaderStorage
    /// How long stopping may wait for RelayBar's own features once the reader has shut down.
    let stopDeadline: Duration

    init(defaults: UserDefaults, catalog: RemoteServerCatalog, makeTunnels: @escaping @MainActor () -> TunnelStore,
         makeFileService: (() -> any RemoteFileServing)? = nil,
         makeUpdates: @escaping @MainActor (TunnelStore) -> any UpdateServicing,
         loginService: any LoginItemServicing, showsWindows: Bool,
         recoveryEvents: any RecoveryEvents, recoveryDebounce: @escaping @Sendable () async throws -> Void, serviceProbe: any ServiceProbing,
         shell: AppShell = .live, readerStorage: ReaderStorage = .inMemory, stopDeadline: Duration = .seconds(20)) {
        self.shell = shell; self.readerStorage = readerStorage; self.stopDeadline = stopDeadline
        self.defaults = defaults; self.catalog = catalog; self.makeTunnels = makeTunnels
        self.makeFileService = makeFileService
        self.makeUpdates = makeUpdates
        self.loginService = loginService; self.showsWindows = showsWindows
        self.recoveryEvents = recoveryEvents
        self.recoveryDebounce = recoveryDebounce
        self.serviceProbe = serviceProbe
    }
}

// MARK: - Features

/// Owns the tunnel store. Each profile's processes belong to the store's own scopes.
struct TunnelsFeature: Feature {
    @Constant var environment: RelayBarEnvironment
    @Offer(RelayServices.Tunnels.self) var tunnels

    func run(_ context: FeatureContext) async throws {
        let store = environment.makeTunnels()
        try context.effect("tunnels", cancel: { store.closeAdmission() }) { await store.shutdown() }
        tunnels.set(store)
    }
}

/// The retry limit is this feature's configuration, so a committed change reloads it and nothing else.
struct RetryLimitSetting: Feature {
    let limit: Int
    @Need(RelayServices.Tunnels.self) var tunnels

    func run(_ context: FeatureContext) async throws { tunnels.setMaxRetryAttempts(limit) }
}

struct UpdatesFeature: Feature {
    @Constant var environment: RelayBarEnvironment
    @Need(RelayServices.Tunnels.self) var tunnels
    @Offer(RelayServices.Updates.self) var updates
    @Offer(RelayServices.UpdateService.self) var service

    func run(_ context: FeatureContext) async throws {
        let service = environment.makeUpdates(tunnels)
        let model = UpdateModel(service: service, available: { [weak context] in context?.isActive == true })
        service.start()
        try context.effect("updater") { await model.stop() }
        updates.set(model)
        self.service.set(service)
    }
}

struct AutomaticUpdateSetting: Feature {
    let enabled: Bool
    @Need(RelayServices.Updates.self) var updates

    func run(_ context: FeatureContext) async throws { updates.setAutomaticallyChecksForUpdates(enabled) }
}

struct LoginFeature: Feature {
    @Constant var environment: RelayBarEnvironment
    @Offer(RelayServices.Login.self) var login

    func run(_ context: FeatureContext) async throws {
        let model = LaunchAtLoginModel(service: environment.loginService,
                                       available: { [weak context] in context?.isActive == true })
        try context.effect("login item", cancel: { model.stop() }) {}
        login.set(model)
    }
}

/// Remote files for the reader, present while the reader runs: the hosts RelayBar knows and the SSH work behind
/// each request. The reader reaches it through a session, never directly.
struct ReaderHostFeature: Feature {
    @Constant var environment: RelayBarEnvironment
    @Need(RelayServices.Tunnels.self) var tunnels
    @Offer(RelayServices.Broker.self) var host

    func run(_ context: FeatureContext) async throws {
        let store = tunnels, catalog = environment.catalog, kinds = RelayBarComposition.readerKinds
        let tunnels = { [weak context] in context?.isActive == true ? store.tunnels : [] }
        let available = { [weak context] in context?.isActive == true }
        let broker = environment.makeFileService.map {
            RemoteFileBroker(catalog: catalog, kinds: kinds, tunnels: tunnels, available: available, makeService: $0)
        } ?? RemoteFileBroker(catalog: catalog, kinds: kinds, tunnels: tunnels, available: available)
        try context.effect("reader files", cancel: { broker.stop() }) { await broker.shutdown() }
        host.set(broker)
    }
}

/// The reader's session with the broker, present while the reader shows remote folders. Each load is a new session,
/// so the helper is checked again and libraries start afresh, as when the reader opened one. It is offered as the
/// contract and closed once the reader's features that used it have unloaded.
struct ReaderHostSessionFeature: Feature {
    @Need(RelayServices.Broker.self) var broker
    @Offer(RemoteHostServices.Host.self) var host

    func run(_ context: FeatureContext) async throws {
        let session = broker.openSession()
        try context.effect("reader session") { session.close() }
        host.set(session)
    }
}

// MARK: - Composition root

/// Where RelayBar's own tree places plugin nodes. A plugin's file names the site; the tree places every plugin of the
/// app's list there and names none.
enum RelayBarSites {
    /// RelayBar's root, beside its tunnels: given the app's environment.
    enum Root: PluginSite { typealias Environment = RelayBarEnvironment }
}

/// The app's one composition root: it owns the only feature runtime and is the only code that sets its tree. The
/// reader's features are one subtree in it, under `reader`, from the window first opening until RelayBar quits.
@MainActor
final class RelayBarComposition: ObservableObject {
    /// The node the reader's features are mounted under.
    nonisolated static let readerID = "reader"
    /// The plugins RelayBar mounts, RelayBar's own and the reader's, in order: one line mounts one of RelayBar's own,
    /// and the reader's are its one list (`ReaderPlugins.mounted`), where one line mounts one. RelayBar's tree places
    /// each at RelayBar's sites and the reader's tree at the reader's; their kinds make the reader's catalog, and the
    /// switchable ones are what the Plugins window lists.
    nonisolated static let plugins: [Plugin] = [
        .vnc,
        .dcv,
        .reconnectOnWake,
        .websiteLabels,
        .paperAppearance,
        .keepAwake,
    ] + ReaderPlugins.mounted + [
        .readerHostSession,
    ]
    /// The catalog of those plugins' kinds, read where RelayBar works on a host's files for the reader: the remote
    /// helper lists the kinds' extensions, and the broker reads which files Archive and Delete act on and pair.
    nonisolated static let readerKinds: KindCatalog = plugins.catalog
    @Published var errorMessage: String?
    let runtime = FeatureRuntime()
    /// The reader, from the window first opening until RelayBar quits. Closing the window keeps it, as the separate
    /// reader app went on after its window closed.
    @Published private(set) var reader: ReaderSession?
    /// Whether the reader's window is open; false from its closing until it is shown again.
    @Published private(set) var readerWindowOpen = false
    private var readerEnding: Task<Void, Never>?
    let readerWindow: ReaderWindowController
    let screenWindow = ScreenWindowController()
    var screenProviders: [ScreenProvider] { mountedPlugins.screenProviders }
    /// The menu bar while the reader's window is open.
    private(set) var mainMenu: RelayBarMainMenu?
    let preferences: PreferenceStore<RelayBarPreferences>
    let environment: RelayBarEnvironment
    private var additionalFeatures: [FeatureNode]
    private var stopping = false
    private var failureReports: AnyCancellable?
    private var observations: Set<AnyCancellable> = []
    private var storeObservation: AnyCancellable?
    private var labelsObservation: AnyCancellable?
    private let unavailableUpdates = UpdateModel(service: UnavailableUpdateService())
    /// The reader's settings for the whole run, open or not: the one owner of the reader's preference document.
    let readerPreferences: ReaderPreferences
    /// Made the first time the Plugins window is shown; closed and released when the app stops.
    private(set) var pluginsWindow: RelayPluginsWindowController?
    /// Made the first time Settings opens; closed and released when the app stops.
    private(set) var settingsWindow: RelaySettingsWindowController?
    /// The plugins this app mounts: `RelayBarComposition.plugins`, or a test's list through the same input.
    let mountedPlugins: [Plugin]
    /// The switchable ones, RelayBar's and the reader's: the one catalog.
    var plugins: [PluginDescriptor] { mountedPlugins.descriptors }

    private let tunnelsPort: ServicePort<TunnelStore>
    private let loginPort: ServicePort<LaunchAtLoginModel>
    private let updatesPort: ServicePort<UpdateModel>
    private let labelsPort: ServicePort<ServiceLabelBoard>
    private let hostPort: ServicePort<RemoteFileBroker>

    var store: TunnelStore? { tunnelsPort.value }
    var login: LaunchAtLoginModel? { loginPort.value }
    var updates: UpdateModel { updatesPort.value ?? unavailableUpdates }
    /// Present while Website Labels runs.
    var serviceLabels: ServiceLabelBoard? { labelsPort.value }
    /// Present while the reader runs, its window open or closed.
    var readerHost: RemoteFileBroker? { hostPort.value }

    init(defaults: UserDefaults = .standard, preferencesURL: URL? = nil, showsWindows: Bool = true,
         makeCatalog: @MainActor () -> RemoteServerCatalog = RemoteServerCatalog.appDefault,
         makeTunnels: (@MainActor () -> TunnelStore)? = nil,
         makeFileService: (() -> any RemoteFileServing)? = nil,
         makeUpdates: @escaping @MainActor (TunnelStore) -> any UpdateServicing = UpdateServiceFactory.make,
         loginService: any LoginItemServicing = MainAppLoginItemService(),
         browser: @escaping (URL) -> Void = { ScreenEffects.open($0) },
         recoveryEvents: any RecoveryEvents = SystemRecoveryEvents(),
         recoveryDebounce: @escaping @Sendable () async throws -> Void = { try await Task.sleep(for: .seconds(2)) },
         serviceProbe: any ServiceProbing = HTTPServiceProbe(),
         shell: AppShell = .live, readerStorage: ReaderStorage = .inMemory, stopDeadline: Duration = .seconds(20),
         additionalFeatures: [FeatureNode] = [], plugins: [Plugin] = RelayBarComposition.plugins) {
        environment = RelayBarEnvironment(defaults: defaults, catalog: makeCatalog(), makeTunnels: makeTunnels ?? {
            TunnelStore(defaults: defaults, browserOpener: browser, persistsRetryLimit: false)
        }, makeFileService: makeFileService, makeUpdates: makeUpdates, loginService: loginService, showsWindows: showsWindows,
           recoveryEvents: recoveryEvents, recoveryDebounce: recoveryDebounce, serviceProbe: serviceProbe,
           shell: shell, readerStorage: readerStorage, stopDeadline: stopDeadline)
        readerWindow = ReaderWindowController(shell: shell)
        preferences = PreferenceStore(url: preferencesURL, initial: RelayBarPreferences()) { try $0.validate() }
        readerPreferences = ReaderPreferences(url: readerStorage.preferencesURL, kinds: plugins.catalog)
        self.additionalFeatures = additionalFeatures
        mountedPlugins = plugins
        tunnelsPort = runtime.port(RelayServices.Tunnels.self)
        loginPort = runtime.port(RelayServices.Login.self)
        updatesPort = runtime.port(RelayServices.Updates.self)
        labelsPort = runtime.port(RelayServices.ServiceLabels.self)
        hostPort = runtime.port(RelayServices.Broker.self)
        // Views observe this object; it republishes when a service appears, changes or disappears.
        tunnelsPort.$value.sink { [weak self] store in
            self?.storeObservation = store?.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
            self?.objectWillChange.send()
        }.store(in: &observations)
        labelsPort.$value.sink { [weak self] board in
            self?.labelsObservation = board?.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
            self?.objectWillChange.send()
        }.store(in: &observations)
        for change in [loginPort.objectWillChange, updatesPort.objectWillChange, hostPort.objectWillChange, preferences.objectWillChange] {
            change.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &observations)
        }
        runtime.$statuses.sink { [weak self] _ in self?.updates.refresh() }.store(in: &observations)
        screenWindow.onOpen = { [weak self] in self?.useScreenMenu() }
        screenWindow.onFocus = { [weak self] in self?.useScreenMenu() }
        screenWindow.onClose = { [weak self] in self?.restoreWindowMenu() }
        readerWindow.onFocus = { [weak self] in self?.useReaderMenu() }
        readerWindow.onClose = { [weak self] in self?.readerWindowClosed() }
        // Paper Appearance as the tree will place it applies before the first window, and again each time the tree is
        // set: the palette follows what the tree declares, whatever phase the plugin's node is in.
        PaperAppearance.prepare(tree(preferences.peek() ?? preferences.value).pluginPlacements)
    }

    /// The whole tree, decided in one place from what the user chose and what is open.
    @FeatureTreeBuilder
    private func tree(_ document: RelayBarPreferences? = nil) -> [FeatureNode] {
        let environment = environment, chosen = document ?? preferences.value
        FeatureNode("tunnels") { TunnelsFeature(environment: environment) }
        FeatureNode("tunnels.retry-limit") { RetryLimitSetting(limit: chosen.retryLimit) }
        mountedPlugins.place(.site(RelayBarSites.Root.self, environment), .site(PluginSites.AppRoot.self),
                             enabled: chosen.plugins.isEnabled)
        FeatureNode("updates") { UpdatesFeature(environment: environment) }
        FeatureNode("updates.schedule") { AutomaticUpdateSetting(enabled: chosen.automaticallyChecksForUpdates) }
        FeatureNode("login") { LoginFeature(environment: environment) }
        if let reader {
            let window = readerWindow, shows = environment.showsWindows && readerMountShowsWindow
            FeatureNode(Self.readerID) {
                ReaderWindowFeature(session: reader, window: window, showsWindow: shows)
            } children: {
                FeatureNode("host") { ReaderHostFeature(environment: environment) }
            }
        }
        additionalFeatures
    }

    /// Sets the tree from the current state. The reader sets its own part through its mount.
    private func apply() async throws {
        let tree = tree()
        PaperAppearance.prepare(tree.pluginPlacements)
        try runtime.set(tree)
        await runtime.settled()
    }

    func start() async {
        stopping = false; errorMessage = nil
        // A feature that failed or is stuck is told to the user once, with its reason. The reader tells its own.
        failureReports = runtime.reportFailures { [weak self] id, reason in
            guard let self, !stopping, !id.hasPrefix(Self.readerID + "/") else { return }
            errorMessage = "\(id): \(reason)"
        }
        do {
            let defaults = environment.defaults
            try preferences.load(importing: { RelayBarPreferences.legacy(defaults) })
            try await apply()
        } catch { errorMessage = error.localizedDescription }
    }

    /// Unloads every feature: the reader first, by its own shutdown, whether its window is open or closed, then
    /// everything else, never waiting past the deadline. Whatever did not finish is reported.
    func stop() async {
        stopping = true
        screenWindow.window?.close()
        if let ending = endReader() { await ending.value }
        pluginsWindow?.close()
        pluginsWindow = nil
        settingsWindow?.close()
        settingsWindow = nil
        let unfinished = await runtime.shutdown(deadline: environment.stopDeadline)
        for status in unfinished { NSLog("RelayBar: %@ did not finish unloading: %@", status.id, "\(status.phase)") }
    }

    func prepareForUpdateTermination() -> Bool {
        runtime.service(RelayServices.UpdateService.self)?.prepareForApplicationTermination() ?? false
    }

    /// Replaces the features supplied from outside the app target (used to prove the extension path).
    func setAdditionalFeatures(_ features: [FeatureNode]) async throws {
        additionalFeatures = features
        try await apply()
    }

    /// The popover's Remote Files…: the reader on its start page. With the window open the folder on show closes; with
    /// it closed the folder is kept behind the start page, first in its list, and comes back as it was left. While the
    /// reader is busy with a file operation or a comment, its window only comes forward.
    func remoteFiles() { showFileWindow(asked: .popover) }

    private func showFileWindow(asked request: FileWindowRequest) {
        guard !stopping else { return }
        readerWindow.logShown(asked: request)
        Task { await showStartPage() }
    }

    func showStartPage() async {
        if let readerEnding { await readerEnding.value }
        let wasRunning = reader != nil, wasShown = readerWindowOpen
        // The start page is put in place before the window comes back, so the folder never shows first.
        if wasRunning, !wasShown { reader?.store.showStartPageKeepingLibrary() }
        await openReaderNow()
        // A reader that has just opened shows its start page already.
        if wasRunning, wasShown, readerEnding == nil { reader?.store.showStartPage() }
    }

    // MARK: Reader

    /// Opens the reader and returns once its window feature is mounted; the reader's own features follow as it starts.
    /// A reader kept while its window was closed gets its window back as it was.
    func openReaderNow() async {
        if let readerEnding { await readerEnding.value }
        guard !stopping else { return }
        if let reader {
            if !readerWindowOpen { windowOpened(reader) }
            if environment.showsWindows { readerWindow.show(reader) }
            return
        }
        guard let session = makeReader(showingWindow: true) else { return }
        windowOpened(session)
        do { try await apply() } catch { errorMessage = error.localizedDescription }
    }

    /// Plugins… shows the reader's features on its map, so a plugin of the reader can be selected there, whether or not
    /// the file window has opened: a reader not yet running starts with its window closed, as it is kept after the
    /// window closes (Task 109).
    func startReaderClosed() async {
        if let readerEnding { await readerEnding.value }
        guard !stopping, reader == nil, let session = makeReader(showingWindow: false) else { return }
        session.store.windowDidClose()
        do { try await apply() } catch { errorMessage = error.localizedDescription }
        // The window's view starts the reader when it shows; with no window the reader is started here, so its
        // features mount. Starting again when the window opens does nothing.
        await session.store.start(modelContext: session.container.mainContext)
    }

    /// Whether the reader's window feature shows the window when it mounts; fixed for each reader, so a later change
    /// to the tree never mounts it again.
    private var readerMountShowsWindow = true

    private func makeReader(showingWindow: Bool) -> ReaderSession? {
        let session: ReaderSession
        do { session = try ReaderSession(runtime: runtime, at: Self.readerID, plugins: mountedPlugins, storage: environment.readerStorage,
                                         preferences: readerPreferences,
                                         pluginChoices: preferences.$value.map(\.plugins).eraseToAnyPublisher()) }
        catch { errorMessage = error.localizedDescription; return nil }
        readerMountShowsWindow = showingWindow
        reader = session
        // Open Quickly… chosen while another of RelayBar's windows is key brings the file window forward in an active app.
        session.menus.broughtForward = { [weak self] in
            self?.readerWindow.logShown(asked: .menu)
            self?.environment.shell.comeForward()
        }
        return session
    }

    /// The window is open, or about to be: RelayBar is in the Dock with the reader's menus in its menu bar.
    private func windowOpened(_ session: ReaderSession) {
        readerWindowOpen = true
        useReaderMenu()
        session.store.windowDidShow()
    }

    func showScreen(provider: String? = nil, route: ScreenRoute? = nil) {
        guard !stopping, let store else { return }
        screenWindow.show(providers: screenProviders, store: store, defaults: environment.defaults,
                          shell: environment.shell, provider: provider, route: route)
    }

    private func useScreenMenu() {
        guard screenWindow.window != nil, mainMenu?.isScreenMenu != true else { return }
        installWindowMenu(nil)
    }

    private func useReaderMenu() {
        guard readerWindowOpen, let reader, mainMenu?.isScreenMenu != false else { return }
        installWindowMenu(reader.menus)
    }

    private func installWindowMenu(_ menus: ReaderMenus?) {
        let menu = RelayBarMainMenu(reader: menus, about: {
            ScreenEffects.showAboutPanel()
        }, settings: { [weak self] in self?.showSettings() }, plugins: { [weak self] in self?.showPlugins() },
           quit: { [weak self] in self?.quitFromMenu() })
        if mainMenu == nil { environment.shell.setDockPresence(.regular) }
        mainMenu = menu
        environment.shell.installMenu(menu)
    }

    private func restoreWindowMenu() {
        if readerWindowOpen { useReaderMenu() }
        else if screenWindow.window != nil { useScreenMenu() }
        else {
            mainMenu = nil
            environment.shell.installMenu(nil)
            environment.shell.setDockPresence(.accessory)
        }
    }

    func readerWindowClosed() {
        guard readerWindowOpen else { return }
        readerWindowOpen = false
        restoreWindowMenu()
        reader?.store.windowDidClose()
    }

    /// RelayBar is stopping: the window goes, then the reader shuts down by its own protocol, and its features are
    /// unmounted after that. Returns the work to wait on, the same for every call until it has finished.
    @discardableResult
    func endReader() -> Task<Void, Never>? {
        if let readerEnding { return readerEnding }
        guard let session = reader else { return nil }
        let task = Task { [weak self] in
            await session.shutDown()
            guard let self else { return }
            reader = nil
            do { try await apply() } catch { NSLog("RelayBar: could not unmount the reader: %@", error.localizedDescription) }
            readerEnding = nil
        }
        readerEnding = task
        readerWindow.close()
        readerWindowClosed()
        return task
    }

    /// The Dock icon was clicked. With the reader's window open it comes forward with its chooser, as it always has;
    /// false when there is no open window to bring forward.
    func reopenReader() -> Bool {
        guard let reader, readerEnding == nil, readerWindowOpen else { return false }
        readerWindow.logShown(asked: .reopen)
        if environment.showsWindows { readerWindow.show(reader) }
        reader.store.presentOpenChooser()
        return true
    }

    /// RelayBar was opened again, from the Dock, Finder, Spotlight or Launchpad. An open window comes forward with its
    /// chooser; a closed one comes back on its start page, as Remote Files… brings it back.
    func reopen() {
        if screenWindow.window != nil && (!readerWindowOpen || mainMenu?.isScreenMenu == true) { showScreen() }
        else if !reopenReader() { showFileWindow(asked: .reopen) }
    }

    /// Quit RelayBar from the menu bar or Command-Q: while a tunnel runs, it asks once first. The popover's Quit does
    /// not come here.
    func quitFromMenu() {
        if (store?.runningCount ?? 0) > 0, !environment.shell.confirmQuit() { return }
        environment.shell.terminate()
    }

    /// Shows the Plugins window, creating it the first time.
    func showPlugins() {
        guard !stopping, environment.showsWindows else { return }
        if pluginsWindow == nil { pluginsWindow = RelayPluginsWindowController(composer: makePluginComposer(), makeWindow: environment.shell.makeWindow) }
        pluginsWindow?.show()
        if reader == nil { Task { await startReaderClosed() } }
    }

    /// The Plugins window's state over the live feature graph. The plugins it shows are those the trees place: where
    /// RelayBar's tree function and the reader's declare them, read without running either, so the reader's plugins are
    /// listed before the reader runs, then any other the running tree places.
    func makePluginComposer() -> PluginComposer {
        PluginComposer(runtime: runtime, placements: listedPlacements(), isEnabled: { [weak self] plugin in
            self?.isPluginEnabled(plugin) ?? false
        }, setEnabled: { [weak self] plugin, enabled in
            try await self?.setPlugin(plugin, enabled: enabled)
        })
    }

    /// Every place RelayBar's tree and the reader's declare a plugin, read from the two tree functions without running
    /// either: what the Plugins window lists, and so what can be switched, before the reader runs.
    func listedPlacements() -> [PluginPlacement] {
        let chosen = preferences.peek() ?? preferences.value
        return tree(chosen).pluginPlacements
            + ReaderComposition.declaredPlacements(chosen.plugins, plugins: mountedPlugins, at: Self.readerID)
    }

    /// Shows the Settings window, creating it the first time; a second request focuses it.
    func showSettings() {
        guard !stopping, environment.showsWindows else { return }
        if settingsWindow == nil { settingsWindow = RelaySettingsWindowController(composition: self) }
        settingsWindow?.show()
    }

    // MARK: Settings

    private func update(_ change: (inout RelayBarPreferences) throws -> Void) async throws {
        guard !stopping else { throw CancellationError() }
        try preferences.update(change)
        try await apply()
    }

    func setRetryLimit(_ limit: Int) async throws { try await update { $0.retryLimit = limit } }

    func setAutomaticUpdates(_ enabled: Bool) async throws {
        try await update { $0.automaticallyChecksForUpdates = enabled }
    }

    /// Before the document has loaded, the saved choice is read directly, as Paper Appearance is.
    func isPluginEnabled(_ plugin: PluginDescriptor) -> Bool {
        (preferences.peek() ?? preferences.value).plugins.isEnabled(plugin)
    }

    /// Stored with RelayBar's preferences, then applied, for any plugin the Plugins window lists: a reader plugin applies now if the reader runs, its window open
    /// or closed, otherwise when it first opens.
    func setPlugin(_ plugin: PluginDescriptor, enabled: Bool) async throws {
        // Any plugin the window lists: where either tree declares it, or the running tree places it.
        guard (listedPlacements() + runtime.placements).contains(where: { $0.plugin.id == plugin.id })
        else { throw CompositionError("Unknown plugin.") }
        try await update { $0.plugins.set(plugin, enabled: enabled) }
    }
}
