import RemoteHostContracts
import PreviewSupport
import SwiftData
import XCTest
@testable import ReaderKit

/// Library search through the store, on folders made on disk: what it covers, what matches, the results list, the
/// file on show, the filters, and what a search does to the scan and the selection.
@MainActor
final class LibrarySearchTests: XCTestCase {
  private func names(_ store: LibraryStore) -> [String] { store.searchState.searchResults.map(\.photo.name) }

  private func deepLibrary() throws -> URL {
    try makeSearchLibrary(self, [
      "top.md": "# Top\n",
      "a/b/c/deep.md": "# Deep\n\nThe lighthouse keeper\nwrites at night.\n",
      "a/mid.txt": "nothing to see",
    ])
  }

  func testChangingAndClosingLibraryClearOnlyLibrarySearch() async throws {
    let first = try makeSearchLibrary(self, ["a.md": "lamp"])
    let next = try makeSearchLibrary(self, ["b.md": "lamp"])
    let (store, catalog) = try await openSearchStore(self, first)
    defer { withExtendedLifetime(catalog) {} }
    let renderer = store.documentRenderer
    let window = QuietWindow(size: NSSize(width: 600, height: 400))
    window.contentView = renderer.webView
    defer { window.contentView = nil }
    renderer.find.open()
    renderer.find.setQuery("lamp")
    for (root, path) in [(first, "a.md"), (next, "b.md")] {
      try await searchAndSettle(store, "lamp")
      let hit = try XCTUnwrap(store.searchState.searchResults.first)
      store.searchState.openSearchResult(hit)
      renderer.show(path: path, location: .local(root))
      renderer.find.mark(store.searchState.searchMarks, path: path, location: .local(root))
      func hasMarks() async throws -> Bool {
        try await renderer.webView.evaluateJavaScript("CSS.highlights.has('reader-library-hit')",
          in: nil, contentWorld: .defaultClient) as? Bool == true
      }
      for _ in 0..<200 {
        if (try? await hasMarks()) == true { break }
        try await Task.sleep(for: .milliseconds(10))
      }
      let marked = try await hasMarks()
      XCTAssertTrue(marked)
      if root == first { await store.openRoot(next) } else { store.closeLibrary() }
      XCTAssertEqual(store.searchState.searchQuery, "")
      XCTAssertTrue(store.searchState.searchResults.isEmpty)
      XCTAssertNil(store.searchState.searchMarks)
      XCTAssertTrue(renderer.find.isOpen)
      XCTAssertEqual(renderer.find.query, "lamp")
      for _ in 0..<200 {
        if try await !hasMarks() { break }
        try await Task.sleep(for: .milliseconds(10))
      }
      let remaining = try await hasMarks()
      XCTAssertFalse(remaining)
    }
  }

  func testANeverExpandedNestedFileIsFoundByNameAndByBodyInEitherModeAndOpensWithItsWordsMarked() async throws {
    for (mode, subfolders) in [(ReaderViewMode.inspect, false), (.inspect, true), (.contactSheet, false), (.contactSheet, true)] {
      let root = try deepLibrary()
      let (store, catalog) = try await openSearchStore(self, root, subfolders: subfolders, mode: mode)
      defer { withExtendedLifetime(catalog) {} }
      XCTAssertNil(store.localFolders?.results["a/b/c"], "The tree never listed a/b/c")
      try await searchAndSettle(store, "deep")
      XCTAssertEqual(names(store), ["deep.md"], "\(mode) subfolders \(subfolders): by name")
      XCTAssertEqual(store.searchState.searchResults.first?.match, .name(.namePrefix))
      try await searchAndSettle(store, "lighthouse")
      XCTAssertEqual(names(store), ["deep.md"], "\(mode) subfolders \(subfolders): by body")
      let hit = try XCTUnwrap(store.searchState.searchResults.first)
      XCTAssertEqual(hit.match, .text(snippet: "The lighthouse keeper", line: 3))
      XCTAssertEqual(hit.folder, "a/b/c")
      if mode == .contactSheet { XCTAssertEqual(store.visiblePhotos.map(\.name), ["deep.md"], "The grid shows the results") }
      store.searchState.openSearchResult(hit)
      try await waitUntil { store.selectedPhoto?.name == "deep.md" }
      XCTAssertEqual(store.viewMode, .inspect)
      XCTAssertEqual(store.searchState.searchQuery, "lighthouse", "Choosing a result keeps the query")
      XCTAssertEqual(store.searchState.searchResults.map(\.id), [hit.id], "and the list")
      XCTAssertEqual(store.searchState.searchMarks, SearchMarks(words: ["lighthouse"], line: 3))
      XCTAssertNotNil(store.localFolders?.results["a/b/c"], "The result's folder is listed in the tree")
      XCTAssertTrue(store.localFolders?.expanded.isSuperset(of: ["a", "a/b", "a/b/c"]) == true)
      store.searchState.clearSearch()
      XCTAssertFalse(store.searchState.isSearching)
      XCTAssertNil(store.searchState.searchMarks, "The marks go with the search")
      XCTAssertEqual(store.selectedPhoto?.name, "deep.md", "The tree comes back with the file on show selected")
      await store.shutdown()
    }
  }

