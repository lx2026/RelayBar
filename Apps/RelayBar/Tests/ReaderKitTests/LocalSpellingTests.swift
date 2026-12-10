import Darwin
import DocumentReview
import XCTest
@testable import ReaderKit

/// Folders on this Mac reached by either Unicode spelling of their name (review of item 10). APFS takes two canonically
/// equivalent spellings as one name but returns the spelling the name was made with, so a folder Finder made in
/// decomposed form can be reached composed, as a Markdown link typed on a keyboard spells it. The file list's folder
/// filters on this Mac accept such a folder by byte or, failing that, by character, as they did before item 10.
@MainActor
final class LocalSpellingTests: XCTestCase {
  /// Each folder as made on disk (decomposed, as Finder and older volumes store it) and as typed (composed).
  private static let folders: [(disk: String, typed: String, tag: String)] = [
    ("Cafe\u{301}", "Caf\u{e9}", "accent"),
    ("\u{304B}\u{3099}\u{304F}", "\u{304C}\u{304F}", "kana"),
  ]

  /// Makes a folder and file under the exact bytes given; Foundation's paths would choose a spelling of their own.
  private static func make(_ root: URL, _ relative: String, folder: Bool) throws {
    let path = root.path + "/" + relative
    if folder {
      guard mkdir(path, 0o755) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    } else {
      let descriptor = open(path, O_CREAT | O_WRONLY | O_TRUNC, 0o644)
      guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
      let text = Array("# \(relative)\n\nText.\n".utf8)
      _ = text.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
      close(descriptor)
    }
  }

