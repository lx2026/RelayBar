import AppKit
import Combine
import Composition
import OSLog
import ReaderViews
import ReaderKit
import ReaderCore
import SwiftData
import SwiftUI

/// What the app asks of AppKit on the reader's behalf and around quitting. Each request goes through here, so a test
/// sees the request while its process keeps its own activation policy, menu and screen.
@MainActor
struct AppShell {
    /// `.regular` while the reader's window is open, `.accessory` once it has closed.
    var setActivationPolicy: @MainActor (NSApplication.ActivationPolicy) -> Void
    /// Brings the app forward after one of its windows was shown.
    var activate: @MainActor () -> Void
    /// Installs the main menu and its Window menu; nil gives back the menu the app had before.
    var installMenu: @MainActor (RelayBarMainMenu?) -> Void
    /// Makes the reader's window.
    var makeWindow: @MainActor (_ contentRect: NSRect, _ style: NSWindow.StyleMask) -> NSWindow
    /// The name the reader window's frame is saved under; nil saves nothing.
    var frameAutosaveName: String?
    /// Asks "Quit RelayBar?" and says whether the person chose Quit.
    var confirmQuit: @MainActor () -> Bool
    /// Quits the app, through `applicationShouldTerminate`.
    var terminate: @MainActor () -> Void

    static var live: AppShell {
        let keeper = MainMenuKeeper()
        return AppShell(
            setActivationPolicy: { NSApplication.shared.setActivationPolicy($0) },
            activate: { NSApplication.shared.activateOverOtherApps() },
            installMenu: { keeper.keep($0) },
            makeWindow: { NSWindow(contentRect: $0, styleMask: $1, backing: .buffered, defer: false) },
            frameAutosaveName: "RelayBar Reader",
            confirmQuit: {
                let alert = NSAlert()
                alert.messageText = "Quit RelayBar?"
                alert.informativeText = "Running tunnels will stop."
                alert.addButton(withTitle: "Quit")
                alert.addButton(withTitle: "Cancel")
                return alert.runModal() == .alertFirstButtonReturn
            },
            terminate: { NSApplication.shared.terminate(nil) })
    }
}

/// Keeps RelayBar's menu bar as the app's main menu while the file window is open. SwiftUI owns the app's menu
/// through its `MenuBarExtra` scene: it sets its own main menu again when the popover closes, rewrites the items of
/// whatever menu is the main menu when the app is shown again after Hide, and sets its own Services menu. Whatever
/// changes them, RelayBar's menus, items, Window, Services and Help menus are put back at once, so the reader's menus
/// and their keys are always in the menu bar. Some of those changes announce nothing, such as an item's submenu
/// replaced, so the app menu is also put back as it is about to open: RelayBar ▸ Services then lists the system's
/// services. With nil the menus the app had before come back and nothing is kept.
@MainActor
final class MainMenuKeeper: NSObject, NSMenuDelegate {
    private let app: NSApplication
    private var kept: RelayBarMainMenu?
    /// The main, Services and Help menus the app had before RelayBar's.
    private var replaced: (main: NSMenu?, services: NSMenu?, help: NSMenu?)?
    private var observations: [NSKeyValueObservation] = []
    private var itemObservers: [NSObjectProtocol] = []
    /// What `servicesMenu` read back after RelayBar's was last set. In the running app it reads back as another, empty
    /// menu while AppKit fills RelayBar's; setting it again would only announce another change, so it is set again
    /// only when something else has changed it since.
    private var servicesReadBack: NSMenu?

    init(app: NSApplication = .shared) { self.app = app }

    func keep(_ menu: RelayBarMainMenu?) {
        guard let menu else {
            stopObserving()
            if kept?.appMenu.delegate === self { kept?.appMenu.delegate = nil }
            kept = nil
            servicesReadBack = nil
            if let replaced {
                app.mainMenu = replaced.main
                app.servicesMenu = replaced.services
                app.helpMenu = replaced.help
            }
            replaced = nil
            return
        }
        if kept == nil { replaced = (app.mainMenu, app.servicesMenu, app.helpMenu) }
        if kept !== menu {
            stopObserving()
            if kept?.appMenu.delegate === self { kept?.appMenu.delegate = nil }
        }
        kept = menu
        menu.appMenu.delegate = self
        restore()
        guard observations.isEmpty else { return }
        observations = [
            app.observe(\.mainMenu) { [weak self] _, _ in self?.scheduleRestore() },
            app.observe(\.windowsMenu) { [weak self] _, _ in self?.scheduleRestore() },
            app.observe(\.servicesMenu) { [weak self] _, _ in self?.scheduleRestore() },
            app.observe(\.helpMenu) { [weak self] _, _ in self?.scheduleRestore() }
        ]
        let names = [NSMenu.didAddItemNotification, NSMenu.didRemoveItemNotification, NSMenu.didChangeItemNotification]
        itemObservers = [menu.menu, menu.appMenu].flatMap { watched in
            names.map { name in
                NotificationCenter.default.addObserver(forName: name, object: watched, queue: nil) { [weak self] _ in
                    self?.scheduleRestore()
                }
            }
        }
    }

