import AppKit
import Composition
import OSLog
import ReaderViews
import ReaderKit
import SwiftData
import SwiftUI

/// What the app asks of AppKit on the reader's behalf and around quitting. Each request goes through here, so a test
/// sees the request while its process keeps its own activation policy, menu and screen.
@MainActor
struct AppShell {
    /// `.regular` while a reader window is open, `.accessory` once the last one has closed.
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
        var replaced: NSMenu?
        return AppShell(
            setActivationPolicy: { NSApplication.shared.setActivationPolicy($0) },
            activate: { NSApplication.shared.activate() },
            installMenu: { menu in
                let app = NSApplication.shared
                if let menu {
                    if app.mainMenu !== menu.menu {
                        if replaced == nil { replaced = app.mainMenu }
                        app.mainMenu = menu.menu
                    }
                    if app.windowsMenu !== menu.windows { app.windowsMenu = menu.windows }
                } else if let previous = replaced {
                    replaced = nil
                    app.mainMenu = previous
                }
            },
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

/// One opening of the reader: its features' owner, its store and its catalog. Made when the window opens and
/// released once the window has closed and the reader has shut down.
@MainActor
final class ReaderSession {
    let composition: ReaderComposition
    let store: LibraryStore
    let container: ModelContainer
    let menus: ReaderMenus
    private let shutdown: ReaderShutdown

    /// `settings` are the app's for its whole run; `connector` reaches the remote files RelayBar offers.
    init(mount: ReaderFeatureMount, storage: ReaderStorage, settings: ReaderSettings,
         connector: @escaping ReaderRemoteLink.Connector) throws {
        container = try storage.openCatalog()
        composition = ReaderComposition(mount: mount, connector: connector, settings: settings)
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
    /// Called each time the window becomes key.
    var onBecomeKey: (() -> Void)?

    /// Where the line for each showing goes: the system log under RelayBar's identifier. A test replaces it.
    var log: (String) -> Void = { line in ReaderWindowController.logger.notice("\(line, privacy: .public)") }
    private nonisolated static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.lx2026.RelayBar",
                                                   category: "file-window")

    init(shell: AppShell) { self.shell = shell }

    /// One line each time the file window is asked for, naming what asked; never a path or a host.
    func logShown(asked request: FileWindowRequest) { log("shown asked=\(request.rawValue)") }

    /// Shows the session's window, making it the first time; a window already open comes forward.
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

    func windowDidBecomeKey(_ notification: Notification) { onBecomeKey?() }

    func windowWillClose(_ notification: Notification) {
        guard let window, notification.object as? NSWindow === window else { return }
        window.delegate = nil
        self.window = nil
        // The hosted views go with the window, so nothing in them outlives the reader.
        DispatchQueue.main.async { window.contentView = nil }
        onClose?()
    }
}

/// Present while the reader is open. Its children are RelayBar's remote files for the reader and the reader's own
/// features, which the reader decides.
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
