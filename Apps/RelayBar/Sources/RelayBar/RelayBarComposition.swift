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
    let makeUpdates: @MainActor (TunnelStore) -> any UpdateServicing
    let loginService: any LoginItemServicing
    let showsWindows: Bool
    let recoveryEvents: any RecoveryEvents
    let recoveryDebounce: Duration
    let serviceProbe: any ServiceProbing
    /// Where the Frame bridge puts its socket: the shared app-group container, or a test's own folder.
    let bridgeRoot: () throws -> URL
    /// The installed Frame, for the start-page request.
    let frame: FrameApplication
    /// AppKit requests made on the reader's behalf and around quitting.
    let shell: AppShell
    /// Where the reader keeps what it saves.
    let readerStorage: ReaderStorage
    /// How long stopping may wait for RelayBar's own features once the reader has shut down.
    let stopDeadline: Duration

    init(defaults: UserDefaults, catalog: RemoteServerCatalog, makeTunnels: @escaping @MainActor () -> TunnelStore,
         makeFileService: @escaping () -> any RemoteFileServing,
         makeUpdates: @escaping @MainActor (TunnelStore) -> any UpdateServicing,
         loginService: any LoginItemServicing, showsWindows: Bool,
         recoveryEvents: any RecoveryEvents, recoveryDebounce: Duration, serviceProbe: any ServiceProbing,
         bridgeRoot: @escaping () throws -> URL, frame: FrameApplication = FrameApplication(),
         shell: AppShell = .live, readerStorage: ReaderStorage = .inMemory, stopDeadline: Duration = .seconds(20)) {
        self.frame = frame
        self.shell = shell; self.readerStorage = readerStorage; self.stopDeadline = stopDeadline
        self.defaults = defaults; self.catalog = catalog; self.makeTunnels = makeTunnels
        self.makeFileService = makeFileService; self.makeUpdates = makeUpdates
        self.loginService = loginService; self.showsWindows = showsWindows
        self.recoveryEvents = recoveryEvents
        self.recoveryDebounce = recoveryDebounce
        self.serviceProbe = serviceProbe; self.bridgeRoot = bridgeRoot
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

/// Remote-file authority for Frame. Discovery and cold launch work before Frame has a session.
struct FrameHostFeature: Feature {
    @Constant var environment: RelayBarEnvironment
    @Need(RelayServices.Tunnels.self) var tunnels
    @Offer(RelayServices.FrameHost.self) var host

    func run(_ context: FeatureContext) async throws {
        let store = tunnels
        let broker = FrameBridgeBroker(catalog: environment.catalog, defaults: environment.defaults, tunnels: { [weak context] in
            context?.isActive == true ? store.tunnels : []
        }, available: { [weak context] in context?.isActive == true }, socketRoot: environment.bridgeRoot, frame: environment.frame)
        broker.start()
        try context.effect("frame bridge", cancel: { broker.stop() }) { await broker.shutdown() }
        host.set(broker)
    }
}

/// Present while the Remote Files window is open. Its children are the enabled preview formats.
struct RemoteFilesWindowFeature: Feature {
    @Constant var environment: RelayBarEnvironment
    @Constant var onClose: @MainActor () -> Void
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
        try context.effect("remote files window") {
            observation.cancel(); windows.onClose = nil
            windows.close()
            await model.shutdown()
        }
        window.set(windows); files.set(model); registry.set(previewRegistry)
        reader.set(service); decoders.set(model.previewDecoders)
        if environment.showsWindows { windows.show(model: model) }
    }
}

/// Connects the open window to the Frame host. The window shows Open in Frame only while this runs.
struct OpenInFrameFeature: Feature {
    @Need(RelayServices.RemoteFiles.self) var files
    @Need(RelayServices.FrameHost.self) var host

    func run(_ context: FeatureContext) async throws {
        let files = files, host = host
        files.frameViewer = { [weak context] server, path, focus in
            guard let context else { throw CancellationError() }
            try context.checkActive()
            host.openInFrame(server: server, path: path, focus: focus)
        }
        try context.effect("open in frame") { files.frameViewer = nil }
    }
}

// MARK: - Composition root

/// The app's one composition root: it owns the only feature runtime and is the only code that sets its tree. The
/// reader's features are one subtree in it, under `reader`, while the reader is open.
@MainActor
final class RelayBarComposition: ObservableObject {
    /// The node the reader's features are mounted under.
    static let readerID = "reader"
    @Published var errorMessage: String?
    let runtime = FeatureRuntime()
    /// The open reader, from the window opening until the reader has shut down after it closed.
    private(set) var reader: ReaderSession?
    private var readerClosing: Task<Void, Never>?
    let readerWindow: ReaderWindowController
    /// The menu bar while the reader is open.
    private(set) var mainMenu: RelayBarMainMenu?
    let preferences: PreferenceStore<RelayBarPreferences>
    let environment: RelayBarEnvironment
    private let startsBridge: Bool
    private var remoteFilesOpen = false
    private var additionalFeatures: [FeatureNode]
    private var stopping = false
    private var reported: Set<String> = []
    private var observations: Set<AnyCancellable> = []
    private var storeObservation: AnyCancellable?
    private var labelsObservation: AnyCancellable?
    private let unavailableUpdates = UpdateModel(service: UnavailableUpdateService())
    /// Made the first time the Plugins window is shown; closed and released when the app stops.
    private(set) var pluginsWindow: RelayPluginsWindowController?
    /// Made the first time Settings opens; closed and released when the app stops.
    private(set) var settingsWindow: RelaySettingsWindowController?
    /// The catalog as decided at launch, when Open in Frame's default was set from whether Frame was installed.
    let plugins: [PluginDescriptor]
    let framePlugin: PluginDescriptor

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
    /// Present while Open in Frame runs and the bridge is listening.
    var frameHost: FrameBridgeBroker? { hostPort.value }

