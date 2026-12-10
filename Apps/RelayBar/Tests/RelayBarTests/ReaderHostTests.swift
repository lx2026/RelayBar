import PreviewSupport
import AppKit
import Composition
import CompositionFixtures
import ReaderCore
import ReaderViews
@testable import ReaderKit
import XCTest
@testable import RelayBar

/// The reader inside RelayBar: one runtime, the reader as one subtree mounted from its window first opening until
/// RelayBar quits, the activation policy and the menu bar that follow the window, and one quit path. Every AppKit request goes through a recording shell, so
/// nothing is shown, nothing is activated and the test process keeps its own policy and menu.
@MainActor
final class ReaderHostTests: XCTestCase {
    func testLaunchOpensNoWindowAndRequestsNothing() async throws {
        let fixture = try HostFixture()
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        XCTAssertNil(fixture.app.errorMessage)
        XCTAssertNotNil(fixture.app.store)
        XCTAssertNil(fixture.app.reader)
        XCTAssertNil(fixture.app.runtime.status(RelayBarComposition.readerID))
        XCTAssertEqual(fixture.shell.windowsMade, 0)
        XCTAssertEqual(fixture.shell.policies, [])
        XCTAssertEqual(fixture.shell.menus.count, 0)
        XCTAssertEqual(fixture.shell.activations, 0)
        XCTAssertFalse(fixture.app.reopenReader(), "with no reader a Dock click does nothing new")
    }