  func testAWordOnlyInTheBodyOfHTMLOrJSONFindsNothingButOneInItsNameFindsIt() async throws {
    let root = try makeSearchLibrary(self, [
      "page.html": "<p>beacon</p>", "data.json": #"{"beacon": true}"#, "table.csv": "beacon,1", "code.swift": "let beacon = 1",
      "notes.txt": "a beacon", "readme.md": "beacon", "beacon.html": "<p>page</p>",
    ])
    let (store, catalog) = try await openSearchStore(self, root)
    defer { withExtendedLifetime(catalog) {} }
    try await searchAndSettle(store, "beacon")
    XCTAssertEqual(names(store), ["beacon.html", "readme.md", "notes.txt"])
    XCTAssertEqual(store.searchState.searchResults.map(\.isTextMatch), [false, true, true])
    try await searchAndSettle(store, "page")
    XCTAssertEqual(names(store), ["page.html"])
    try await searchAndSettle(store, "data")
    XCTAssertEqual(names(store), ["data.json"])
  }

  func testTypingNeverChangesTheFileOnShowAndNoResultsLeavesTheReaderAsItIs() async throws {
    let root = try makeSearchLibrary(self, ["note.md": "# Note\n\nHarbor lights.", "other.md": "# Other\n"])
    let (store, catalog) = try await openSearchStore(self, root)
    defer { withExtendedLifetime(catalog) {} }
    let note = try XCTUnwrap(store.files(in: "").first { $0.name == "note.md" })
    store.showFile(note)
    XCTAssertEqual(store.selectedPhoto?.name, "note.md")
    for query in ["o", "ot", "other", "zebra"] {
      store.searchState.setSearchQuery(query)
      XCTAssertEqual(store.selectedPhoto?.name, "note.md", "Typing \(query) changed the file on show")
    }
    try await settleSearch(store)
    XCTAssertEqual(store.selectedPhoto?.name, "note.md")
    XCTAssertEqual(store.viewMode, .inspect)
    XCTAssertTrue(store.searchState.searchResults.isEmpty)
    XCTAssertEqual(store.searchState.searchSummary.line, "No results")
    XCTAssertTrue(store.mutations.canDelete, "The file on show is shown, so it can still be acted on")
    XCTAssertEqual(store.actionPhotos.map(\.name), ["note.md"])
    store.searchState.setSearchQuery("other")
    try await settleSearch(store)
    XCTAssertEqual(names(store), ["other.md"])
    XCTAssertEqual(store.selectedPhoto?.name, "note.md", "A result arriving does not open it")
    store.navigate(by: 1)
    XCTAssertEqual(store.selectedPhoto?.name, "other.md", "Next steps into the results")
    store.navigate(by: 1)
    XCTAssertEqual(store.selectedPhoto?.name, "other.md", "and through them only")
    store.searchState.clearSearch()
    XCTAssertEqual(store.selectedPhoto?.name, "other.md")
  }

