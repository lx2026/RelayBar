import Combine
import DocumentReview
import RemoteHostContracts
import SwiftData
import XCTest
@testable import ReaderKit

/// A file removed in one window never comes back in another (the store review's H1 and H2): every list of a host's files
/// a person can see or pick from is read through the folder index's one rule, so no array kept elsewhere, a running
/// Subfolders scan's or Quick Open's names, can put it back. A file created again at the same path shows once a listing
/// asked for after the removal brings it.
@MainActor
final class RemovalsAcrossWindowsTests: XCTestCase {
  private nonisolated static let source = HostSource(id: String(repeating: "d", count: 64), name: "host")

  /// A folder's listing, as the client lists it: each file carries the listing it came from.
  private nonisolated static func listing(_ folder: String, files: [String], folders: [String] = []) -> ScanResult {
    let rootID = RelayRemoteClient.rootID(source.id), listingID = UUID()
    let items = files.map { name -> PhotoItem in
      let path = folder + "/" + name
      var item = PhotoItem(id: FavoriteRecord.makeKey(rootID: rootID, relativePath: path), rootID: rootID,
                           url: URL(fileURLWithPath: "/fixture" + path), relativePath: path, folderRelativePath: folder,
                           name: name, format: .markdown, fileSize: 7, createdAt: nil, modifiedAt: nil, fileIdentifier: nil)
      item.remote = RemoteAssetReference(source: source, listingID: listingID,
                                         entry: HostEntry(name: name, path: path, directory: false, size: 7,
                                                          modified: "2026-12-01T10:00:00Z"))
      return item
    }
    let children = folders.map {
      FolderNode(id: $0, name: ($0 as NSString).lastPathComponent, relativePath: $0, photoCount: 0, children: [])
    }
    return ScanResult(photos: items, rootFolder: FolderNode(id: folder, name: (folder as NSString).lastPathComponent,
                                                            relativePath: folder, photoCount: items.count, children: children),
                      files: items)
  }

  /// What the host has, changed as a test goes on.
  private final class Host: @unchecked Sendable {
    private let lock = NSLock()
    private var folders: [String: (files: [String], folders: [String])]
    init(_ folders: [String: (files: [String], folders: [String])]) { self.folders = folders }
    func set(_ path: String, files: [String], folders: [String] = []) { lock.withLock { self.folders[path] = (files, folders) } }
    func list(_ path: String) -> ScanResult {
      let folder = lock.withLock { folders[path] } ?? ([], [])
      return RemovalsAcrossWindowsTests.listing(path, files: folder.files, folders: folder.folders)
    }
  }

  /// The host's index of names for Quick Open, asked for over the library opened at its root.
  private struct NamesReview: RemoteReviewing {
    let library: FixtureRemoteLibrary
    let names: HostNames
    func openReviewLibrary(source: HostSource, path: String) async throws -> ScanResult {
      var result = try await library.list(source: source, path: path)
      result.reviewLibrary = RemoteReviewLibrary(id: UUID(), source: source, path: path)
      return result
    }
    func names(_ library: RemoteReviewLibrary) async throws -> HostNames { names }
    func searchLibrary(_ library: RemoteReviewLibrary, query: String) async throws -> SearchProgress { throw CancellationError() }
    func searchFiles(_ library: RemoteReviewLibrary) async throws -> HostSearchWalk { throw CancellationError() }
    func searchRead(_ library: RemoteReviewLibrary, _ reads: [HostSearchRead]) async throws -> [Data?] { throw CancellationError() }
    func comments(_ library: RemoteReviewLibrary, path: String, text: String?, expected: String?) async throws -> HostComments {
      throw CancellationError()
    }
  }

  /// A window: a store over the session's one record of listings, with remote Delete sent at once.
  private func window(_ library: FixtureRemoteLibrary, catalog: ModelContainer, path: String,
                      review: (any RemoteReviewing)? = nil) async -> LibraryStore {
    let actions = FixtureRemoteActions(deletion: { _, _ in [] })
    let composition = ReaderComposition(preferencesURL: nil,
                                        remoteSession: SessionDoubles(library: library, actions: actions, review: review))
    let store = LibraryStore(defaults: UserDefaults(suiteName: "RemovalsAcrossWindows.\(UUID())")!, previews: composition)
    store.mutations.deletionClock = { _ in }
    addTeardownBlock { await store.shutdown() }
    await store.start(modelContext: catalog.mainContext)
    await store.openRemote(Self.source, path: path)
    // The fixture's files are not on this Mac, so Icons mode, where a file need not be readable here to be acted on.
    store.setViewMode(.contactSheet)
    return store
  }

  private func catalog() throws -> ModelContainer {
    try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
  }

