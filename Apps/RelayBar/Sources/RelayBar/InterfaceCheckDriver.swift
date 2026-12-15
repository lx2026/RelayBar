import AppKit
import Composition
import Observation
import ReaderKit
import WebKit
import ServerViewers
import SwiftUI

/// The copy `InterfaceCheck` starts: the app as a person starts it, with the same scenes and delegate, and this driver
/// pressing keys and clicking in it. Events go to the app's own queue, so each takes the path a person's takes from
/// `NSApplication.sendEvent` on: the key window, the reader's key handling, then the menu bar. Each row is judged by
/// what the interface shows: the main menu AppKit holds, the first responder and the window's views.
@MainActor
final class InterfaceCheckDriver: NSObject {
    nonisolated static let flag = "--interface-check-driver"

    struct Configuration {
        let library: URL
        let pictures: URL
        /// Pictures for every row, or for failed rows only.
        let picturesForAll: Bool
    }

    /// Set from the arguments before the app starts; only the copy the check made accepts them.
    static var configuration: Configuration?

    /// Reads the driver's arguments, or ends the process when this is not the check's copy, so the installed app
    /// never drives itself on the person's own data.
    static func configure(_ arguments: [String], identifier: String?) {
        guard identifier?.hasSuffix(InterfaceCheck.identifierSuffix) == true, arguments.count == 3 else {
            InterfaceCheck.say("only the copy that \(InterfaceCheck.flag) makes runs the driver", error: true)
            exit(InterfaceCheck.Exit.usage.rawValue)
        }
        configuration = Configuration(library: URL(fileURLWithPath: arguments[0], isDirectory: true),
                                      pictures: URL(fileURLWithPath: arguments[1], isDirectory: true),
                                      picturesForAll: arguments[2] == "all")
    }

    /// Called once the app has started; drives it and ends the process with the result.
    static func startIfConfigured(_ composition: RelayBarComposition) {
        guard let configuration, ScreenEffects.allowsInterfaceCheck() else { return }
        let driver = InterfaceCheckDriver(composition: composition, configuration: configuration)
        Task { await driver.run() }
    }

    private let composition: RelayBarComposition
    private let configuration: Configuration
    private var rows = 0, failures = 0, skips = 0
    /// The main menu SwiftUI gave the app before the reader opened; SwiftUI sets it again when the popover closes.
    private var swiftUIMenu: NSMenu?
    /// Set when no event in this process showed the popover; the rows that need it are then skipped.
    private var statusItemUnreachable = false
    private static let unreachable = "unproven: no event in this process shows it. A posted click and one sent "
        + "through the app reach the status bar button and its own click runs, but the popover stays hidden; the menu "
        + "bar is drawn by the system, whose click reaches the app another way"
    private var sent: [NSMenuItem] = []
    private var termination: DispatchSourceSignal?
    /// The file window is entering or leaving full screen; a key pressed meanwhile meets a window in motion.
    private var fullScreenChanging = false
    /// How many times the file window has finished entering full screen.
    private var fullScreenEntries = 0

    private init(composition: RelayBarComposition, configuration: Configuration) {
        self.composition = composition
        self.configuration = configuration
        super.init()
    }

    private var readerWindow: NSWindow? { composition.readerWindow.window }
    private var store: LibraryStore? { composition.reader?.store }

    // MARK: Run

