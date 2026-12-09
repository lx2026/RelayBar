import DocumentReview
import RemoteHostContracts
import SwiftData
import XCTest
@testable import ReaderKit

/// Two trees over one host's listings, as two windows of the same session would be: one tree's work never empties the
/// other's folder (the third review's T1), and a file one removes is left out of everything the other reads from a
/// listing, its search and Previous and Next included (T2).
@MainActor
final class ListingsAcrossTreesTests: XCTestCase {
  private nonisolated static let source = HostSource(id: String(repeating: "a", count: 64), name: "host")
  /// A folder's listing, its files in the library of the host's root, as the client lists them.
  private nonisolated static func listing(_ folder: String, files: [String]) -> ScanResult {
    let rootID = RelayRemoteClient.rootID(source.id)
    let items = files.map { name in
      PhotoItem(id: folder + "/" + name, rootID: rootID, url: URL(fileURLWithPath: "/fixture/" + name),
                relativePath: folder + "/" + name, folderRelativePath: folder, name: name, format: .markdown, fileSize: 7,
                createdAt: nil, modifiedAt: nil, fileIdentifier: nil)
    }
    return ScanResult(photos: items, rootFolder: FolderNode(id: folder, name: (folder as NSString).lastPathComponent,
                                                            relativePath: folder, photoCount: items.count, children: []), files: items)
  }

  /// The review's case: B shows `/a`; A lists 200 folders, as a Subfolders scan over them does; B still shows `/a`.
  func testAnotherTreesWorkNeverEmptiesAFolderATreeShows() async throws {
    let listings = RemoteListings()
    let b = RemoteFolderIndex(source: Self.source, path: "/", listings: listings) { _, path in Self.listing(path, files: ["x.md"]) }
    _ = try await b.load("/a")
    let a = RemoteFolderIndex(source: Self.source, path: "/", listings: listings) { _, path in Self.listing(path, files: ["y.md"]) }
    for index in 0..<200 { _ = try await a.load("/f\(index)") }
    XCTAssertEqual(b.cachedFiles(at: "/a")?.map(\.name), ["x.md"], "B's folder on show is B's: A's work does not let it go")
    XCTAssertEqual(b.cachedListings.flatMap { $0.map(\.name) }, ["x.md"], "and B's search still reads it")
    XCTAssertEqual(a.listed(since: .distantPast).count, RemoteListings.maximumFolders,
                   "A keeps its own most recent folders, as each window's own cache did")
    XCTAssertNotNil(a.cachedFiles(at: "/f199"))
    XCTAssertNil(a.cachedFiles(at: "/f0"), "A's own least recently used folder went first")
  }

  /// Memory stays bounded with several trees: each tree holds at most the limit of its own, and what no tree shows is
  /// held to the limit once more, so with `n` trees at most `(n + 1)` times the folder limit and `(2n + 1)` times the
  /// file limit are kept. A tree that goes leaves what it showed to the shared limit.
  func testWithSeveralTreesTheListingsKeptStayBounded() async throws {
    let listings = RemoteListings(), files = (0..<500).map { "\($0).md" }
    var trees: [RemoteFolderIndex] = []
    for tree in 0..<3 {
      let index = RemoteFolderIndex(source: Self.source, path: "/", listings: listings) { _, path in Self.listing(path, files: files) }
      for folder in 0..<200 { _ = try await index.load("/t\(tree)/f\(folder)") }
      trees.append(index)
    }
    for folder in 0..<300 {
      listings.record(Self.listing("/doc\(folder)", files: files), source: Self.source.id, path: "/doc\(folder)", askedAt: .now)
    }
    let kept = listings.keptCounts, n = trees.count
    XCTAssertLessThanOrEqual(kept.folders, (n + 1) * RemoteListings.maximumFolders)
    XCTAssertLessThanOrEqual(kept.files, (2 * n + 1) * RemoteListings.maximumFiles)
    for tree in trees {
      XCTAssertLessThanOrEqual(tree.listed(since: .distantPast).count, RemoteListings.maximumFolders)
      XCTAssertLessThanOrEqual(tree.cachedListings.reduce(0) { $0 + $1.count }, RemoteListings.maximumFiles)
    }
    trees.removeAll()
    let after = listings.keptCounts
    XCTAssertLessThanOrEqual(after.folders, RemoteListings.maximumFolders, "Once the trees have gone, only the shared limit holds")
    XCTAssertLessThanOrEqual(after.files, RemoteListings.maximumFiles + 500)
  }