  private func library() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderSpelling-\(UUID())")
      .resolvingSymlinksInPath().standardizedFileURL
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    try Self.make(root, "top.md", folder: false)
    for folder in Self.folders + [("plain", "plain", "plain")] {
      try Self.make(root, folder.disk, folder: true)
      try Self.make(root, folder.disk + "/alpha\(folder.tag).md", folder: false)
      try Self.make(root, folder.disk + "/sub", folder: true)
      try Self.make(root, folder.disk + "/sub/beta\(folder.tag).md", folder: false)
    }
    // The disk keeps the spelling it was given.
    let listed = try FileManager.default.contentsOfDirectory(atPath: root.path)
    for folder in Self.folders { XCTAssertTrue(listed.contains { $0.isSamePath(folder.disk) }, folder.tag) }
    return root
  }

  private func openLibrary() async throws -> LibraryStore {
    let root = try library()
    let (store, _) = try await openSearchStore(self, root, subfolders: true, mode: .contactSheet)
    try await waitUntil(seconds: 10) { store.scans.libraryScan.phase == .finished && !store.scans.isScanningSubfolders }
    return store
  }

  private func names(_ store: LibraryStore) -> Set<String> { Set(store.visiblePhotos.map(\.name)) }

  func testWithSubfoldersOnAFolderListsItsFilesByEitherSpellingThroughTheTree() async throws {
    let store = try await openLibrary()
    for folder in Self.folders {
      for spelling in [folder.disk, folder.typed] {
        store.selectFolder(spelling)
        try await waitUntil(seconds: 10, failing: "\(folder.tag) by \(spelling.isSamePath(folder.disk) ? "disk" : "typed") spelling") {
          store.localFolders?.results[spelling] != nil && !store.scans.isScanningSubfolders
            && self.names(store) == ["alpha\(folder.tag).md", "beta\(folder.tag).md"]
        }
        try await searchAndSettle(store, "beta\(folder.tag)")
        XCTAssertEqual(store.searchState.searchResults.map(\.photo.name), ["beta\(folder.tag).md"], "\(folder.tag): found by search")
        store.searchState.clearSearch()
      }
    }
  }

  func testWithSubfoldersOnAFolderReachedThroughALinkListsItsFiles() async throws {
    let store = try await openLibrary()
    for folder in Self.folders {
      for spelling in [folder.typed, folder.disk] {
        store.selectFolder("")
        store.openDocumentLink(spelling + "/alpha\(folder.tag).md")
        try await waitUntil(seconds: 10, failing: "\(folder.tag): the link opens") {
          store.selectedPhoto?.name == "alpha\(folder.tag).md" && !store.scans.isScanningSubfolders
        }
        XCTAssertTrue(store.selectedFolderPath == folder.disk, "\(folder.tag): the folder on show, in one spelling or the other")
        try await waitUntil(seconds: 10, failing: "\(folder.tag) through a \(spelling.isSamePath(folder.disk) ? "disk" : "typed") link: \(names(store))") {
          self.names(store) == ["alpha\(folder.tag).md", "beta\(folder.tag).md"]
        }
        try await searchAndSettle(store, "beta\(folder.tag)")
        XCTAssertEqual(store.searchState.searchResults.map(\.photo.name), ["beta\(folder.tag).md"], "\(folder.tag): found by search")
        store.searchState.clearSearch()
      }
    }
  }

  func testOpenQuicklyListsEachFolderOnceAfterItWasReachedByTheOtherSpelling() async throws {
    let store = try await openLibrary()
    for folder in Self.folders {
      store.openDocumentLink(folder.typed + "/alpha\(folder.tag).md")
      try await waitUntil(seconds: 10) { store.selectedPhoto?.name == "alpha\(folder.tag).md" }
      store.selectFolder("")
      try await waitUntil(seconds: 10) { !store.scans.isScanningSubfolders }
      let rows = try await store.searchState.quickOpenRows(folder.typed).filter { $0.section == "Folders" && $0.title == folder.typed }
      XCTAssertEqual(rows.count, 1, "\(folder.tag): \(rows.map(\.id))")
    }
  }

  /// A folder deleted below a folder only the whole-library scan listed: the change events relist it and it is dropped
  /// with its files, for every spelling of name.
  func testDeletingAFolderTheScanListedTakesItsFilesOutOfTheListAndSearch() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderSpelling-\(UUID())")
      .resolvingSymlinksInPath().standardizedFileURL
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    try Self.make(root, "top.md", folder: false)
    try Self.make(root, "outer", folder: true)
    let all = [("plain", "plain", "plain")] + Self.folders
    for folder in all {
      try Self.make(root, "outer/" + folder.disk, folder: true)
      try Self.make(root, "outer/" + folder.disk + "/alpha\(folder.tag).md", folder: false)
      try Self.make(root, "outer/" + folder.disk + "/sub", folder: true)
      try Self.make(root, "outer/" + folder.disk + "/sub/beta\(folder.tag).md", folder: false)
    }
    let (store, _) = try await openSearchStore(self, root, subfolders: true, mode: .contactSheet)
    try await waitUntil(seconds: 10) { store.scans.libraryScan.phase == .finished && !store.scans.isScanningSubfolders }
    XCTAssertNil(store.localFolders?.results["outer"], "Only the scan lists the parent")
    for folder in all {
      try await waitUntil(seconds: 10) { self.names(store).contains("beta\(folder.tag).md") }
      try FileManager.default.removeItem(atPath: root.path + "/outer/" + folder.disk)
      try await waitUntil(seconds: 15, failing: "\(folder.tag): \(names(store))") {
        !self.names(store).contains("alpha\(folder.tag).md") && !self.names(store).contains("beta\(folder.tag).md")
      }
      try await searchAndSettle(store, "beta\(folder.tag)")
      XCTAssertEqual(store.searchState.searchResults.count, 0, "\(folder.tag): gone from search")
      store.searchState.clearSearch()
    }
  }

  /// The scan index drops a gone folder and everything below it whichever spelling the change gives, as it did before
  /// item 10: the file system and its change events can spell one folder on this Mac two ways.
  func testTheScanIndexDropsAGoneFolderNamedInTheOtherSpelling() throws {
    for folder in Self.folders {
      let index = LibraryScanIndex(), rootID = UUID()
      index.reset(rootID: rootID)
      var batch = LibraryScanBatch()
      batch.folders = [
        ScannedFolder(path: folder.disk, files: [], children: [folder.disk + "/sub"]),
        ScannedFolder(path: folder.disk + "/sub", files: [], children: []),
      ]
      batch.skipped = [folder.disk + "/node_modules"]
      index.install(batch)
      XCTAssertEqual(index.listedFolders.count, 2)
      var gone = LibraryScanBatch()
      gone.gone = [folder.typed]
      index.install(gone)
      XCTAssertEqual(index.listedFolders.count, 0, folder.tag)
      XCTAssertTrue(index.skipped.isEmpty, folder.tag)
    }
  }
}
