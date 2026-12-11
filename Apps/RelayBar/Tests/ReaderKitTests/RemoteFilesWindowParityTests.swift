import AppKit
import RemoteHostContracts
import Foundation
import os
import SwiftUI
import SwiftData
import XCTest
@testable import ReaderKit
@testable import ReaderViews

/// What the Remote Files window did that the file window does again (Task 109): a folder that fails offers Remove
/// from Recents and a dismiss beside Retry, a silent host gives up on a listing after 75 seconds, and a link the
/// reader will not open says so.
@MainActor
final class RemoteFilesWindowParityTests: XCTestCase {
  private let source = HostSource(id: String(repeating: "d", count: 64), name: "Parity host")

  private func catalog() throws -> ModelContainer {
    try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
  }

  func testAFolderThatFailsOffersRemoveFromRecentsAndDismiss() async throws {
    let shown = HostLocation(id: "shown", source: source, path: "/shown")
    let gone = HostLocation(id: "gone", source: source, path: "/gone")
    let recents = Recents([shown, gone])
    let source = source
    let hosts = FixtureRemoteHosts(removingRecent: { await recents.remove($0) })
    let store = makeRemoteStore(
      defaults: UserDefaults(suiteName: "Parity.\(UUID())")!,
      remoteCatalogLoader: { .fixture([source], locations: await recents.locations) },
      remoteFolderLoader: { _, path in
        if path == "/gone" { throw HostError("No such folder") }
        return FolderOpeningTests.remoteListing(path, files: ["a.md"])
      }, hosts: hosts)
    let container = try catalog()
    addTeardownBlock { await store.shutdown() }
    await store.start(modelContext: container.mainContext)
    await store.refreshRemoteLocations()
    XCTAssertEqual(store.remoteLocations.map(\.id), [UUID.named("shown"), UUID.named("gone")])

    await store.openRemote(source, path: "/shown")
    XCTAssertNil(store.remoteError)
    XCTAssertNil(store.failedRecentLocation, "A folder that opened offers nothing to remove")
    await store.openRemote(source, path: "/gone")
    XCTAssertNotNil(store.remoteError)
    XCTAssertEqual(store.failedRecentLocation?.id, UUID.named("gone"))

    // Dismiss goes back to the folder shown before.
    store.dismissFolderError()
    try await waitUntil { store.remotePath == "/shown" && store.remoteError == nil && !store.isReadingFolder }
    XCTAssertEqual(store.visiblePhotos.map(\.name), ["a.md"])

    // Remove from Recents takes it out of RelayBar's history and goes back too.
    await store.openRemote(source, path: "/gone")
    XCTAssertEqual(store.failedRecentLocation?.id, UUID.named("gone"))
    await store.removeFailedFromRecents()
    let removed = await recents.removed
    XCTAssertEqual(removed, [UUID.named("gone")])
    XCTAssertEqual(store.remoteLocations.map(\.id), [UUID.named("shown")])
    try await waitUntil { store.remotePath == "/shown" && store.remoteError == nil }
  }

  func testDismissOnTheFirstFolderThatFailsGoesToTheStartPage() async throws {
    let store = makeRemoteStore(defaults: UserDefaults(suiteName: "Parity.\(UUID())")!,
                                remoteFolderLoader: { _, _ in throw HostError("No such folder") })
    let container = try catalog()
    addTeardownBlock { await store.shutdown() }
    await store.start(modelContext: container.mainContext)
    await store.openRemote(source, path: "/gone")
    XCTAssertNotNil(store.remoteError)
    XCTAssertNil(store.failedRecentLocation, "A path that is not in the history offers no Remove from Recents")
    store.dismissFolderError()
    XCTAssertTrue(store.showsStartPage)
    XCTAssertNil(store.remoteSource)
  }

  func testAnUnavailableFolderOfThisMacCanBeRemovedFromRecents() async throws {
    let container = try catalog()
    let id = UUID()
    container.mainContext.insert(LibraryRootRecord(id: id, displayName: "Offline archive", bookmarkData: Data()))
    let store = LibraryStore(defaults: UserDefaults(suiteName: "Parity.\(UUID())")!)
    addTeardownBlock { await store.shutdown() }
    await store.start(modelContext: container.mainContext)
    await store.openRecent(id)
    XCTAssertTrue(store.rootUnavailable)
    XCTAssertTrue(store.recentFolders.contains { $0.id == id })
    store.removeUnavailableFromRecents()
    XCTAssertFalse(store.recentFolders.contains { $0.id == id })
    XCTAssertNil(store.activeRootID)
    XCTAssertTrue(store.showsStartPage)
  }

