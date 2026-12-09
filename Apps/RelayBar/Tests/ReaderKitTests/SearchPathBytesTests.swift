import DocumentReview
import PreviewSupport
import RemoteHostContracts
import XCTest
@testable import ReaderKit

/// Search, Open Quickly and the start page with a host's names that start with a combining mark. "/" and the mark after
/// it are one Swift character, so a root cut off by character count misses such a name or takes its mark away.
@MainActor
final class SearchPathBytesTests: XCTestCase {
  private let mark = "\u{301}"

  /// A host file with the identity the reader gives it, so Open Quickly finds it again.
  nonisolated private static func item(_ path: String) -> PhotoItem {
    let name = (path as NSString).lastPathComponent
    let rootID = RelayRemoteClient.rootID(RemoteSearchTests.source.id)
    var photo = PhotoItem(id: FavoriteRecord.makeKey(rootID: rootID, relativePath: path), rootID: rootID,
                          url: URL(fileURLWithPath: "/fixture" + path), relativePath: path,
                          folderRelativePath: (path as NSString).deletingLastPathComponent, name: name, format: .markdown,
                          fileSize: 10, createdAt: nil, modifiedAt: nil, fileIdentifier: nil, companions: [])
    photo.remote = RemoteAssetReference(source: RemoteSearchTests.source, listingID: UUID(),
      entry: HostEntry(name: name, path: path, directory: false, size: 10, modified: "2026-11-01T00:00:00Z"), companions: [])
    return photo
  }

  private func store(_ custom: RemoteFolderIndex.Loader? = nil) async -> LibraryStore {
    let mark = mark
    let suite = "ReaderSearchPathBytes.\(UUID())"
    let defaults = UserDefaults(suiteName: suite)!
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let loader: RemoteFolderIndex.Loader = { _, path in
      let files: [PhotoItem], children: [FolderNode]
      if path.isSamePath("/lib") {
        files = [Self.item("/lib/x.md"), Self.item("/lib/" + mark + "x.md")]
        children = [FolderNode(id: "/lib/" + mark + "d", name: mark + "d", relativePath: "/lib/" + mark + "d", photoCount: 0, children: [])]
      } else if path.isSamePath("/lib/" + mark + "d") {
        files = [Self.item("/lib/" + mark + "d/y.md")]
        children = []
      } else { files = []; children = [] }
      return ScanResult(photos: files, rootFolder: FolderNode(id: path, name: path, relativePath: path, photoCount: files.count, children: children))
    }
    let session = SessionDoubles(library: FixtureRemoteLibrary(loader: custom ?? loader))
    let store = LibraryStore(defaults: defaults, previews: ReaderComposition(remoteSession: session))
    addTeardownBlock { await store.shutdown() }
    return store
  }

  func testLibrarySearchFindsAndOpensAHostFileInAFolderThatStartsWithAMark() async throws {
    let store = await store()
    await store.openRemote(RemoteSearchTests.source, path: "/lib")
    store.setRemoteFolderExpanded("/lib/" + mark + "d", true)
    try await waitUntil { store.remoteFolders?.cachedFiles(at: "/lib/" + self.mark + "d") != nil }

    try await searchAndSettle(store, "md")
    let hits = store.searchState.searchResults
    XCTAssertEqual(Set(hits.map(\.photo.relativePath.pathKey)),
                   Set(["/lib/x.md", "/lib/" + mark + "x.md", "/lib/" + mark + "d/y.md"].map(\.pathKey)))
    let below = try XCTUnwrap(hits.first { $0.photo.name == "y.md" })
    XCTAssertTrue(below.folder.isSamePath(mark + "d"), "The folder is shown within the library under its own name")
    store.searchState.openSearchResult(below)
    try await waitUntil { store.selectedPhoto?.relativePath.isSamePath("/lib/" + self.mark + "d/y.md") == true }
  }

  func testOpenQuicklyListsAndOpensAHostNameThatStartsWithAMark() async throws {
    let store = await store()
    await store.openRemote(RemoteSearchTests.source, path: "/lib")
    store.setRemoteFolderExpanded("/lib/" + mark + "d", true)
    try await waitUntil { store.remoteFolders?.cachedFiles(at: "/lib/" + self.mark + "d") != nil }
    let rows = try await store.searchState.quickOpenRows("md")
    let files = rows.filter { $0.section == "Files" }
    XCTAssertEqual(Set(files.map(\.title.pathKey)), Set(["x.md", mark + "x.md", "y.md"].map(\.pathKey)))
    let marked = try XCTUnwrap(files.first { $0.title.isSamePath(mark + "x.md") })
    guard case .file(let path) = marked.destination else { return XCTFail("Not a file row") }
    XCTAssertTrue(path.isSamePath("/lib/" + mark + "x.md"))
    store.openQuickRow(marked)
    try await waitUntil { store.selectedPhoto?.relativePath.isSamePath("/lib/" + self.mark + "x.md") == true }
    let folders = try await store.searchState.quickOpenRows(mark + "d")
    let folder = try XCTUnwrap(folders.first { $0.section == "Folders" })
    guard case .folder(let opened) = folder.destination else { return XCTFail("Not a folder row") }
    XCTAssertTrue(opened.isSamePath("/lib/" + mark + "d"))
  }

