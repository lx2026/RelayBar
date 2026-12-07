import DocumentReview
import RemoteFileProtocol
import SwiftData
import XCTest
@testable import ReaderKit

/// `.relaybar` holds the reader's own files, as `.frame` did for an earlier build. Neither is in any listing, count, scan
/// or search, in either kind of library, with the Comments plugin on or off; other dot names are counted and shown as
/// before.
@MainActor
final class ReservedFolderTests: XCTestCase {
  private var catalogs: [ModelContainer] = []

  private func makeStore() async throws -> (LibraryStore, URL) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderReserved-\(UUID())")
    let files = ["report.md", "notes/plan.md", ".relaybar/comments/report.md.json", "notes/.relaybar/comments/plan.md.json",
                 ".relaybar/stray.md", ".hidden.md", "notes/.relaybar/comments/inside.png", ".frame/comments/report.md.json",
                 "notes/.frame/stray.md"]
    for name in files {
      let url = root.appendingPathComponent(name)
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data("lagoon fixture".utf8).write(to: url)
    }
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    let suite = "ReaderReserved.\(UUID())", defaults = UserDefaults(suiteName: suite)!
    defaults.set(false, forKey: "localIncludesSubfolders")
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    catalogs.append(model)
    let store = LibraryStore(defaults: defaults)
    await store.start(modelContext: model.mainContext)
    await store.openRoot(root)
    for _ in 0..<400 where store.localFolders?.results[""] == nil || store.isScanning { try await Task.sleep(for: .milliseconds(5)) }
    return (store, root)
  }

  private func assertHidden(_ store: LibraryStore, _ note: String, file: StaticString = #filePath, line: UInt = #line) async throws {
    XCTAssertFalse(store.subfolders.map(\.name).contains { ReaderReservedNames.isReserved($0) }, note, file: file, line: line)
    XCTAssertEqual(store.hiddenCount(in: ""), 1, "only .hidden.md is counted: \(note)", file: file, line: line)
    store.revealHidden(in: "")
    XCTAssertEqual(Set(store.visiblePhotos.map(\.name)), [".hidden.md", "report.md"], note, file: file, line: line)
    XCTAssertEqual(Set(store.subfolders.map(\.name)), ["notes"], note, file: file, line: line)
    XCTAssertFalse(store.treeFiles(in: "").contains { ReaderReservedNames.isReserved(path: $0.relativePath) }, note, file: file, line: line)
    // Subfolders scans the whole library; nothing below .frame is found, at the top or deeper. (With a document
    // on show, turning Subfolders on refreshes only its folder, so the folder is chosen again first.)
    store.selectFolder("notes"); store.selectFolder("")
    await store.setIncludesSubfolders(true)
    for _ in 0..<400 where store.isScanningSubfolders || !store.visiblePhotos.contains(where: { $0.relativePath == "notes/plan.md" }) {
      try await Task.sleep(for: .milliseconds(5))
    }
    XCTAssertFalse(store.visiblePhotos.contains { ReaderReservedNames.isReserved(path: $0.relativePath) }, note, file: file, line: line)
    XCTAssertTrue(store.visiblePhotos.contains { $0.relativePath == "notes/plan.md" }, note, file: file, line: line)
    // The library search covers every folder by name and Markdown by text; it finds none of the reader's own files.
    for query in ["md", "lagoon"] {
      try await searchAndSettle(store, query)
      let found = Set(store.searchResults.map(\.photo.relativePath))
      XCTAssertEqual(found, ["report.md", "notes/plan.md"], "\(query): \(note)", file: file, line: line)
    }
    store.clearSearch()
    await store.setIncludesSubfolders(false)
  }

  func testTheReservedFolderIsInNoListingCountScanOrSearch() async throws {
    let (store, root) = try await makeStore()
    try await assertHidden(store, "plugin on")
    try await store.previews.setPlugin(ReaderPlugins.comments, enabled: false)
    try await assertHidden(store, "plugin off")
    // The scanners themselves leave it out.
    let rootID = UUID()
    XCTAssertFalse(try FileScanner.directory(rootURL: root, rootID: rootID, path: "").rootFolder.children.contains { ReaderReservedNames.isReserved($0.name) })
    XCTAssertFalse(try FileScanner.directory(rootURL: root, rootID: rootID, path: "notes").files.contains { ReaderReservedNames.isReserved(path: $0.relativePath) })
    XCTAssertThrowsError(try FileScanner.directory(rootURL: root, rootID: rootID, path: "notes/.relaybar/comments"))
    XCTAssertThrowsError(try FileScanner.scan(rootURL: root.appendingPathComponent(".relaybar"), rootID: rootID))
    XCTAssertThrowsError(try FileScanner.scan(rootURL: root.appendingPathComponent(".frame"), rootID: rootID))
    let scan = try FileScanner.scan(rootURL: root, rootID: rootID)
    XCTAssertFalse(scan.files.contains { ReaderReservedNames.isReserved(path: $0.relativePath) })
    await store.shutdown()
  }

  func testRemoteListingsLeaveItOut() async throws {
    let source = HostSource(id: String(repeating: "c", count: 64), name: "Fixture")
    let folders: [HostEntry] = [".relaybar", ".frame", ".cache", "notes"].map { HostEntry(name: $0, path: "/docs/" + $0, directory: true, size: 0, modified: "") }
    let files: [HostEntry] = ["report.md", ".relaybar.md"].map { HostEntry(name: $0, path: "/docs/" + $0, directory: false, size: 4, modified: "") }
    let client = RelayRemoteClient(host: HostFixture.listing(folders + files))
    for path in ["/docs/.RelayBar/comments", "/docs/.Frame/comments"] {
      do {
        _ = try await client.list(source: source, path: path)
        XCTFail("A manually entered reserved folder opened: \(path)")
      } catch { XCTAssertTrue(error.localizedDescription.contains("stores comments"), path) }
    }
    let result = try await client.list(source: source, path: "/docs")
    XCTAssertEqual(result.rootFolder.children.map(\.name).sorted(), [".cache", "notes"], "other dot folders are still listed for the Show row")
    XCTAssertEqual(result.files.map(\.name).sorted(), [".relaybar.md", "report.md"])
  }
}