  func testAListingGivesUpAfterSeventyFiveSecondsWhileOtherJobsWaitLonger() async throws {
    XCTAssertEqual(RelayRemoteClient.defaultListingDeadline, .seconds(75))
    XCTAssertGreaterThan(RelayRemoteClient.defaultDeadline, RelayRemoteClient.defaultListingDeadline)
    // A listing has its own, shorter limit; a host that never answers is given up on at that limit.
    let host = HostDoubleSet(browsing: BrowsingDouble(list: { _, _, _, _ in
      try await Task.sleep(for: .seconds(60)); return HostListing(id: UUID(), entries: [])
    }))
    let clock = ManualClock()
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: host, deadline: .seconds(30),
                                   listingDeadline: .milliseconds(150), clock: clock)
    addTeardownBlock { await client.shutdown() }
    let listing = Task { try await client.list(source: source, path: "/silent") }
    // Time moves only here: the listing's limit passes, the client's own 30 seconds do not.
    await clock.waitUntilSleeping(1)
    clock.advance(by: .milliseconds(150))
    do {
      _ = try await listing.value
      XCTFail("A silent host's listing should time out")
    } catch {
      XCTAssertEqual(error.localizedDescription, "Remote request timed out. Retry when the host is available.")
    }
  }

  func testARefusedLinkSaysWhyInTheRemoteFilesWindowsWords() throws {
    func link(_ scheme: String, _ value: String) -> URL {
      let encoded = Data(value.utf8).base64EncodedString()
        .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
      return URL(string: "\(scheme)://open/token/\(encoded)")!
    }
    XCTAssertEqual(DocumentRenderer.refusedLinkNotice(link("relaybar-wiki", "Other Note")), "Wiki Link Not Opened: “Other Note”")
    XCTAssertEqual(DocumentRenderer.refusedLinkNotice(link("relaybar-tag", "project")), "Tag Not Opened: “#project”")
    XCTAssertEqual(DocumentRenderer.refusedLinkNotice(link("relaybar-footnote", "1")),
                   "Footnote 1: The footnote is listed at the end of this document.")
    XCTAssertEqual(DocumentRenderer.refusedLinkNotice(URL(string: "ftp://example.invalid/file")!),
                   "Link Not Opened: RelayBar only opens absolute HTTP, HTTPS, and email links.")
  }

  func testALinkToAFileThatIsNotThereShowsANotice() async throws {
    let store = makeRemoteStore(defaults: UserDefaults(suiteName: "Parity.\(UUID())")!,
                                remoteFolderLoader: { _, path in FolderOpeningTests.remoteListing(path, files: ["a.md"]) })
    let container = try catalog()
    addTeardownBlock { await store.shutdown() }
    await store.start(modelContext: container.mainContext)
    await store.openRemote(source, path: "/notes")
    store.openDocumentLink("missing.md")
    try await waitUntil { store.notice != nil }
    XCTAssertEqual(store.notice?.message, "Link Not Opened: “missing.md”")
    XCTAssertNil(store.errorMessage)
  }
}

extension RemoteFilesWindowParityTests {
  /// A host with `/notes` (a.md, b.md and the folder sub), `/shown` and `/notes/sub`; anything else is no folder. Each
  /// listing asked for is counted.
  private func addPathStore() async throws -> (LibraryStore, Listings) {
    let listings = Listings()
    let store = makeRemoteStore(defaults: UserDefaults(suiteName: "Parity.\(UUID())")!, remoteFolderLoader: { _, path in
      await listings.asked(path)
      switch path {
      case "/notes": return FolderOpeningTests.remoteListing(path, files: ["a.md", "b.md"])
      case "/shown", "/notes/sub": return FolderOpeningTests.remoteListing(path, files: ["c.md"])
      default: throw HostError("No such folder")
      }
    })
    let container = try catalog()
    addTeardownBlock { await store.shutdown(); _ = container }
    await store.start(modelContext: container.mainContext)
    return (store, listings)
  }

  /// Item 1: a path naming a file opens its folder with the file on show; the folder is listed once.
  func testAddPathToAFileOpensItsFolderWithTheFileOnShow() async throws {
    let (store, listings) = try await addPathStore()
    let failure = await store.addPath(source, path: "/notes/b.md")
    XCTAssertNil(failure)
    try await waitUntil { store.selectedPhoto?.name == "b.md" }
    XCTAssertEqual(store.remoteFolders?.rootPath, "/notes")
    XCTAssertFalse(store.folderIsSelected)
    let asked = await listings.paths
    XCTAssertEqual(asked, ["/notes/b.md", "/notes"], "The folder the sheet listed is the one the library shows")
  }