  func testTheStartPageShowsARememberedHostFileUnderItsOwnName() {
    let row = QuickOpenRow(id: "remote:lib", title: "lib", detail: "/lib", section: "Recent Folders", symbol: "folder",
                           destination: .choose, prepared: SearchMatching.Candidate(name: "lib", path: "/lib"))
    let library = StartLibrary(row: row, library: .local(UUID()), key: "lib",
                               files: ["/lib/" + mark + "d/y.md", "/lib/" + mark + "x.md"], prefix: "/lib/")
    let files = StartPage.content("", libraries: [library], hosts: [], expanded: false).rows.filter { $0.section == "Recent Files" }
    XCTAssertEqual(files.map(\.title.pathKey), ["y.md", mark + "x.md"].map(\.pathKey))
    XCTAssertEqual(files.map(\.detail.pathKey), [mark + "d", ""].map(\.pathKey), "Each shows its own folder")
  }

  /// U+093F is a mark that folding keeps, so the folded path still has "/" and the mark as one character.
  func testTheMatcherCutsTheRootOffAHostPathByByte() {
    let vowel = "\u{93F}"
    let candidate = SearchMatching.Candidate(name: vowel + "x.md", path: "/lib/" + vowel + "x.md")
    let relative = candidate.below(foldedPrefix: SearchMatching.fold("/lib/"))
    XCTAssertTrue(relative.path.isSamePath(SearchMatching.fold(vowel + "x.md")), "The path within the library is matched")
    XCTAssertNil(relative.quickRank(SearchMatching.Query("lib")!), "The root is not matched as part of the path")
  }

  /// Two folders on a host whose names differ only in Unicode spelling are two folders: each is listed for itself,
  /// and removing a file from one leaves the other's file of the same spelling-equivalent name in its listing.
  func testTwoHostFoldersSpelledDifferentlyKeepTheirOwnListings() async throws {
    let composed = "/lib/caf\u{e9}", combining = "/lib/cafe\u{301}"
    let tree = RemoteFolderIndex(source: RemoteSearchTests.source, path: "/lib") { _, path in
      let files = path.isSamePath(composed) ? [Self.item(composed + "/\u{e9}.md")]
        : path.isSamePath(combining) ? [Self.item(combining + "/e\u{301}.md")] : []
      return ScanResult(photos: files, rootFolder: FolderNode(id: path, name: path, relativePath: path, photoCount: files.count, children: []))
    }
    let first = try await tree.load(composed), second = try await tree.load(combining)
    XCTAssertTrue(try XCTUnwrap(first.files.first).relativePath.isSamePath(composed + "/\u{e9}.md"))
    XCTAssertTrue(try XCTUnwrap(second.files.first).relativePath.isSamePath(combining + "/e\u{301}.md"),
                  "The second folder was served the first one's listing")
    tree.remove(first.files)
    XCTAssertEqual(tree.files(at: composed).count, 0)
    XCTAssertEqual(tree.files(at: combining).map(\.relativePath.pathKey), [(combining + "/e\u{301}.md").pathKey])
  }

  /// A host folder holding one name in both Unicode spellings (review of item 10). Swift's `==` takes the two paths as
  /// one, and so do a row's id, the palette's selection and the store's file ids; until those are byte-exact, Open
  /// Quickly offers one row for the two, the first listed, as before item 10, and that row opens the file it shows.
  func testOpenQuicklyOffersOneRowForTwoSpellingsOfANameAndOpensTheOneItShows() async throws {
    let composed = "/lib/caf\u{e9}.md", combining = "/lib/cafe\u{301}.md"
    let store = await store { _, path in
      let files = path.isSamePath("/lib") ? [Self.item(composed), Self.item(combining)] : []
      return ScanResult(photos: files, rootFolder: FolderNode(id: path, name: path, relativePath: path, photoCount: files.count, children: []))
    }
    await store.openRemote(RemoteSearchTests.source, path: "/lib")
    try await waitUntil { store.remoteFolders?.cachedFiles(at: "/lib") != nil }
    let rows = try await store.searchState.quickOpenRows("caf")
    XCTAssertEqual(rows.count, Set(rows.map(\.id)).count, "Every row's id is its own")
    let files = rows.filter { $0.section == "Files" }
    XCTAssertEqual(files.count, 1, "One row for the two spellings")
    let row = try XCTUnwrap(files.first)
    guard case .file(let path) = row.destination else { return XCTFail("Not a file row") }
    XCTAssertTrue(path.isSamePath(composed), "The first listed, as before item 10")
    XCTAssertTrue(row.id.isSamePath("item:" + path))
    store.openQuickRow(row)
    try await waitUntil { store.selectedPhoto.map { $0.relativePath.isSamePath(path) } == true }
  }
}