    private func run() async {
        // The parent ends a run when the person comes back: the windows go first.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler {
            MainActor.assumeIsolated { for window in NSApp.windows { window.orderOut(nil) } }
            exit(InterfaceCheck.Exit.interrupted.rawValue)
        }
        source.resume()
        termination = source
        // SwiftUI describes its views to accessibility only once something asks for that; the check finds the
        // popover's button and reads the find bar's count through it, in this process.
        _ = NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: NSNumber(value: true),
                          with: "AXEnhancedUserInterface")
        traceClicks()
        NotificationCenter.default.addObserver(self, selector: #selector(menuSent(_:)),
                                               name: NSMenu.willSendActionNotification, object: nil)
        for name in [NSWindow.willEnterFullScreenNotification, NSWindow.didEnterFullScreenNotification,
                     NSWindow.willExitFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(fullScreenChanged(_:)), name: name, object: nil)
        }
        swiftUIMenu = NSApp.mainMenu
        log("main menu before the reader: \(menuTitles())")
        // Nothing is activated here: the app starts in the background, as it does when a person clicks its status
        // item while another app is in front.
        await openedFromPopover()
        await pointRows("opened", document: false)
        if await openFolder() { await pointRows("folder", document: true); await pdfRow("folder") }
        await popoverShownAndClosed()
        await pointRows("popover", document: store?.selectedPhoto != nil)
        await settingsAndPluginsShown()
        await pointRows("settings", document: store?.selectedPhoto != nil)
        await leftAndReturned()
        await pointRows("returned", document: store?.selectedPhoto != nil)
        await remoteFilesWindowRows()
        await closeRow()
        await closedRows()
        await screenShortcutRow()
        await dcvRows()
        await keepAwakeRows()
        await finish()
    }

    /// The system menu bar may ignore a posted click. Exercise the same menu
    /// content in its own window even when that part of the check was skipped.
    private func keepAwakeRows() async {
        guard let session = composition.runtime.service(KeepAwakeService.self) else {
            report("power", "Keep Awake is available", false, "missing plugin")
            return
        }
        defer { session.stop() }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: RelayBarPopoverLayout.size),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: RelayBarMenuContent(composition: composition))
        window.center()
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        let before = session.closedLid.enabled
        let stop = before == true ? "No Session" : "Normal"
        for (label, target) in [("Keep Awake", KeepAwake.Mode.normal), ("Keep System Awake", .system),
                                ("Keep System & Display Awake", .display), (stop, .normal)] {
            let found = await wait(3) { window.isKeyWindow && Self.elementFrame(labelled: label, in: window) != nil }
            guard found, let frame = Self.elementFrame(labelled: label, in: window) else {
                report("power", label, false, "no accessible control")
                return
            }
            click(at: NSPoint(x: frame.midX, y: frame.midY), in: window)
            let ready = await wait(3) {
                Self.elementFrame(labelled: "Back", in: window) != nil && session.mode == target && !session.paused
            }
            report("power", label, ready, session.error ?? session.mode.rawValue)
            if !ready { return }
        }

        // Exercise the real review in either direction. Never ask for administrator access.
        let action = before == true ? "Restore Sleep…" : "Disable Sleep…"
        for (label, expected) in [("Closed-Lid Mode", action), ("Cancel", "Closed-Lid Mode")] {
            guard let frame = Self.elementFrame(labelled: label, in: window) else {
                report("power", label, false, "no accessible control")
                return
            }
            click(at: NSPoint(x: frame.midX, y: frame.midY), in: window)
            let ready = await wait(3) { Self.elementFrame(labelled: expected, in: window) != nil }
            let unchanged = before != nil && before == ClosedLidMode.readSystem() && !session.closedLid.requesting
            report("power", label, ready && unchanged, "expected \(expected), system sleep unchanged: \(unchanged)")
            if !ready { return }
        }
    }

    /// Use the installed plugin and window, with no real host or network access.
    /// A saved, stopped screen must be reachable without starting SSH or using the owner's profiles.
    private func screenShortcutRow() async {
        guard let store = composition.store else { return }
        let tunnel = Tunnel(name: "Studio", localPort: 5901, destinationHost: "localhost",
                            destinationPort: 5900, sshHost: "viewer.invalid")
        store.add(tunnel)
        let menu = NSWindow(contentRect: NSRect(origin: .zero, size: RelayBarPopoverLayout.size),
                            styleMask: [.titled], backing: .buffered, defer: false)
        menu.isReleasedWhenClosed = false
        menu.contentView = NSHostingView(rootView: RelayBarMenuContent(composition: composition))
        menu.center()
        menu.makeKeyAndOrderFront(nil)
        defer {
            composition.screenWindow.window?.close()
            menu.close()
            store.delete(tunnel)
        }
        let labels = ["Remote Files…", "Open Screen", "Quit RelayBar"]
        let ready = await wait(3) {
            labels.allSatisfy { Self.elementFrame(labelled: $0, in: menu) != nil }
        }
        picture("server", "shortcuts")
        if let frame = Self.elementFrame(labelled: "Open Screen", in: menu) {
            click(at: NSPoint(x: frame.midX, y: frame.midY), in: menu)
        }
        let desktop = composition.screenWindow
        let opened = await wait(3) {
            guard let window = desktop.window, window.isKeyWindow else { return false }
            return Self.elementFrame(labelled: "Search desktops", in: window) != nil
                && Self.elementFrame(labelled: "Mac username", in: window) != nil
        }
        let valid = ready && opened && store.phase(for: tunnel) == .stopped
            && Self.elementFrame(labelled: "Open Amazon DCV", in: menu) == nil
        report("closed", "Screen opens on a stopped forward", valid,
               valid ? "One Screen action, SSH stayed stopped" : "shortcut or login window missing")
        guard let window = desktop.window, let model = desktop.workspace else { return }
        let fields = Self.elementFrame(labelled: "Mac password", in: window) != nil
            && Self.elementFrame(labelled: "Save in Keychain", in: window) != nil
        report("closed", "Mac User sign-in", fields,
               fields ? "username and secure password available" : "missing Mac login fields")
        picture("server", "mac-user")
        model.query = "Studio"
        ScreenEffects.minimize(window)
        let minimized = await wait(3) { window.isMiniaturized }
        menu.makeKeyAndOrderFront(nil)
        if let frame = Self.elementFrame(labelled: "Open Screen", in: menu) {
            click(at: NSPoint(x: frame.midX, y: frame.midY), in: menu)
        }
        let raised = await wait(3) {
            minimized && window.isKeyWindow && !window.isMiniaturized && desktop.workspace === model && model.query == "Studio"
        }
        report("closed", "Screen returns to the same window", raised,
               raised ? "search retained" : "lost Screen state")
        await screenLoginRow(tunnel, store: store)
    }

    /// The isolated copy has no login Keychain. Exercise the real form with a
    /// local account fixture. ScreenLoginTests exercise Security and live SSH.
    @MainActor private final class LoginFixture: ScreenLoginStore {
        var account: ScreenAccount?
        func savedAccount(macUser: Bool) -> ScreenAccount? { macUser ? account : nil }
        func password(for account: ScreenAccount) throws -> String { throw CancellationError() }
        func save(_ password: String, for account: ScreenAccount) throws { throw CancellationError() }
        func forget(macUser: Bool) { if macUser { account = nil } }
    }

    private func screenLoginRow(_ tunnel: Tunnel, store: TunnelStore) async {
        let desktop = composition.screenWindow
        guard let source = desktop.workspace?.source as? ForwardDesktops, let route = source.current else {
            report("closed", "Screen recalls the saved account", false, "no selected forward")
            return
        }
        let logins = LoginFixture()
        let username = "studio-reader"
        logins.account = ScreenAccount(username: username)
        source.makeLogins = { _, _ in logins }
        source.edit(route)
        source.select(.forward(route))
        let recalled = await wait(3) {
            guard let window = desktop.window, window.isKeyWindow else { return false }
            let fields = Self.views(in: window.contentView).compactMap { $0 as? NSTextField }
            return fields.contains { $0.stringValue == username }
                && Self.elementFrame(labelled: "Save in Keychain", in: window) == nil
                && Self.elementFrame(labelled: "Forget saved login", in: window) != nil
        }
        let stopped = store.phase(for: tunnel) == .stopped
        report("closed", "Screen recalls the saved account", recalled && stopped,
               recalled && stopped ? "fixture account shown, SSH stayed stopped" : "unexpected account or SSH state")
        picture("server", "saved-login")
        if let window = desktop.window, let frame = Self.elementFrame(labelled: "Forget saved login", in: window) {
            click(at: NSPoint(x: frame.midX, y: frame.midY), in: window)
        }
        let removed = await wait(3) {
            guard let window = desktop.window, logins.account == nil else { return false }
            return Self.elementFrame(labelled: "Forget saved login", in: window) == nil
                && Self.elementFrame(labelled: "Save in Keychain", in: window) != nil
        }
        report("closed", "Forget saved login", removed, removed ? "fixture removed, save option restored" : "login still present")
    }

    /// Capture the outgoing URL without opening a client or server.
    private func dcvRows() async {
        let desktop = composition.screenWindow
        let original = desktop.openURL
        var requests: [URL] = []
        desktop.openURL = { requests.append($0); return true }
        defer { desktop.window?.close(); desktop.openURL = original }
        composition.showScreen(provider: Plugin.dcv.id)
        let ready = await wait(3) {
            guard let window = desktop.window else { return false }
            return window.isKeyWindow && Self.elementFrame(labelled: "DCV address", in: window) != nil
        }
        report("dcv", "DCV opens without a running tunnel", ready && requests.isEmpty,
               ready ? "Screen shows DCV without connecting" : "missing DCV form")
        guard let window = desktop.window, let form = (desktop.workspace?.source as? DCVDesktops)?.launcher else { return }
        form.client = .browser
        form.address = "gpu.example.invalid:8443#studio"
        _ = await wait(3) {
            Self.accessibilityTexts(in: window).contains(form.address)
                && Self.elementFrame(labelled: "Open desktop", in: window) != nil
        }
        picture("dcv", "direct")
        if let frame = Self.elementFrame(labelled: "Open desktop", in: window) {
            click(at: NSPoint(x: frame.midX, y: frame.midY), in: window)
        }
        let sent = await wait(3) { desktop.window === window && requests.count == 1 }
        let correct = sent && requests.first?.absoluteString == "https://gpu.example.invalid:8443/#studio"
        report("dcv", "Open desktop hands off the session", correct,
               correct ? "one HTTPS URL captured locally" : "unexpected or missing client request")
    }

    @objc private func fullScreenChanged(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === readerWindow else { return }
        switch notification.name {
        case NSWindow.willEnterFullScreenNotification, NSWindow.willExitFullScreenNotification: fullScreenChanging = true
        case NSWindow.didEnterFullScreenNotification: fullScreenChanging = false; fullScreenEntries += 1
        default: fullScreenChanging = false
        }
        log("full screen: \(notification.name.rawValue)")
    }

    private var isFullScreen: Bool { readerWindow?.styleMask.contains(.fullScreen) == true }

    /// Waits, bounded, until the file window is no longer entering or leaving full screen.
    private func settleFullScreen() async {
        if !(await wait(8) { !self.fullScreenChanging }) { log("full screen: still changing after 8 s") }
    }

    /// Leaves full screen and waits until the window has finished leaving it. True when it is no longer full screen.
    @discardableResult
    private func leaveFullScreen() async -> Bool {
        await settleFullScreen()
        if isFullScreen { readerWindow?.toggleFullScreen(nil) }
        let left = await wait(8) { !self.isFullScreen && !self.fullScreenChanging }
        try? await Task.sleep(for: .milliseconds(300))
        return left
    }

    /// Every action a menu sent, with its item: proof that a key reached the menu bar's command.
    @objc private func menuSent(_ notification: Notification) {
        if let item = notification.userInfo?["MenuItem"] as? NSMenuItem { sent.append(item) }
    }

    private func finish() async {
        NotificationCenter.default.removeObserver(self)
        await composition.stop()
        for window in NSApp.windows { window.orderOut(nil) }
        let skipped = skips == 0 ? "" : ", \(skips) skipped as unproven"
        print(failures == 0 ? "passed: \(rows - skips) rows\(skipped)" : "failed: \(failures) of \(rows) rows\(skipped)")
        fflush(stdout)
        exit(failures == 0 ? InterfaceCheck.Exit.passed.rawValue : InterfaceCheck.Exit.failed.rawValue)
    }

    // MARK: Points

    /// The status item is clicked, then Remote Files… in the popover, as a person opens the file window; then the
    /// person clicks in the file window, which closes the popover if it is still open.
    private func openedFromPopover() async {
        let shown = await clickStatusItem()
        if shown != nil {
            report("opened", "status item shows the popover", statusClick != .button,
                   "\(statusClick?.rawValue ?? "a click") showed it" + (statusClick == .button ? "; events did not" : ""))
        } else {
            statusItemUnreachable = true
            skip("opened", "status item shows the popover", statusItemMissing + Self.unreachable)
        }
        var clicked = false
        let filesLabel = "Browse Remote Files…"
        if let shown, let root = shown.contentView {
            let help = Self.accessibilityElements(root).filter { ($0.accessibilityLabel?() ?? nil) == filesLabel }
                .compactMap { $0.accessibilityHelp?() ?? nil }
            let hint = Self.remoteFilesHint(help)
            report("opened", "Remote Files… has its hint", hint != nil,
                   hint ?? "its help reads \(help.isEmpty ? "nothing" : help.joined(separator: "; "))")
        }
        if let shown, let frame = Self.elementFrame(labelled: filesLabel, in: shown) {
            click(at: NSPoint(x: frame.midX, y: frame.midY), in: shown)
            clicked = await wait(8) { self.readerWindow?.isVisible == true }
            report("opened", "Remote Files… opens the file window", clicked,
                   clicked ? "the file window is shown" : "the click did not open it")
        }
        if !clicked {
            if shown == nil {
                skip("opened", "Remote Files… opens the file window",
                     "unproven: the popover could not be shown; its button's own call opens the window instead")
            }
            composition.remoteFiles()
            _ = await wait(8) { self.readerWindow?.isVisible == true }
        }
        if let shown {
            let closed = await wait(2) { !shown.isVisible }
            report("opened", "the popover closes after Remote Files…", closed, closed ? "closed" : "the popover is still open")
        } else {
            skip("opened", "the popover closes after Remote Files…", "unproven: the popover could not be shown")
        }
        await activeRow("opened", "Remote Files… makes RelayBar active, window key")
        // Open Folder… as soon as the window is key, before the reader's library has started: the folder panel needs
        // no catalog, so it shows.
        await press(Press("⇧⌘O", "o", 31, [.command, .shift]), at: "opened", expect: "a folder panel",
                    named: "⇧⌘O at once after the window opened", waitsForEnabled: false,
                    restore: { await self.dismissPanel() }) {
            self.panel() is NSOpenPanel ? "a folder panel is shown" : nil
        }
        // The person clicks in the file window. A posted click carries no permission to come forward, so the app is
        // brought forward as the window server does for a real click.
        if let window = readerWindow {
            click(at: window.convertPoint(toScreen: NSPoint(x: window.frame.width / 2, y: window.frame.height - 10)),
                  in: window)
            activate()
            _ = await wait(3) { window.isKeyWindow && NSApp.isActive }
        }
        let ready = await wait(3) {
            self.focused() == TypingGuard.quickOpenIdentifier.rawValue
                && (self.editor()?.delegate as? NSTextField)?.placeholderString == "user@host or SSH alias"
        }
        report("opened", "first use focuses the SSH address", ready,
               ready ? "ready to type a host" : "the address field does not have the focus")
    }

    /// The generated library, opened as Open Folder… would, with its Markdown document shown.
    private func openFolder() async -> Bool {
        guard let store else { report("folder", "a folder opens", false, "the reader is not open"); return false }
        await store.openRoot(configuration.library)
        let listed = await wait(15) { store.photos.contains { $0.name == InterfaceCheck.LibraryNames.document } }
        guard listed, let document = store.photos.first(where: { $0.name == InterfaceCheck.LibraryNames.document }) else {
            report("folder", "a folder opens", false, "the library was not listed: \(store.errorMessage ?? "no error")")
            return false
        }
        store.selectFile(document)
        store.inspect(document)
        let shown = await wait(10) { self.webView() != nil && store.showsSearchableDocument }
        readerWindow?.makeKeyAndOrderFront(nil)
        report("folder", "a folder opens with a document shown", shown,
               shown ? "\(InterfaceCheck.LibraryNames.document) is shown" : "no document view appeared")
        return shown
    }

    /// The popover opened and closed three times by the status item while the file window is open; the menu bar is
    /// read after each.
    private func popoverShownAndClosed() async {
        if statusItemUnreachable {
            skip("popover", "status item opens and closes the popover", Self.unreachable)
        } else {
            for round in 1...3 {
                let shown = await clickStatusItem()
                let opening = statusClick
                var closing: StatusClick?
                if shown != nil {
                    _ = await clickStatusItem(expectingPopover: false)
                    closing = statusClick
                }
                let ways = [opening, closing].compactMap { $0 }
                report("popover", "status item opens and closes the popover \(round)",
                       opening != nil && closing != nil && !ways.contains(.button),
                       opening == nil ? "the popover did not appear"
                       : closing == nil ? "\(opening!.rawValue) showed it; it stayed open"
                       : "\(opening!.rawValue) showed it; \(closing!.rawValue) closed it")
                menuBarRow("popover", "menu bar after popover \(round)")
            }
        }
        // What SwiftUI does when the popover closes, done directly: the main menu it gave the app is set again.
        if let swiftUIMenu {
            NSApp.mainMenu = swiftUIMenu
            try? await Task.sleep(for: .milliseconds(500))
            menuBarRow("popover", "menu bar after SwiftUI's menu is set again")
        } else {
            report("popover", "menu bar after SwiftUI's menu is set again", false, "SwiftUI gave the app no main menu")
        }
        await makeReaderKey()
    }

    /// Settings from the popover's button and Plugins, each asked for while another app is in front; then Open
    /// Quickly… pressed while Settings is key.
    private func settingsAndPluginsShown() async {
        await leave()
        var fromPopover = false
        if !statusItemUnreachable, let shown = await clickStatusItem(),
           let frame = Self.elementFrame(labelled: "Settings", in: shown) {
            click(at: NSPoint(x: frame.midX, y: frame.midY), in: shown)
            fromPopover = true
        }
        if !fromPopover { composition.showSettings() }
        _ = await wait(3) { self.composition.settingsWindow?.window.isVisible == true }
        await activeRow("settings", fromPopover ? "Settings from the popover: active, key" : "Settings…: RelayBar active, key",
                        window: composition.settingsWindow?.window)
        menuBarRow("settings", "menu bar with Settings key")

        await leave()
        composition.showPlugins()
        await activeRow("settings", "Plugins…: RelayBar active, Plugins key", window: composition.pluginsWindow?.window)
        let minimisable = Self.pluginsMinimisable(composition.pluginsWindow?.window)
        report("settings", "Plugins can be minimised", minimisable != nil,
               minimisable ?? "no enabled yellow button on \(describe(composition.pluginsWindow?.window))")
        menuBarRow("settings", "menu bar with Plugins key")

        composition.showSettings()
        _ = await wait(3) { self.composition.settingsWindow?.window.isKeyWindow == true }
        await press(Press("⌘O", "o", 31), at: "settings", expect: "the file window key with the Open field focused",
                    prepare: { self.store?.showsOpenChooser = false }) {
            self.readerWindow?.isKeyWindow == true && NSApp.isActive
                && self.focused() == TypingGuard.quickOpenIdentifier.rawValue
                ? "the file window is key, its Open field has the focus" : nil
        }
        store?.showsOpenChooser = false
        composition.settingsWindow?.window.close()
        composition.pluginsWindow?.window.close()
        await makeReaderKey()
    }

    /// Another app comes forward, then RelayBar is opened again as the Dock or Finder asks. `open` on the copy's own
    /// bundle sends the reopen event from another process, so the copy takes it on its main thread as it takes the
    /// Dock's; an event an app sends to itself is handled on the sending thread. The bundle is the copy's, under its
    /// own identifier, so the installed RelayBar is never asked.
    private func leftAndReturned() async {
        await leave()
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = [Bundle.main.bundleURL.path]
        let started = Date()
        do { try open.run() } catch { log("reopen: open did not start: \(error.localizedDescription)") }
        _ = await wait(5) { !open.isRunning }
        log("reopen: open on \(Bundle.main.bundleIdentifier ?? "the copy") ended with "
            + "\(open.isRunning ? "nothing yet" : "\(open.terminationStatus)") after "
            + "\(String(format: "%.2f", Date().timeIntervalSince(started))) s")
        await activeRow("returned", "opening RelayBar again: active, window key")
        store?.showsOpenChooser = false
        await makeReaderKey()
    }

    /// The app is left for Finder.
    private func leave() async {
        // Finder really takes over. `deactivate()` alone leaves RelayBar the active app with no key window, and its
        // window then cannot become key again, which no person can bring about.
        if let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first {
            NSApp.yieldActivation(to: finder)
            finder.activate()
        } else { NSApp.deactivate() }
        _ = await wait(3) { !NSApp.isActive }
    }

    /// Passes when RelayBar is the active app, the frontmost one, with `window` (the file window by default) key.
    private func activeRow(_ point: String, _ name: String, window: NSWindow? = nil) async {
        let window = window ?? readerWindow
        let start = Date()
        var times: [String: Double] = [:]
        let active = await wait(5) {
            let elapsed = Date().timeIntervalSince(start)
            if NSApp.isActive, times["active"] == nil { times["active"] = elapsed }
            if self.isFrontmost, times["frontmost"] == nil { times["frontmost"] = elapsed }
            if window?.isKeyWindow == true, times["key"] == nil { times["key"] = elapsed }
            return self.isFrontmost && window?.isKeyWindow == true
        }
        if !active {
            log("\(point) \(name): first seen \(times.map { "\($0.key) \(String(format: "%.2f", $0.value)) s" }.sorted()); "
                + "frontmost \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none")")
        }
        report(point, name, active, "active: \(NSApp.isActive), frontmost: \(isFrontmost ? "RelayBar" : "another app"), "
               + "key window: \(describe(NSApp.keyWindow)), after \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
    }

    private var isFrontmost: Bool {
        NSApp.isActive && NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid()
    }

    private func closeRow(_ point: String = "returned") async {
        await press(Press("⌘W", "w", 13), at: point, expect: "the file window closed") {
            self.readerWindow == nil || self.readerWindow?.isVisible == false ? "closed" : nil
        }
        // A key that did not arrive leaves the window open; it is closed as its red button would, so the rows after
        // it still start from a closed window.
        if let window = readerWindow, window.isVisible { window.performClose(nil) }
        _ = await wait(3) { !self.composition.readerWindowOpen }
    }

    // MARK: What the Remote Files window did (Task 109)

    /// The Remote Files window's behaviours the file window took over, on the check's own folder on this Mac: the
    /// folder's path in its header, a file's date and size in the tree, a row's actions, ⌘↓ on a folder row and ⌘[
    /// back to the folder before. Those that need a host are named as unproven: the check's copy has none.
    private func remoteFilesWindowRows() async {
        let point = "files"
        guard let store, let window = readerWindow else {
            report(point, "the file window is open", false, "the reader is not open"); return
        }
        let mode = store.viewMode
        store.setViewMode(.contactSheet)
        let path = store.shownFolderPath ?? ""
        var header: String?
        _ = await wait(3) { header = Self.headerShowsPath(Self.accessibilityTexts(in: window), path: path); return header != nil }
        report(point, "the folder header shows the folder's path", header != nil,
               header ?? "the header does not show \(path.isEmpty ? "a path" : path)")
        store.setViewMode(mode)
        _ = await wait(3) { self.treeRow(named: InterfaceCheck.LibraryNames.document) != nil }

        if let document = store.photos.first(where: { $0.name == InterfaceCheck.LibraryNames.document }),
           let (_, _, cell) = treeRow(named: document.name) {
            let detail = Self.treeGivesDetail(cell, detail: LibraryStore.treeDetail(document))
            report(point, "a file row gives its date and size", detail != nil,
                   detail ?? "the row reads \(cell.accessibilityLabel() ?? "nothing")")
            let offers = Self.rowOffers(cell, delete: store.deleteTitle)
            report(point, "a file row offers Open, Export, Move to Trash", offers != nil,
                   offers ?? "its actions: \(Self.actionNames(cell).joined(separator: ", "))")
        } else {
            report(point, "a file row gives its date and size", false, "the tree does not list the document")
        }

        let folder = "Folder"
        await folderPinRows(store, folder: folder)
        if let (outline, row, _) = treeRow(named: folder), let item = outline.item(atRow: row) {
            let down = String(UnicodeScalar(UInt16(NSDownArrowFunctionKey))!)
            await press(Press("⌘↓", down, 125), at: point, expect: "\(folder) expanded and shown",
                        named: "⌘↓ opens the folder row", ownKey: "ReaderFileTree", prepare: {
                outline.collapseItem(item)
                outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                window.makeFirstResponder(outline)
                // The folder counts as shown once its listing is in, as the Back history records it.
                _ = await self.wait(3) { store.visiblePhotos.contains { $0.name == "inside.md" } }
            }) {
                Self.folderOpened(store, folder: folder, expanded: outline.isItemExpanded(item))
            }
            await press(Press("⌘[", "[", 33), at: point, expect: "the folder opened before \(folder)",
                        named: "⌘[ goes back to the folder before", prepare: {
                _ = await self.wait(3) { !store.isReadingFolder }
                self.log("\(point) ⌘[: back steps \(store.backSteps), reading \(store.isReadingFolder), folder "
                    + "\"\(store.selectedFolderPath)\", scanning \(store.isScanning), subfolders \(store.isScanningSubfolders)")
            }) {
                Self.wentBack(store, to: "")
            }
            // A Back that left the folder for the start page is taken back, so the stages after this one still run.
            if store.activeRootID == nil || store.showsStartPage {
                log("\(point) ⌘[ left the folder; it is opened again for the stages after")
                await store.openRoot(configuration.library)
                _ = await wait(10) { store.photos.contains { $0.name == InterfaceCheck.LibraryNames.document } }
            }
        } else {
            report(point, "⌘↓ opens the folder row", false, "the tree does not list \(folder)")
        }
        if store.selectedPhoto?.name != InterfaceCheck.LibraryNames.document,
           let document = store.photos.first(where: { $0.name == InterfaceCheck.LibraryNames.document }) {
            store.selectFile(document)
            store.inspect(document)
        }
        await makeReaderKey()

        let host = "unproven: needs a host, and the check's copy has none; the tests cover it off screen"
        skip(point, "Add Path… opens a file's folder or keeps the error", host)
        skip(point, "Add Path… over a folder on a host", host)
        skip(point, "Back cancels a folder being opened", host)
        skip(point, "⌘Z undoes a delete on a host", host)
        skip(point, "Download Folder… on a host folder row", host)
        skip(point, "percentage and bytes, video fetch Cancel", host)
        skip(point, "failed folder: Remove from Recents, Dismiss", host)
        skip(point, "host row expands with → and ←; the note", host)
        skip(point, "a refused link shows its notice", "unproven: it needs a click on a link inside the web view, which "
             + "draws in its own process; the tests cover it off screen")
        skip(point, "double-click a file with no preview", "unproven: the check's folder has no such file; the tests "
             + "cover it off screen")
    }

    private func folderPinRows(_ store: LibraryStore, folder: String) async {
        func action(_ title: String) -> NSAccessibilityCustomAction? {
            treeRow(named: folder)?.2.accessibilityCustomActions()?.first { $0.name == title }
        }
        let selected = store.selectionID, path = store.selectedFolderPath
        let ran = action("Pin Folder")?.handler?() == true
        let pinned = await wait(3) { action("Unpin Folder") != nil && store.isFolderPinned(folder) }
        let rows = try? await store.quickOpenRows("")
        let listed = rows?.filter { $0.title == folder && $0.section == "Pinned Folders" }.count == 1
        let stayed = store.selectionID == selected && store.selectedFolderPath == path
        report("files", "Pin Folder adds a shortcut without navigating", ran && pinned && listed && stayed,
               "row changed: \(pinned), in Quick Open: \(listed), selection kept: \(stayed)")

        let removed = action("Unpin Folder")?.handler?() == true
        let unpinned = await wait(3) { action("Pin Folder") != nil && !store.isFolderPinned(folder) }
        report("files", "Unpin Folder removes the shortcut", removed && unpinned,
               "row offers Pin Folder again: \(unpinned)")
    }

    private func treeRow(named name: String) -> (NSOutlineView, Int, NSView)? { Self.treeRow(named: name, in: readerWindow) }

    /// The tree's row for a file or folder with this name, with its outline and cell.
    static func treeRow(named name: String, in window: NSWindow?) -> (NSOutlineView, Int, NSView)? {
        guard let outline = views(in: window?.contentView)
            .first(where: { $0.identifier?.rawValue == "ReaderFileTree" }) as? NSOutlineView else { return nil }
        for row in 0..<outline.numberOfRows {
            guard let cell = outline.view(atColumn: 0, row: row, makeIfNecessary: true) else { continue }
            let label = cell.accessibilityLabel() ?? ""
            if label == name || label.hasPrefix(name + ", ") { return (outline, row, cell) }
        }
        return nil
    }

    /// The Task 109 rows' judgements; the tests run them off screen. Each says what it saw, or nil when the row fails.
    static func headerShowsPath(_ texts: [String], path: String) -> String? {
        guard !path.isEmpty, texts.contains(where: { $0 == path || $0 == "Path \(path)" }) else { return nil }
        return "the header shows \(path)"
    }

    /// The row reads out the date and size; whether they are drawn beside the name depends on the column's width.
    static func treeGivesDetail(_ cell: NSView, detail: String) -> String? {
        guard (cell.accessibilityLabel() ?? "").hasSuffix(", " + detail) else { return nil }
        let drawn = views(in: cell).contains { ($0 as? NSTextField)?.stringValue == detail && !$0.isHiddenOrHasHiddenAncestor }
        return "it reads \(detail); " + (drawn ? "drawn beside the name"
            : "not drawn: the column is \(Int(cell.bounds.width)) points wide, too narrow beside the name")
    }

    static func actionNames(_ cell: NSView) -> [String] {
        (cell.accessibilityCustomActions() ?? []).map(\.name)
    }

    static func rowOffers(_ cell: NSView, delete: String) -> String? {
        let names = actionNames(cell)
        return names == ["Open", "Export Exact Copy…", delete] ? names.joined(separator: ", ") : nil
    }

    static func folderOpened(_ store: LibraryStore, folder: String, expanded: Bool) -> String? {
        store.selectedFolderPath == folder && expanded && !store.showsStartPage ? "\(folder) is expanded and shown" : nil
    }

    static func wentBack(_ store: LibraryStore, to folder: String) -> String? {
        !store.showsStartPage && store.activeRootID != nil && store.selectedFolderPath == folder
            ? "\(folder.isEmpty ? "the folder's top" : folder) is shown again" : nil
    }

    static func revealOffered(_ store: LibraryStore, file: URL) -> String? {
        guard let notice = store.notice, notice.actionTitle == ReaderNotice.revealTitle,
              notice.reveal?.standardizedFileURL == file.standardizedFileURL else { return nil }
        return "\(notice.message) with \(ReaderNotice.revealTitle)"
    }

    static func pluginsMinimisable(_ window: NSWindow?) -> String? {
        guard let window, window.styleMask.contains(.miniaturizable),
              window.standardWindowButton(.miniaturizeButton)?.isEnabled == true else { return nil }
        return "its yellow button is enabled"
    }

    static func remoteFilesHint(_ help: [String]) -> String? {
        let words = [RelayBarPopoverLayout.remoteFilesHelp, RelayBarPopoverLayout.remoteFilesHint]
        return help.contains(where: words.contains) ? "it reads \(help.filter(words.contains).joined(separator: "; "))" : nil
    }

    // MARK: Closed (Task 110)

    /// Closing the file window keeps the reader: no Dock icon while it is closed; Remote Files… brings it back on the
    /// start page with the folder first and Return opens it as it was left; Source stays chosen; ⌘Z undoes a Trash
    /// made before the window closed; an export running when it closes finishes and its notice is there on return.
    private func closedRows() async {
        let gone = Self.dockIconGone(NSApp.activationPolicy(), composition)
        report("closed", "closing the window leaves no Dock icon", gone != nil,
               gone ?? "policy \(NSApp.activationPolicy().rawValue), reader kept: \(composition.reader != nil), "
               + "window open: \(composition.readerWindowOpen)")
        guard await returned("closed"), let store else { return }

        store.documentRenderer.setShowsSource(true)
        await closeRow("source")
        if await returned("source") {
            let kept = Self.sourceKept(store)
            report("source", "close and reopen: Source still chosen", kept != nil,
                   (kept ?? "Rendered is shown after the window came back") + "; Source was chosen by the switch's own call")
        }
        store.documentRenderer.setShowsSource(false)

        if let plain = store.photos.first(where: { $0.name == InterfaceCheck.LibraryNames.trashed }) {
            store.selectFile(plain)
            store.inspect(plain)
            let undo = store.undoCount
            store.deleteSelected()
            let file = configuration.library.appendingPathComponent(plain.name)
            _ = await wait(5) { store.undoCount == undo + 1 && !FileManager.default.fileExists(atPath: file.path) }
            await closeRow("trash")
            if await returned("trash") {
                await press(Press("⌘Z", "z", 6), at: "trash", expect: "\(plain.name) back in the folder",
                            named: "close, reopen and undo a Trash with ⌘Z") {
                    Self.trashUndone(store, file: file, undoCount: undo)
                }
                // The undo says "Restored" once the folder is read again, which can be after the file is back; the
                // export below must not finish first, or its notice is the one replaced.
                _ = await wait(3) { store.notice?.message.hasPrefix("Restored") == true }
            }
        } else {
            report("trash", "close, reopen and undo a Trash with ⌘Z", false, "the library does not list the file to trash")
        }

        guard let document = store.photos.first(where: { $0.name == InterfaceCheck.LibraryNames.document }) else {
            report("export", "close during an export and see it finish", false, "the document is not listed")
            return
        }
        store.selectFile(document)
        store.inspect(document)
        await makeReaderKey()
        let destination = configuration.library.deletingLastPathComponent().appendingPathComponent("exported-\(document.name)")
        try? FileManager.default.removeItem(at: destination)
        // The window closes, as its red button closes it, the moment the export starts and while it runs.
        @MainActor final class CloseOnce { var closed = false }
        let state = CloseOnce()
        withObservationTracking { _ = store.isExporting } onChange: {
            MainActor.assumeIsolated { [weak self] in
                self?.readerWindow?.performClose(nil)
                state.closed = true
            }
        }
        await store.export(document, to: ExportDestination(chosen: destination))
        let closedWhileExporting = state.closed
        let finished = closedWhileExporting && !composition.readerWindowOpen
            && FileManager.default.contentsEqual(atPath: destination.path, andPath: document.url.path)
        report("export", "close during an export and see it finish", finished,
               finished ? "the export ran with the window closed and the copy is there"
               : "closed while exporting: \(closedWhileExporting), window open: \(composition.readerWindowOpen), copy: "
               + "\(FileManager.default.fileExists(atPath: destination.path))")
        if await returned("export") {
            let shown = await wait(3) { self.noticeShown("Exported exact copy") }
            report("export", "its notice is there when the window comes back", shown,
                   shown ? "the window shows \(store.notice?.message ?? "the notice")" : "no notice; the store holds "
                   + "\(store.notice?.message ?? "none")")
            let reveal = Self.revealOffered(store, file: destination)
            let button = Self.accessibilityTexts(in: readerWindow ?? NSWindow()).contains(ReaderNotice.revealTitle)
            report("export", "its notice offers Reveal in Finder", reveal != nil && button,
                   reveal.map { $0 + (button ? "" : ", but the window does not draw the button") }
                   ?? "the notice holds \(store.notice?.actionTitle ?? "no action")")
        }
    }

    /// Remote Files… with the window closed: the start page with the kept folder first, then Return, which opens the
    /// row the start page selected, a file of that folder, in the folder as it was left. True when it is back.
    private func returned(_ point: String) async -> Bool {
        guard let store else { report(point, "Remote Files… after closing", false, "the reader is not kept"); return false }
        let root = store.activeRootID, undo = store.undoCount
        composition.remoteFiles()
        _ = await wait(8) { self.readerWindow?.isVisible == true }
        await makeReaderKey()
        let covered = await wait(3) { Self.startPageCoversFolder(store) != nil }
        report(point, "Remote Files… shows the start page, folder first", covered,
               Self.startPageCoversFolder(store) ?? "start page: \(store.showsStartPage), folder kept behind it: "
               + "\(store.startPageCoversLibrary), window: \(describe(readerWindow))")
        guard covered else { return false }
        _ = await wait(3) { self.focused() == TypingGuard.quickOpenIdentifier.rawValue }
        key(36)
        let back = await wait(5) { !store.showsStartPage && store.activeRootID == root }
        report(point, "Return opens the kept folder as it was left", back && store.undoCount == undo,
               back ? "the folder is back with its undo history (\(store.undoCount))"
               : "start page: \(store.showsStartPage), focus: \(focused() ?? "none")")
        await makeReaderKey()
        return back
    }

    /// The window shows a notice starting with `prefix`, as drawn.
    private func noticeShown(_ prefix: String) -> Bool {
        guard let window = readerWindow else { return false }
        return Self.accessibilityTexts(in: window).contains { $0.hasPrefix(prefix) }
    }

    /// The closed rows' judgements; the tests run them off screen. Each says what it saw, or nil when the row fails.
    static func dockIconGone(_ policy: NSApplication.ActivationPolicy, _ composition: RelayBarComposition) -> String? {
        policy == .accessory && composition.reader != nil && !composition.readerWindowOpen
            ? "RelayBar is not in the Dock and the reader is kept" : nil
    }

    static func startPageCoversFolder(_ store: LibraryStore) -> String? {
        guard store.showsStartPage, store.startPageCoversLibrary, let first = store.startLibraries(files: false).first,
              store.isCoveredLibrary(first.library) else { return nil }
        return "the start page is on show with \(first.row.title) first in its list"
    }

    static func sourceKept(_ store: LibraryStore) -> String? {
        !store.showsStartPage && store.documentRenderer.showsSource
            ? "Source is still chosen for \(store.selectedPhoto?.name ?? "the document")" : nil
    }

    static func trashUndone(_ store: LibraryStore, file: URL, undoCount: Int) -> String? {
        FileManager.default.fileExists(atPath: file.path) && store.undoCount == undoCount
            ? "\(file.lastPathComponent) is back in the folder" : nil
    }

    // MARK: Rows at a point

    /// The main menu AppKit holds is the one RelayBar installed, with the reader's menus.
    private func menuBarRow(_ point: String, _ name: String = "menu bar holds the reader's menus",
                            also: (holds: Bool, says: String)? = nil) {
        let titles = NSApp.mainMenu?.items.map { $0.title.isEmpty ? "(untitled)" : $0.title } ?? []
        let own = NSApp.mainMenu != nil && NSApp.mainMenu === composition.mainMenu?.menu
        report(point, name, own && titles == RelayBarMainMenu.expectedTitles && also?.holds != false,
               "\(own ? "RelayBar's menu" : "another menu"): \(titles.joined(separator: ", ")); key window: "
               + "\(describe(NSApp.keyWindow)); active: \(NSApp.isActive)" + (also.map { "; \($0.says)" } ?? ""))
    }

    private func pointRows(_ point: String, document: Bool) async {
        await makeReaderKey()
        menuBarRow(point)

        await press(Press("⌘O", "o", 31), at: point, expect: "the Open field has the focus",
                    prepare: { self.store?.showsOpenChooser = false; self.readerWindow?.makeFirstResponder(nil) },
                    restore: {
                        // Escape, as a person leaves the field; taking the focus away by hand leaves it drawn.
                        if self.focused() == TypingGuard.quickOpenIdentifier.rawValue { self.key(53) }
                        _ = await self.wait(2) { self.store?.showsOpenChooser == false }
                        self.store?.showsOpenChooser = false
                    }) {
            self.focused() == TypingGuard.quickOpenIdentifier.rawValue ? "the Open field has the focus" : nil
        }
        await press(Press("⇧⌘O", "o", 31, [.command, .shift]), at: point, expect: "a folder panel",
                    restore: { await self.dismissPanel() }) {
            self.panel() is NSOpenPanel ? "a folder panel is shown" : nil
        }
        await press(Press("⌘,", ",", 43), at: point, expect: "Settings is key",
                    restore: {
                        self.composition.settingsWindow?.window.close(); await self.makeReaderKey()
                        self.menuBarRow(point, "menu bar after Settings closed")
                    }) {
            self.composition.settingsWindow?.window.isKeyWindow == true ? "Settings is key" : nil
        }
        await press(Press("⌘H", "h", 4), at: point, expect: "RelayBar hidden",
                    restore: {
                        NSApp.unhide(nil); _ = await self.wait(3) { !NSApp.isHidden }; await self.makeReaderKey()
                        self.menuBarRow(point, "menu bar after hide and show")
                    }) {
            NSApp.isHidden ? "RelayBar is hidden" : nil
        }
        await press(Press("⌘M", "m", 46), at: point, expect: "the window minimized",
                    restore: {
                        self.readerWindow?.deminiaturize(nil)
                        await self.makeReaderKey()
                        // AppKit can mark the window key while the Dock is still restoring it.
                        // Wait for the window to be on screen before posting the next shortcut.
                        let visible = await self.wait(4) {
                            guard let window = self.readerWindow else { return false }
                            return !window.isMiniaturized && window.isKeyWindow && window.occlusionState.contains(.visible)
                        }
                        self.menuBarRow(point, "menu bar after minimize and restore", also: (visible, "restored: \(visible)"))
                    }) {
            self.readerWindow?.isMiniaturized == true ? "the file window is minimized" : nil
        }
        if document { await documentRows(point) }
        let help = NSApp.mainMenu?.items.first { $0.title == "Help" }?.submenu
        report(point, "Help menu is the app's help menu", help != nil && NSApp.helpMenu === help,
               help == nil ? "no Help menu; the menu bar held \(menuTitles())"
               : "Help menu present; the app's help menu: \(NSApp.helpMenu === help ? "this one" : "another or none")")
        servicesRow(point)
        byItem(point, Press("⌥⌘H", "h", 4, [.command, .option]), "it hides the person's other apps")
        byItem(point, Press("⌘Q", "q", 12), "the spec checks Quit by its item")
        byItem(point, Press("⌘X", "x", 7), "it writes the person's pasteboard")
        byItem(point, Press("⌘C", "c", 8), "it writes the person's pasteboard")
        byItem(point, Press("⌘V", "v", 9), "it reads the person's pasteboard into the window")
        byItem(point, Press("⌥⇧⌘V", "v", 9, [.command, .option, .shift]), "it reads the person's pasteboard")
        byItem(point, Press("⌘↑", "\u{F700}", 126), "it is for remote folders and hidden for a local one")
    }

    /// RelayBar ▸ Services is the menu AppKit fills: the item's submenu and the app's services menu are both the one
    /// RelayBar built. The app menu is updated first, as it is when a person opens it.
    private func servicesRow(_ point: String) {
        let app = NSApp.mainMenu?.items.first?.submenu
        app?.update()
        let services = app?.items.first { $0.title == "Services" }?.submenu
        let built = composition.mainMenu?.services
        func name(_ menu: NSMenu?) -> String {
            guard let menu else { return "none" }
            if menu === built { return "RelayBar's own" }
            return "another menu \"\(menu.title)\" with \(menu.numberOfItems) items"
        }
        // What a person sees: the item opens RelayBar's own menu and AppKit has filled it. `servicesMenu` is printed
        // too; in the running app it reads back as another, empty menu even right after RelayBar's was set.
        let passed = services != nil && built != nil && services === built && (built?.numberOfItems ?? 0) > 0
        report(point, "Services in the app menu", passed,
               services == nil ? "the app menu holds \((app?.items.map(\.title) ?? []).filter { !$0.isEmpty }.joined(separator: ", "))"
               : "the Services item shows \(name(services)); RelayBar's own has \(built?.numberOfItems ?? 0) items; "
               + "the app's servicesMenu reads \(name(NSApp.servicesMenu)) (\(NSApp.className))")
    }

    /// The rows that need a document on show: find, library search, refresh, comments, the viewer and export.
    private func documentRows(_ point: String) async {
        let word = InterfaceCheck.LibraryNames.word
        await press(Press("⌘F", "f", 3), at: point, expect: "the find field has the focus") {
            self.focused() == TypingGuard.findFieldIdentifier.rawValue ? "the find field has the focus" : nil
        }
        await settleFullScreen()
        if focused() == TypingGuard.findFieldIdentifier.rawValue {
            type(word)
            _ = await wait(3) { self.findCount()?.hasPrefix("1 of") == true }
        }
        await press(Press("⌘G", "g", 5), at: point, expect: "the count moves to 2") {
            self.findCount().flatMap { $0.hasPrefix("2 of") ? "the find bar shows \($0)" : nil }
        }
        await press(Press("⇧⌘G", "g", 5, [.command, .shift]), at: point, expect: "the count moves back to 1",
                    restore: { self.key(53); _ = await self.wait(2) { self.findCount() == nil } }) {
            self.findCount().flatMap { $0.hasPrefix("1 of") ? "the find bar shows \($0)" : nil }
        }
        await press(Press("⌘A", "a", 0), at: point, expect: "the find field's text is selected",
                    prepare: {
                        self.store?.revealFind()
                        _ = await self.wait(2) { self.focused() == TypingGuard.findFieldIdentifier.rawValue }
                        self.type(word)
                        self.editor()?.setSelectedRange(NSRange(location: 0, length: 0))
                    },
                    restore: { self.key(53); _ = await self.wait(2) { self.findCount() == nil } }) {
            guard let editor = self.editor(), editor.string.count > 0,
                  editor.selectedRange() == NSRange(location: 0, length: (editor.string as NSString).length) else { return nil }
            return "all \(editor.string.count) characters of the find field are selected"
        }
        await press(Press("⇧⌘F", "f", 3, [.command, .shift]), at: point, expect: "the library search has the focus",
                    restore: { self.readerWindow?.makeFirstResponder(nil) }) {
            self.focused() == TypingGuard.searchFieldIdentifier.rawValue ? "the library search field has the focus" : nil
        }
        let added = "added-\(point).md"
        await press(Press("⌘R", "r", 15), at: point, expect: "the folder lists \(added)",
                    prepare: {
                        try? Data("# Added\n".utf8).write(to: self.configuration.library.appendingPathComponent(added))
                    }) {
            self.treeNames().contains(added) ? "the file tree lists \(added)" : nil
        }
        await commentRows(point)
        var entries = 0
        await press(Press("⌃⌘F", "f", 3, [.command, .control]), at: point, expect: "the viewer is full screen",
                    within: 8,
                    prepare: { await self.leaveFullScreen(); entries = self.fullScreenEntries },
                    restore: {
                        let left = await self.leaveFullScreen()
                        await self.makeReaderKey()
                        self.menuBarRow(point, "menu bar after full screen and back",
                                        also: (left && !self.isFullScreen, "full screen: \(self.isFullScreen)"))
                    }) {
            // Passed once the window has finished entering full screen, so leaving it is not asked mid-animation.
            self.fullScreenEntries > entries && self.isFullScreen && !self.fullScreenChanging
                ? "the file window is full screen" : nil
        }
        await viewerFindRow(point)
        await press(Press("⇧⌘E", "e", 14, [.command, .shift]), at: point, expect: "an export panel",
                    restore: { await self.dismissPanel() }) {
            self.panel().map { _ in "an export panel is shown" }
        }
    }

    /// A PDF shows its pages in the PDF viewer, and the find bar counts its matches (Task 118). The document shown
    /// before is shown again after.
    private func pdfRow(_ point: String) async {
        let name = "a PDF shows its pages and find counts in it"
        guard let store, let pdf = store.photos.first(where: { $0.name == InterfaceCheck.LibraryNames.pdf }) else {
            report(point, name, false, "\(InterfaceCheck.LibraryNames.pdf) is not listed")
            return
        }
        let before = store.selectedPhoto
        store.showFile(pdf)
        let find = store.documentRenderer.find
        find.open()
        find.setQuery(InterfaceCheck.LibraryNames.pdfWord)
        let counted = await wait(10) { find.count == 2 }
        report(point, name, counted, counted ? "the find bar shows \(find.status)" : "count: \(find.count.map(String.init) ?? "none")")
        find.close()
        if let before { store.showFile(before) }
    }

    /// In the full-screen viewer, ⌘F shows the find bar above the page and gives its field the focus; letters typed at
    /// once all reach the field.
    private func viewerFindRow(_ point: String) async {
        let word = InterfaceCheck.LibraryNames.word
        guard let store else { return }
        await press(Press("⌘F", "f", 3), at: point, expect: "the find field holds \(word)",
                    named: "⌘F in the viewer, then typing at once", within: 8,
                    prepare: {
                        await self.leaveFullScreen()
                        let entries = self.fullScreenEntries
                        store.toggleFullScreen()
                        _ = await self.wait(8) { self.fullScreenEntries > entries && !self.fullScreenChanging }
                        try? await Task.sleep(for: .milliseconds(300))
                    },
                    after: { self.type(word) },
                    restore: {
                        await self.settleFullScreen()
                        if self.focused() == TypingGuard.findFieldIdentifier.rawValue { self.key(53) }
                        _ = await self.wait(2) { self.findCount() == nil }
                        await self.leaveFullScreen()
                        await self.makeReaderKey()
                    }) {
            guard !self.fullScreenChanging, self.focused() == TypingGuard.findFieldIdentifier.rawValue,
                  let editor = self.editor() else { return nil }
            return editor.string == word ? "the find field holds \(word), full screen: \(self.isFullScreen)" : nil
        }
        if let editor = editor(), focused() == TypingGuard.findFieldIdentifier.rawValue, editor.string != word {
            log("\(point) viewer find: the field holds \"\(editor.string)\"")
        }
    }

    /// Add Comment needs a passage chosen in the document, as a person drags across one; the selection is made in
    /// the page. Then typing in the comment, Select All, Undo and Redo.
    private func commentRows(_ point: String) async {
        let typed = "check"
        await press(Press("⌥⌘M", "m", 46, [.command, .option]), at: point, expect: "the comment field has the focus",
                    prepare: { await self.selectPassage() }) {
            self.focused() == TypingGuard.commentFieldIdentifier.rawValue ? "the comment field has the focus" : nil
        }
        guard focused() == TypingGuard.commentFieldIdentifier.rawValue else { return }
        type(typed)
        _ = await wait(2) { self.commentText() == typed }
        await press(Press("⌘Z", "z", 6), at: point, expect: "the typing is undone",
                    ownKey: TypingGuard.commentFieldIdentifier.rawValue) {
            self.commentText().flatMap { $0.isEmpty ? "the comment's typing was undone" : nil }
        }
        await press(Press("⇧⌘Z", "z", 6, [.command, .shift]), at: point, expect: "the typing is back",
                    ownKey: TypingGuard.commentFieldIdentifier.rawValue,
                    restore: {
                        self.key(53)
                        _ = await self.wait(2) { self.focused() != TypingGuard.commentFieldIdentifier.rawValue }
                    }) {
            self.commentText() == typed ? "the comment reads \(typed) again" : nil
        }
    }

    // MARK: One row

    struct Press {
        let label: String
        let key: String
        let code: UInt16
        let modifiers: NSEvent.ModifierFlags

        init(_ label: String, _ key: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = .command) {
            self.label = label; self.key = key; self.code = code; self.modifiers = modifiers
        }
    }

    /// Presses the key with the file window key and passes when the menu sent the item's action and `effect` saw what
    /// the window should show. The line says what the menu bar held when the key did not arrive.
    /// `ownKey` names a view that takes the key itself before the menu, as the comment editor does with its own undo;
    /// the row then passes on the effect when that view has the focus.
    /// The key is pressed once its item can be enabled (`waitsForEnabled`, bounded), and the line reports the item's
    /// state as it was at the press. `after` runs right after the key is posted, as a person types on at once.
    private func press(_ press: Press, at point: String, expect: String, named: String? = nil, ownKey: String? = nil,
                       waitsForEnabled: Bool = true, within: Double = 4,
                       prepare: () async -> Void = {}, after: () -> Void = {}, restore: () async -> Void = {},
                       effect: @escaping () -> String?) async {
        await settleFullScreen()
        await prepare()
        let item = menuItem(press)
        let name = named ?? "\(press.label) \(item?.title ?? "")"
        var enabledAtPress = false
        if let item {
            enabledAtPress = waitsForEnabled ? await Self.readyToPress(item, within: 5) : Self.enabledNow(item)
        }
        let key = readerWindow?.isKeyWindow == true
        sent.removeAll()
        self.key(press.code, press.modifiers)
        after()
        let seen = await wait(within) { effect() != nil }
        let reached = sent.first { Self.matches($0, press) }
        let ownedBy = ownKey.flatMap { focused() == $0 ? $0 : nil }
        let detail: String
        if seen, let reached {
            detail = "\(effect() ?? expect); the menu sent \(reached.title)"
        } else if seen, let ownedBy {
            detail = "\(effect() ?? expect); \(ownedBy) took the key before the menu, as it handles that key itself"
        } else if item == nil {
            detail = "no item has \(press.label); the menu bar held \(menuTitles()); key window: \(describe(NSApp.keyWindow))"
        } else if reached == nil {
            detail = "the menu bar holds \(item?.title ?? "") (enabled when pressed: \(enabledAtPress)) but the menu sent "
                + "nothing; the window \(seen ? "showed" : "did not show") \(expect); file window key: \(key); "
                + "full screen: \(isFullScreen); first responder: \(describe(NSApp.keyWindow?.firstResponder))"
        } else {
            detail = "the menu sent \(reached?.title ?? "") but the window did not show: \(expect); first responder: "
                + "\(describe(NSApp.keyWindow?.firstResponder))"
        }
        let passed = seen && (reached != nil || ownedBy != nil)
        if !passed {
            var chain: [String] = []
            var responder = NSApp.keyWindow?.firstResponder
            while let current = responder, chain.count < 12 { chain.append(current.className); responder = current.nextResponder }
            let target = item?.target.map { String(describing: Swift.type(of: $0)) } ?? "nil"
            let action = item?.action.map(NSStringFromSelector) ?? "none"
            let state = "policy \(NSApp.activationPolicy().rawValue), active \(NSApp.isActive), "
                + "open chooser \(store?.showsOpenChooser == true)"
            let found = "item \(item?.title ?? "none") in \(item?.menu?.title ?? "none"), target \(target), "
                + "action \(action), enabled when pressed \(enabledAtPress)"
            log("\(point) \(press.label): \(state), \(found), menu sent \(sent.map(\.title)), responders \(chain)")
        }
        report(point, name, passed, detail)
        await restore()
    }

    /// Waits, bounded, until the item can be pressed: its menu updated as before a key is matched, the item enabled.
    /// Returns the item's state when the wait ended, which is the state the key is pressed in.
    static func readyToPress(_ item: NSMenuItem, within seconds: Double) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while true {
            let enabled = enabledNow(item)
            if enabled || Date() > end { return enabled }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// The item's state now, asked of whatever would receive its action, as AppKit asks before it sends one; the
    /// menu is updated too, so what it draws agrees.
    static func enabledNow(_ item: NSMenuItem) -> Bool {
        item.menu?.update()
        guard item.menu?.autoenablesItems != false, let action = item.action else { return item.isEnabled }
        guard let receiver = NSApplication.shared.target(forAction: action, to: item.target, from: item) as AnyObject? else {
            return false
        }
        if let validating = receiver as? NSMenuItemValidation { return validating.validateMenuItem(item) }
        if let validating = receiver as? NSUserInterfaceValidations { return validating.validateUserInterfaceItem(item) }
        return true
    }

    /// Items a press would carry outside the check: present with their key in the menu bar AppKit holds. Whether
    /// they are enabled and something would receive their action is stated, since that rightly depends on the focus
    /// (Cut has nothing to cut while no text is focused). Not pressed, and the line says why.
    private func byItem(_ point: String, _ press: Press, _ reason: String) {
        guard let item = menuItem(press) else {
            report(point, "\(press.label) (by item)", false, "no item has \(press.label); the menu bar held \(menuTitles())")
            return
        }
        item.menu?.update()
        let receiver = item.action.flatMap { NSApp.target(forAction: $0, to: item.target, from: item) } != nil
        let state = item.isHidden ? "hidden" : item.isEnabled ? "enabled" : "disabled"
        let hiddenAsExpected = press.key == "\u{F700}" ? item.isHidden : true
        report(point, "\(press.label) \(item.title) (by item)", hiddenAsExpected,
               "in the menu bar, \(state), receiver: \(receiver); not pressed: \(reason)")
    }

    /// A row nothing in this process can drive; it counts neither way and its line says why.
    private func skip(_ point: String, _ name: String, _ reason: String) {
        rows += 1
        skips += 1
        print("\(point.padding(toLength: 9, withPad: " ", startingAt: 0)) "
              + "\(name.padding(toLength: 40, withPad: " ", startingAt: 0)) skipped  \(reason)")
        fflush(stdout)
    }

    private func report(_ point: String, _ name: String, _ passed: Bool, _ detail: String) {
        rows += 1
        if !passed { failures += 1 }
        let line = "\(point.padding(toLength: 9, withPad: " ", startingAt: 0)) "
            + "\(name.padding(toLength: 40, withPad: " ", startingAt: 0)) \(passed ? "passed" : "failed")  \(detail)"
        print(line)
        fflush(stdout)
        if !passed || configuration.picturesForAll { picture("\(String(format: "%03d", rows))-\(point)", name) }
    }

    /// The window on show, drawn by the app from its own views (web content draws in its own process and may be
    /// blank).
    private func picture(_ prefix: String, _ name: String) {
        guard let window = NSApp.keyWindow ?? readerWindow, let view = window.contentView?.superview ?? window.contentView,
              view.bounds.width > 0, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        let slug = name.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
        try? rep.representation(using: .png, properties: [:])?
            .write(to: configuration.pictures.appendingPathComponent("\(prefix)-\(slug).png"))
    }

    // MARK: Events

    /// A key press and release, posted to the app's own queue.
    /// A key pressed and released in the key window. The event is made as the keyboard's are: the system turns the
    /// key code into characters with the current layout, which is what a menu matches a shortcut against. It is
    /// posted to this app's queue only, never to the system.
    private func key(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) {
        let number = NSApp.keyWindow?.windowNumber ?? readerWindow?.windowNumber ?? 0
        let source = CGEventSource(stateID: .privateState)
        var flags = CGEventFlags()
        if modifiers.contains(.command) { flags.insert(.maskCommand) }
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if modifiers.contains(.control) { flags.insert(.maskControl) }
        for down in [true, false] {
            guard let made = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { continue }
            made.flags = flags
            // The field the window server fills with the window the key goes to.
            made.setIntegerValueField(CGEventField(rawValue: 51)!, value: Int64(number))
            if let event = NSEvent(cgEvent: made) { NSApp.postEvent(event, atStart: false) }
        }
    }

    private static let letterCodes: [Character: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
        "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45,
        "m": 46
    ]

    private func type(_ text: String) {
        for character in text { key(Self.letterCodes[character] ?? 0) }
    }

    /// A left click at a point on the screen, posted to the window under it.
    private func click(at point: NSPoint, in window: NSWindow) {
        let location = window.convertPoint(fromScreen: point)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                                                 timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                 clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) else { continue }
            NSApp.postEvent(event, atStart: false)
        }
    }

    /// How a click reached the status item: posted to the event queue, sent straight through the app, or, when
    /// neither showed the popover, the button's own click so that later rows can go on (the row then fails).
    private enum StatusClick: String, CaseIterable {
        case posted = "a posted click", sent = "a click sent through the app", button = "the button's own click"
    }

    /// The way the last status item click worked; the first way that works is tried first from then on.
    private var statusClick: StatusClick?
    private var statusWays = StatusClick.allCases
    private var statusItemMissing = ""
    private var describedStatusItem = false

    private func statusButton() -> NSStatusBarButton? {
        for window in NSApp.windows {
            if let button = Self.views(in: window.contentView).first(where: { $0 is NSStatusBarButton }) {
                return button as? NSStatusBarButton
            }
        }
        return nil
    }

    /// The popover: a shown window that is neither the status item's own, the file window, Settings nor Plugins.
    private func popoverWindow() -> NSWindow? {
        NSApp.windows.first { window in
            window.isVisible && window !== readerWindow && window !== composition.settingsWindow?.window
                && window !== composition.pluginsWindow?.window && !window.className.contains("StatusBar")
                && !window.className.contains("Toolbar")
                && !Self.views(in: window.contentView).contains { $0 is NSStatusBarButton }
                && !(window is NSSavePanel)
        }
    }

    /// Clicks the status item and returns the popover once it is shown, or, when `expectingPopover` is false, once
    /// it is gone. Each way of clicking is tried in turn; what each did goes to the copy's log.
    private func clickStatusItem(expectingPopover: Bool = true) async -> NSWindow? {
        statusClick = nil
        guard let button = statusButton(), let window = button.window else {
            statusItemMissing = "no status bar button in \(NSApp.windows.count) windows;"
            return nil
        }
        if !describedStatusItem {
            describedStatusItem = true
            log("status item: \(button.className) in \(window.className) \"\(window.title)\" at \(window.frame), "
                + "target \(button.target.map { String(describing: Swift.type(of: $0)) } ?? "none"), "
                + "action \(button.action.map(NSStringFromSelector) ?? "none")")
        }
        var popover: NSWindow?
        for way in statusWays {
            let center = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
            tracingClicks = true
            switch way {
            case .posted: click(at: window.convertPoint(toScreen: center), in: window)
            case .sent:
                let events = [NSEvent.EventType.leftMouseDown, .leftMouseUp].compactMap { type in
                    NSEvent.mouseEvent(with: type, location: center, modifierFlags: [],
                                       timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                       clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)
                }
                if events.count == 2 { NSApp.postEvent(events[1], atStart: true); NSApp.sendEvent(events[0]) }
            case .button: button.performClick(nil)
            }
            let settled = await wait(3) {
                popover = self.popoverWindow()
                return expectingPopover == (popover != nil)
            }
            tracingClicks = false
            log("status item: \(way.rawValue) \(settled ? "did" : "did not") \(expectingPopover ? "show" : "close") "
                + "the popover; shown: \(NSApp.windows.filter(\.isVisible).map { "\($0.className) \"\($0.title)\"" })")
            if settled {
                statusClick = way
                if way != .button { statusWays = [way] + statusWays.filter { $0 != way } }
                return popover
            }
        }
        return popover
    }

    /// While a status item click is under way, each mouse event's window and the view under it go to the log.
    private var tracingClicks = false
    private var clickMonitor: Any?

    private func traceClicks() {
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.tracingClicks else { return }
                let hit = event.window?.contentView?.superview?.hitTest(event.locationInWindow)
                self.log("event: \(event.type == .leftMouseDown ? "down" : "up") in "
                    + "\(event.window?.className ?? "no window") over \(hit?.className ?? "nothing")")
            }
            return event
        }
    }

    private func log(_ line: String) {
        FileHandle.standardError.write(Data(("interface check: " + line + "\n").utf8))
    }

    private func activate() {
        // `activate(ignoringOtherApps:)` through its selector, as a click on the status item allows; posted events
        // carry no permission to come forward.
        let selector = NSSelectorFromString("activateIgnoringOtherApps:")
        typealias Activate = @convention(c) (AnyObject, Selector, Bool) -> Void
        let method = unsafeBitCast(NSApp.method(for: selector), to: Activate.self)
        method(NSApp, selector, true)
    }

    /// The file window key in the active app, as after a person's click in it.
    private func makeReaderKey() async {
        guard let window = readerWindow, window.isVisible || window.isMiniaturized else { return }
        if !NSApp.isActive { activate() }
        if !window.isKeyWindow { window.makeKeyAndOrderFront(nil) }
        _ = await wait(3) { window.isKeyWindow }
    }

    private func dismissPanel() async {
        panel()?.cancel(nil)
        if !(await wait(2) { self.panel() == nil }), NSApp.modalWindow != nil { NSApp.abortModal() }
        _ = await wait(2) { self.panel() == nil }
        await makeReaderKey()
    }

    private func selectPassage() async {
        guard let web = webView() else { return }
        let script = """
            (() => { const p = document.querySelector('p'); if (!p) return false;
              const range = document.createRange(); range.selectNodeContents(p);
              const s = getSelection(); s.removeAllRanges(); s.addRange(range);
              document.dispatchEvent(new Event('selectionchange')); return true; })()
            """
        _ = try? await web.evaluateJavaScript(script)
        guard let item = menuItem(Press("⌥⌘M", "m", 46, [.command, .option])) else { return }
        _ = await wait(3) { item.menu?.update(); return item.isEnabled }
    }

    /// Polls `condition` until it holds or `seconds` pass, letting events and the run loop go on meanwhile.
    private func wait(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !condition() {
            if Date() > end { return false }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return true
    }

    // MARK: What the interface shows

    private func menuItem(_ press: Press) -> NSMenuItem? {
        func search(_ menu: NSMenu?) -> NSMenuItem? {
            for item in menu?.items ?? [] {
                if Self.matches(item, press) { return item }
                if let found = search(item.submenu) { return found }
            }
            return nil
        }
        return search(NSApp.mainMenu)
    }

    /// As AppKit matches: a capital key equivalent stands for the letter with Shift.
    static func matches(_ item: NSMenuItem, _ press: Press) -> Bool {
        let key = item.keyEquivalent
        var modifiers = item.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask)
        if key != key.lowercased() { modifiers.insert(.shift) }
        return key.lowercased() == press.key && modifiers == press.modifiers
    }

    private func menuTitles() -> String {
        (NSApp.mainMenu?.items.map { $0.title.isEmpty ? "(untitled)" : $0.title } ?? ["no menu"]).joined(separator: ", ")
    }

    /// The identifier of the reader's text control that has the focus: the field itself, or the field an editor works
    /// for.
    private func focused() -> String? {
        var responder: NSResponder? = readerWindow?.firstResponder
        if let editor = responder as? NSTextView, editor.isFieldEditor, let field = editor.delegate as? NSView {
            responder = field
        }
        var view = responder as? NSView
        while let current = view {
            if let identifier = current.identifier?.rawValue, identifier.hasPrefix("Reader") { return identifier }
            view = current.superview
        }
        return nil
    }

    private func editor() -> NSTextView? {
        (readerWindow?.firstResponder as? NSTextView).flatMap { $0.isFieldEditor ? $0 : nil }
    }

    private func commentText() -> String? {
        guard focused() == TypingGuard.commentFieldIdentifier.rawValue else { return nil }
        return (readerWindow?.firstResponder as? NSTextView)?.string
    }

    /// The find bar's count, as drawn: "2 of 5".
    private func findCount() -> String? {
        // The find bar's count is the last "n of m" before its Previous match button; the toolbar shows another.
        guard let window = readerWindow else { return nil }
        var count: String?
        for text in Self.accessibilityTexts(in: window) {
            if text == "Previous match" { return count }
            if text.range(of: #"^\d+ of \d+$"#, options: .regularExpression) != nil { count = text }
        }
        return nil
    }

    /// The names the file tree's rows show.
    private func treeNames() -> [String] {
        guard let outline = Self.views(in: readerWindow?.contentView)
            .first(where: { $0.identifier?.rawValue == "ReaderFileTree" }) as? NSOutlineView else { return [] }
        return (0..<outline.numberOfRows).flatMap { row -> [String] in
            guard let cell = outline.view(atColumn: 0, row: row, makeIfNecessary: true) else { return [] }
            return Self.views(in: cell).compactMap { ($0 as? NSTextField)?.stringValue }
        }
    }

    private func webView() -> WKWebView? {
        Self.views(in: readerWindow?.contentView).first { $0 is WKWebView && !$0.isHiddenOrHasHiddenAncestor } as? WKWebView
    }

    /// A folder, export or save panel on show.
    private func panel() -> NSSavePanel? {
        (NSApp.modalWindow as? NSSavePanel) ?? NSApp.windows.first { $0 is NSSavePanel && $0.isVisible } as? NSSavePanel
    }

    private func windowList() -> String {
        NSApp.windows.filter(\.isVisible).map { describe($0) }.joined(separator: ", ")
    }

    private func describe(_ window: NSWindow?) -> String {
        guard let window else { return "none" }
        if window === readerWindow { return "the file window" }
        return window.title.isEmpty ? window.className : "\(window.title) (\(window.className))"
    }

    private func describe(_ responder: NSResponder?) -> String {
        guard let responder else { return "none" }
        let identifier = (responder as? NSView)?.identifier?.rawValue
        return identifier.map { "\(responder.className) \($0)" } ?? responder.className
    }

    static func views(in root: NSView?) -> [NSView] {
        guard let root else { return [] }
        return [root] + root.subviews.flatMap { views(in: $0) }
    }

    /// The screen frame of the accessibility element with this label in the window.
    static func elementFrame(labelled label: String, in window: NSWindow) -> NSRect? {
        guard let root = window.contentView else { return nil }
        return Self.accessibilityElements(root).first { ($0.accessibilityLabel?() ?? nil) == label }
            .flatMap { $0.accessibilityFrame?() }
    }

    /// AppKit menu buttons can expose their description as AXHelp instead of AXLabel.
    static func menuFrame(help: String, in window: NSWindow) -> NSRect? {
        guard let root = window.contentView else { return nil }
        return accessibilityElements(root).first { ($0.accessibilityHelp?() ?? nil) == help }
            .flatMap { $0.accessibilityFrame?() }
    }

    private static func accessibilityTexts(in window: NSWindow) -> [String] {
        guard let root = window.contentView else { return [] }
        return accessibilityElements(root).compactMap { element in
            let value = element.responds(to: NSSelectorFromString("accessibilityValue"))
                ? element.perform(NSSelectorFromString("accessibilityValue"))?.takeUnretainedValue() as? String : nil
            return value ?? (element.accessibilityLabel?() ?? nil)
        }
    }

    /// The window's accessibility elements, SwiftUI's included, read in this process.
    private static func accessibilityElements(_ root: AnyObject, depth: Int = 0) -> [AnyObject] {
        guard depth < 40 else { return [] }
        let children = (root.accessibilityChildren?() ?? nil) ?? []
        return [root] + children.flatMap { accessibilityElements($0 as AnyObject, depth: depth + 1) }
    }
}

/// The check's copy changes no login item: it reports none and refuses to register.
struct InterfaceCheckLoginItems: LoginItemServicing {
    var status: LoginItemStatus { .notRegistered }
    func register() throws { throw CocoaError(.featureUnsupported) }
    func unregister() throws {}
    func openLoginItemsSettings() {}
}