  /// Item 2: a folder opens once it answers, listed once; a path that fails leaves what was on show alone and gives the
  /// sheet the reason.
  func testAddPathKeepsWhatIsOnShowUntilThePathOpensAndReturnsTheReason() async throws {
    let (store, listings) = try await addPathStore()
    let none = await store.addPath(source, path: "/missing")
    XCTAssertEqual(none, "No such folder")
    XCTAssertNil(store.activeRootID, "Nothing opened behind the sheet")
    XCTAssertNil(store.remoteError)
    let openedShown = await store.addPath(source, path: "/shown"); XCTAssertNil(openedShown)
    XCTAssertEqual(store.remotePath, "/shown")
    XCTAssertEqual(store.visiblePhotos.map(\.name), ["c.md"])
    await listings.reset()
    let failure = await store.addPath(source, path: "/elsewhere/gone")
    XCTAssertEqual(failure, "No such folder")
    XCTAssertEqual(store.remotePath, "/shown", "The folder on show stays")
    XCTAssertEqual(store.visiblePhotos.map(\.name), ["c.md"])
    XCTAssertNil(store.remoteError)
    XCTAssertFalse(store.isReadingFolder)
    let asked = await listings.paths
    XCTAssertEqual(asked, ["/elsewhere/gone", "/elsewhere"], "The folder on show is not listed again")
  }

  /// Item 3: Add Path… opens over a folder on show from File and the folder's menu, and the folder stays behind it.
  func testAddPathOpensOverAFolderOnShowFromTheFileMenu() async throws {
    let (store, _) = try await addPathStore()
    let menus = ReaderMenus(store: store)
    let file = try XCTUnwrap(menus.menus().first { $0.title == "File" }?.submenu)
    let add = try XCTUnwrap(file.items.first { $0.title == "Add Path…" })
    XCTAssertTrue(menus.validateMenuItem(add), "From the start page")
    let openedShown = await store.addPath(source, path: "/shown"); XCTAssertNil(openedShown)
    let root = store.activeRootID
    XCTAssertTrue(menus.validateMenuItem(add), "Over a folder on show")
    XCTAssertFalse(add.isHidden)
    menus.performCommand(add)
    XCTAssertNotNil(store.addPathRequest)
    XCTAssertFalse(menus.validateMenuItem(add), "Once is enough")
    XCTAssertEqual(store.activeRootID, root)
    XCTAssertEqual(store.remotePath, "/shown")
    XCTAssertFalse(store.showsStartPage)
    store.addPathRequest = nil
    store.presentAddPath(host: source)
    XCTAssertEqual(store.addPathRequest?.host, source)
  }

  /// Item 4: Back and ⌘[ step back through the folders opened in this window, then to the start page; Back while a
  /// folder is being read cancels it.
  func testBackStepsThroughTheFoldersOpenedThenToTheStartPage() async throws {
    let (store, _) = try await addPathStore()
    let menus = ReaderMenus(store: store)
    let view = try XCTUnwrap(menus.menus().first { $0.title == "View" }?.submenu)
    let back = try XCTUnwrap(view.items.first { $0.title == "Back" })
    XCTAssertEqual(back.keyEquivalent, "[")
    XCTAssertEqual(back.keyEquivalentModifierMask.intersection([.command, .shift, .option, .control]), .command)
    XCTAssertFalse(menus.validateMenuItem(back), "Nothing to go back from on the start page")
    let openedNotes = await store.addPath(source, path: "/notes"); XCTAssertNil(openedNotes)
    store.selectFolder("/notes/sub")
    try await waitUntil { store.remotePath == "/notes/sub" && !store.isReadingFolder }
    XCTAssertTrue(menus.validateMenuItem(back))
    XCTAssertEqual(store.backHelp, "Go back")
    menus.performCommand(back)
    try await waitUntil { store.remotePath == "/notes" && !store.isReadingFolder }
    store.goBack()
    XCTAssertTrue(store.showsStartPage, "From the first folder Back goes to the start page")
  }

  func testBackWhileAFolderIsBeingReadCancelsIt() async throws {
    let gate = KeyedGate(failure: "The listing did not start", timeout: CancellationError())
    let store = makeRemoteStore(defaults: UserDefaults(suiteName: "Parity.\(UUID())")!, remoteFolderLoader: { _, path in
      if path == "/held" { await gate.wait(path) }
      return FolderOpeningTests.remoteListing(path, files: ["c.md"])
    })
    let container = try catalog()
    addTeardownBlock { await gate.releaseAll(); await store.shutdown(); _ = container }
    await store.start(modelContext: container.mainContext)
    await store.openRemote(source, path: "/shown")
    let held = Task { await store.openRemote(source, path: "/held", browseFolder: true) }
    try await gate.waitFor("/held")
    XCTAssertTrue(store.isReadingFolder)
    XCTAssertEqual(store.backHelp, "Cancel opening this folder")
    store.goBack()
    try await waitUntil { store.remotePath == "/shown" && !store.isReadingFolder }
    await gate.releaseAll()
    await held.value
    XCTAssertEqual(store.remotePath, "/shown")
  }
}