  /// A file A removes leaves what B loads, shows and is told, at once: B's owner is told which paths went.
  func testARemovalInOneTreeReachesEveryTreeOfTheHost() async throws {
    let listings = RemoteListings()
    let a = RemoteFolderIndex(source: Self.source, path: "/a", listings: listings) { _, path in Self.listing(path, files: ["x.md", "y.md"]) }
    let b = RemoteFolderIndex(source: Self.source, path: "/a", listings: listings) { _, path in Self.listing(path, files: ["x.md", "y.md"]) }
    let other = RemoteFolderIndex(source: HostSource(id: String(repeating: "b", count: 64), name: "other"), path: "/a",
                                  listings: listings) { _, path in Self.listing(path, files: ["x.md"]) }
    var told: [Set<PathKey>] = [], toldA = 0, toldOther = 0
    b.onRemoval = { told.append($0) }
    a.onRemoval = { _ in toldA += 1 }
    other.onRemoval = { _ in toldOther += 1 }
    _ = try await a.load("/a"); _ = try await b.load("/a"); _ = try await other.load("/a")
    a.remove(a.files(at: "/a").filter { $0.name == "x.md" })
    XCTAssertEqual(told, [["/a/x.md".pathKey]], "B's owner is told")
    XCTAssertEqual(toldA, 0, "The tree that removed it has told its owner already")
    XCTAssertEqual(toldOther, 0, "Another host's tree is not")
    XCTAssertEqual(b.files(at: "/a").map(\.name), ["y.md"])
    let again = try await b.load("/a")
    XCTAssertEqual(again.files.map(\.name), ["y.md"], "A load within the minute leaves it out")
    XCTAssertEqual(other.files(at: "/a").map(\.name), ["x.md"])
  }

  /// A load asked for before the removal, answered after it, hands its caller the listing without the file.
  func testALoadAskedBeforeARemovalHandsBackTheListingWithoutTheFile() async throws {
    let listings = RemoteListings(), gate = ListingGate()
    let a = RemoteFolderIndex(source: Self.source, path: "/a", listings: listings) { _, path in Self.listing(path, files: ["x.md", "y.md"]) }
    let b = RemoteFolderIndex(source: Self.source, path: "/a", listings: listings) { _, path in
      await gate.wait(); return Self.listing(path, files: ["x.md", "y.md"])
    }
    let pending = Task { try await b.load("/a") }
    await gate.arrived()
    _ = try await a.load("/a")
    a.remove(a.files(at: "/a").filter { $0.name == "x.md" })
    await gate.open()
    let loaded = try await pending.value
    XCTAssertEqual(loaded.files.map(\.name), ["y.md"])
  }

  /// Past the removals kept, the oldest is forgotten (the store review's H9). What another tree shows is never let go
  /// for it: the removal is written into the listings kept from before it, and a load asked before it and still on its
  /// way shows without the file when it arrives.
  func testForgettingTheOldestRemovalNeverLetsGoOfWhatAnotherTreeShows() async throws {
    let listings = RemoteListings(), gate = ListingGate()
    let b = RemoteFolderIndex(source: Self.source, path: "/", listings: listings) { _, path in Self.listing(path, files: ["x.md", "y.md"]) }
    let c = RemoteFolderIndex(source: Self.source, path: "/", listings: listings) { _, path in
      await gate.wait(); return Self.listing(path, files: ["x.md", "y.md"])
    }
    _ = try await b.load("/a")
    let pending = Task { try await c.load("/a") }
    await gate.arrived()
    listings.remove(["/a/x.md".pathKey], source: Self.source.id, at: Date())
    let others = Set((0..<RemoteListings.maximumRemovals).map { "/c/\($0).md".pathKey })
    listings.remove(others, source: Self.source.id, at: Date().addingTimeInterval(1))
    XCTAssertFalse(listings.remembersRemoval(of: "/a/x.md", source: Self.source.id), "The oldest removal is forgotten")
    XCTAssertEqual(b.cachedFiles(at: "/a")?.map(\.name), ["y.md"], "B still shows its folder, without the file")
    XCTAssertEqual(b.cachedListings.flatMap { $0.map(\.name) }, ["y.md"], "and its search reads it so")
    await gate.open()
    let loaded = try await pending.value
    XCTAssertEqual(loaded.files.map(\.name), ["y.md"], "A load asked before the removal hands it back without the file")
    XCTAssertEqual(c.cachedFiles(at: "/a")?.map(\.name), ["y.md"], "and its tree shows the folder")
  }

