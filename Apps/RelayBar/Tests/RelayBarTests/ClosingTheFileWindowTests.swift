import AppKit
import CompositionFixtures
import ReaderViews
@testable import ReaderKit
import XCTest
@testable import RelayBar

/// Closing the file window hides it and the reader goes on until RelayBar quits (Task 110). Every window here is a
/// quiet one, off screen, and every AppKit request goes through the recording shell.
@MainActor
final class ClosingTheFileWindowTests: XCTestCase {
    private struct Kept: Equatable {
        var rootID: UUID?
        var folder: String
        var selection: String?
        var selecting: Bool
        var checked: Set<String>
        var viewMode: ReaderViewMode
        var showsSource: Bool
        var find: String
        var findOpen: Bool
        var search: String
        var undo: Int
    }

    private func kept(_ store: LibraryStore) -> Kept {
        Kept(rootID: store.activeRootID, folder: store.selectedFolderPath, selection: store.selectionID,
             selecting: store.isSelecting, checked: store.batchSelection.ids, viewMode: store.viewMode,
             showsSource: store.documentRenderer.showsSource, find: store.documentRenderer.find.query,
             findOpen: store.documentRenderer.find.isOpen, search: store.searchState.search.query, undo: store.mutations.undoCount)
    }

    private func library() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderClosing-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        for name in ["alpha", "beta", "gamma", "delta"] {
            try Data("# \(name.capitalized)\n\nA note about relay \(name).\n".utf8).write(to: folder.appendingPathComponent("\(name).md"))
        }
        return folder
    }

    /// A menu bar item for the reader's file action `id`, as `ReaderMenus` draws it.
    private func command(_ id: String) -> NSMenuItem {
        let item = NSMenuItem()
        item.representedObject = id
        return item
    }

    /// Everything Work 2 lists is kept while the window is closed; Remote Files… brings it back on the start page with
    /// that folder first, the start page acts on nothing behind it, and opening the folder returns to it as it was
    /// left, where ⌘Z undoes the Trash made before the window closed.
    func testClosingKeepsTheReaderAndRemoteFilesReturnsToTheFolderAsItWasLeft() async throws {
        let folder = try library()
        let fixture = try HostFixture()
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        await fixture.app.openReaderNow()
        let session = try XCTUnwrap(fixture.app.reader)
        let store = session.store
        await store.start(modelContext: session.container.mainContext)
        await store.openRoot(folder)
        let listed = await waitUntil(seconds: 5) { store.photos.count == 4 }
        XCTAssertTrue(listed)

        // A Trash, then a document in Source with find, Select mode with two files, and a library search.
        let trashed = try XCTUnwrap(store.photos.first { $0.name == "delta.md" })
        store.selectFile(trashed)
        store.inspect(trashed)
        await store.mutations.deleteSelection()
        XCTAssertEqual(store.mutations.undoCount, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("delta.md").path))
        store.dismissNotice()
        let beta = try XCTUnwrap(store.photos.first { $0.name == "beta.md" })
        store.selectFile(beta)
        store.inspect(beta)
        store.documentRenderer.setShowsSource(true)
        store.documentRenderer.find.open()
        store.documentRenderer.find.setQuery("relay")
        store.setViewMode(.contactSheet)
        store.toggleSelectMode()
        let checked = Set(store.photos.filter { $0.name != "beta.md" }.prefix(2).map(\.id))
        store.updateGridSelection(checked, currentID: checked.first)
        store.searchState.setSearchQuery("note")
        let before = kept(store)
        XCTAssertNotNil(before.rootID)
        XCTAssertTrue(before.selecting && before.checked == checked && before.showsSource && before.findOpen)
        XCTAssertEqual(before.search, "note")

        let window = try XCTUnwrap(fixture.app.readerWindow.window)
        window.performClose(nil)
        XCTAssertNil(fixture.app.readerWindow.window, "the window went")
        XCTAssertEqual(fixture.shell.policies.last, .accessory, "RelayBar left the Dock")
        XCTAssertNil(fixture.shell.menus.last ?? nil)
        XCTAssertTrue(fixture.app.reader === session, "the reader goes on")
        XCTAssertNotNil(fixture.app.runtime.status(RelayBarComposition.readerID))
        XCTAssertFalse(store.isWindowShown)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(kept(store), before, "nothing is lost while the window is closed")

        // Remote Files…: the start page, the folder kept behind it and first in its list.
        fixture.app.remoteFiles()
        let back = await waitUntil(seconds: 5) { fixture.app.readerWindowOpen && fixture.app.readerWindow.window != nil }
        XCTAssertTrue(back)
        XCTAssertEqual(fixture.shell.windowsMade, 2, "a new window draws what the reader kept")
        XCTAssertEqual(fixture.shell.policies.last, .regular)
        XCTAssertTrue(store.showsStartPage && store.startPageCoversLibrary)
        XCTAssertTrue(store.isWindowShown)
        XCTAssertEqual(kept(store), before, "the folder is kept behind the start page")
        let first = try XCTUnwrap(store.startLibraries().first)
        XCTAssertEqual(first.library, .local(try XCTUnwrap(before.rootID)), "the folder on show is first in the list")
        // The start page acts on nothing behind it: its commands are the start page's.
        for blocked in ["find", "search-library", "delete", "undo", "export", "refresh", "contact-sheet"] {
            XCTAssertFalse(session.menus.validateMenuItem(command(blocked)), "\(blocked) is off on the start page")
        }
        XCTAssertTrue(session.menus.validateMenuItem(command("open-quickly")))
        XCTAssertTrue(session.menus.validateMenuItem(command("open-folder")))
        store.presentOpenChooser()
        XCTAssertFalse(store.showsOpenChooser, "Open Quickly… focuses the start page's field, not a palette")

        // Opening the folder from the list returns to it as it was left.
        XCTAssertNil(store.openQuickRow(first.row), "nothing is opened again")
        XCTAssertFalse(store.startPageCoversLibrary)
        XCTAssertFalse(store.showsStartPage)
        XCTAssertEqual(kept(store), before)

        // ⌘Z: Edit ▸ Undo restores the Trash made before the window closed.
        store.searchState.setSearchQuery("")
        let undo = command("undo")
        XCTAssertTrue(session.menus.validateMenuItem(undo))
        XCTAssertEqual(undo.title, store.mutations.undoTitle)
        session.menus.performCommand(undo)
        let restored = await waitUntil(seconds: 5) { store.mutations.undoCount == 0 && store.photos.contains { $0.name == "delta.md" } }
        XCTAssertTrue(restored)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("delta.md").path))
        XCTAssertTrue(fixture.app.reader === session)
        XCTAssertTrue(store.documentRenderer.showsSource, "Source is still chosen")
    }

    /// Another folder chosen on the start page replaces the kept one, as opening a folder always has.
    func testAnotherFolderFromTheStartPageReplacesTheKeptOne() async throws {
        let first = try library(), second = try library()
        let fixture = try HostFixture(showsWindows: false)
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        await fixture.app.openReaderNow()
        let session = try XCTUnwrap(fixture.app.reader)
        let store = session.store
        await store.start(modelContext: session.container.mainContext)
        await store.openRoot(second)
        await store.openRoot(first)
        let firstID = try XCTUnwrap(store.activeRootID)
        fixture.app.readerWindowClosed()
        await fixture.app.showStartPage()
        XCTAssertTrue(store.startPageCoversLibrary)
        let rows = store.startLibraries()
        XCTAssertEqual(rows.first?.library, .local(firstID))
        let other = try XCTUnwrap(rows.first { $0.library != .local(firstID) })
        await store.openQuickRow(other.row)?.value
        XCTAssertFalse(store.startPageCoversLibrary)
        XCTAssertNotEqual(store.activeRootID, firstID)
        XCTAssertNotNil(store.activeRootID)

        // Remote Files… with the window open closes the folder on show, as it did before.
        await fixture.app.showStartPage()
        XCTAssertNil(store.activeRootID)
        XCTAssertFalse(store.startPageCoversLibrary)
    }

    /// While a comment is being written the window comes back as it was, with the comment's text.
    func testACommentBeingWrittenComesBackAsItWas() async throws {
        let folder = try library()
        let fixture = try HostFixture(showsWindows: false)
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        await fixture.app.openReaderNow()
        let session = try XCTUnwrap(fixture.app.reader)
        let store = session.store
        await store.start(modelContext: session.container.mainContext)
        await store.openRoot(folder)
        guard let comments = store.previews.pageTools.first(DocumentComments.self) else {
            throw XCTSkip("the Comments plugin is not mounted")
        }
        let draft = DocumentComments.Draft(quote: .init(exact: "relay"), place: .init(), position: nil,
                                           geometry: .init(rect: .zero), text: "not saved yet")
        comments.draft = draft
        fixture.app.readerWindowClosed()
        await fixture.app.showStartPage()
        XCTAssertTrue(fixture.app.readerWindowOpen)
        XCTAssertFalse(store.showsStartPage, "the folder stays on show")
        XCTAssertEqual(comments.draft, draft, "the unsaved text is kept")
        comments.draft = nil
    }

    /// An export running when the window closes finishes while it is closed; its notice waits for the folder to be
    /// on show again and only then starts its time.
    func testAnExportFinishesWhileClosedAndItsNoticeWaits() async throws {
        let folder = try library()
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderClosingExport-\(UUID()).md")
        addTeardownBlock { try? FileManager.default.removeItem(at: destination) }
        let fixture = try HostFixture(showsWindows: false)
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        await fixture.app.openReaderNow()
        let session = try XCTUnwrap(fixture.app.reader)
        let store = session.store
        await store.start(modelContext: session.container.mainContext)
        await store.openRoot(folder)
        store.noticeDuration = .milliseconds(300)
        let photo = try XCTUnwrap(store.photos.first { $0.name == "alpha.md" })
        // The window closes the moment the export starts, while it runs.
        var closedWhileExporting = false
        let watch = store.fileWork.$isExporting.dropFirst().first { $0 }.sink { _ in
            fixture.app.readerWindowClosed()
            closedWhileExporting = true
        }
        await store.transfers.export(photo, to: ExportDestination(chosen: destination))
        watch.cancel()
        XCTAssertTrue(closedWhileExporting, "the export was running when the window closed")
        XCTAssertFalse(fixture.app.readerWindowOpen)
        XCTAssertEqual(try Data(contentsOf: destination), try Data(contentsOf: photo.url), "it finished while closed")
        XCTAssertEqual(store.notice?.message, "Exported exact copy to \(destination.lastPathComponent)")
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertNotNil(store.notice, "the notice waits while the window is closed")

        await fixture.app.showStartPage()
        XCTAssertTrue(store.startPageCoversLibrary)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertNotNil(store.notice, "it waits while the start page covers the folder")
        let row = try XCTUnwrap(store.startLibraries().first)
        store.openQuickRow(row.row)
        XCTAssertNotNil(store.notice, "it is there when the folder is on show again")
        let gone = await waitUntil(seconds: 5) { store.notice == nil }
        XCTAssertTrue(gone, "then it goes after its time")
    }

    /// A remote Delete waiting with Undo when the window closes reaches the host while it is closed.
    func testAPendingRemoteDeleteReachesTheHostWhileClosed() async throws {
        let host = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderClosingHost-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: host) }
        let service = ScriptedReaderService(folder: host)
        let fixture = try HostFixture(showsWindows: false, fileService: service)
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        let server = try fixture.app.environment.catalog.add(name: "Fixture", sshHost: "fixture.invalid")
        await fixture.app.openReaderNow()
        let session = try XCTUnwrap(fixture.app.reader)
        let store = session.store
        await store.start(modelContext: session.container.mainContext)
        await fixture.app.runtime.settled()
        let broker = try XCTUnwrap(fixture.app.readerHost)
        await store.openRemote(broker.source(server), path: "/work")
        let listed = await waitUntil(seconds: 5) { store.photos.contains { $0.name == "notes.md" } }
        XCTAssertTrue(listed)
        store.mutations.remoteDeletionDelay = .milliseconds(300)
        store.selectFile(try XCTUnwrap(store.photos.first { $0.name == "notes.md" }))
        store.mutations.deleteSelected()
        XCTAssertEqual(store.mutations.pendingDeletionItems.map(\.name), ["notes.md"])
        fixture.app.readerWindowClosed()
        var sent = false
        for _ in 0..<300 where !sent {
            sent = await service.actions.contains("deleteBatch")
            if !sent { try await Task.sleep(for: .milliseconds(10)) }
        }
        XCTAssertTrue(sent, "the delete reached the host with the window closed")
        XCTAssertTrue(fixture.app.reader === session)
    }

    /// Quitting with the window closed ends the reader by the same shutdown as with it open.
    func testQuittingWithTheWindowClosedShutsTheReaderDown() async throws {
        let fixture = try HostFixture()
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        await fixture.app.openReaderNow()
        let session = try XCTUnwrap(fixture.app.reader)
        await session.store.start(modelContext: session.container.mainContext)
        try XCTUnwrap(fixture.app.readerWindow.window).performClose(nil)
        XCTAssertTrue(fixture.app.reader === session)
        var replies: [Bool] = []
        let delegate = RelayBarAppDelegate(composition: fixture.app) { _, reply in replies.append(reply) }
        XCTAssertEqual(delegate.applicationShouldTerminate(NSApplication.shared), .terminateLater)
        let replied = await waitUntil(seconds: 15) { replies == [true] }
        XCTAssertTrue(replied)
        XCTAssertNil(fixture.app.reader, "the reader shut down")
        XCTAssertTrue(session.store.isClosing, "by its own shutdown")
        XCTAssertNil(fixture.app.runtime.status(RelayBarComposition.readerID))
        XCTAssertEqual(fixture.shell.policies, [.regular, .accessory], "nothing more is asked of the Dock")
    }

    /// Fifty closings and returns keep one reader and leave no window behind.
    func testFiftyClosingsAndReturnsKeepOneReaderAndReleaseEachWindow() async throws {
        let fixture = try HostFixture()
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        await fixture.app.openReaderNow()
        let session = try XCTUnwrap(fixture.app.reader)
        await session.store.start(modelContext: session.container.mainContext)
        var windows: [WeakWindow] = []
        for round in 0..<50 {
            let window = try XCTUnwrap(fixture.app.readerWindow.window, "round \(round)")
            windows.append(WeakWindow(window: window))
            window.performClose(nil)
            XCTAssertFalse(fixture.app.readerWindowOpen)
            await fixture.app.showStartPage()
            XCTAssertTrue(fixture.app.reader === session, "round \(round)")
        }
        XCTAssertEqual(fixture.shell.windowsMade, 51)
        XCTAssertEqual(fixture.shell.policies, [.regular] + Array(repeating: [.accessory, .regular], count: 50).flatMap { $0 })
        let released = await waitUntil(seconds: 10) { windows.allSatisfy { $0.window == nil } }
        XCTAssertTrue(released, "\(windows.filter { $0.window != nil }.count) closed windows are still held")
    }
}

private struct WeakWindow {
    weak var window: NSWindow?
}