extension RemoteFilesWindowParityTests {
  /// A host folder `/photos` with a document, a file the reader cannot show and the folder `sub`; deletes and
  /// downloads are recorded.
  private func rowStore(_ host: RowHost) async throws -> LibraryStore { try await rowStoreAndCatalog(host).0 }
  private func rowStoreAndCatalog(_ host: RowHost) async throws -> (LibraryStore, ModelContainer) {
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: HostDoubleSet(browsing: BrowsingDouble(list: { _, path, _, _ in await host.list(path) })))
    let actions = FixtureRemoteActions(deletion: { photos, _ in await host.deleted(photos.map(\.name)); return [] })
    let transfers = FixtureRemoteTransfers(downloading: { _, path, directory, destination, _ in
      await host.downloaded(path + (directory ? "/" : ""))
      if directory { try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true) }
      else { try Data("copy".utf8).write(to: destination) }
    })
    let store = makeRemoteStore(defaults: UserDefaults(suiteName: "Parity.\(UUID())")!,
                                remoteFolderLoader: { try await client.list(source: $0, path: $1) },
                                actions: actions, transfers: transfers)
    let container = try catalog()
    addTeardownBlock { await store.shutdown(); await client.shutdown(); _ = container }
    await store.start(modelContext: container.mainContext)
    await store.openRemote(host.source, path: "/photos")
    store.mutations.deletionClock = { _ in try await Task.sleep(for: .seconds(60)) }
    return (store, container)
  }
  private func node(_ store: LibraryStore, _ name: String) throws -> FileTree.Coordinator.Node {
    let file = try XCTUnwrap(store.visiblePhotos.first { $0.name == name })
    let node = FileTree.Coordinator.Node(path: file.relativePath, name: name)
    node.file = file
    return node
  }

  /// Item 5: a row's right-click menu and its accessibility actions offer Open, Export Exact Copy… or Download
  /// Folder…, and Delete, each acting on that row; a delete is announced.
  func testARowOffersOpenExportOrDownloadAndDeleteAsMenuAndAccessibilityActions() async throws {
    let host = RowHost()
    let store = try await rowStore(host)
    var heard: [String] = []
    store.mutations.announce = { heard.append($0) }
    let tree = FileTree.Coordinator(store)
    let notes = try node(store, "notes.md"), folder = FileTree.Coordinator.Node(path: "/photos/sub", name: "sub")
    XCTAssertEqual(tree.rowActions(notes).map(\.title), ["Open", "Export Exact Copy…", "Delete"])
    XCTAssertEqual(tree.rowActions(notes).map(\.enabled), [true, true, true])
    XCTAssertEqual(tree.rowActions(folder).map(\.title), ["Open", "Download Folder…"])
    XCTAssertEqual(tree.rowActions(folder).map(\.enabled), [true, true])
    // The same actions are the row's accessibility actions.
    let outline = FileOutline()
    let cell = try XCTUnwrap(tree.outlineView(outline, viewFor: nil, item: notes))
    XCTAssertEqual(cell.accessibilityCustomActions()?.map(\.name), ["Open", "Export Exact Copy…", "Delete"])
    // Download Folder… on a folder row copies that folder, not the one on show.
    let destination = FileManager.default.temporaryDirectory.appendingPathComponent("Parity.\(UUID())")
    addTeardownBlock { try? FileManager.default.removeItem(at: destination) }
    store.transfers.panels = ReaderPanels(chooseUploadFile: { nil }, confirmUploadReplacement: { _ in false },
                                chooseFolderDownload: { _ in destination }, chooseExportFile: { _ in nil },
                                chooseExportFolder: { _ in nil }, confirmExportReplacement: { _ in false })
    tree.rowActions(folder)[1].run()
    try await waitUntil { store.transfers.transfer == nil && !store.fileWork.isFileOperation && store.notice?.message == "Downloaded sub" }
    let downloads = await host.downloads
    XCTAssertEqual(downloads, ["/photos/sub/"])
    // Delete on a row shows it, then deletes it with Undo; when it reaches the host VoiceOver hears it.
    XCTAssertFalse(tree.rowActions(try node(store, "data.bin"))[2].enabled, "Only documents and media are deleted, as before")
    let other = try node(store, "notes.md")
    store.mutations.remoteDeletionDelay = .milliseconds(1)
    store.mutations.deletionClock = { _ in }
    tree.rowActions(other)[2].run()
    try await waitUntil { !heard.isEmpty }
    XCTAssertEqual(heard, ["Deleted notes.md."])
    let deleted = await host.deletions
    XCTAssertEqual(deleted, [["notes.md"]])
  }

  /// Item 6: ⌘↓ in the tree opens the selected folder row; on a file it asks nothing, as before; a double click on a file
  /// with nothing to show offers Export Exact Copy…, through the tree's own key and double click handling.
  func testCommandDownOpensAFolderRowAndADoubleClickOnAFileWithNoPreviewOffersExport() async throws {
    let host = RowHost()
    let store = try await rowStore(host)
    var asked: [String] = []
    store.transfers.panels = ReaderPanels(chooseUploadFile: { nil }, confirmUploadReplacement: { _ in false },
                                chooseFolderDownload: { _ in nil }, chooseExportFile: { asked.append($0.name); return nil },
                                chooseExportFolder: { _ in nil }, confirmExportReplacement: { _ in false })
    try await waitUntil { store.visiblePhotos.contains { $0.name == "data.bin" } && !store.isReadingFolder }
    // The tree as the window draws it, with its own key handling, off screen.
    let view = NSHostingView(rootView: LibraryColumn(store: store).observingParts(of: store).frame(width: 260, height: 700))
    let window = QuietWindow(size: NSSize(width: 260, height: 700))
    window.contentView = view
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    view.layoutSubtreeIfNeeded()
    let outline = try XCTUnwrap(TreeKeys.outline(in: view))
    let tree = try XCTUnwrap(outline.dataSource as? FileTree.Coordinator)
    tree.update(store)
    func press(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags, on name: String) async throws {
      let row = try XCTUnwrap(TreeKeys.rowIndex(name, in: outline), name)
      outline.selectRowIndexes([row], byExtendingSelection: false)
      outline.keyDown(with: try XCTUnwrap(TreeKeys.keyEvent(code, modifiers)))
      try await TreeKeys.settle(store)
    }
    let binary = try XCTUnwrap(store.visiblePhotos.first { $0.name == "data.bin" })
    XCTAssertTrue(store.hasNoPreview(binary))
    XCTAssertFalse(store.hasNoPreview(try XCTUnwrap(store.visiblePhotos.first { $0.name == "notes.md" })))
    try await press(125, .command, on: "notes.md")
    XCTAssertEqual(store.selectedPhoto?.name, "notes.md")
    try await press(125, .command, on: "data.bin")
    XCTAssertEqual(store.selectedPhoto?.name, "data.bin")
    XCTAssertEqual(asked, [], "⌘↓ on a file shows it and asks nothing, as before")
    try await press(125, .command, on: "sub")
    try await waitUntil { store.remoteFolders?.expanded.contains("/photos/sub") == true }
    // The outline itself must show the folder open before the next key, or its redraw takes the selection away.
    try await waitUntil { TreeKeys.rowIndex("sub", in: outline).map { outline.isItemExpanded(outline.item(atRow: $0)) } == true }
    try await press(125, [], on: "sub")
    XCTAssertEqual(asked, [], "↓ alone moves, as before")
    XCTAssertEqual(outline.selectedRow, try XCTUnwrap(TreeKeys.rowIndex("sub", in: outline)) + 1)
    // A double click, as the tree's own handler takes it.
    let clicked = ClickedOutline()
    let row = FileTree.Coordinator.Node(path: binary.relativePath, name: binary.name)
    row.file = binary
    clicked.node = row
    tree.doubleClicked(clicked)
    try await TreeKeys.settle(store)
    XCTAssertEqual(asked, ["data.bin"], "a file with nothing to show offers Export Exact Copy…")
  }

  /// Item 7: ⌘Z takes back a remote Delete while its Undo notice is up, and VoiceOver hears it.
  func testCommandZUndoesARemoteDeleteWhileItsNoticeIsUp() async throws {
    let host = RowHost()
    let store = try await rowStore(host)
    var heard: [String] = []
    store.mutations.announce = { heard.append($0) }
    let menus = ReaderMenus(store: store)
    let edit = try XCTUnwrap(menus.menus().first { $0.title == "Edit" }?.submenu)
    let undo = try XCTUnwrap(edit.items.first { $0.keyEquivalent == "z" && $0.keyEquivalentModifierMask == .command })
    XCTAssertFalse(menus.validateMenuItem(undo), "Nothing to undo on a host")
    store.mutations.deleteFile(try XCTUnwrap(store.visiblePhotos.first { $0.name == "notes.md" }))
    XCTAssertEqual(store.notice?.message, "Deleting notes.md…")
    XCTAssertTrue(menus.validateMenuItem(undo))
    XCTAssertEqual(undo.title, "Undo Delete 1 Assets")
    menus.performCommand(undo)
    XCTAssertTrue(store.mutations.pendingDeletionItems.isEmpty)
    XCTAssertTrue(store.visiblePhotos.contains { $0.name == "notes.md" })
    XCTAssertEqual(heard, ["Deletion undone. No files were deleted."])
    XCTAssertFalse(menus.validateMenuItem(undo))
    let deleted = await host.deletions
    XCTAssertEqual(deleted, [])
  }
}