  /// Deletes the file named `name` in `store`'s grid and waits for the host's answer.
  private func delete(_ name: String, in store: LibraryStore) async throws {
    let target = try XCTUnwrap(store.visiblePhotos.first { $0.name == name })
    store.updateGridSelection([target.id], currentID: target.id)
    XCTAssertTrue(store.mutations.canDelete)
    store.mutations.deleteSelected()
    try await waitUntil(seconds: 60, failing: "the delete did not finish") {
      !store.fileWork.isFileOperation && store.mutations.deletionHidden.isEmpty && store.notice?.message == "1 deleted"
    }
  }

  /// The review's case for H1: window B runs Subfolders and has listed `/r`; window A deletes `/r/x.md`; B's scan goes
  /// on and ends. Its grid, counts, contact sheet, Previous and Next, search and Quick Open never have `x.md` again.
  func testAFileRemovedInAnotherWindowDoesNotComeBackThroughARunningSubfoldersScan() async throws {
    let catalog = try catalog(), gate = ListingGate()
    let host = Host(["/r": (["w.md", "x.md", "y.md"], ["/r/b"]), "/r/b": (["z.md"], [])])
    var library = FixtureRemoteLibrary()
    library.loader = { _, path in
      // Only B's scan lists `/r/b`; it waits there until A has deleted the file.
      if path == "/r/b" { await gate.wait() }
      return host.list(path)
    }
    let a = await window(library, catalog: catalog, path: "/r"), b = await window(library, catalog: catalog, path: "/r")
    await b.scans.setIncludesSubfolders(true)
    await gate.arrived()
    XCTAssertTrue(b.scans.isScanningSubfolders)
    XCTAssertTrue(b.visiblePhotos.contains { $0.name == "x.md" }, "B's scan has listed `/r`")

    try await delete("x.md", in: a)
    host.set("/r", files: ["w.md", "y.md"], folders: ["/r/b"])
    XCTAssertFalse(b.visiblePhotos.contains { $0.name == "x.md" }, "B is told at once")

    await gate.open()
    try await waitUntil(seconds: 60, failing: "B's scan did not end") { !b.scans.isScanningSubfolders }
    XCTAssertEqual(b.visiblePhotos.map(\.name).sorted(), ["w.md", "y.md", "z.md"], "B's grid and contact sheet leave it out")
    XCTAssertFalse(b.photos.contains { $0.name == "x.md" }, "and so does every file B holds")
    XCTAssertEqual(b.folderFileCount, 3, "its count")
    XCTAssertEqual(b.kindCounts.values.reduce(0, +) > 0, true)
    XCTAssertFalse(b.searchState.searchFiles().lists.joined().contains { $0.name == "x.md" }, "what search reads")
    let rows = try await b.searchState.quickOpenRows("x.md")
    XCTAssertFalse(rows.contains { $0.title == "x.md" }, "Quick Open")
    var seen: Set<String> = []
    for _ in 0..<6 { b.navigate(by: 1); seen.insert(b.selectedPhoto?.name ?? "") }
    b.navigate(by: -1); seen.insert(b.selectedPhoto?.name ?? "")
    XCTAssertFalse(seen.contains("x.md"), "Previous and Next")
    try await searchAndSettle(b, "x.md")
    XCTAssertEqual(b.searchState.searchResults.map(\.photo.name), [], "and search")
    withExtendedLifetime(catalog) {}
  }