    init(defaults: UserDefaults = .standard, preferencesURL: URL? = nil,
         startsBridge: Bool = true, showsWindows: Bool = true,
         makeCatalog: @MainActor () -> RemoteServerCatalog = RemoteServerCatalog.appDefault,
         makeTunnels: (@MainActor () -> TunnelStore)? = nil,
         makeFileService: @escaping () -> any RemoteFileServing = { SFTPRemoteFileService() },
         makeUpdates: @escaping @MainActor (TunnelStore) -> any UpdateServicing = UpdateServiceFactory.make,
         loginService: any LoginItemServicing = MainAppLoginItemService(),
         browser: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) },
         recoveryEvents: any RecoveryEvents = SystemRecoveryEvents(),
         recoveryDebounce: Duration = .seconds(2),
         serviceProbe: any ServiceProbing = HTTPServiceProbe(),
         frameInstalled: Bool = NSWorkspace.shared.urlForApplication(withBundleIdentifier: FrameBridgeEnvironment.frameBundle) != nil,
         bridgeRoot: @escaping () throws -> URL = FrameBridgeEnvironment.root,
         frame: FrameApplication = FrameApplication(),
         shell: AppShell = .live, readerStorage: ReaderStorage = .inMemory, stopDeadline: Duration = .seconds(20),
         additionalFeatures: [FeatureNode] = []) {
        environment = RelayBarEnvironment(defaults: defaults, catalog: makeCatalog(), makeTunnels: makeTunnels ?? {
            TunnelStore(defaults: defaults, browserOpener: browser, persistsRetryLimit: false)
        }, makeFileService: makeFileService, makeUpdates: makeUpdates, loginService: loginService, showsWindows: showsWindows,
           recoveryEvents: recoveryEvents, recoveryDebounce: recoveryDebounce, serviceProbe: serviceProbe,
           bridgeRoot: bridgeRoot, frame: frame, shell: shell, readerStorage: readerStorage, stopDeadline: stopDeadline)
        readerWindow = ReaderWindowController(shell: shell)
        preferences = PreferenceStore(url: preferencesURL, initial: RelayBarPreferences()) { try $0.validate() }
        self.startsBridge = startsBridge
        self.additionalFeatures = additionalFeatures
        plugins = RelayPlugins.all(frameInstalled: frameInstalled)
        framePlugin = RelayPlugins.frame(installed: frameInstalled)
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
    }

    /// The whole tree, decided in one place from what the user chose and what is open.
    @FeatureTreeBuilder
    private func tree() -> [FeatureNode] {
        let environment = environment, chosen = preferences.value, close: @MainActor () -> Void = { [weak self] in
            self?.closeRemoteFiles()
        }
        let frame = chosen.plugins.isEnabled(framePlugin)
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
        if startsBridge && frame { FeatureNode("frame.host") { FrameHostFeature(environment: environment) } }
        if remoteFilesOpen {
            FeatureNode("remote.files") { RemoteFilesWindowFeature(environment: environment, onClose: close) } children: {
                for descriptor in RemotePreviewPlugins.descriptors where chosen.preview(descriptor.id).enabled {
                    FeatureNode("preview.\(descriptor.id)") {
                        RemotePreviewFormat(kind: descriptor.id, maximumBytes: chosen.preview(descriptor.id).maximumBytes,
                                            extendedImages: descriptor.id != "image" || chosen.plugins.isEnabled(PreviewPlugins.moreImages))
                    }
                }
                if frame { FeatureNode("open-in-frame") { OpenInFrameFeature() } }
            }
        }
        if let reader {
            let window = readerWindow, shows = environment.showsWindows
            FeatureNode(Self.readerID) { ReaderWindowFeature(session: reader, window: window, showsWindow: shows) } children: {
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

    /// Refreshed when the popover opens or its Frame bridge changes. Drawing reads only the stored hint.
    @Published private(set) var remoteFilesOpensFrame = false
    func refreshRemoteFilesHint() { remoteFilesOpensFrame = frameHost?.startPageApplication != nil }

    /// The popover's Remote Files…: Frame's start page when Open in Frame runs, a verified Frame that has the page is
    /// installed and it is already allowed in; the Remote Files window in every other case.
    func remoteFiles() {
        guard !stopping else { return }
        if frameHost?.showStartPage(onFailure: { [weak self] in self?.openRemoteFiles() }) == true { return }
        openRemoteFiles()
    }

    func closeRemoteFiles() {
        guard !stopping, remoteFilesOpen else { return }
        Task {
            do { try await setRemoteFilesOpen(false) } catch { errorMessage = error.localizedDescription }
        }
    }

    func revokeFrame() { runtime.service(RelayServices.FrameHost.self)?.revoke() }

    // MARK: Reader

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
        do { session = try ReaderSession(mount: mount, storage: environment.readerStorage) }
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

    /// Open in Frame's default can differ at the next launch, so its choice is pinned even when it matches today's.
    func setPlugin(_ plugin: PluginDescriptor, enabled: Bool) async throws {
        let pins = plugin.id == framePlugin.id
        try await update { pins ? $0.plugins.pin(plugin, enabled: enabled) : $0.plugins.set(plugin, enabled: enabled) }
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