extension RemoteFilesWindowParityTests {
  /// Item 9: a copy says its percentage and bytes, as the Remote Files window did; a fetch reports the same.
  func testCopiesAndFetchesSayTheirPercentageAndBytes() async throws {
    XCTAssertEqual(FileTransfer.describe(512, of: 1_024), "50% · 512 bytes of 1 KB")
    XCTAssertEqual(FileTransfer.describe(1_024, of: 1_024), "99% · 1 KB of 1 KB", "Held at 99 until the copy ends")
    XCTAssertEqual(FileTransfer.describe(4_096, of: nil), "4 KB", "A folder has no total")
    XCTAssertEqual(FileTransfer.describe(0, of: 0), "Zero KB of Zero KB")
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("Parity.\(UUID())")
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    let reports = OSAllocatedUnfairLock(initialState: [(String, String?)]())
    let size = Int64(3 << 20)
    let host = HostDoubleSet(browsing: BrowsingDouble(list: { _, path, _, _ in
      HostListing(id: UUID(), entries: [HostEntry(name: "notes.md", path: path + "/notes.md", directory: false, size: size, modified: "fixture")])
    }), transfers: TransferDouble(fetch: { _, name, _, directory, progress in
      progress(size / 4)
      let file = directory.appendingPathComponent(name)
      try Data(count: Int(size)).write(to: file)
      return file
    }))
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: host, cacheRoot: root, progress: { id, message in reports.withLock { $0.append((id, message)) } })
    addTeardownBlock { await client.shutdown() }
    let photo = try await client.list(source: source, path: "/docs").photos[0]
    _ = try await client.resolve(photo)
    XCTAssertEqual(reports.withLock { $0 }.first?.1, "25% · 786 KB of 3.1 MB")
    XCTAssertNil(reports.withLock { $0 }.last?.1, "The line goes when the fetch ends")
  }

  /// Item 9: a video being fetched from a host can be cancelled; the poster offers Play original again.
  func testAVideoBeingFetchedCanBeCancelled() async throws {
    let gate = KeyedGate(failure: "The fetch did not start", timeout: CancellationError())
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: HostDoubleSet(browsing: BrowsingDouble(list: { _, path, _, _ in
      HostListing(id: UUID(), entries: [HostEntry(name: "take.mov", path: path + "/take.mov", directory: false, size: 4_096, modified: "fixture")])
    })))
    let library = FixtureRemoteLibrary(loader: { try await client.list(source: $0, path: $1) })
    let composition = ReaderComposition.fixture(library: library, files: HeldFiles(gate: gate))
    let store = LibraryStore(defaults: UserDefaults(suiteName: "Parity.\(UUID())")!, previews: composition)
    let container = try catalog()
    addTeardownBlock { await gate.releaseAll(); await store.shutdown(); await client.shutdown(); _ = container }
    await store.start(modelContext: container.mainContext)
    await store.openRemote(source, path: "/videos")
    store.clearFileFilters()
    let take = try XCTUnwrap(store.visiblePhotos.first { $0.name == "take.mov" })
    store.showFile(take)
    store.previews.preparePlayback(take, downloadOriginal: true)
    try await gate.waitFor()
    XCTAssertTrue(store.playback.isPreparing)
    store.cancelVideoFetch()
    XCTAssertFalse(store.playback.isPreparing)
    XCTAssertNil(store.playback.failure, "Cancelling is not a failure")
    XCTAssertNil(store.playback.player)
  }
}