  // MARK: Two stores over one host's listings

  private struct Window { let store: LibraryStore; let deleted: DeletedPaths }

  private actor DeletedPaths {
    private(set) var paths: [String] = []
    func add(_ photos: [PhotoItem]) { paths += photos.map(\.relativePath) }
  }

  private func window(_ library: FixtureRemoteLibrary, catalog: ModelContainer) async -> Window {
    let deleted = DeletedPaths()
    let actions = FixtureRemoteActions(deletion: { photos, _ in await deleted.add(photos); return [] })
    let store = LibraryStore(defaults: UserDefaults(suiteName: "ListingsAcrossTrees.\(UUID())")!,
                             previews: .fixture(library: library, actions: actions))
    store.mutations.deletionClock = { _ in }
    addTeardownBlock { await store.shutdown() }
    await store.start(modelContext: catalog.mainContext)
    await store.openRemote(Self.source, path: "/a")
    // The fixture's files are not on this Mac, so Icons mode, where a file need not be readable here to be acted on.
    store.setViewMode(.contactSheet)
    return Window(store: store, deleted: deleted)
  }

  /// The review's case for T2: B loaded `/a` before A deleted `x.md`. B's grid, its search, Previous and Next, its
  /// counts and the files search reads all leave it out, read through the folder index's one rule.
  func testAFileDeletedInOneWindowIsLeftOutOfAnotherWindowsGridSearchAndNavigation() async throws {
    let catalog = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
                                     configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    var library = FixtureRemoteLibrary()
    library.loader = { _, path in Self.listing(path, files: ["w.md", "x.md", "y.md"]) }
    let a = await window(library, catalog: catalog), b = await window(library, catalog: catalog)
    XCTAssertEqual(b.store.visiblePhotos.map(\.name).sorted(), ["w.md", "x.md", "y.md"])
    let x = try XCTUnwrap(b.store.visiblePhotos.first { $0.name == "x.md" })
    b.store.updateGridSelection([x.id], currentID: x.id)
    XCTAssertEqual(b.store.selectedPhoto?.name, "x.md")

    let target = try XCTUnwrap(a.store.visiblePhotos.first { $0.name == "x.md" })
    a.store.updateGridSelection([target.id], currentID: target.id)
    XCTAssertTrue(a.store.mutations.canDelete)
    a.store.mutations.deleteSelected()
    try await waitUntil(seconds: 10, failing: "A's delete did not finish") {
      !a.store.mutations.isFileOperation && a.store.mutations.deletionHidden.isEmpty && a.store.notice?.message == "1 deleted"
    }
    let sent = await a.deleted.paths
    XCTAssertEqual(sent, ["/a/x.md"])

    XCTAssertEqual(b.store.visiblePhotos.map(\.name).sorted(), ["w.md", "y.md"], "B's grid leaves it out")
    XCTAssertEqual(b.store.files(in: "/a").map(\.name).sorted(), ["w.md", "y.md"], "and its tree's rows")
    XCTAssertEqual(b.store.folderFileCount, 2, "and its counts")
    XCTAssertNotEqual(b.store.selectedPhoto?.name, "x.md", "The file on show moved on, as after a delete")
    XCTAssertFalse(b.store.searchState.searchFiles().lists.joined().contains { $0.name == "x.md" }, "Search reads no list with it")
    var seen: Set<String> = []
    for _ in 0..<4 {
      b.store.navigate(by: 1)
      seen.insert(b.store.selectedPhoto?.name ?? "")
    }
    XCTAssertEqual(seen, ["w.md", "y.md"], "Next never lands on it")
    b.store.navigate(by: -1)
    XCTAssertNotEqual(b.store.selectedPhoto?.name, "x.md", "nor does Previous")
    try await searchAndSettle(b.store, "y.md")
    XCTAssertEqual(b.store.searchState.searchResults.map(\.photo.name), ["y.md"], "B's search finds what is there")
    try await searchAndSettle(b.store, "x.md")
    XCTAssertEqual(b.store.searchState.searchResults.map(\.photo.name), [], "and not the file A deleted")
    withExtendedLifetime(catalog) {}
  }
}