    /// The app menu is about to be drawn or searched for a key: whatever replaced its items or its Services menu
    /// without announcing it is put back first.
    nonisolated func menuNeedsUpdate(_ menu: NSMenu) {
        MainActor.assumeIsolated { restore() }
    }

    /// After the change has finished, so the code that made it never sees its menu swapped mid-call.
    private nonisolated func scheduleRestore() {
        Task { @MainActor in self.restore() }
    }

    private func restore() {
        guard let kept else { return }
        if !kept.menu.items.elementsEqual(kept.tops, by: ===) { kept.menu.items = kept.tops }
        for (top, submenu) in zip(kept.tops, kept.submenus) where top.submenu !== submenu { top.submenu = submenu }
        if !kept.appMenu.items.elementsEqual(kept.appItems, by: ===) { kept.appMenu.items = kept.appItems }
        if kept.servicesItem.submenu !== kept.services { kept.servicesItem.submenu = kept.services }
        if app.mainMenu !== kept.menu { app.mainMenu = kept.menu }
        if app.windowsMenu !== kept.windows { app.windowsMenu = kept.windows }
        if app.servicesMenu !== kept.services, app.servicesMenu !== servicesReadBack || servicesReadBack == nil {
            app.servicesMenu = kept.services
            servicesReadBack = app.servicesMenu
        }
        if app.helpMenu !== kept.help { app.helpMenu = kept.help }
    }

    private func stopObserving() {
        observations = []
        for observer in itemObservers { NotificationCenter.default.removeObserver(observer) }
        itemObservers = []
    }
}

extension NSApplication {
    /// Comes forward over the app in front, as the separate reader app did. A window shown from the popover was asked
    /// for by the person, but the click on the status item does not give the app the system's leave to come forward,
    /// so `activate()` alone leaves the window behind the app in front with the keyboard there. The deprecated
    /// `activate(ignoringOtherApps:)` is called through its selector.
    func activateOverOtherApps() {
        let selector = NSSelectorFromString("activateIgnoringOtherApps:")
        guard responds(to: selector) else { activate(); return }
        typealias Activate = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(method(for: selector), to: Activate.self)(self, selector, true)
    }
}

/// Where the reader keeps what it saves, and how long its shutdown may take.
struct ReaderStorage {
    /// The reader's preference document, separate from RelayBar's own; nil keeps it in memory.
    var preferencesURL: URL?
    /// The reader's catalog (recent folders, favourites, opened marks); nil keeps it in memory.
    var catalogURL: URL?
    var defaults: UserDefaults
    /// The reader's own shutdown protocol: cleanup is awaited this long after everything was cancelled.
    var shutdownDeadline: Duration = .seconds(10)

    /// Both files sit in RelayBar's Application Support folder, beside RelayBar's preferences.
    static func inApplicationSupport(_ folder: URL, defaults: UserDefaults = .standard) -> ReaderStorage {
        ReaderStorage(preferencesURL: folder.appendingPathComponent("reader-preferences.json"),
                      catalogURL: folder.appendingPathComponent("reader-catalog.store"), defaults: defaults)
    }

    static var inMemory: ReaderStorage { ReaderStorage(preferencesURL: nil, catalogURL: nil, defaults: .standard) }