/// A host whose originals are held until the test lets them go, or the fetch is cancelled.
private struct HeldFiles: RemoteFileReading {
  let gate: KeyedGate
  func resolve(_ photo: PhotoItem, includeCompanions: Bool, allowVideo: Bool, priority: Int) async throws -> PhotoItem {
    await gate.wait()
    try Task.checkCancellation()
    throw HostError("Released")
  }
  func documentStats(source: HostSource, root: String, paths: [String]) async throws -> [HostEntry] { [] }
  func cachedMedia(_ photo: PhotoItem) async -> PhotoItem? { nil }
  func companionText(_ photo: PhotoItem) async -> [HostCompanionText] { [] }
  func pin(_ photo: PhotoItem?) async {}
}

extension RemoteFilesWindowParityTests {
  /// Item 11: a file's date and size beside its name when the tree is wide enough, and the folder's path in the
  /// header.
  func testTheTreeShowsDateAndSizeWhenWideAndTheHeaderShowsThePath() async throws {
    let host = RowHost()
    let store = try await rowStore(host)
    let notes = try XCTUnwrap(store.visiblePhotos.first { $0.name == "notes.md" })
    XCTAssertEqual(LibraryStore.treeDetail(notes), "7 bytes", "A host that gives no date shows the size alone")
    let dated = PhotoItem(id: "d", rootID: UUID(), url: URL(fileURLWithPath: "/fixture/a.md"), relativePath: "a.md",
                          folderRelativePath: "", name: "a.md", format: .markdown, fileSize: 2_048, createdAt: nil,
                          modifiedAt: Date(timeIntervalSince1970: 1_780_000_000), fileIdentifier: nil)
    let date = Date(timeIntervalSince1970: 1_780_000_000).formatted(.dateTime.month(.abbreviated).day().year().hour().minute())
    XCTAssertEqual(LibraryStore.treeDetail(dated), "\(date) · 2 KB")
    let cell = TreeCell(frame: NSRect(x: 0, y: 0, width: 200, height: 26))
    cell.configure(name: "a.md", symbol: "doc.text", symbolDescription: "Markdown", isRoot: false, favorite: false,
                   changed: false, detail: LibraryStore.treeDetail(dated))
    cell.layoutSubtreeIfNeeded(); cell.layout()
    XCTAssertFalse(cell.showsDetail, "A narrow column keeps the room for the name")
    cell.setFrameSize(NSSize(width: 420, height: 26))
    cell.layout()
    XCTAssertTrue(cell.showsDetail)
    // The folder header's path: the folder on the host.
    XCTAssertEqual(store.shownFolderPath, "/photos")
    store.selectFolder("/photos/sub")
    try await waitUntil { store.selectedFolderPath == "/photos/sub" && !store.isReadingFolder }
    XCTAssertEqual(store.shownFolderPath, "/photos/sub")
  }
}