  /// The review's case for H2: B shows `/r/b`, A deletes `/r/a/x.md`; B's Quick Open, whose host names were read before,
  /// no longer offers it, within the five minutes it keeps them.
  func testQuickOpenInAnotherWindowNoLongerOffersAFileRemovedThere() async throws {
    let catalog = try catalog()
    let host = Host(["/r": ([], ["/r/a", "/r/b"]), "/r/a": (["x.md"], []), "/r/b": (["y.md"], [])])
    var library = FixtureRemoteLibrary()
    library.loader = { _, path in host.list(path) }
    let names = try JSONDecoder().decode(HostNames.self, from: Data(#"{"files":["a/x.md","b/y.md"],"modified":[0,0],"folders":["a","b"]}"#.utf8))
    let review = NamesReview(library: library, names: names)
    let b = await window(library, catalog: catalog, path: "/r", review: review)
    b.selectFolder("/r/b")
    try await waitUntil(seconds: 60, failing: "B did not show /r/b") { b.visiblePhotos.map(\.name) == ["y.md"] }
    await b.searchState.prepareQuickOpen()
    let before = try await b.searchState.quickOpenRows("x.md")
    XCTAssertTrue(before.contains { $0.title == "x.md" }, "B's Quick Open offers the host's file")

    let a = await window(library, catalog: catalog, path: "/r/a")
    try await delete("x.md", in: a)
    host.set("/r/a", files: [])
    await b.searchState.prepareQuickOpen()
    let after = try await b.searchState.quickOpenRows("x.md")
    XCTAssertFalse(after.contains { $0.title == "x.md" }, "nor after A deleted it, though the names are still kept")
    let other = try await b.searchState.quickOpenRows("y.md")
    XCTAssertTrue(other.contains { $0.title == "y.md" }, "The other names stay")
    withExtendedLifetime(catalog) {}
  }

  /// The one rule keeps a file created again at the path a person removed, once a listing asked for after the removal
  /// brings it, while another window still holds a listing from before.
  func testAFileCreatedAgainAtARemovedPathShowsOnceAListingAfterTheRemovalBringsIt() async throws {
    let catalog = try catalog()
    let host = Host(["/r": (["w.md", "x.md"], [])])
    var library = FixtureRemoteLibrary()
    library.loader = { _, path in host.list(path) }
    let a = await window(library, catalog: catalog, path: "/r"), b = await window(library, catalog: catalog, path: "/r")
    try await delete("x.md", in: a)
    XCTAssertEqual(b.visiblePhotos.map(\.name), ["w.md"])
    host.set("/r", files: ["w.md", "x.md"])
    a.refresh()
    try await waitUntil(seconds: 60, failing: "A did not list /r again") { a.visiblePhotos.contains { $0.name == "x.md" } }
    XCTAssertEqual(a.photos.map(\.name).sorted(), ["w.md", "x.md"], "A holds the new file")
    XCTAssertEqual(b.visiblePhotos.map(\.name), ["w.md"], "B, which has not listed /r since, still leaves the old one out")
    withExtendedLifetime(catalog) {}
  }

  /// A running scan drops what it found at once when told of a removal, so the file stays out even once the host's
  /// record of the removal is forgotten, as it is when every listing of its folder is asked for after it.
  func testAScanDropsARemovedFileItHeldEvenAfterTheRemovalIsForgotten() async throws {
    let listings = RemoteListings(), gate = ListingGate()
    let host = Host(["/r": (["x.md", "y.md"], ["/r/b"]), "/r/b": (["z.md"], [])])
    let index = RemoteFolderIndex(source: Self.source, path: "/r", listings: listings) { _, path in
      if path == "/r/b" { await gate.wait() }
      return host.list(path)
    }
    var snapshots: [[String]] = []
    let scan = Task { @MainActor in
      try await RemoteSubfolderScan.run(index: index, path: "/r") { snapshots.append($0.files.map(\.name).sorted()) }
    }
    await gate.arrived()
    XCTAssertEqual(snapshots.last, ["x.md", "y.md"])
    index.remove(index.files(at: "/r").filter { $0.name == "x.md" })
    listings.clear()
    XCTAssertFalse(listings.remembersRemoval(of: "/r/x.md", source: Self.source.id), "The record of the removal is gone")
    await gate.open()
    try await scan.value
    XCTAssertEqual(snapshots.last, ["y.md", "z.md"])
  }

  /// The one rule: what a host listed before a removal leaves the file out, what it listed after keeps it, and a file
  /// from a listing no longer known counts as listed before.
  func testTheRuleComparesWhenEachListingWasAskedForWithWhenTheFileWasRemoved() {
    let listings = RemoteListings()
    let before = Self.listing("/r", files: ["x.md"]), after = Self.listing("/r", files: ["x.md"])
    let asked = Date()
    listings.record(before, source: Self.source.id, path: "/r", askedAt: asked)
    listings.remove(["/r/x.md".pathKey], source: Self.source.id, at: asked.addingTimeInterval(1))
    listings.record(after, source: Self.source.id, path: "/r", askedAt: asked.addingTimeInterval(2))
    let unknown = Self.listing("/r", files: ["x.md"])
    XCTAssertEqual(listings.leavingOutRemovals(before.files, source: Self.source.id) { $0 }.count, 0)
    XCTAssertEqual(listings.leavingOutRemovals(after.files, source: Self.source.id) { $0 }.count, 1)
    XCTAssertEqual(listings.leavingOutRemovals(unknown.files, source: Self.source.id) { $0 }.count, 0)
    XCTAssertEqual(listings.leavingOutRemovals(["/r/x.md"], source: Self.source.id, listedAt: asked) { $0 }, [])
    XCTAssertEqual(listings.leavingOutRemovals(["/r/x.md"], source: Self.source.id, listedAt: asked.addingTimeInterval(3)) { $0 },
                   ["/r/x.md"])
    XCTAssertEqual(listings.leavingOutRemovals(["/r/x.md"], source: "other", listedAt: asked) { $0 }, ["/r/x.md"],
                   "Another host's files are its own")
  }
}
