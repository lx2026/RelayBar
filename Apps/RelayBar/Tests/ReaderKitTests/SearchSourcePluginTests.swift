import Composition
import CompositionFixtures
import Foundation
import ReaderCore
import RemoteHostContracts
import XCTest
@testable import ReaderKit

@MainActor
final class SearchSourcePluginTests: XCTestCase {
  private func names(_ store: LibraryStore) -> [String] { store.searchState.searchResults.map(\.photo.name) }

  func testATestOnlySearchSourceMountedThroughThePluginsInputIsReadByLibrarySearch() async throws {
    let root = try makeSearchLibrary(self, [
      "field." + SampleSearchSource.ext: "Notes on a quokka seen at dawn",
      "other.md": "# Other\n",
    ])
    let preferences = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
    addTeardownBlock { try? FileManager.default.removeItem(at: preferences) }
    let composition = ReaderComposition(plugins: ReaderTestHost.plugins + [SampleSearchSource.plugin], preferencesURL: preferences)
    let (store, catalog) = try await openSearchStore(self, root, composition: composition)
    defer { withExtendedLifetime(catalog) {} }
    try await searchAndSettle(store, "quokka")
    XCTAssertEqual(names(store), ["field." + SampleSearchSource.ext])
    XCTAssertEqual(store.searchState.searchResults.first?.match, .text(snippet: "Notes on a quokka seen at dawn", line: 1))

    // Without the plugin in the list, the same file is found by its name only.
    let (without, other) = try await openSearchStore(self, root)
    defer { withExtendedLifetime(other) {} }
    try await searchAndSettle(without, "quokka")
    XCTAssertEqual(names(without), [])
    try await searchAndSettle(without, "field")
    XCTAssertEqual(names(without), ["field." + SampleSearchSource.ext])

    let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Sources")
    let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?
      .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
    XCTAssertFalse(files.isEmpty)
    for url in files {
      let text = try String(contentsOf: url, encoding: .utf8)
      for name in [SampleSearchSource.sourceID, "\"\(SampleSearchSource.ext)\"", "SampleSearchSource"] {
        XCTAssertFalse(text.contains(name), "\(url.lastPathComponent) names \(name)")
      }
    }
  }

  /// On a host a source reads the walked files it reads within its plugin's declared budget, the newest first, and the
  /// search says so by the plugin's title when the budget left some unread; a source with no budget reads none.
  func testAWalkedFileIsReadOnlyWithinItsSourcesDeclaredBudget() {
    let entries = (0..<3).map { number in
      let date = Date(timeIntervalSince1970: TimeInterval(1_700_000_000 + number))
      return HostEntry(name: "n\(number).\(SampleSearchSource.ext)", path: "/tree/n\(number).\(SampleSearchSource.ext)",
                       directory: false, size: 10, modified: HostTime.format(date), date: date)
    }
    let photos = RelayRemoteClient.photos(entries, source: RemoteSearchTests.source, listingID: UUID(), parent: "/tree",
                                          rootID: UUID(), limited: false, kinds: BuiltInKinds.catalog).files
    let source = SearchTextSourceContribution(
      id: SampleSearchSource.sourceID, order: 5,
      reads: { ($0.file.name as NSString).pathExtension == SampleSearchSource.ext },
      read: { _, _ in nil })
    let budget = SearchReadBudget(source: SampleSearchSource.sourceID, title: "Sample Search", noun: "notes", files: 2, bytes: 100)
    let chosen = HostLibrarySearch.choose(photos, sources: [source], budgets: [budget])
    XCTAssertEqual(chosen.files.map(\.name), ["n2.smps", "n1.smps"])
    XCTAssertEqual(chosen.notices, ["Sample Search limit reached · 2 notes"])
    let none = HostLibrarySearch.choose(photos, sources: [source], budgets: [])
    XCTAssertTrue(none.files.isEmpty)
    XCTAssertTrue(none.notices.isEmpty)
  }

