import AppKit
import ReaderKit
import ReaderViews
import PDFKit
import XCTest
@testable import RelayBar

/// The parts of `RelayBar --check-interface` that work without a screen: its arguments, the idle gate's rule, when it
/// refuses, and how its copy is kept apart from the person's data. The rows themselves need the screen and run only in
/// the check.
final class InterfaceCheckTests: XCTestCase {
    func testArgumentsAreReadAndAnythingElseIsRefused() {
        XCTAssertEqual(InterfaceCheck.Options.parse([]), InterfaceCheck.Options())
        XCTAssertEqual(InterfaceCheck.Options.parse(["--now"]), InterfaceCheck.Options(now: true))
        XCTAssertEqual(InterfaceCheck.Options.parse(["--pictures", "out", "--now"]),
                       InterfaceCheck.Options(now: true, pictures: "out"))
        XCTAssertNil(InterfaceCheck.Options.parse(["--pictures"]))
        XCTAssertNil(InterfaceCheck.Options.parse(["--pictures", "--now"]))
        XCTAssertNil(InterfaceCheck.Options.parse(["--later"]))
    }

    /// A run starts after five minutes without keyboard or pointer use, and any fall in the idle count is a person.
    func testTheGateWaitsFiveMinutesAndStopsAtAnyUse() {
        XCTAssertFalse(InterfaceCheck.Gate.mayStart(idle: 0))
        XCTAssertFalse(InterfaceCheck.Gate.mayStart(idle: 299.9))
        XCTAssertTrue(InterfaceCheck.Gate.mayStart(idle: 300))
        XCTAssertFalse(InterfaceCheck.Gate.personReturned(previous: 300, current: 300.25))
        XCTAssertFalse(InterfaceCheck.Gate.personReturned(previous: 300, current: 300))
        XCTAssertTrue(InterfaceCheck.Gate.personReturned(previous: 320, current: 0.01))
        XCTAssertTrue(InterfaceCheck.Gate.personReturned(previous: 320, current: 319.9))
        XCTAssertNotNil(InterfaceCheck.idleSeconds(), "the HID system's idle count is readable without permission")
    }

    func testALockedScreenOrAnAsleepDisplayIsRefused() {
        XCTAssertNil(InterfaceCheck.ScreenState(locked: false, displayAsleep: false).refusal)
        XCTAssertEqual(InterfaceCheck.ScreenState(locked: true, displayAsleep: false).refusal, "the screen is locked")
        XCTAssertEqual(InterfaceCheck.ScreenState(locked: false, displayAsleep: true).refusal, "the display is asleep")
    }

    /// The copy gets its own identifier, so its preferences domain, caches and saved state are its own, and its own
    /// home and temporary folder, so its files and the reader's session folder are too.
    func testTheCopyHasItsOwnIdentifierHomeAndTemporaryFolder() throws {
        let folder = try temporaryFolder()
        let app = folder.appendingPathComponent("RelayBar.app", isDirectory: true)
        try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        let info: [String: Any] = ["CFBundleIdentifier": "com.lx2026.RelayBar", "CFBundleVersion": "41"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))

        XCTAssertEqual(try InterfaceCheck.Copy.renameBundle(app), "com.lx2026.RelayBar.interface-check")
        XCTAssertEqual(try InterfaceCheck.Copy.renameBundle(app), "com.lx2026.RelayBar.interface-check", "never twice")
        let written = try XCTUnwrap(NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")))
        XCTAssertEqual(written["CFBundleVersion"] as? String, "41", "nothing else changes")

        let copy = InterfaceCheck.Copy(folder: folder, app: app, identifier: "com.lx2026.RelayBar.interface-check")
        let environment = copy.environment(["HOME": "/Users/someone", "TMPDIR": "/var/folders/x/T/", "PATH": "/usr/bin"])
        XCTAssertEqual(environment["HOME"], copy.home.path)
        XCTAssertEqual(environment["CFFIXED_USER_HOME"], copy.home.path)
        XCTAssertEqual(environment["TMPDIR"], copy.temporary.path + "/")
        XCTAssertEqual(environment["PATH"], "/usr/bin")
        XCTAssertTrue(copy.home.path.hasPrefix(folder.path) && copy.temporary.path.hasPrefix(folder.path))
    }