private actor RowHost {
  let source = HostSource(id: String(repeating: "e", count: 64), name: "Rows")
  private(set) var deletions: [[String]] = []
  private(set) var downloads: [String] = []
  func list(_ root: String) -> HostListing {
    let files = root == "/photos" ? ["notes.md": Int64(7), "data.bin": 9] : [:]
    let folders = root == "/photos" ? ["sub"] : []
    return HostListing(id: UUID(), entries: files.sorted { $0.key < $1.key }.map {
      HostEntry(name: $0.key, path: root + "/" + $0.key, directory: false, size: $0.value, modified: "fixture")
    } + folders.map { HostEntry(name: $0, path: root + "/" + $0, directory: true, size: 0, modified: "fixture") })
  }
  func deleted(_ names: [String]) { deletions.append(names) }
  func downloaded(_ path: String) { downloads.append(path) }
}

/// The listings a fixture host was asked for, in order.
private actor Listings {
  private(set) var paths: [String] = []
  func asked(_ path: String) { paths.append(path) }
  func reset() { paths = [] }
}

/// RelayBar's history of remote folders, as a fixture.
private actor Recents {
  private(set) var locations: [HostLocation]
  private(set) var removed: [UUID] = []
  init(_ locations: [HostLocation]) { self.locations = locations }
  func remove(_ location: HostLocation) {
    removed.append(location.id); locations.removeAll { $0.id == location.id }
  }
}

