import RemoteHostContracts
import XCTest
@testable import ReaderKit

/// Library search with an older RelayBar: names in the folders listed so far, widened as folders arrive.
@MainActor
final class RemoteSearchTests: XCTestCase {
  nonisolated static let source = HostSource(id: String(repeating: "d", count: 64), name: "Remote fixture")

  nonisolated static func item(_ path: String, format: PhotoFormat = .markdown) -> PhotoItem {
    let name = (path as NSString).lastPathComponent
    var photo = PhotoItem(id: path, rootID: RelayRemoteClient.rootID(source.id), url: URL(fileURLWithPath: "/fixture" + path),
                          relativePath: path, folderRelativePath: (path as NSString).deletingLastPathComponent, name: name,
                          format: format, fileSize: 10, createdAt: nil, modifiedAt: nil, fileIdentifier: nil, companions: [])
    photo.remote = RemoteAssetReference(source: source, listingID: UUID(),
                                        entry: HostEntry(name: name, path: path, directory: false, size: 10, modified: "2026-11-01T00:00:00Z"),
                                        companions: [])
    return photo
  }

  private func store(_ loader: @escaping RemoteFolderIndex.Loader) async -> LibraryStore {
    let suite = "ReaderRemoteSearch.\(UUID())"
    let defaults = UserDefaults(suiteName: suite)!
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let session = FixedRemoteSession(PartialRemoteSession(library: FixtureRemoteLibrary(loader: loader)))
    let store = LibraryStore(defaults: defaults, previews: ReaderComposition(remoteSession: session))
    addTeardownBlock { await store.shutdown() }
    return store
  }

  private func names(_ store: LibraryStore) -> [String] { store.searchResults.map(\.photo.name).sorted() }

  func testARemoteSearchWithoutAGrantCoversNamesInTheFoldersOpenedSoFar() async throws {
    let store = await store { _, path in
      let files: [PhotoItem], children: [FolderNode]
      if path == "/lib" {
        files = [Self.item("/lib/one.md"), Self.item("/lib/top.jpg", format: .jpeg)]
        children = [FolderNode(id: "/lib/sub", name: "sub", relativePath: "/lib/sub", photoCount: 0, children: [])]
      } else {
        files = [Self.item("/lib/sub/two.md"), Self.item("/lib/sub/three.md")]
        children = []
      }
      return ScanResult(photos: files, rootFolder: FolderNode(id: path, name: path, relativePath: path, photoCount: files.count, children: children))
    }
    await store.openRemote(Self.source, path: "/lib")
    try await searchAndSettle(store, "two")
    XCTAssertEqual(names(store), [], "A folder nobody opened is not searched")
    XCTAssertEqual(store.searchSummary.notices, [], "Without a library grant only the folders opened so far are searched")
    XCTAssertEqual(store.searchSummary.line, "No results")
    // Opening the folder in the tree widens the search without typing again.
    store.setRemoteFolderExpanded("/lib/sub", true)
    try await waitUntil { self.names(store) == ["two.md"] }
    XCTAssertEqual(store.searchResults.first?.folder, "sub", "The folder is shown within the library")
    // Choosing a file from the tree no longer shrinks what is searched.
    let two = try XCTUnwrap(store.files(in: "/lib/sub").first { $0.name == "two.md" })
    store.showFile(two)
    try await searchAndSettle(store, "md")
    XCTAssertEqual(names(store), ["one.md", "three.md", "two.md"])
    try await searchAndSettle(store, "sub three")
    XCTAssertEqual(names(store), ["three.md"], "The path within the library is searched")
    store.openSearchResult(try XCTUnwrap(store.searchResults.first))
    try await waitUntil { store.selectedPhoto?.name == "three.md" }
    XCTAssertEqual(store.searchQuery, "sub three")
    XCTAssertNil(store.searchMarks, "A name match marks nothing")
  }

  func testASubfoldersScanWidensTheSearchAsFoldersArriveAndNeverCancelsIt() async throws {
    let store = await store { _, path in
      try await Task.sleep(for: .milliseconds(25))
      let files = [Self.item(path + "/match-\((path as NSString).lastPathComponent).md")]
      let children = path == "/lib"
        ? (0..<60).map { FolderNode(id: "/lib/f\($0)", name: "f\($0)", relativePath: "/lib/f\($0)", photoCount: 0, children: []) } : []
      return ScanResult(photos: files, rootFolder: FolderNode(id: path, name: path, relativePath: path, photoCount: 1, children: children))
    }
    await store.openRemote(Self.source, path: "/lib")
    store.setViewMode(.contactSheet)
    try await searchAndSettle(store, "match")
    XCTAssertEqual(store.searchResultCount, 1)
    let rounds = store.search.state
    await store.setIncludesSubfolders(true)
    var widenedWhileScanning = false, waited = false
    while store.isScanningSubfolders {
      if store.searchResultCount > 1 { widenedWhileScanning = true }
      if store.search.state.phase == .waiting { waited = true }
      try await Task.sleep(for: .milliseconds(5))
    }
    try await settleSearch(store)
    XCTAssertTrue(widenedWhileScanning, "Results arrived while the scan ran")
    XCTAssertFalse(waited, "No snapshot started the wait again")
    XCTAssertEqual(store.searchResultCount, 61)
    XCTAssertEqual(store.searchQuery, rounds.query)
    XCTAssertEqual(store.searchSummary.line, "61 results")
  }
}