  /// The tree mobile's File Search is given (`SearchSourceTree`), as a host's library opened at its top folder: library
  /// search finds the same files by the sources' text, the sample source's file and the image whose companion holds the
  /// prompt in a folder never listed, through the host's walk and its reads; mobile's test of the same tree finds the
  /// same paths. No source's file is dropped for not being an image.
  func testTheSharedTreeOnAHostFindsTheSameFilesAsMobile() async throws {
    let root = try makeSearchLibrary(self, [:])
    let peer = SearchTreePeer()
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: peer.host, cacheRoot: root.appendingPathComponent("cache"))
    let composition = ReaderComposition(plugins: ReaderTestHost.plugins + [SampleSearchSource.plugin],
                                        preferencesURL: root.appendingPathComponent("prefs.json"),
                                        remoteSession: SessionDoubles(client))
    let (store, catalog) = try await openSearchStore(self, root, composition: composition)
    defer { withExtendedLifetime(catalog) {} }
    await store.openRemote(RemoteSearchTests.source, path: SearchTreePeer.top)
    try await waitUntil { store.remoteFolders?.reviewLibrary != nil && !store.scans.isScanning }
    for (query, paths) in SearchSourceTree.found {
      try await searchAndSettle(store, query)
      XCTAssertEqual(store.searchState.searchResults.map { String($0.photo.relativePath.dropFirst(SearchTreePeer.top.count + 1)) }, paths, query)
    }
    let reads = await peer.reads
    XCTAssertFalse(reads.contains { $0.hasSuffix(".png") }, "an image itself is never read")
    XCTAssertEqual(Set(reads), [SearchTreePeer.top + "/samples/heron.json", SearchTreePeer.top + "/notes/field." + SampleSearchSource.ext],
                   "only what a source reads, within its budget")
  }

  /// A companion that is not valid JSON is searched by its own text, as on mobile, and read once while its stamp holds:
  /// two searches read it once.
  func testACompanionThatIsNotJSONIsSearchedByItsTextAndReadOnce() async throws {
    let root = try makeSearchLibrary(self, [:])
    let peer = SearchTreePeer(["samples/egret.png": Data([0x89, 0x50, 0x4E, 0x47]),
                               "samples/egret.json": Data(#"{"prompt": "an egret on the sluice gate""#.utf8)])
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: peer.host, cacheRoot: root.appendingPathComponent("cache"))
    let composition = ReaderComposition(plugins: ReaderTestHost.plugins, preferencesURL: root.appendingPathComponent("prefs.json"),
                                        remoteSession: SessionDoubles(client))
    let (store, catalog) = try await openSearchStore(self, root, composition: composition)
    defer { withExtendedLifetime(catalog) {} }
    await store.openRemote(RemoteSearchTests.source, path: SearchTreePeer.top)
    try await waitUntil { store.remoteFolders?.reviewLibrary != nil && !store.scans.isScanning }
    for _ in 0..<2 {
      try await searchAndSettle(store, "egret sluice")
      XCTAssertEqual(store.searchState.searchResults.map(\.photo.relativePath), [SearchTreePeer.top + "/samples/egret.png"])
    }
    let reads = await peer.reads
    XCTAssertEqual(reads, [SearchTreePeer.top + "/samples/egret.json"], "read once while its stamp holds")
  }
}

/// A host holding a tree of files at `top`, `SearchSourceTree` unless told otherwise: its listings, a search walk that
/// finds no name, the walk's files and their reads, each read recorded.
private actor SearchTreePeer {
  static let top = "/tree"
  let tree: [String: Data]
  init(_ tree: [String: Data] = SearchSourceTree.files) { self.tree = tree }
  let grant = UUID()
  private(set) var reads: [String] = []
  private let modified: Int64 = 1_700_000_000 * 1_000_000_000

  nonisolated var host: RemoteHost {
    RemoteHost.doubles(
      catalog: CatalogDouble(catalog: { .fixture([RemoteSearchTests.source]) }),
      browsing: BrowsingDouble(list: { _, path, openLibrary, _ in await self.list(path, openLibrary) }),
      review: ReviewDouble(search: { _, _ in try await self.search() }, files: { _ in await self.files() },
                           read: { _, reads in await self.read(reads) }))
  }

  private var folders: [String: [String]] {
    Dictionary(grouping: tree.keys) { ($0 as NSString).deletingLastPathComponent }
      .mapValues { $0.map { ($0 as NSString).lastPathComponent }.sorted() }
  }
  private func file(_ folder: String, _ name: String) -> HostSearchFile {
    HostSearchFile(name: name, size: Int64(tree[folder + "/" + name]!.count), modified: modified,
                   inode: UInt64(abs((folder + "/" + name).hashValue) % 1_000_000))
  }
  private func list(_ path: String, _ openLibrary: Bool) -> HostListing {
    let entries: [HostEntry]
    if path == Self.top {
      entries = folders.keys.sorted().map { HostEntry(name: $0, path: Self.top + "/" + $0, directory: true, size: 0, modified: "") }
    } else {
      let folder = String(path.dropFirst(Self.top.count + 1))
      entries = (folders[folder] ?? []).map { name in
        HostEntry(name: name, path: path + "/" + name, directory: false, size: file(folder, name).size,
                  modified: "2023-11-14T22:13:20Z", fingerprint: "fixture")
      }
    }
    return HostListing(id: UUID(), entries: entries, libraryID: openLibrary && path == Self.top ? grant : nil)
  }
  private func search() throws -> HostSearchResult {
    let response: [String: Any] = ["hits": [], "files": tree.count, "folders": folders.count, "matched": 0]
    return try JSONDecoder().decode(HostSearchResult.self, from: JSONSerialization.data(withJSONObject: response))
  }
  private func files() -> HostSearchFiles {
    HostSearchFiles(folders: folders.keys.sorted().map { folder in
      HostSearchFolder(folder: folder, files: folders[folder]!.map { file(folder, $0) })
    })
  }
  private func read(_ asked: [HostSearchRead]) -> [HostSearchReadReply] {
    asked.map { read in
      reads.append(read.path)
      let data = tree[String(read.path.dropFirst(Self.top.count + 1))]
      return HostSearchReadReply(data: data, failed: data == nil ? "missing" : nil)
    }
  }
}