  func testResultsAreRankedLimitedAndNarrowedByTheKindAndPinnedFilters() async throws {
    var files: [(String, String)] = [("harbor.png", ""), ("harbor notes.md", ""), ("old harbor.txt", ""), ("seaharbor.md", ""),
                                     ("harbor/inside.md", ""), ("story.md", "The harbor at dusk.")]
    files += (1...210).map { ("bulk/harbor-\($0).md", "") }
    let root = try makeSearchLibrary(self, KeyValuePairs(dictionaryLiteral: ("placeholder.md", "")))
    for (index, (path, text)) in files.enumerated() {
      let url = root.appendingPathComponent(path)
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(text.utf8).write(to: url)
      try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000 + Double(index))], ofItemAtPath: url.path)
    }
    let (store, catalog) = try await openSearchStore(self, root, mode: .contactSheet)
    defer { withExtendedLifetime(catalog) {} }
    try await searchAndSettle(store, "harbor")
    XCTAssertEqual(store.searchState.searchResultCount, 216)
    XCTAssertEqual(store.searchState.searchResults.count, LibrarySearchState.searchResultLimit)
    XCTAssertEqual(store.searchState.searchSummary.line, "216 results")
    XCTAssertEqual(store.searchState.searchSummary.more, "Showing the first 200 of 216. Type more to narrow the search.")
    XCTAssertEqual(Array(names(store).prefix(3)), ["harbor-210.md", "harbor-209.md", "harbor-208.md"], "Name prefixes, newest first")
    XCTAssertEqual(store.visiblePhotos.map(\.id), store.searchState.searchResults.map(\.id), "The grid shows the results in their order")
    XCTAssertTrue(store.gridFolders.isEmpty)
    XCTAssertEqual(store.kindCounts[.all], 216)
    XCTAssertEqual(store.kindCounts[.images], 1)
    store.setFileTypeFilter(.images)
    XCTAssertEqual(names(store), ["harbor.png"])
    XCTAssertEqual(store.kindCounts[.all], 216, "The chips count the results before the kind filter")
    store.setFileTypeFilter(.all)
    try await searchAndSettle(store, "harbor dusk")
    XCTAssertEqual(names(store), ["story.md"], "A word only in the text")
    XCTAssertEqual(store.searchState.searchSummary.more, nil)
    try await searchAndSettle(store, "harbor notes")
    XCTAssertEqual(names(store), ["harbor notes.md"])
    let notes = try XCTUnwrap(store.searchState.searchResults.first)
    store.updateGridSelection([notes.id], currentID: notes.id)
    store.toggleFavorite()
    store.setFilter(.notFavorited)
    XCTAssertTrue(store.searchState.searchResults.isEmpty, "Hide Pinned Items narrows the results")
    store.setFilter(.favorites)
    XCTAssertEqual(names(store), ["harbor notes.md"])
  }

  func testDotNamesSkippedFoldersTheArchiveAndCompanionsAreNotSearched() async throws {
    let root = try makeSearchLibrary(self, [
      "node_modules/pkg/beacon.md": "", ".hidden/beacon-hidden.md": "", ".beacon-dot.md": "", "build/beacon-build.md": "",
      "shot.png": "", "shot.json": #"{"prompt": "beacon"}"#, "keep/beacon-keep.md": "",
    ])
    let (store, catalog) = try await openSearchStore(self, root)
    defer { withExtendedLifetime(catalog) {} }
    try await searchAndSettle(store, "beacon")
    XCTAssertEqual(names(store), ["beacon-keep.md", "shot.png"], "The PNG matches by its companion's text with Prompt Search on")
    XCTAssertEqual(store.searchState.searchSummary.notices, ["Not searched: 2 folders (build, node_modules)."])
    try await searchAndSettle(store, "shot.json")
    XCTAssertTrue(store.searchState.searchResults.isEmpty, "A companion is not a result of its own")
    // A skipped folder opened in the tree is listed there, and still not searched.
    store.localFolders?.toggle("node_modules")
    try await waitUntil { store.localFolders?.results["node_modules"] != nil }
    try await searchAndSettle(store, "beacon-hidden")
    XCTAssertTrue(store.searchState.searchResults.isEmpty)
  }

  func testTheFirstSearchStartsTheLibraryScanInFilesModeWithSubfoldersOff() async throws {
    let root = try deepLibrary()
    let (store, catalog) = try await openSearchStore(self, root, subfolders: false, mode: .inspect)
    defer { withExtendedLifetime(catalog) {} }
    XCTAssertEqual(store.scans.libraryScan.phase, .idle, "Files mode with Subfolders off needs no scan")
    store.searchState.setSearchQuery("mid")
    XCTAssertEqual(store.scans.libraryScan.phase, .scanning)
    try await settleSearch(store)
    XCTAssertEqual(store.scans.libraryScan.phase, .finished)
    XCTAssertEqual(names(store), ["mid.txt"])
    XCTAssertEqual(store.listedFolderCountForTests, 1, "Nothing deeper was added to the tree")
  }

  func testTheLineAboveTheResultsSaysWhenALimitStoppedTheScan() async throws {
    let root = try makeSearchLibrary(self, ["one/a-note.md": "", "two/b-note.md": "", "three/c-note.md": "", "d-note.md": ""])
    let (store, catalog) = try await openSearchStore(self, root)
    defer { withExtendedLifetime(catalog) {} }
    store.scans.scanLimits = LibraryScanLimits(folders: 2, files: 100)
    try await searchAndSettle(store, "note")
    XCTAssertEqual(store.scans.libraryScan.limit, .folders(2))
    XCTAssertEqual(store.searchState.searchSummary.notices, ["Searched the first 2 folders."])
    XCTAssertEqual(store.searchState.searchResultCount, 2, "The top level and the one folder the scan reached")
  }

  func testFolderChangeEventsKeepTheSearchCurrentInFoldersOnlyTheScanListed() async throws {
    let root = try deepLibrary()
    let (store, catalog) = try await openSearchStore(self, root)
    defer { withExtendedLifetime(catalog) {} }
    try await searchAndSettle(store, "night")
    XCTAssertEqual(names(store), ["deep.md"])
    XCTAssertNil(store.localFolders?.results["a/b/c"])
    // A new file, an edit that keeps the size, a new folder and a removal, all where the tree never looked.
    let deep = root.appendingPathComponent("a/b/c")
    try Data("# Fresh\n\nnight shift".utf8).write(to: deep.appendingPathComponent("fresh.md"))
    try Data("# Deep\n\nThe lighthouse keeper\nwrites at noon.\n".utf8).write(to: deep.appendingPathComponent("deep.md"))
    try FileManager.default.createDirectory(at: deep.appendingPathComponent("d"), withIntermediateDirectories: true)
    try Data("night owl".utf8).write(to: deep.appendingPathComponent("d/owl.txt"))
    try FileManager.default.removeItem(at: root.appendingPathComponent("a/mid.txt"))
    try await waitUntil(seconds: 10) { Set(self.names(store)) == ["fresh.md", "owl.txt"] }
    try await searchAndSettle(store, "mid")
    XCTAssertTrue(store.searchState.searchResults.isEmpty, "A removed file leaves the results")
    try await searchAndSettle(store, "noon")
    XCTAssertEqual(names(store), ["deep.md"], "An edited file is read again")
  }

  func testAFileOperationRemovesItsFilesFromTheResultsAtOnce() async throws {
    let root = try makeSearchLibrary(self, ["one-marker.md": "", "two-marker.md": ""])
    let (store, catalog) = try await openSearchStore(self, root, mode: .contactSheet)
    defer { withExtendedLifetime(catalog) {} }
    try await searchAndSettle(store, "marker")
    let one = try XCTUnwrap(store.searchState.searchResults.first { $0.photo.name == "one-marker.md" })
    store.updateGridSelection([one.id], currentID: one.id)
    XCTAssertEqual(store.actionPhotos.map(\.name), ["one-marker.md"])
    await store.mutations.archiveSelection()
    XCTAssertEqual(names(store), ["two-marker.md"])
  }

  func testNothingHiddenCanBeActedOnWhileSearching() async throws {
    let root = try makeSearchLibrary(self, ["alpha-one.md": "", "bravo.md": "", "alpha-two.md": ""])
    let (store, catalog) = try await openSearchStore(self, root, mode: .contactSheet)
    defer { withExtendedLifetime(catalog) {} }
    let all = store.visiblePhotos
    XCTAssertEqual(all.count, 3)
    store.updateGridSelection(Set(all.map(\.id)), currentID: all.first?.id)
    try await searchAndSettle(store, "alpha")
    XCTAssertEqual(Set(store.actionPhotos.map(\.name)), ["alpha-one.md", "alpha-two.md"], "Icons mode acts on the results only")
    XCTAssertEqual(store.selectionCountLabel, "2 selected")
    store.searchState.clearSearch()
    XCTAssertEqual(store.actionPhotos.count, 3, "The checked files the search did not show are still checked when it ends")
    try await searchAndSettle(store, "alpha")
    // Select mode in Files mode: a checked file the results do not show is not a target.
    let bravo = try XCTUnwrap(all.first { $0.name == "bravo.md" })
    store.setViewMode(.inspect)
    store.toggleSelectMode()
    store.inspect(bravo)
    store.toggleCurrentSelection()
    XCTAssertTrue(store.actionPhotos.allSatisfy { $0.name != "bravo.md" })
  }
}

extension LibraryStore {
  /// How many folders the tree has listed, for the tests.
  var listedFolderCountForTests: Int { localFolders?.results.count ?? 0 }
}