    func testOneRuntimeHoldsRelayBarAndTheReaderWithUniqueIdentifiers() async throws {
        let fixture = try HostFixture(showsWindows: false)
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        await fixture.app.openReaderNow()
        let session = try XCTUnwrap(fixture.app.reader)
        await session.store.start(modelContext: session.container.mainContext)
        await fixture.app.runtime.settled()

        let ids = fixture.app.runtime.graph.nodes.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "every feature id is unique")
        for id in ["tunnels", "updates", "login", "reader", "reader/host", "reader/access", "reader/library.catalog", "reader/documents", "reader/preview.image",
                   "reader/preview.markdown", "reader/comments", "reader/prompt-search", "reader/remote",
                   "reader/remote/preview.image", "reader/remote/thumbnails"] where commentsMounted || id != "reader/comments" {
            XCTAssertTrue(ids.contains(id), id)
        }
        for id in ["tunnels", "reader", "reader/host", "reader/access",
                   "reader/library.catalog", "reader/documents", "reader/preview.image", "reader/preview.markdown"] {
            XCTAssertEqual(fixture.app.runtime.status(id)?.phase, .active, id)
        }
        // The reader keeps its own identifiers, below its node; RelayBar's stay where they were.
        let readerIDs = Set(ids.filter { $0.hasPrefix("reader/") }.map { String($0.dropFirst("reader/".count)) })
        XCTAssertTrue(readerIDs.isSuperset(of: ["relay.link", "remote/source", "files.trash", "search.documents"]))
        XCTAssertTrue(ids.filter { !$0.hasPrefix("reader") }.allSatisfy { !readerIDs.contains($0) },
                      "no RelayBar feature sits where a reader feature would")
        XCTAssertEqual(session.composition.remoteRealm, "reader/remote")
        XCTAssertTrue(session.composition.runtime === fixture.app.runtime, "the reader has no runtime of its own")
        XCTAssertNil(fixture.app.errorMessage)
        XCTAssertNil(session.store.errorMessage)
        XCTAssertTrue(fixture.app.runtime.diagnostics.isEmpty, fixture.app.runtime.diagnostics.joined(separator: "\n"))
    }

    /// Fifty rounds of opening the window, closing it, which keeps the reader, and ending the reader as quitting does.
    func testTheReaderMountedAndUnmountedFiftyTimesLeavesNothingBehind() async throws {
        let fixture = try HostFixture()
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        let tunnels = try XCTUnwrap(fixture.app.store)
        let tunnelsGeneration = try XCTUnwrap(fixture.app.runtime.status("tunnels")?.generation)
        let before = Set(fixture.app.runtime.statuses.map(\.id))
        var left: [Weak] = []
        for round in 0..<50 {
            await fixture.app.openReaderNow()
            let session = try XCTUnwrap(fixture.app.reader, "round \(round)")
            await session.store.start(modelContext: session.container.mainContext)
            XCTAssertEqual(fixture.app.runtime.status("reader/access")?.phase, .active, "round \(round)")
            _ = session.store.documentRenderer.webView
            let window = try XCTUnwrap(fixture.app.readerWindow.window)
            left += [Weak(session), Weak(session.store), Weak(session.composition), Weak(session.container),
                     Weak(session.menus), Weak(session.store.documentRenderer), Weak(session.store.documentRenderer.webView),
                     Weak(window)]
            // Command-W: File > Close sends performClose: to the reader's window.
            window.performClose(nil)
            XCTAssertNil(fixture.app.readerWindow.window, "round \(round)")
            XCTAssertTrue(fixture.app.reader === session, "closing the window keeps the reader, round \(round)")
            await fixture.app.endReader()?.value
            XCTAssertNil(fixture.app.reader)
        }
        await fixture.app.runtime.settled()
        XCTAssertEqual(Set(fixture.app.runtime.statuses.map(\.id)), before, "only RelayBar's own features remain")
        XCTAssertFalse(fixture.app.runtime.graph.nodes.contains { $0.id.hasPrefix(RelayBarComposition.readerID) })
        let released = await waitUntil(seconds: 10) { left.allSatisfy { $0.object == nil } }
        XCTAssertTrue(released, "still held: \(left.filter { $0.object != nil }.map(\.name))")
        XCTAssertEqual(fixture.shell.policies, Array(repeating: [.regular, .accessory], count: 50).flatMap { $0 })
        XCTAssertEqual(fixture.shell.windowsMade, 50)
        XCTAssertTrue(fixture.app.store === tunnels)
        XCTAssertEqual(fixture.app.runtime.status("tunnels")?.generation, tunnelsGeneration)
        XCTAssertTrue(fixture.app.runtime.diagnostics.isEmpty, fixture.app.runtime.diagnostics.joined(separator: "\n"))
    }

    func testTheReaderWindowFollowsTheRulesAndTunnelsKeepRunning() async throws {
        let profile = Tunnel(name: "Kept", localPort: 43_391, destinationHost: "127.0.0.1", destinationPort: 80,
                             sshHost: "fixture.invalid")
        let fixture = try HostFixture(profiles: [profile])
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        let tunnels = try XCTUnwrap(fixture.app.store)
        tunnels.start(profile)
        let running = await waitUntil(seconds: 5) { tunnels.phase(for: profile) == .running }
        XCTAssertTrue(running)
        let generation = try XCTUnwrap(fixture.app.runtime.status("tunnels")?.generation)

        await fixture.app.openReaderNow()
        XCTAssertEqual(fixture.shell.policies, [.regular])
        XCTAssertEqual(fixture.shell.menus.count, 1)
        XCTAssertNotNil(fixture.shell.menus.last ?? nil)
        let session = try XCTUnwrap(fixture.app.reader)
        let window = try XCTUnwrap(fixture.app.readerWindow.window)
        XCTAssertEqual(window.title, "RelayBar")
        XCTAssertEqual(window.titleVisibility, .hidden)
        XCTAssertTrue(window.titlebarAppearsTransparent)
        XCTAssertTrue(window.styleMask.isSuperset(of: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]))
        // The reader's own minimum is 960 × 640 below the hidden title bar, as it was in the earlier separate app.
        XCTAssertEqual(window.contentMinSize.width, 960)
        XCTAssertEqual(window.contentMinSize.height, 640 + window.frame.height - window.contentLayoutRect.height)
        XCTAssertEqual(window.contentRect(forFrameRect: window.frame).size, NSSize(width: 1_280, height: 800))
        XCTAssertTrue(session.store.window() === window, "the reader's commands act on its own window")
        XCTAssertEqual(fixture.shell.windowsMade, 1)
        await session.store.start(modelContext: session.container.mainContext)

        // A second open and a Dock click bring the same window forward, the Dock click with its chooser.
        await fixture.app.openReaderNow()
        let requests = session.store.startFocusRequests
        XCTAssertTrue(fixture.app.reopenReader())
        XCTAssertEqual(session.store.startFocusRequests, requests + 1)
        XCTAssertEqual(fixture.shell.windowsMade, 1)
        XCTAssertEqual(fixture.shell.policies, [.regular])

        window.performClose(nil)
        XCTAssertEqual(fixture.shell.policies, [.regular, .accessory])
        XCTAssertNil(fixture.shell.menus.last ?? nil, "the app's own menu comes back")
        XCTAssertTrue(fixture.app.reader === session, "the reader goes on with its window closed")
        XCTAssertFalse(fixture.app.readerWindowOpen)
        XCTAssertFalse(fixture.app.reopenReader(), "a Dock click needs an open window; there is no Dock icon")
        await fixture.app.endReader()?.value
        XCTAssertNil(fixture.app.reader)
        XCTAssertEqual(tunnels.phase(for: profile), .running, "the reader never touches a tunnel")
        XCTAssertTrue(fixture.app.store === tunnels)
        XCTAssertEqual(fixture.app.runtime.status("tunnels")?.generation, generation)
        XCTAssertEqual(fixture.shell.terminations, 0, "Command-W leaves RelayBar running")
    }

    func testEveryReaderCommandIsInTheMainMenuWithItsShortcut() async throws {
        let fixture = try HostFixture()
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        await fixture.app.openReaderNow()
        let session = try XCTUnwrap(fixture.app.reader)
        await session.store.start(modelContext: session.container.mainContext)
        let installed = try XCTUnwrap(fixture.shell.menus.last ?? nil)
        let menu = installed.menu
        var tops = ["RelayBar", "File", "Edit", "View", "Media"]
#if DEBUG
        tops.append("Verification")
#endif
        tops += ["Window", "Help"]
        XCTAssertEqual(menu.items.map(\.title), tops)
        XCTAssertEqual(RelayBarMainMenu.expectedTitles, tops, "--check-interface expects the menu bar the app installs")
        XCTAssertTrue(menu.items.first { $0.title == "Window" }?.submenu === installed.windows,
                      "the Window menu lists the app's windows")
        XCTAssertTrue(menu.items.last?.submenu === installed.help, "the Help menu is the one AppKit gives its search")
        XCTAssertTrue(menu.items.first?.submenu?.items.first { $0.title == "Services" }?.submenu === installed.services,
                      "the app menu holds Services")

        func item(_ top: String, _ title: String) -> NSMenuItem? {
            let submenu = menu.items.first { $0.title == top }?.submenu
            submenu?.update()
            return submenu?.items.first { $0.title == title }
        }
        let command: NSEvent.ModifierFlags = .command
        let expected: [(String, String, String, NSEvent.ModifierFlags)] = [
            ("RelayBar", "About RelayBar", "", []), ("RelayBar", "Settings…", ",", command), ("RelayBar", "Plugins…", "", []),
            ("RelayBar", "Quit RelayBar", "q", command),
            ("File", "Open Quickly…", "o", command), ("File", "Open Folder…", "o", [.command, .shift]), ("File", "Close", "w", command),
            ("Edit", session.store.mutations.undoTitle, "z", command), ("Edit", "Cut", "x", command), ("Edit", "Copy", "c", command),
            ("Edit", "Paste", "v", command), ("Edit", "Select All", "a", command),
            ("Edit", "Add Comment", "m", [.command, .option]), ("Edit", "Find…", "f", command), ("Edit", "Find Next", "g", command),
            ("Edit", "Find Previous", "g", [.command, .shift]), ("Edit", "Search Library…", "f", [.command, .shift]),
            ("View", "Parent Folder", "\u{F700}", command), ("View", "Refresh Folder", "r", command),
            ("Media", "Previous File (← in viewer)", "", []), ("Media", "Next File (→ in viewer)", "", []),
            ("Media", "Pin and Next (F)", "", []), ("Media", "Contact Sheet (G in viewer)", "", []),
            ("Media", "Open Viewer (Return)", "", []), ("Media", "Full Screen Viewer", "f", [.control, .command]),
            ("Media", "Play (Space in viewer)", "", []), ("Media", "Archive Selected Assets", "", []),
            ("Media", "Move to Trash 0 Assets", "", []), ("Media", "Export Exact Copy…", "e", [.command, .shift]),
            ("Window", "Minimize", "m", command), ("Window", "Zoom", "", []), ("Window", "Bring All to Front", "", [])
        ]
        for (top, title, key, modifiers) in expected {
            guard let found = item(top, title) else { XCTFail("\(top) > \(title) is missing"); continue }
            XCTAssertEqual(found.keyEquivalent, key, title)
            if !key.isEmpty {
                XCTAssertEqual(found.keyEquivalentModifierMask.intersection([.command, .shift, .option, .control]), modifiers, title)
            }
        }
        // Every command the reader declares has an item, so nothing it can do is missing from the menu bar.
        let ids = Set(menu.items.compactMap(\.submenu).flatMap(\.items).filter { $0.target === session.menus }
            .compactMap { $0.representedObject as? String })
        XCTAssertEqual(ids, Set(ReaderPlugins.mounted.declaredActions.filter { $0.standardCommand == nil && $0.placements.contains(where: \.isAppMenu) }
            .map(\.id)))
        // Command-W is the window's own Close; the reader's Parent Folder shows only in a remote folder.
        XCTAssertEqual(item("File", "Close")?.action, #selector(NSWindow.performClose(_:)))
        XCTAssertTrue(item("View", "Parent Folder")?.isHidden == true)
        // With nothing open, Find and Search Library wait for a folder and Open Folder is ready.
        XCTAssertEqual(item("Edit", "Find…")?.isEnabled, false)
        XCTAssertEqual(item("File", "Open Folder…")?.isEnabled, true)
        XCTAssertEqual(item("File", "Open Quickly…")?.isEnabled, true)

        // Settings… and Plugins… open RelayBar's own windows; here windows are recorded, not shown.
        XCTAssertEqual(item("RelayBar", "Settings…")?.target as? RelayBarMainMenu, installed)
        XCTAssertEqual(item("RelayBar", "Plugins…")?.action, #selector(RelayBarMainMenu.showPlugins(_:)))
    }

    /// Every key equivalent of the menu bar RelayBar installs, in every menu and submenu, is a claim: the shared table's
  /// (`AppKeys`) or one of the reader's actions', so a plugin can never take it, in RelayBar or in mobile.
  func testEveryKeyEquivalentOfTheMenuBarIsAClaim() async throws {
    let fixture = try HostFixture()
    addTeardownBlock { await fixture.close() }
    await fixture.app.start()
    await fixture.app.openReaderNow()
    let session = try XCTUnwrap(fixture.app.reader)
    await session.store.start(modelContext: session.container.mainContext)
    let installed = try XCTUnwrap(fixture.shell.menus.last ?? nil)
    let claimed = AppKeys.claims.union(ReaderPlugins.mounted.declaredActions.flatMap { $0.claims })
    var items: [NSMenuItem] = []
    func walk(_ menu: NSMenu) {
      menu.update()
      for item in menu.items {
        items.append(item)
        if let submenu = item.submenu { walk(submenu) }
      }
    }
    walk(installed.menu)
    var checked: [String] = []
    for item in items where !item.keyEquivalent.isEmpty {
      let equivalent = item.keyEquivalent
      var modifiers = MediaKeyAction.modifiers(item.keyEquivalentModifierMask)
      let key: Key? = switch equivalent {
      case "\u{F700}": .up
      case "\u{F701}": .down
      case "\u{F702}": .left
      case "\u{F703}": .right
      case "\u{8}": .delete
      case "\u{7F}": .forwardDelete
      default: MediaKeyAction.key(character: equivalent)
      }
      if equivalent.count == 1, equivalent.first?.isUppercase == true { modifiers.insert(.shift) }
      guard let key, key.isTakeable else { XCTFail("\(item.title): \(equivalent.debugDescription) is no key an action can name"); continue }
      let claims = AppKey(item.title, [KeyShortcut(key, modifiers: modifiers)]).claims
      XCTAssertTrue(claims.isSubset(of: claimed), "\(item.title) (\(FileActionContribution.describe(key, modifiers))) is not claimed")
      checked.append(item.title)
    }
    XCTAssertTrue(Set(checked).isSuperset(of: ["Settings…", "Quit RelayBar", "Hide RelayBar", "Hide Others", "Minimize", "Find…"]),
                  "\(checked)")
  }

  /// SwiftUI sets its own main menu when the popover closes. Whatever sets another one while the reader is open,
    /// RelayBar's comes back; once the reader has closed, the earlier menu returns and nothing is kept. Whether this
    /// holds in the running app is shown by `--check-interface`, not here.
    func testTheKeeperPutsRelayBarsMenuBackWhateverReplacesIt() async throws {
        let fixture = try HostFixture()
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        await fixture.app.openReaderNow()
        let installed = try XCTUnwrap(fixture.shell.menus.last ?? nil)
        let app = NSApplication.shared, original = (app.mainMenu, app.servicesMenu, app.helpMenu)
        let earlier = NSMenu(title: "Earlier"), earlierHelp = NSMenu(title: "Help")
        addTeardownBlock { @MainActor in
            app.mainMenu = original.0; app.servicesMenu = original.1; app.helpMenu = original.2
        }
        app.mainMenu = earlier
        app.helpMenu = earlierHelp
        let keeper = MainMenuKeeper()
        keeper.keep(installed)
        XCTAssertTrue(app.mainMenu === installed.menu && app.windowsMenu === installed.windows)
        XCTAssertTrue(app.servicesMenu === installed.services && app.helpMenu === installed.help,
                      "AppKit fills RelayBar's Services menu and gives its Help menu the search field")
        for _ in 1...3 {
            app.mainMenu = NSMenu(title: "Another")
            let back = await waitUntil(seconds: 2) { app.mainMenu === installed.menu }
            XCTAssertTrue(back, "RelayBar's menu came back")
        }
        // SwiftUI also rewrites the items of the menu that is the main menu, and sets its own Services menu.
        let tops = installed.menu.items.map(\.title)
        installed.menu.items = ["RelayBar", "View", "Window", "Help"].map { NSMenuItem(title: $0, action: nil, keyEquivalent: "") }
        app.servicesMenu = NSMenu(title: "Services")
        let rebuilt = await waitUntil(seconds: 2) {
            installed.menu.items.map(\.title) == tops && app.servicesMenu === installed.services
        }
        XCTAssertTrue(rebuilt, "RelayBar's items and Services menu came back")
        // A Services item whose submenu, or an app menu whose items, were replaced without a word: put back before
        // the app menu opens, so RelayBar ▸ Services lists the system's services.
        let otherServices = NSMenu(title: "Services")
        let swapped = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        swapped.submenu = otherServices
        installed.appMenu.items = [swapped]
        installed.servicesItem.submenu = NSMenu(title: "Services")
        let opening = try XCTUnwrap(installed.appMenu.delegate, "the keeper watches the app menu open")
        opening.menuNeedsUpdate?(installed.appMenu)
        XCTAssertTrue(installed.appMenu.items.elementsEqual(installed.appItems, by: ===), "the app menu's items came back")
        let shown = installed.menu.items.first?.submenu?.items.first { $0.title == "Services" }?.submenu
        XCTAssertTrue(shown === installed.services && app.servicesMenu === installed.services,
                      "RelayBar ▸ Services is the menu AppKit fills")
        keeper.keep(nil)
        XCTAssertTrue(app.mainMenu === earlier && app.helpMenu === earlierHelp, "the menu the app had before comes back")
        let other = NSMenu(title: "Another")
        app.mainMenu = other
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(app.mainMenu === other, "nothing is kept once the reader has closed")
    }

    func testQuitFromTheMenuAsksOnceOnlyWhileATunnelRuns() async throws {
        let profile = Tunnel(name: "Asked", localPort: 43_392, destinationHost: "127.0.0.1", destinationPort: 80,
                             sshHost: "fixture.invalid")
        let fixture = try HostFixture(profiles: [profile])
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        await fixture.app.openReaderNow()
        let installed = try XCTUnwrap(fixture.shell.menus.last ?? nil)
        let quit = try XCTUnwrap(installed.menu.items.first?.submenu?.items.first { $0.title == "Quit RelayBar" })
        func choose() { NSApplication.shared.sendAction(quit.action!, to: quit.target, from: quit) }

        choose()
        XCTAssertEqual(fixture.shell.questions, 0, "nothing to stop, nothing to ask")
        XCTAssertEqual(fixture.shell.terminations, 1)

        let tunnels = try XCTUnwrap(fixture.app.store)
        tunnels.start(profile)
        let running = await waitUntil(seconds: 5) { tunnels.phase(for: profile) == .running }
        XCTAssertTrue(running)
        fixture.shell.answer = false
        choose()
        XCTAssertEqual(fixture.shell.questions, 1)
        XCTAssertEqual(fixture.shell.terminations, 1, "Cancel keeps RelayBar running")
        XCTAssertEqual(tunnels.phase(for: profile), .running)
        fixture.shell.answer = true
        choose()
        XCTAssertEqual(fixture.shell.questions, 2, "asked once per Quit")
        XCTAssertEqual(fixture.shell.terminations, 2)
    }

    func testQuitShutsTheReaderDownFirstThenRelayBarWithinTheDeadlinesAndRepliesOnce() async throws {
        let log = QuitLog()
        let fixture = try HostFixture(readerDeadline: .milliseconds(300), stopDeadline: .milliseconds(500),
                                      additionalFeatures: [FeatureNode("held") { HeldCleanup(log: log) }])
        addTeardownBlock { @MainActor in log.release(); await fixture.close() }
        await fixture.app.start()
        await fixture.app.openReaderNow()
        let session = try XCTUnwrap(fixture.app.reader)
        await session.store.start(modelContext: session.container.mainContext)
        log.app = fixture.app
        // The reader's cleanup is held past its own deadline.
        try session.store.presentation.own("held reader cleanup") { await log.wait() }

        var replies: [Bool] = []
        let delegate = RelayBarAppDelegate(composition: fixture.app) { _, reply in replies.append(reply) }
        let start = ContinuousClock.now
        XCTAssertEqual(delegate.applicationShouldTerminate(NSApplication.shared), .terminateLater)
        XCTAssertEqual(delegate.applicationShouldTerminate(NSApplication.shared), .terminateLater)
        let replied = await waitUntil(seconds: 10) { replies.count == 1 }
        XCTAssertTrue(replied)
        let elapsed = start.duration(to: .now)
        XCTAssertGreaterThanOrEqual(elapsed, .milliseconds(800), "the reader's deadline, then RelayBar's")
        XCTAssertLessThan(elapsed, .seconds(5))
        XCTAssertEqual(replies, [true])
        XCTAssertEqual(log.readerFeaturesWhenRelayBarStopped, [], "the reader was out of the tree before RelayBar stopped")
        XCTAssertEqual(log.readerWhenRelayBarStopped, false, "the reader had shut down before RelayBar stopped")
        XCTAssertEqual(fixture.shell.questions, 0, "quitting from elsewhere never asks")
        XCTAssertEqual(fixture.shell.policies, [.regular, .accessory])
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(replies, [true], "one reply")
    }

    // MARK: Remote Files…, Upload and Download…, Open in Viewer

    /// Opening RelayBar again, from the Dock, Finder, Spotlight or Launchpad, opens the reader on its start page, as
    /// Remote Files… does; with its window closed, the same reader comes back. Launch itself opens nothing.
    func testOpeningRelayBarAgainOpensTheClosedReaderOnItsStartPage() async throws {
        let fixture = try HostFixture()
        addTeardownBlock { await fixture.close() }
        let delegate = RelayBarAppDelegate(composition: fixture.app)
        await fixture.app.start()
        XCTAssertNil(fixture.app.reader, "launch opens no window")
        XCTAssertEqual(fixture.shell.windowsMade, 0)

        XCTAssertFalse(delegate.applicationShouldHandleReopen(NSApplication.shared, hasVisibleWindows: false),
                       "RelayBar handles it; AppKit adds nothing")
        let opened = await waitUntil(seconds: 5) { fixture.app.reader != nil }
        XCTAssertTrue(opened, "the closed reader opens")
        let session = try XCTUnwrap(fixture.app.reader)
        await session.store.start(modelContext: session.container.mainContext)
        XCTAssertNil(session.store.activeRootID, "on its start page")
        XCTAssertEqual(fixture.shell.windowsMade, 1)
        XCTAssertEqual(fixture.shell.policies, [.regular])

        // Closed, it comes back: the same reader, on its start page, in a new window.
        let window = try XCTUnwrap(fixture.app.readerWindow.window)
        window.performClose(nil)
        XCTAssertTrue(fixture.app.reader === session)
        XCTAssertFalse(delegate.applicationShouldHandleReopen(NSApplication.shared, hasVisibleWindows: false))
        let reopened = await waitUntil(seconds: 5) { fixture.app.readerWindowOpen && fixture.app.readerWindow.window != nil }
        XCTAssertTrue(reopened)
        XCTAssertTrue(fixture.app.reader === session, "the reader was kept")
        XCTAssertTrue(session.store.showsStartPage)
        XCTAssertEqual(fixture.shell.windowsMade, 2)
        XCTAssertEqual(fixture.shell.policies, [.regular, .accessory, .regular])
    }

    /// Opening RelayBar again while the reader is open brings that window forward with its chooser; no second reader
    /// or window is made.
    func testOpeningRelayBarAgainBringsTheOpenReaderForward() async throws {
        let fixture = try HostFixture()
        addTeardownBlock { await fixture.close() }
        let delegate = RelayBarAppDelegate(composition: fixture.app)
        await fixture.app.start()
        await fixture.app.openReaderNow()
        let session = try XCTUnwrap(fixture.app.reader)
        await session.store.start(modelContext: session.container.mainContext)
        let requests = session.store.startFocusRequests

        XCTAssertFalse(delegate.applicationShouldHandleReopen(NSApplication.shared, hasVisibleWindows: true))
        XCTAssertTrue(fixture.app.reader === session, "the same reader")
        XCTAssertEqual(session.store.startFocusRequests, requests + 1, "with its chooser")
        XCTAssertEqual(fixture.shell.windowsMade, 1)
        XCTAssertEqual(fixture.shell.policies, [.regular])
    }

    /// The popover's Remote Files… opens the reader on its start page and, when it is open, goes back to it, except
    /// while a comment is being written.
    func testRemoteFilesShowsTheStartPageAndLeavesWorkInProgressAlone() async throws {
        let fixture = try HostFixture(showsWindows: false)
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        fixture.app.remoteFiles()
        let opened = await waitUntil(seconds: 5) { fixture.app.reader != nil }
        XCTAssertTrue(opened)
        let session = try XCTUnwrap(fixture.app.reader)
        let store = session.store
        await store.start(modelContext: session.container.mainContext)
        XCTAssertNil(store.activeRootID, "the reader opens on its start page")

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderStartPage-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        try Data("# Notes".utf8).write(to: folder.appendingPathComponent("notes.md"))
        await store.openRoot(folder)
        XCTAssertNotNil(store.activeRootID)
        let requests = store.startFocusRequests
        await fixture.app.showStartPage()
        XCTAssertNil(store.activeRootID, "Remote Files… goes back to the start page")
        XCTAssertEqual(store.startFocusRequests, requests + 1, "with the focus in its field")
        XCTAssertTrue(fixture.app.reader === session, "the same reader")

        await store.openRoot(folder)
        if let comments = store.previews.pageTools.first(DocumentComments.self) {
            let draft = DocumentComments.Draft(quote: .init(exact: "Notes"), place: .init(), position: nil, geometry: .init(rect: .zero), text: "")
            comments.draft = draft
            await fixture.app.showStartPage()
            XCTAssertNotNil(store.activeRootID, "a comment being written keeps its folder")
            XCTAssertEqual(comments.draft, draft)
            comments.draft = nil
        }
    }

    /// Each way of asking for the file window logs one line that names it, and no path or host.
    func testEachWayOfAskingForTheFileWindowIsLogged() async throws {
        let fixture = try HostFixture(showsWindows: false)
        addTeardownBlock { await fixture.close() }
        var lines: [String] = []
        fixture.app.readerWindow.log = { lines.append($0) }
        await fixture.app.start()
        fixture.app.remoteFiles()
        let opened = await waitUntil(seconds: 5) { fixture.app.reader != nil }
        XCTAssertTrue(opened)
        let session = try XCTUnwrap(fixture.app.reader)
        await session.store.start(modelContext: session.container.mainContext)
        XCTAssertEqual(lines, ["shown asked=popover"])

        fixture.app.reopen()
        XCTAssertEqual(lines.last, "shown asked=reopen", "opening RelayBar again with the reader open")

        session.store.window = { nil }
        let item = NSMenuItem()
        item.representedObject = "open-quickly"
        session.menus.performCommand(item)
        XCTAssertEqual(lines.last, "shown asked=menu")

        fixture.app.readerWindowClosed()
        fixture.app.reopen()
        let reopened = await waitUntil(seconds: 5) { fixture.app.readerWindowOpen }
        XCTAssertTrue(reopened)
        XCTAssertTrue(fixture.app.reader === session)
        XCTAssertEqual(lines, ["shown asked=popover", "shown asked=reopen", "shown asked=menu", "shown asked=reopen"],
                       "opening RelayBar again with the reader closed")
    }

    /// Closing the window leaves the reader's session with RelayBar and its transfer running; ending the reader, as
    /// quitting does, ends the session: the broker goes and the transfer stops at once.
    func testClosingTheWindowKeepsTheSessionAndEndingTheReaderStopsItsWork() async throws {
        let host = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderCloseHost-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: host) }
        let service = ScriptedReaderService(folder: host)
        let fixture = try HostFixture(showsWindows: false, fileService: service)
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        let server = try fixture.app.environment.catalog.add(name: "Fixture", sshHost: "fixture.invalid")
        XCTAssertNil(fixture.app.readerHost, "no broker while the reader is closed")
        await fixture.app.openReaderNow()
        let session = try XCTUnwrap(fixture.app.reader)
        await session.store.start(modelContext: session.container.mainContext)
        await fixture.app.runtime.settled()
        let broker = try XCTUnwrap(fixture.app.readerHost)
        let store = session.store, source = broker.source(server)
        let opening = Task { await store.openRemote(source, path: "/held") }
        var holding = false
        for _ in 0..<400 where !holding {
            holding = await service.holding
            if !holding { try await Task.sleep(for: .milliseconds(5)) }
        }
        XCTAssertTrue(holding)
        fixture.app.readerWindowClosed()
        try await Task.sleep(for: .milliseconds(300))
        let cancelledWhileClosed = await service.cancelled
        XCTAssertEqual(cancelledWhileClosed, 0, "the transfer goes on while the window is closed")
        XCTAssertTrue(fixture.app.reader === session)
        XCTAssertTrue(fixture.app.readerHost === broker, "the broker stays while the window is closed")
        await fixture.app.endReader()?.value
        var cancelled = 0
        for _ in 0..<400 where cancelled == 0 {
            cancelled = await service.cancelled
            if cancelled == 0 { try await Task.sleep(for: .milliseconds(5)) }
        }
        XCTAssertEqual(cancelled, 1, "the reader's transfer stopped when the reader ended")
        await opening.value
        XCTAssertNil(fixture.app.reader)
        XCTAssertNil(fixture.app.readerHost)
        XCTAssertNil(fixture.app.runtime.status("reader/host"))
    }

    /// Off-screen PNGs of the reader's start page in RelayBar's reader window, light and dark, when
    /// `RELAYBAR_SNAPSHOT_DIR` is set.
    func testWritesTheStartPageSnapshots() async throws {
        guard let path = ProcessInfo.processInfo.environment["RELAYBAR_SNAPSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set RELAYBAR_SNAPSHOT_DIR to write start page snapshots.")
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fixture = try HostFixture()
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        _ = try fixture.app.environment.catalog.add(name: "gpu-box", sshHost: "gpu-box.invalid")
        _ = try fixture.app.environment.catalog.add(name: "staging", sshHost: "staging.invalid")
        fixture.app.remoteFiles()
        let opened = await waitUntil(seconds: 5) { fixture.app.reader != nil && fixture.app.readerWindow.window != nil }
        XCTAssertTrue(opened)
        let session = try XCTUnwrap(fixture.app.reader)
        let window = try XCTUnwrap(fixture.app.readerWindow.window)
        await session.store.start(modelContext: session.container.mainContext)
        await session.store.refreshRemoteLocations()
        let hosts = await waitUntil(seconds: 5) { session.store.startPageShowsRemote && session.store.remoteHosts.count == 2 }
        XCTAssertTrue(hosts)
        let content = try XCTUnwrap(window.contentView)
        for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            window.appearance = NSAppearance(named: appearance)
            try await Task.sleep(for: .milliseconds(400))
            content.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: bitmap)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                .write(to: directory.appendingPathComponent("reader-start-page-\(label).png"))
            XCTAssertFalse(window.isKeyWindow)
            XCTAssertLessThan(window.frame.maxX, -50_000)
        }
    }

    // MARK: Reader plugins and settings

    /// A reader plugin switched while the reader is closed takes effect when it mounts; switched while it is open,
    /// at once.
    func testReaderPluginsSwitchClosedAndOpen() async throws {
        let fixture = try HostFixture(showsWindows: false)
        addTeardownBlock { await fixture.close() }
        try XCTSkipUnless(commentsMounted, "switches the Comments plugin")
        await fixture.app.start()
        try await fixture.app.setPlugin(ReaderPlugins.comments, enabled: false)
        try await fixture.app.setPlugin(PreviewPlugins.promptSearch, enabled: false)
        XCTAssertNil(fixture.app.reader)
        await fixture.app.openReaderNow()
        let session = try XCTUnwrap(fixture.app.reader)
        await session.store.start(modelContext: session.container.mainContext)
        await fixture.app.runtime.settled()
        XCTAssertNil(fixture.app.runtime.status("reader/comments"))
        XCTAssertNil(fixture.app.runtime.status("reader/prompt-search"))
        XCTAssertFalse(session.composition.offersComments)
        XCTAssertNotNil(fixture.app.runtime.status("reader/documents"), "the rest of the reader runs")

        try await fixture.app.setPlugin(ReaderPlugins.comments, enabled: true)
        await fixture.app.runtime.settled()
        XCTAssertEqual(fixture.app.runtime.status("reader/comments")?.isActive, true)
        XCTAssertTrue(session.composition.offersComments)
        XCTAssertNil(fixture.app.runtime.status("reader/prompt-search"))
        // As in build 44, Add Comment is offered whenever the plugin is on, whether or not its feature has loaded:
        // with the feature held out of the tree it is still offered, and it is withdrawn only with the plugin.
        try await session.composition.exclude("comments")
        XCTAssertNil(fixture.app.runtime.status("reader/comments"))
        XCTAssertTrue(session.composition.offersComments, "offered while the plugin is on and its feature is not running")
        try await session.composition.exclude("comments", false)
        try await fixture.app.setPlugin(ReaderPlugins.comments, enabled: false)
        await fixture.app.runtime.settled()
        XCTAssertNil(fixture.app.runtime.status("reader/comments"))
        XCTAssertFalse(session.composition.offersComments)
        XCTAssertTrue(fixture.app.reader === session, "switching never reopens the reader")
    }

    /// The reader's settings are read and changed in RelayBar's Settings whether or not the reader is open, through one
    /// owner of the reader's preference document.
    func testReaderSettingsChangeWhileTheReaderIsClosedAndOpen() async throws {
        let fixture = try HostFixture(showsWindows: false)
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        let settings = fixture.app.readerPreferences
        let kind = try XCTUnwrap(ReaderComposition.descriptors.first { $0.maximumBytes < Int64.max })
        try settings.load()
        try await settings.setEnabled(kind.id, false)
        try await settings.setShowsRemoteFolders(false)
        XCTAssertFalse(settings.isEnabled(kind.id))

        await fixture.app.openReaderNow()
        let session = try XCTUnwrap(fixture.app.reader)
        await session.store.start(modelContext: session.container.mainContext)
        XCTAssertTrue(session.composition.preferences === settings, "one owner of the reader's preferences")
        XCTAssertFalse(session.composition.enabledKinds.contains(kind.id), "a choice made while closed applies at mount")
        XCTAssertFalse(session.store.showsRemoteFolders)

        try await settings.setEnabled(kind.id, true)
        try await settings.setMaximumBytes(kind.id, 1_024 * 1_024)
        try await settings.setShowsRemoteFolders(true)
        await fixture.app.runtime.settled()
        XCTAssertTrue(session.composition.enabledKinds.contains(kind.id), "a choice made while open applies at once")
        XCTAssertEqual(session.composition.maximumBytes(kind.id), 1_024 * 1_024)
        XCTAssertTrue(session.store.showsRemoteFolders)
        do { try await settings.setMaximumBytes(kind.id, kind.maximumBytes + 1); XCTFail("An invalid limit was saved") } catch {}

        // As in build 44, a switch flipped in Settings while the reader is open is applied by the reader before the
        // call returns, and an error in applying it comes back to Settings, not to the reader's window.
        var shownInReader: [String] = []
        session.composition.errorHandler = { shownInReader.append($0.localizedDescription) }
        try await settings.setEnabled(kind.id, false)
        XCTAssertNil(session.composition.active("preview.\(kind.id)"), "applied before the switch returns")
        try? await session.composition.setAdditionalFeatures([FeatureNode("access") { ReaderTestNothing() }])
        do { try await settings.setEnabled(kind.id, true); XCTFail("The reader's error did not reach Settings") } catch {}
        XCTAssertEqual(shownInReader, [], "the error is shown where the switch was flipped")
        try await session.composition.setAdditionalFeatures([])
        try await settings.setEnabled(kind.id, true)

        await fixture.app.endReader()?.value
        XCTAssertEqual(settings.maximumBytes(kind.id), 1_024 * 1_024, "the choice outlives the reader")
        XCTAssertTrue(settings.showsRemoteFolders)
    }
}