    /// The reader clears its session folder when the app starts; it is found through `TMPDIR`, which the copy has
    /// pointed at its own folder.
    func testTheReaderSessionFolderFollowsTheTemporaryFolder() {
        let temporary = ProcessInfo.processInfo.environment["TMPDIR"] ?? NSTemporaryDirectory()
        XCTAssertEqual(RemoteSessionStorage.root.deletingLastPathComponent().standardizedFileURL.path,
                       URL(fileURLWithPath: temporary, isDirectory: true).standardizedFileURL.path)
    }

    func testTheLibraryHoldsEachKindOfFile() throws {
        let library = try temporaryFolder().appendingPathComponent("library")
        try InterfaceCheck.writeLibrary(at: library)
        let names = try FileManager.default.subpathsOfDirectory(atPath: library.path).sorted()
        XCTAssertEqual(names, ["Folder", "Folder/inside.md", "Notes.md", "chart.pdf", "data.json", "picture.png", "plain.txt"])
        let chart = try XCTUnwrap(PDFDocument(url: library.appendingPathComponent(InterfaceCheck.LibraryNames.pdf)))
        XCTAssertEqual(chart.findString(InterfaceCheck.LibraryNames.pdfWord, withOptions: .caseInsensitive).count, 2,
                       "find in the PDF has two matches")
        let notes = try String(contentsOf: library.appendingPathComponent(InterfaceCheck.LibraryNames.document), encoding: .utf8)
        XCTAssertGreaterThanOrEqual(notes.components(separatedBy: InterfaceCheck.LibraryNames.word).count - 1, 2,
                                    "Find Next has a second match to move to")
        XCTAssertNotNil(NSImage(contentsOf: library.appendingPathComponent("picture.png")))
        XCTAssertNoThrow(try JSONSerialization.jsonObject(with: Data(contentsOf: library.appendingPathComponent("data.json"))))
    }

    /// The closed-window rows' judgements (Task 110), on the reader driven off screen through the steps the rows take:
    /// each fails before its step and passes after it. The events themselves need the screen and run only in the check.
    @MainActor
    func testTheClosedWindowRowsJudgeWhatTheReaderKeeps() async throws {
        let library = try temporaryFolder().appendingPathComponent("library")
        try InterfaceCheck.writeLibrary(at: library)
        let fixture = try HostFixture()
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        await fixture.app.openReaderNow()
        let session = try XCTUnwrap(fixture.app.reader)
        let store = session.store
        await store.start(modelContext: session.container.mainContext)
        await store.openRoot(library)
        let listed = await eventually { store.photos.first { $0.name == InterfaceCheck.LibraryNames.document } }
        let document = try XCTUnwrap(listed)
        store.selectFile(document)
        store.inspect(document)

        func closeAndReturn() async throws {
            try XCTUnwrap(fixture.app.readerWindow.window).performClose(nil)
            XCTAssertNil(InterfaceCheckDriver.startPageCoversFolder(store))
            fixture.app.remoteFiles()
            _ = await eventually { fixture.app.readerWindowOpen ? true : nil }
            XCTAssertNotNil(InterfaceCheckDriver.startPageCoversFolder(store), "Remote Files… shows the start page, folder first")
            XCTAssertNil(InterfaceCheckDriver.sourceKept(store), "nothing passes while the start page is on show")
            let first = try XCTUnwrap(store.startLibraries(files: false).first)
            store.openQuickRow(first.row)
            XCTAssertNil(InterfaceCheckDriver.startPageCoversFolder(store))
        }

        XCTAssertNil(InterfaceCheckDriver.dockIconGone(NSApp.activationPolicy(), fixture.app), "open: in the Dock")
        try XCTUnwrap(fixture.app.readerWindow.window).performClose(nil)
        XCTAssertNotNil(InterfaceCheckDriver.dockIconGone(.accessory, fixture.app), "closed: no Dock icon, reader kept")
        XCTAssertNil(InterfaceCheckDriver.dockIconGone(.regular, fixture.app))
        await fixture.app.openReaderNow()

        XCTAssertNil(InterfaceCheckDriver.sourceKept(store))
        store.documentRenderer.setShowsSource(true)
        try await closeAndReturn()
        XCTAssertNotNil(InterfaceCheckDriver.sourceKept(store), "Source still chosen")
        store.documentRenderer.setShowsSource(false)

        let plain = try XCTUnwrap(store.photos.first { $0.name == InterfaceCheck.LibraryNames.trashed })
        let file = library.appendingPathComponent(plain.name)
        store.selectFile(plain)
        store.inspect(plain)
        await store.mutations.deleteSelection()
        XCTAssertNil(InterfaceCheckDriver.trashUndone(store, file: file, undoCount: 0))
        try await closeAndReturn()
        let undo = NSMenuItem()
        undo.representedObject = "undo"
        session.menus.performCommand(undo)
        let back = await eventually { InterfaceCheckDriver.trashUndone(store, file: file, undoCount: 0) }
        XCTAssertNotNil(back, "⌘Z's command undid the Trash made before the window closed")
    }