    @MainActor
    func openCatalog() throws -> ModelContainer {
        guard let catalogURL else {
            return try ModelContainer(for: ReaderCatalogStore.schema,
                                      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        try FileManager.default.createDirectory(at: catalogURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        return try ReaderCatalogStore.open(at: catalogURL)
    }
}

/// The reader: its features' owner, its store and its catalog. Made when the window first opens, kept while the
/// window is closed, and released once the reader has shut down as RelayBar quits.
@MainActor
final class ReaderSession {
    let composition: ReaderComposition
    let store: LibraryStore
    let container: ModelContainer
    let menus: ReaderMenus
    private let shutdown: ReaderShutdown

    /// `preferences` are the app's for its whole run; `pluginChoices` publishes the app's plugin choices, which the
    /// reader's plugins are among; `connector` reaches the remote files RelayBar offers; `plugins` are the reader
    /// plugins the app mounts.
    init(runtime: FeatureRuntime, at path: String, plugins: [ReaderPlugin], storage: ReaderStorage, preferences: ReaderPreferences,
         pluginChoices: AnyPublisher<PluginChoices, Never>, connector: @escaping ReaderRemoteLink.Connector) throws {
        container = try storage.openCatalog()
        composition = ReaderComposition(runtime: runtime, at: path, plugins: plugins, connector: connector, preferences: preferences,
                                        pluginChoices: pluginChoices)
        store = LibraryStore(defaults: storage.defaults, previews: composition)
        menus = ReaderMenus(store: store)
        shutdown = ReaderShutdown(store: store, deadline: storage.shutdownDeadline)
    }

    /// The reader's own shutdown: its work is cancelled, its features leave the app's tree, and its cleanup is awaited
    /// up to its deadline. Every call waits for the same one.
    func shutDown() async { await shutdown.run() }
}

/// What asked for the file window: the popover's Remote Files…, opening RelayBar again, or the menu's Open Quickly….
enum FileWindowRequest: String { case popover, reopen, menu }

/// The reader's window: a hidden title bar with the traffic lights placed by the reader's own chrome.
@MainActor
final class ReaderWindowController: NSObject, NSWindowDelegate {
    static let defaultSize = NSSize(width: 1_280, height: 800)
    static let minimumSize = NSSize(width: 960, height: 640)
    static let title = "RelayBar"

    private let shell: AppShell
    private(set) var window: NSWindow?
    /// Called once the window has closed, by any means.
    var onClose: (() -> Void)?

    /// Where the line for each showing goes: the system log under RelayBar's identifier. A test replaces it.
    var log: (String) -> Void = { line in ReaderWindowController.logger.notice("\(line, privacy: .public)") }
    private nonisolated static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.lx2026.RelayBar",
                                                   category: "file-window")

    init(shell: AppShell) { self.shell = shell }

    /// One line each time the file window is asked for, naming what asked; never a path or a host.
    func logShown(asked request: FileWindowRequest) { log("shown asked=\(request.rawValue)") }

    /// Shows the session's window, making it each time it was closed; a window already open comes forward. A closed
    /// window's views went with it, so a new one is drawn from what the reader kept.
    func show(_ session: ReaderSession) {
        if let window {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            shell.activate()
            return
        }
        let window = shell.makeWindow(NSRect(origin: .zero, size: Self.defaultSize),
                                      [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView])
        window.title = Self.title
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.collectionBehavior.insert(.fullScreenPrimary)
        // As in the earlier separate app: the reader is at least 960 × 640 below the hidden title bar, draws under the bar
        // itself, and its overlays keep clear of it. The hosted view keeps the window's minimum to that.
        window.contentMinSize = Self.minimumSize
        window.contentView = NSHostingView(rootView: ReaderRootView(store: session.store, modelContainer: session.container)
            .frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height))
        window.setContentSize(Self.defaultSize)
        window.center()
        if let name = shell.frameAutosaveName { window.setFrameAutosaveName(name) }
        window.delegate = self
        session.store.window = { [weak window] in window }
        self.window = window
        window.makeKeyAndOrderFront(nil)
        shell.activate()
    }

    func close() { window?.close() }

    func windowWillClose(_ notification: Notification) {
        guard let window, notification.object as? NSWindow === window else { return }
        window.delegate = nil
        self.window = nil
        // The hosted views go with the window; the reader keeps its state, and the next window draws it again.
        DispatchQueue.main.async { window.contentView = nil }
        onClose?()
    }
}

/// Present while the reader runs, its window open or closed, until RelayBar quits. Its children are RelayBar's remote
/// files for the reader and the reader's own features, which the reader decides.
struct ReaderWindowFeature: Feature {
    @Constant var session: ReaderSession
    @Constant var window: ReaderWindowController
    let showsWindow: Bool
    @Offer(RelayServices.Reader.self) var reader

    func run(_ context: FeatureContext) async throws {
        let window = window, store = session.store
        try context.effect("reader window") {
            window.close()
            store.window = { nil }
        }
        reader.set(session)
        if showsWindow { window.show(session) }
    }
}