// MARK: - Fixtures

/// Records what the app asks of AppKit and makes quiet windows.
@MainActor
final class RecordingShell {
    var policies: [NSApplication.ActivationPolicy] = []
    var menus: [RelayBarMainMenu?] = []
    var activations = 0
    var windowsMade = 0
    var questions = 0
    var answer = true
    var terminations = 0

    func makeShell() -> AppShell {
        AppShell(setDockPresence: { [unowned self] in policies.append($0) },
                 comeForward: { [unowned self] in activations += 1 },
                 installMenu: { [unowned self] in menus.append($0) },
                 makeWindow: { [unowned self] rect, style in
                     windowsMade += 1
                     return QuietWindow(contentRect: rect, styleMask: style, backing: .buffered, defer: false)
                 },
                 frameAutosaveName: nil,
                 confirmQuit: { [unowned self] in questions += 1; return answer },
                 terminate: { [unowned self] in terminations += 1 })
    }
}

@MainActor
final class HostFixture {
    let app: RelayBarComposition
    let shell = RecordingShell()
    private let suite: String
    private let defaults: UserDefaults
    private let directory: URL

    init(profiles: [Tunnel] = [], showsWindows: Bool = true, readerDeadline: Duration = .seconds(10),
         stopDeadline: Duration = .seconds(20), additionalFeatures: [FeatureNode] = [],
         fileService: any RemoteFileServing = IdleFileService(),
         plugins: [Plugin] = RelayBarComposition.plugins) throws {
        QuietWindow.prepareTestProcess()
        let suite = "ReaderHost.\(UUID())", defaults = UserDefaults(suiteName: suite)!
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        self.suite = suite; self.defaults = defaults; self.directory = directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defaults.set(try JSONEncoder().encode(profiles), forKey: "savedTunnels.v2")
        let executable = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/fake-ssh.sh")
        let environment = ["RELAYBAR_FAKE_SSH_LOG": directory.appendingPathComponent("ssh.log").path]
        let readerDefaults = UserDefaults(suiteName: suite + ".reader")!
        app = RelayBarComposition(defaults: defaults, preferencesURL: directory.appendingPathComponent("preferences.json"),
            showsWindows: showsWindows,
            makeCatalog: { RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent")) },
            makeTunnels: { TunnelStore(defaults: defaults, sshExecutableURL: executable, maxRetryAttempts: 2,
                retryDelayProvider: { _ in 1 }, browserOpener: { _ in }, processEnvironment: environment,
                processTerminationGracePeriod: 0.1, persistsRetryLimit: false) },
            makeFileService: { fileService },
            makeUpdates: { _ in UnavailableUpdateService() }, loginService: HostLoginService(),
            shell: shell.makeShell(),
            readerStorage: ReaderStorage(preferencesURL: nil, catalogURL: nil, defaults: readerDefaults,
                                         shutdownDeadline: readerDeadline),
            stopDeadline: stopDeadline, additionalFeatures: additionalFeatures, plugins: plugins)
    }

    func close() async {
        await app.stop()
        defaults.removePersistentDomain(forName: suite)
        UserDefaults.standard.removePersistentDomain(forName: suite + ".reader")
        try? FileManager.default.removeItem(at: directory)
    }
}

/// Holds a reference without keeping its object alive.
private struct Weak {
    weak var object: AnyObject?
    let name: String
    init(_ object: AnyObject) { self.object = object; name = String(describing: type(of: object)) }
}

/// What RelayBar's own features saw when they began to stop, and a cleanup held until the test lets it go.
@MainActor
private final class QuitLog {
    weak var app: RelayBarComposition?
    var readerFeaturesWhenRelayBarStopped: [String]?
    var readerWhenRelayBarStopped: Bool?
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var released = false

    func relayBarStopping() {
        guard readerWhenRelayBarStopped == nil, let app else { return }
        readerFeaturesWhenRelayBarStopped = app.runtime.statuses.map(\.id).filter { $0.hasPrefix("reader") }
        readerWhenRelayBarStopped = app.reader != nil
    }

    func wait() async {
        if released { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func release() {
        released = true
        for waiter in waiters { waiter.resume() }
        waiters = []
    }
}

/// A RelayBar feature whose cleanup does not finish by itself.
private struct HeldCleanup: Feature {
    @Constant var log: QuitLog

    func run(_ context: FeatureContext) async throws {
        let log = log
        try context.effect("held") {
            log.relayBarStopping()
            await log.wait()
        }
    }
}

private struct HostLoginService: LoginItemServicing {
    var status: LoginItemStatus { .notRegistered }
    func register() throws {}
    func unregister() throws {}
    func openLoginItemsSettings() {}
}

/// A feature that does nothing, for a tree a test makes invalid on purpose.
private struct ReaderTestNothing: Feature {
    func run(_ context: FeatureContext) async throws {}
}