    /// The Task 109 rows' judgements, on the file window's own tree and store driven off screen: each fails before its
    /// step and passes after it. ⌘↓ goes to the tree's own key handling and ⌘[ to the menu's command, not to the screen.
    @MainActor
    func testTheRemoteFilesWindowRowsJudgeWhatTheFileWindowShows() async throws {
        let library = try temporaryFolder().appendingPathComponent("library")
        try InterfaceCheck.writeLibrary(at: library)
        let fixture = try HostFixture()
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        await fixture.app.openReaderNow()
        let session = try XCTUnwrap(fixture.app.reader)
        let store = session.store
        await store.start(modelContext: session.container.mainContext)
        await store.openRoot(library)
        let listed = await eventually { store.photos.first { $0.name == InterfaceCheck.LibraryNames.document } }
        let document = try XCTUnwrap(listed)
        let window = try XCTUnwrap(fixture.app.readerWindow.window)

        let path = try XCTUnwrap(store.shownFolderPath)
        XCTAssertNil(InterfaceCheckDriver.headerShowsPath(["library", "4 items"], path: path))
        XCTAssertNotNil(InterfaceCheckDriver.headerShowsPath(["library", "Path \(path)"], path: path))
        XCTAssertNil(InterfaceCheckDriver.headerShowsPath(["Path "], path: ""), "no folder, no path")

        let found = await eventually { InterfaceCheckDriver.treeRow(named: document.name, in: window) }
        let cell = try XCTUnwrap(found?.2, "the tree lists the document")
        let bare = NSTableCellView()
        bare.setAccessibilityLabel(document.name)
        XCTAssertNil(InterfaceCheckDriver.treeGivesDetail(bare, detail: LibraryStore.treeDetail(document)))
        XCTAssertNil(InterfaceCheckDriver.rowOffers(bare, delete: store.mutations.deleteTitle))
        XCTAssertNotNil(InterfaceCheckDriver.treeGivesDetail(cell, detail: LibraryStore.treeDetail(document)),
                        "the row reads \(cell.accessibilityLabel() ?? "nothing")")
        XCTAssertEqual(InterfaceCheckDriver.rowOffers(cell, delete: store.mutations.deleteTitle),
                       "Open, Export Exact Copy…, Move to Trash")

        let folder = "Folder"
        let row = try XCTUnwrap(InterfaceCheckDriver.treeRow(named: folder, in: window))
        let (outline, index) = (row.0, row.1)
        let item = try XCTUnwrap(outline.item(atRow: index))
        outline.collapseItem(item)
        outline.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        // The folder counts as shown once its listing is in, as the Back history records it.
        _ = await eventually { store.visiblePhotos.contains { $0.name == "inside.md" } ? true : nil }
        XCTAssertNil(InterfaceCheckDriver.folderOpened(store, folder: folder, expanded: outline.isItemExpanded(item)),
                     "selected, not yet opened")
        let down = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: String(UnicodeScalar(UInt16(NSDownArrowFunctionKey))!),
            charactersIgnoringModifiers: String(UnicodeScalar(UInt16(NSDownArrowFunctionKey))!), isARepeat: false,
            keyCode: 125))
        outline.keyDown(with: down)
        XCTAssertNotNil(InterfaceCheckDriver.folderOpened(store, folder: folder, expanded: outline.isItemExpanded(item)),
                        "⌘↓ expanded and showed the folder")

        XCTAssertNil(InterfaceCheckDriver.wentBack(store, to: ""))
        let back = NSMenuItem()
        back.representedObject = "back"
        session.menus.performCommand(back)
        let returned = await eventually { InterfaceCheckDriver.wentBack(store, to: "") }
        XCTAssertNotNil(returned, "⌘[ went back to the folder's top")

        let destination = library.deletingLastPathComponent().appendingPathComponent("exported-\(document.name)")
        XCTAssertNil(InterfaceCheckDriver.revealOffered(store, file: destination))
        await store.transfers.export(document, to: ExportDestination(chosen: destination))
        XCTAssertNotNil(InterfaceCheckDriver.revealOffered(store, file: destination), "the notice offers Reveal in Finder")
        XCTAssertNil(InterfaceCheckDriver.revealOffered(store, file: library), "only for the copy made")

        XCTAssertNil(InterfaceCheckDriver.pluginsMinimisable(nil))
        let plain = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        XCTAssertNil(InterfaceCheckDriver.pluginsMinimisable(plain))
        fixture.app.showPlugins()
        XCTAssertNotNil(InterfaceCheckDriver.pluginsMinimisable(fixture.app.pluginsWindow?.window))
        fixture.app.pluginsWindow?.window.close()

        XCTAssertNil(InterfaceCheckDriver.remoteFilesHint([]))
        XCTAssertNil(InterfaceCheckDriver.remoteFilesHint(["Open Folder…"]))
        XCTAssertNotNil(InterfaceCheckDriver.remoteFilesHint([RelayBarPopoverLayout.remoteFilesHelp]))
    }

    @MainActor
    private func eventually<T>(_ value: () -> T?) async -> T? {
        for _ in 0..<3_000 {  // 30 seconds or more, which only catch a hang
            if let found = value() { return found }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return value()
    }

    /// Removing the copy's preferences removes only a domain that ends in the check's suffix, and leaves no file.
    /// The domains are written and read by the `defaults` tool, another process, as the copy is.
    func testOnlyTheCopysPreferencesAreRemoved() throws {
        let copy = "com.lx2026.RelayBar.tests-\(UUID().uuidString)\(InterfaceCheck.identifierSuffix)"
        let other = "com.lx2026.RelayBar.tests-\(UUID().uuidString)"
        let preferences = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences")
        addTeardownBlock {
            // Removing the file drops the domain; `defaults delete` would leave an empty file behind.
            try? FileManager.default.removeItem(at: preferences.appendingPathComponent("\(other).plist"))
        }
        for domain in [copy, other] { try Self.defaults("write", domain, "kept", "value") }
        InterfaceCheck.Copy.removeDefaults(copy)
        InterfaceCheck.Copy.removeDefaults(other)
        XCTAssertNil(try Self.defaults("read", copy, "kept"))
        XCTAssertEqual(try Self.defaults("read", other, "kept"), "value")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: preferences.appendingPathComponent("\(copy).plist").path),
                       "no emptied file comes back")
    }

    /// Runs the `defaults` tool; its output, or nil when it failed.
    @discardableResult
    private static func defaults(_ arguments: String...) throws -> String? {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A press matches an item by its key and its modifiers, whatever else AppKit keeps in the mask.
    @MainActor
    func testAPressMatchesTheItemWithItsKeyAndModifiers() {
        let item = NSMenuItem(title: "Search Library…", action: nil, keyEquivalent: "f")
        item.keyEquivalentModifierMask = [.command, .shift, .numericPad]
        XCTAssertFalse(InterfaceCheckDriver.matches(item, .init("⌘F", "f", 3)))
        item.keyEquivalentModifierMask = [.command, .shift]
        XCTAssertTrue(InterfaceCheckDriver.matches(item, .init("⇧⌘F", "f", 3, [.command, .shift])))
        XCTAssertFalse(InterfaceCheckDriver.matches(item, .init("⌃⌘F", "f", 3, [.command, .control])))
    }

    /// A copy that crashes or ends before its last stage fails the run, and the line names the stages that did not
    /// run; a whole run passes on its own status.
    func testACopyThatEndsEarlyFailsTheRunAndNamesTheStagesThatDidNotRun() {
        func row(_ stage: String) -> String { "\(stage.padding(toLength: 9, withPad: " ", startingAt: 0)) a row   passed  seen" }
        let upToSettings = ["started: idle 302 s"] + ["opened", "folder", "popover", "settings"].map(row)
        let crashed = InterfaceCheck.judge(output: upToSettings.joined(separator: "\n"), crashed: true, status: 5)
        XCTAssertEqual(crashed.exit, .failed)
        XCTAssertEqual(crashed.lines, ["failed: the copy crashed (signal 5) after the stage settings; these stages did "
                                       + "not run: returned, files, closed, source, trash, export"])
        let ended = InterfaceCheck.judge(output: upToSettings.joined(separator: "\n"), crashed: false, status: 0)
        XCTAssertEqual(ended.exit, .failed, "an exit without the summary is not a whole run")
        XCTAssertTrue(ended.lines.first?.contains("without its summary") == true)
        let whole = (InterfaceCheck.stages.map(row) + ["passed: 140 rows"]).joined(separator: "\n")
        XCTAssertEqual(InterfaceCheck.judge(output: whole, crashed: false, status: 0).exit, .passed)
        XCTAssertEqual(InterfaceCheck.judge(output: whole, crashed: false, status: 1).exit, .failed)
        let short = (InterfaceCheck.stages.filter { $0 != "trash" }.map(row) + ["failed: 1 of 120 rows"])
        let skipped = InterfaceCheck.judge(output: short.joined(separator: "\n"), crashed: false, status: 1)
        XCTAssertEqual(skipped.lines, ["failed: these stages did not run: trash"])
    }

    /// A key row presses once its item can be enabled, and reports the item's state as it was at the press, not as it
    /// is seconds later.
    @MainActor
    func testAKeyRowWaitsForItsItemAndReportsItsStateAtThePress() async {
        let target = Validated()
        let menu = NSMenu(title: "File")
        let item = NSMenuItem(title: "Open Folder…", action: #selector(Validated.act(_:)), keyEquivalent: "o")
        item.target = target
        menu.addItem(item)
        XCTAssertFalse(InterfaceCheckDriver.enabledNow(item), "still starting")
        let notYet = await InterfaceCheckDriver.readyToPress(item, within: 0.2)
        XCTAssertFalse(notYet, "the row says the item was disabled when the key went")
        Task { @MainActor in try? await Task.sleep(for: .milliseconds(150)); target.enabled = true }
        target.enabled = false
        let ready = await InterfaceCheckDriver.readyToPress(item, within: 3)
        XCTAssertTrue(ready, "the row waits until the item can be enabled, then presses")
    }

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("interface-check-tests-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }
}

@MainActor
private final class Validated: NSObject, NSMenuItemValidation {
    var enabled = false
    @objc func act(_ sender: Any?) {}
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool { enabled }
}