/// Pictures of what the file window took over, made off screen in light and dark when READER_SNAPSHOT_DIR is set.
extension RemoteFilesWindowParityTests {
  func testRemoteFilesWindowPictures() async throws {
    guard ProcessInfo.processInfo.environment["READER_SNAPSHOT_DIR"] != nil else {
      throw XCTSkip("Set READER_SNAPSHOT_DIR to make the pictures.")
    }
    // A folder on a host: Back and the path in the header (Icons), then a file with the tree beside it.
    let (store, container) = try await rowStoreAndCatalog(RowHost())
    store.setViewMode(.contactSheet)
    let (window, page) = pictureWindow(ReaderRootView(store: store, modelContainer: container))
    try await waitUntil { !store.isReadingFolder && !store.showsStartPage }
    try await picture(page, window, "folder-header")
    store.setViewMode(.inspect)
    let notes = try XCTUnwrap(store.visiblePhotos.first { $0.name == "notes.md" })
    store.showFile(notes)
    try await picture(page, window, "tree-and-back")

    // A file row with its date and size, and the same row too narrow for them.
    let dated = PhotoItem(id: "d", rootID: UUID(), url: URL(fileURLWithPath: "/fixture/report.md"), relativePath: "report.md",
                          folderRelativePath: "", name: "report.md", format: .markdown, fileSize: 48_213, createdAt: nil,
                          modifiedAt: Date(timeIntervalSince1970: 1_780_000_000), fileIdentifier: nil)
    for width in [420.0, 220] {
      let cell = TreeCell(frame: NSRect(x: 0, y: 0, width: width, height: 26))
      cell.configure(name: dated.name, symbol: "doc.text", symbolDescription: "Markdown", isRoot: false, favorite: false,
                     changed: false, detail: LibraryStore.treeDetail(dated))
      let row = QuietWindow(size: NSSize(width: width, height: 26))
      row.contentView = cell
      row.orderInOffscreen()
      defer { row.orderOut(nil); row.contentView = nil }
      cell.layout()
      XCTAssertEqual(cell.showsDetail, width > 300)
      try await picture(cell, row, "tree-row-\(Int(width))")
    }

    // A folder that fails, opened from the recent folders.
    let source = source
    let recents = Recents([HostLocation(id: "shown", source: source, path: "/shown"),
                           HostLocation(id: "gone", source: source, path: "/gone")])
    let failing = makeRemoteStore(
      defaults: UserDefaults(suiteName: "Parity.\(UUID())")!,
      remoteCatalogLoader: { .fixture([source], locations: await recents.locations) },
      remoteFolderLoader: { _, path in
        if path == "/gone" { throw HostError("No such folder") }
        return FolderOpeningTests.remoteListing(path, files: ["a.md"])
      }, hosts: FixtureRemoteHosts(removingRecent: { await recents.remove($0) }))
    let failingCatalog = try catalog()
    addTeardownBlock { await failing.shutdown(); _ = failingCatalog }
    await failing.start(modelContext: failingCatalog.mainContext)
    await failing.refreshRemoteLocations()
    await failing.openRemote(source, path: "/shown")
    await failing.openRemote(source, path: "/gone")
    XCTAssertEqual(failing.failedRecentLocation?.id, UUID.named("gone"))
    let (failedWindow, failedPage) = pictureWindow(ReaderRootView(store: failing, modelContainer: failingCatalog))
    try await picture(failedPage, failedWindow, "folder-failed")

    // A video whose original is being fetched, with Cancel.
    let gate = KeyedGate(failure: "The fetch did not start", timeout: CancellationError())
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: HostDoubleSet(browsing: BrowsingDouble(list: { _, path, _, _ in
      HostListing(id: UUID(), entries: [HostEntry(name: "take.mov", path: path + "/take.mov", directory: false, size: 4_096, modified: "fixture")])
    })))
    let library = FixtureRemoteLibrary(loader: { try await client.list(source: $0, path: $1) })
    let composition = ReaderComposition.fixture(library: library, files: HeldFiles(gate: gate))
    let video = LibraryStore(defaults: UserDefaults(suiteName: "Parity.\(UUID())")!, previews: composition)
    let videoCatalog = try catalog()
    addTeardownBlock { await gate.releaseAll(); await video.shutdown(); await client.shutdown(); _ = videoCatalog }
    await video.start(modelContext: videoCatalog.mainContext)
    await video.openRemote(source, path: "/videos")
    video.clearFileFilters()
    let take = try XCTUnwrap(video.visiblePhotos.first { $0.name == "take.mov" })
    video.showFile(take)
    video.previews.preparePlayback(take, downloadOriginal: true)
    try await gate.waitFor()
    let (videoWindow, videoPage) = pictureWindow(ReaderRootView(store: video, modelContainer: videoCatalog))
    try await picture(videoPage, videoWindow, "video-fetch")
  }

  private func pictureWindow<V: View>(_ view: V) -> (QuietWindow, NSHostingView<V>) {
    let window = QuietWindow(size: NSSize(width: 1280, height: 760), styleMask: [.titled, .fullSizeContentView])
    let page = NSHostingView(rootView: view)
    window.contentView = page
    window.orderInOffscreen()
    addTeardownBlock { window.orderOut(nil); window.contentView = nil }
    return (window, page)
  }

  private func picture(_ view: NSView, _ window: NSWindow, _ name: String) async throws {
    guard let path = ProcessInfo.processInfo.environment["READER_SNAPSHOT_DIR"] else { return }
    let directory = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      window.appearance = NSAppearance(named: appearance)
      try await Task.sleep(for: .milliseconds(300))
      view.layoutSubtreeIfNeeded()
      let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: bitmap)
      try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        .write(to: directory.appendingPathComponent("task-109-\(name)-\(label).png"))
      XCTAssertFalse(window.isKeyWindow)
      XCTAssertLessThan(window.frame.maxX, -50_000)
    }
  }
}
