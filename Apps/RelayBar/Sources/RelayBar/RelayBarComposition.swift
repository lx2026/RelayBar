import AppKit
import BridgeProtocol
import Combine
import Composition
import CompositionUI
import Frame
import FrameKit
import HouseStyle
import PreviewSupport

/// The services RelayBar's features exchange. A key is a type, so a feature can only name what exists.
enum RelayServices {
    enum Tunnels: ServiceKey { typealias Value = TunnelStore }
    enum Updates: ServiceKey { typealias Value = UpdateModel }
    enum UpdateService: ServiceKey { typealias Value = any UpdateServicing }
    enum Login: ServiceKey { typealias Value = LaunchAtLoginModel }
    enum FrameHost: ServiceKey { typealias Value = FrameBridgeBroker }
    enum RemoteFiles: ServiceKey { typealias Value = RemoteFilesModel }
    enum RemoteWindow: ServiceKey { typealias Value = RemoteFilesWindowController }
    enum PreviewRegistry: ServiceKey { typealias Value = RemotePreviewPlugins.Registry }
    enum PreviewReader: ServiceKey { typealias Value = any RemoteFileServing }
    enum PreviewDecoders: ServiceKey { typealias Value = RelayPreviewDecoders }
    enum ServiceLabels: ServiceKey { typealias Value = ServiceLabelBoard }
    enum Reader: ServiceKey { typealias Value = ReaderSession }
}

/// Values the composition root hands to features: stores that never unload, factories, and test doubles.
@MainActor
final class RelayBarEnvironment {
    let defaults: UserDefaults
    let catalog: RemoteServerCatalog
    let makeTunnels: @MainActor () -> TunnelStore
    let makeFileService: () -> any RemoteFileServing
    /// The reader's remote files; nil uses the broker's own SFTP service, sized for originals.
    let makeReaderFileService: (() -> any RemoteFileServing)?
    let makeUpdates: @MainActor (TunnelStore) -> any UpdateServicing
    let loginService: any LoginItemServicing
    let showsWindows: Bool
    let recoveryEvents: any RecoveryEvents
    let recoveryDebounce: Duration
    let serviceProbe: any ServiceProbing
    /// AppKit requests made on the reader's behalf and around quitting.
    let shell: AppShell
    /// Where the reader keeps what it saves.
    let readerStorage: ReaderStorage
    /// How long stopping may wait for RelayBar's own features once the reader has shut down.
    let stopDeadline: Duration

