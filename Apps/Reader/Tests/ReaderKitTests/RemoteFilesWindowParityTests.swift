import RemoteFileProtocol
import Foundation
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
    XCTAssertEqual(store.remoteLocations.map(\.id), ["shown", "gone"])

    await store.openRemote(source, path: "/shown")
    XCTAssertNil(store.remoteError)
    XCTAssertNil(store.failedRecentLocation, "A folder that opened offers nothing to remove")
    await store.openRemote(source, path: "/gone")
    XCTAssertNotNil(store.remoteError)
    XCTAssertEqual(store.failedRecentLocation?.id, "gone")

    // Dismiss goes back to the folder shown before.
    store.dismissFolderError()
    try await waitUntil { store.remotePath == "/shown" && store.remoteError == nil && !store.isReadingFolder }
    XCTAssertEqual(store.visiblePhotos.map(\.name), ["a.md"])

    // Remove from Recents takes it out of RelayBar's history and goes back too.
    await store.openRemote(source, path: "/gone")
    XCTAssertEqual(store.failedRecentLocation?.id, "gone")
    await store.removeFailedFromRecents()
    let removed = await recents.removed
    XCTAssertEqual(removed, ["gone"])
    XCTAssertEqual(store.remoteLocations.map(\.id), ["shown"])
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
    let host = HostFixture(list: { _, _, _, _ in
      try await Task.sleep(for: .seconds(60)); return HostListing(id: UUID(), entries: [])
    })
    let client = RelayRemoteClient(host: host, deadline: .seconds(30), listingDeadline: .milliseconds(150))
    addTeardownBlock { await client.shutdown() }
    let started = ContinuousClock.now
    do {
      _ = try await client.list(source: source, path: "/silent")
      XCTFail("A silent host's listing should time out")
    } catch {
      XCTAssertEqual(error.localizedDescription, "Remote request timed out. Retry when the host is available.")
    }
    XCTAssertLessThan(started.duration(to: .now), .seconds(5))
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

/// The listings a fixture host was asked for, in order.
private actor Listings {
  private(set) var paths: [String] = []
  func asked(_ path: String) { paths.append(path) }
  func reset() { paths = [] }
}

/// RelayBar's history of remote folders, as a fixture.
private actor Recents {
  private(set) var locations: [HostLocation]
  private(set) var removed: [String] = []
  init(_ locations: [HostLocation]) { self.locations = locations }
  func remove(_ location: HostLocation) {
    removed.append(location.id); locations.removeAll { $0.id == location.id }
  }
}