    init(defaults: UserDefaults, catalog: RemoteServerCatalog, makeTunnels: @escaping @MainActor () -> TunnelStore,
         makeFileService: @escaping () -> any RemoteFileServing,
         makeReaderFileService: (() -> any RemoteFileServing)? = nil,
         makeUpdates: @escaping @MainActor (TunnelStore) -> any UpdateServicing,
         loginService: any LoginItemServicing, showsWindows: Bool,
         recoveryEvents: any RecoveryEvents, recoveryDebounce: Duration, serviceProbe: any ServiceProbing,
         shell: AppShell = .live, readerStorage: ReaderStorage = .inMemory, stopDeadline: Duration = .seconds(20)) {
        self.shell = shell; self.readerStorage = readerStorage; self.stopDeadline = stopDeadline
        self.defaults = defaults; self.catalog = catalog; self.makeTunnels = makeTunnels
        self.makeFileService = makeFileService; self.makeReaderFileService = makeReaderFileService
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

/// Remote files for the reader, present while the reader is open: the hosts RelayBar knows and the SSH work behind
/// each request. The reader reaches it through the session its link opens, never directly.
struct FrameHostFeature: Feature {
    @Constant var environment: RelayBarEnvironment
    @Need(RelayServices.Tunnels.self) var tunnels
    @Offer(RelayServices.FrameHost.self) var host

    func run(_ context: FeatureContext) async throws {
        let store = tunnels, catalog = environment.catalog, transferRoot = environment.readerStorage.transferRoot
        let tunnels = { [weak context] in context?.isActive == true ? store.tunnels : [] }
        let available = { [weak context] in context?.isActive == true }
        let broker = environment.makeReaderFileService.map {
            FrameBridgeBroker(catalog: catalog, tunnels: tunnels, available: available, transferRoot: transferRoot, makeService: $0)
        } ?? FrameBridgeBroker(catalog: catalog, tunnels: tunnels, available: available, transferRoot: transferRoot)
        try context.effect("reader files", cancel: { broker.stop() }) { await broker.shutdown() }
        try broker.start()
        host.set(broker)
    }
}

extension FrameBridgeBroker {
    /// The reader's connection: each request goes straight to `respond`, and closing it ends the session and releases
    /// its work.
    func connection(ended: @escaping @MainActor (BridgeError) -> Void) -> FrameRemoteLink.Connection {
        let session = openSession(ended: ended)
        return FrameRemoteLink.Connection(transport: { [weak self] request in
            guard let self else { throw BridgeError("RelayBar is closing.", sessionFailure: .unavailable) }
            return await self.respond(request, session: session)
        }, close: { [weak self] in
            Task { @MainActor in self?.endSession(session) }
        })
    }
}

/// Present while the Remote Files window is open. Its children are the enabled preview formats.
struct RemoteFilesWindowFeature: Feature {
    @Constant var environment: RelayBarEnvironment
    @Constant var onClose: @MainActor () -> Void
    /// Open in Viewer: the reader at a folder, with the named files selected.
    @Constant var openInViewer: @MainActor (RemoteServer, String, [String]) -> Void
    @Need(RelayServices.Tunnels.self) var tunnels
    @Offer(RelayServices.RemoteWindow.self) var window
    @Offer(RelayServices.RemoteFiles.self) var files
    @Offer(RelayServices.PreviewRegistry.self) var registry
    @Offer(RelayServices.PreviewReader.self) var reader
    @Offer(RelayServices.PreviewDecoders.self) var decoders

    func run(_ context: FeatureContext) async throws {
        let service = environment.makeFileService(), previewRegistry = RemotePreviewPlugins.Registry()
        let previews = RemotePreviews(registry: previewRegistry, ready: { [weak context] in
            guard let context else { throw CancellationError() }
            try context.checkActive()
        }, stop: {}) // The parent runtime owns registrations and awaits their disposal.
        let model = RemoteFilesModel(tunnels: tunnels.tunnels, service: service,
                                     serverCatalog: environment.catalog, previews: previews)
        let windows = RemoteFilesWindowController()
        let observation = tunnels.$tunnels.sink { [weak model] in model?.updateTunnels($0) }
        windows.onClose = onClose
        model.viewer = openInViewer
        try context.effect("remote files window") {
            observation.cancel(); windows.onClose = nil; model.viewer = nil
            windows.close()
            await model.shutdown()
        }
        window.set(windows); files.set(model); registry.set(previewRegistry)
        reader.set(service); decoders.set(model.previewDecoders)
        if environment.showsWindows { windows.show(model: model) }
    }
}

// MARK: - Composition root

/// The app's one composition root: it owns the only feature runtime and is the only code that sets its tree. The
/// reader's features are one subtree in it, under `reader`, while the reader is open.
@MainActor
final class RelayBarComposition: ObservableObject {
    /// The node the reader's features are mounted under.
    nonisolated static let readerID = "reader"
    @Published var errorMessage: String?
    let runtime = FeatureRuntime()
    /// The open reader, from the window opening until the reader has shut down after it closed.
    @Published private(set) var reader: ReaderSession?
    private var readerClosing: Task<Void, Never>?
    let readerWindow: ReaderWindowController
    /// The menu bar while the reader is open.
    private(set) var mainMenu: RelayBarMainMenu?
    let preferences: PreferenceStore<RelayBarPreferences>
    let environment: RelayBarEnvironment
    private var remoteFilesOpen = false
    private var additionalFeatures: [FeatureNode]
    private var stopping = false
    private var reported: Set<String> = []
    private var observations: Set<AnyCancellable> = []
    private var storeObservation: AnyCancellable?
    private var labelsObservation: AnyCancellable?
    private let unavailableUpdates = UpdateModel(service: UnavailableUpdateService())
    /// The reader's settings for the whole run, open or not: the one owner of the reader's preference document.
    let readerSettings: ReaderSettings
    /// Made the first time the Plugins window is shown; closed and released when the app stops.
    private(set) var pluginsWindow: RelayPluginsWindowController?
    /// Made the first time Settings opens; closed and released when the app stops.
    private(set) var settingsWindow: RelaySettingsWindowController?
    /// The one catalog: RelayBar's plugins and the reader's.
    let plugins = RelayPlugins.all

    private let tunnelsPort: ServicePort<TunnelStore>
    private let loginPort: ServicePort<LaunchAtLoginModel>
    private let updatesPort: ServicePort<UpdateModel>
    private let windowPort: ServicePort<RemoteFilesWindowController>
    private let labelsPort: ServicePort<ServiceLabelBoard>
    private let hostPort: ServicePort<FrameBridgeBroker>

    var store: TunnelStore? { tunnelsPort.value }
    var login: LaunchAtLoginModel? { loginPort.value }
    var updates: UpdateModel { updatesPort.value ?? unavailableUpdates }
    var windows: RemoteFilesWindowController? { windowPort.value }
    /// Present while Website Labels runs.
    var serviceLabels: ServiceLabelBoard? { labelsPort.value }
    /// Present while the reader is open.
    var frameHost: FrameBridgeBroker? { hostPort.value }

    init(defaults: UserDefaults = .standard, preferencesURL: URL? = nil, showsWindows: Bool = true,
         makeCatalog: @MainActor () -> RemoteServerCatalog = RemoteServerCatalog.appDefault,
         makeTunnels: (@MainActor () -> TunnelStore)? = nil,
         makeFileService: @escaping () -> any RemoteFileServing = { SFTPRemoteFileService() },
         makeReaderFileService: (() -> any RemoteFileServing)? = nil,
         makeUpdates: @escaping @MainActor (TunnelStore) -> any UpdateServicing = UpdateServiceFactory.make,
         loginService: any LoginItemServicing = MainAppLoginItemService(),
         browser: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) },
         recoveryEvents: any RecoveryEvents = SystemRecoveryEvents(),
         recoveryDebounce: Duration = .seconds(2),
         serviceProbe: any ServiceProbing = HTTPServiceProbe(),
         shell: AppShell = .live, readerStorage: ReaderStorage = .inMemory, stopDeadline: Duration = .seconds(20),
         additionalFeatures: [FeatureNode] = []) {
        environment = RelayBarEnvironment(defaults: defaults, catalog: makeCatalog(), makeTunnels: makeTunnels ?? {
            TunnelStore(defaults: defaults, browserOpener: browser, persistsRetryLimit: false)
        }, makeFileService: makeFileService, makeReaderFileService: makeReaderFileService, makeUpdates: makeUpdates, loginService: loginService, showsWindows: showsWindows,
           recoveryEvents: recoveryEvents, recoveryDebounce: recoveryDebounce, serviceProbe: serviceProbe,
           shell: shell, readerStorage: readerStorage, stopDeadline: stopDeadline)
        readerWindow = ReaderWindowController(shell: shell)
        preferences = PreferenceStore(url: preferencesURL, initial: RelayBarPreferences()) { try $0.validate() }
        readerSettings = ReaderSettings(url: readerStorage.preferencesURL, defaults: readerStorage.defaults,
                                        plugins: (preferences.peek() ?? preferences.value).plugins)
        self.additionalFeatures = additionalFeatures
        tunnelsPort = runtime.port(RelayServices.Tunnels.self)
        loginPort = runtime.port(RelayServices.Login.self)
        updatesPort = runtime.port(RelayServices.Updates.self)
        windowPort = runtime.port(RelayServices.RemoteWindow.self)
        labelsPort = runtime.port(RelayServices.ServiceLabels.self)
        hostPort = runtime.port(RelayServices.FrameHost.self)

        // Views observe this object; it republishes when a service appears, changes or disappears.
        tunnelsPort.$value.sink { [weak self] store in
            self?.storeObservation = store?.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
            self?.objectWillChange.send()
        }.store(in: &observations)
        labelsPort.$value.sink { [weak self] board in
            self?.labelsObservation = board?.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
            self?.objectWillChange.send()
        }.store(in: &observations)
        for change in [loginPort.objectWillChange, updatesPort.objectWillChange, windowPort.objectWillChange,
                       hostPort.objectWillChange, preferences.objectWillChange] {
            change.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &observations)
        }
        runtime.$statuses.sink { [weak self] statuses in self?.statusesChanged(statuses) }.store(in: &observations)
        readerWindow.onClose = { [weak self] in self?.closeReader() }
        readerWindow.onBecomeKey = { [weak self] in
            guard let self, let mainMenu else { return }
            environment.shell.installMenu(mainMenu)
        }
        // Paper Appearance is drawn by the shell, not run as a feature: the saved choice applies before the first
        // window, and each later choice applies at once. This is the one place in the app that applies it.
        let saved = preferences.peek()?.plugins ?? preferences.value.plugins
        HousePalette.apply(PaperAppearance.form(saved))
        preferences.$value.dropFirst().map { PaperAppearance.form($0.plugins) }.removeDuplicates()
            .sink { HousePalette.apply($0) }.store(in: &observations)
        // The reader's plugins are in the one catalog; it reads the choices from here, before each tree is applied.
        preferences.$value.dropFirst().map(\.plugins).removeDuplicates()
            .sink { [readerSettings] in readerSettings.plugins = $0 }.store(in: &observations)
    }

    /// The whole tree, decided in one place from what the user chose and what is open.
    @FeatureTreeBuilder
    private func tree() -> [FeatureNode] {
        let environment = environment, chosen = preferences.value, close: @MainActor () -> Void = { [weak self] in
            self?.closeRemoteFiles()
        }, openInViewer: @MainActor (RemoteServer, String, [String]) -> Void = { [weak self] server, path, focus in
            self?.openInViewer(server: server, path: path, focus: focus)
        }
        FeatureNode("tunnels") { TunnelsFeature(environment: environment) }
        FeatureNode("tunnels.retry-limit") { RetryLimitSetting(limit: chosen.retryLimit) }
        if chosen.plugins.isEnabled(RelayPlugins.recovery) {
            FeatureNode("recovery") {
                RecoveryFeature(debounce: environment.recoveryDebounce, events: environment.recoveryEvents)
            }
        }
        if chosen.plugins.isEnabled(RelayPlugins.services) {
            FeatureNode("services") { ServiceLabelsFeature(probe: environment.serviceProbe) }
        }
        FeatureNode("updates") { UpdatesFeature(environment: environment) }
        FeatureNode("updates.schedule") { AutomaticUpdateSetting(enabled: chosen.automaticallyChecksForUpdates) }
        FeatureNode("login") { LoginFeature(environment: environment) }
        if remoteFilesOpen {
            FeatureNode("remote.files") {
                RemoteFilesWindowFeature(environment: environment, onClose: close, openInViewer: openInViewer)
            } children: {
                for descriptor in RemotePreviewPlugins.descriptors where chosen.preview(descriptor.id).enabled {
                    FeatureNode("preview.\(descriptor.id)") {
                        RemotePreviewFormat(kind: descriptor.id, maximumBytes: chosen.preview(descriptor.id).maximumBytes,
                                            extendedImages: descriptor.id != "image" || chosen.plugins.isEnabled(PreviewPlugins.moreImages))
                    }
                }
            }
        }
        if let reader {
            let window = readerWindow, shows = environment.showsWindows
            let host = ReaderHostActions(openRemoteFiles: { [weak self] in self?.openRemoteFiles() })
            FeatureNode(Self.readerID) {
                ReaderWindowFeature(session: reader, window: window, showsWindow: shows, host: host)
            } children: {
                FeatureNode("host") { FrameHostFeature(environment: environment) }
                reader.composition.features()
            }
        }
        additionalFeatures
    }

    /// Sets the tree from the current state. The reader calls this through its mount when its own part changes.
    private func applyTree() throws {
        try runtime.set(tree())
    }

    private func apply() async throws {
        try applyTree()
        await runtime.settled()
    }

    func start() async {
        stopping = false; errorMessage = nil; reported = []
        do {
            let defaults = environment.defaults
            try preferences.load(importing: { RelayBarPreferences.legacy(defaults) })
            try await apply()
        } catch { errorMessage = error.localizedDescription }
    }

    /// Unloads every feature: the reader first, by its own shutdown, then everything else, never waiting past the
    /// deadline. Whatever did not finish is reported.
    func stop() async {
        stopping = true
        if let closing = closeReader() { await closing.value }
        remoteFilesOpen = false
        pluginsWindow?.close()
        pluginsWindow = nil
        settingsWindow?.close()
        settingsWindow = nil
        let unfinished = await runtime.shutdown(deadline: environment.stopDeadline)
        for status in unfinished { NSLog("RelayBar: %@ did not finish unloading: %@", status.id, "\(status.phase)") }
    }

    private func statusesChanged(_ statuses: [FeatureStatus]) {
        updates.refresh()
        // A feature that failed or is stuck is told to the user once, with its reason. The reader tells its own.
        for status in statuses where !status.id.hasPrefix(Self.readerID + "/") {
            let reason: String
            switch status.phase {
            case .failed(let message): reason = message
            case .stuck(let message): reason = message
            default: reported.remove(status.id); continue
            }
            if reported.insert(status.id).inserted, !stopping { errorMessage = "\(status.id): \(reason)" }
        }
    }

    func prepareForUpdateTermination() -> Bool {
        runtime.service(RelayServices.UpdateService.self)?.prepareForApplicationTermination() ?? false
    }

    /// Replaces the features supplied from outside the app target (used to prove the extension path).
    func setAdditionalFeatures(_ features: [FeatureNode]) async throws {
        additionalFeatures = features
        try await apply()
    }

    func setRemoteFilesOpen(_ open: Bool) async throws {
        guard !stopping else { throw CancellationError() }
        remoteFilesOpen = open
        try await apply()
    }

    func openRemoteFiles() {
        guard !stopping else { return }
        if remoteFilesOpen, let windows, let model = windows.model { windows.show(model: model); return }
        Task {
            do { try await setRemoteFilesOpen(true) } catch { errorMessage = error.localizedDescription }
        }
    }

    /// The popover's Remote Files…: the reader on its start page, never the folder last on show. While the reader is
    /// busy with a file operation or a comment, its window only comes forward.
    func remoteFiles() {
        guard !stopping else { return }
        Task { await showStartPage() }
    }

    func showStartPage() async {
        let wasOpen = reader != nil && readerClosing == nil
        await openReaderNow()
        // A reader that has just opened shows its start page already.
        if wasOpen, readerClosing == nil { reader?.store.showStartPage() }
    }

    /// Open in Viewer, from the Remote Files window: the reader at that folder with the named files selected.
    func openInViewer(server: RemoteServer, path: String, focus: [String]) {
        guard !stopping, FrameBridgeEnvironment.validPath(path) else { return }
        let path = RemotePath.normalized(path), focus = Array(focus.filter(FrameBridgeEnvironment.validName).prefix(1_000))
        Task {
            await openReaderNow()
            guard let reader, readerClosing == nil, let host = frameHost else { return }
            let store = reader.store
            guard store.showsRemoteFolders else { store.errorMessage = FrameRemoteLink.hiddenMessage; return }
            await store.openRemote(host.source(server), path: path, focus: focus)
        }
    }

    func closeRemoteFiles() {
        guard !stopping, remoteFilesOpen else { return }
        Task {
            do { try await setRemoteFilesOpen(false) } catch { errorMessage = error.localizedDescription }
        }
    }

    // MARK: Reader

    /// How the reader's link reaches the remote files RelayBar offers while the reader is open: a session with the
    /// broker, or, when there is none, one that is already over.
    private var readerConnector: FrameRemoteLink.Connector {
        let port = hostPort
        return { ended in
            guard let broker = port.value else {
                return FrameRemoteLink.Connection(transport: { _ in
                    throw BridgeError("Remote folders are unavailable.", sessionFailure: .unavailable)
                })
            }
            return broker.connection(ended: ended)
        }
    }

    /// Opens the reader window, or brings it forward when it is already open. Launch never opens it.
    func openReader() {
        guard !stopping else { return }
        if let reader, readerClosing == nil, environment.showsWindows { readerWindow.show(reader); return }
        Task { await openReaderNow() }
    }

    /// Opens the reader and returns once its window feature is mounted; the reader's own features follow as it starts.
    func openReaderNow() async {
        if let readerClosing { await readerClosing.value }
        guard !stopping else { return }
        if let reader {
            if environment.showsWindows { readerWindow.show(reader) }
            return
        }
        let mount = FrameFeatureMount(runtime: runtime, path: Self.readerID) { [weak self] in try self?.applyTree() }
        let session: ReaderSession
        do { session = try ReaderSession(mount: mount, storage: environment.readerStorage, settings: readerSettings, connector: readerConnector) }
        catch { errorMessage = error.localizedDescription; return }
        reader = session
        let menu = RelayBarMainMenu(reader: session.menus, about: {
            NSApplication.shared.orderFrontStandardAboutPanel(nil)
        }, settings: { [weak self] in self?.showSettings() }, plugins: { [weak self] in self?.showPlugins() },
           quit: { [weak self] in self?.quitFromMenu() })
        mainMenu = menu
        environment.shell.setActivationPolicy(.regular)
        environment.shell.installMenu(menu)
        do { try await apply() } catch { errorMessage = error.localizedDescription }
    }

    /// The reader window closed, or the app is stopping: the window goes at once and RelayBar leaves the Dock; the
    /// reader then shuts down by its own protocol, and its window feature is unmounted after that. Returns the work
    /// to wait on, the same for every call until it has finished.
    @discardableResult
    func closeReader() -> Task<Void, Never>? {
        if let readerClosing { return readerClosing }
        guard let session = reader else { return nil }
        let task = Task { [weak self] in
            await session.shutDown()
            guard let self else { return }
            reader = nil
            do { try await apply() } catch { NSLog("RelayBar: could not unmount the reader: %@", error.localizedDescription) }
            readerClosing = nil
        }
        readerClosing = task
        readerWindow.close()
        mainMenu = nil
        environment.shell.installMenu(nil)
        environment.shell.setActivationPolicy(.accessory)
        return task
    }

    /// The Dock icon was clicked. With the reader open its window comes forward with its chooser, as it always has;
    /// false when there is no reader to bring forward.
    func reopenReader() -> Bool {
        guard let reader, readerClosing == nil else { return false }
        if environment.showsWindows { readerWindow.show(reader) }
        reader.store.presentOpenChooser()
        return true
    }

    /// RelayBar was opened again, from the Dock, Finder, Spotlight or Launchpad. The open reader comes forward with
    /// its chooser; a closed one opens on its start page, as Remote Files… opens it.
    func reopen() {
        if !reopenReader() { remoteFiles() }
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
        if pluginsWindow == nil {
            let composer = PluginComposer(runtime: runtime, plugins: plugins, isEnabled: { [weak self] plugin in
                self?.isPluginEnabled(plugin) ?? false
            }, setEnabled: { [weak self] plugin, enabled in
                try await self?.setPlugin(plugin, enabled: enabled)
            })
            pluginsWindow = RelayPluginsWindowController(composer: composer)
        }
        pluginsWindow?.show()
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

    /// Stored with RelayBar's preferences, then applied: a reader plugin applies now if the reader is open, otherwise
    /// when it next opens.
    func setPlugin(_ plugin: PluginDescriptor, enabled: Bool) async throws {
        guard plugins.contains(where: { $0.id == plugin.id }) else { throw CompositionError("Unknown plugin.") }
        try await update { $0.plugins.set(plugin, enabled: enabled) }
    }

    func previewEnabled(_ kind: String) -> Bool { preferences.value.preview(kind).enabled }
    func previewLimit(_ kind: String) -> Int64 { preferences.value.preview(kind).maximumBytes }

    func setPreviewEnabled(_ kind: String, _ enabled: Bool) async throws {
        try await update { preferences in
            var preview = preferences.preview(kind)
            preview.enabled = enabled
            preferences.previews[kind] = preview
        }
    }

    func setPreviewLimit(_ kind: String, _ bytes: Int64) async throws {
        _ = try RemotePreviewPlugins.descriptor(kind, maximumBytes: bytes)
        try await update { preferences in
            var preview = preferences.preview(kind)
            preview.maximumBytes = bytes
            preferences.previews[kind] = preview
        }
    }
}
