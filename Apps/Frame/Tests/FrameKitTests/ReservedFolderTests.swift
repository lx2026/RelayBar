import DocumentReview
import BridgeProtocol
import SwiftData
import XCTest
@testable import FrameKit

/// `.frame` holds Frame's own files. It is in no listing, count, scan or search, in either kind of library, with the
/// Comments plugin on or off; other dot names are counted and shown as before.
@MainActor
final class ReservedFolderTests: XCTestCase {
  private var catalogs: [ModelContainer] = []

  private func makeStore() async throws -> (LibraryStore, URL) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("FrameReserved-\(UUID())")
    let files = ["report.md", "notes/plan.md", ".frame/comments/report.md.json", "notes/.frame/comments/plan.md.json",
                 ".frame/stray.md", ".hidden.md", "notes/.frame/comments/inside.png"]
    for name in files {
      let url = root.appendingPathComponent(name)
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data("lagoon fixture".utf8).write(to: url)
    }
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    let suite = "FrameReserved.\(UUID())", defaults = UserDefaults(suiteName: suite)!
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
    XCTAssertFalse(store.subfolders.map(\.name).contains(".frame"), note, file: file, line: line)
    XCTAssertEqual(store.hiddenCount(in: ""), 1, "only .hidden.md is counted: \(note)", file: file, line: line)
    store.revealHidden(in: "")
    XCTAssertEqual(Set(store.visiblePhotos.map(\.name)), [".hidden.md", "report.md"], note, file: file, line: line)
    XCTAssertEqual(Set(store.subfolders.map(\.name)), ["notes"], note, file: file, line: line)
    XCTAssertFalse(store.treeFiles(in: "").contains { FrameReservedNames.isReserved(path: $0.relativePath) }, note, file: file, line: line)
    // Subfolders scans the whole library; nothing below .frame is found, at the top or deeper. (With a document
    // on show, turning Subfolders on refreshes only its folder, so the folder is chosen again first.)
    store.selectFolder("notes"); store.selectFolder("")
    await store.setIncludesSubfolders(true)
    for _ in 0..<400 where store.isScanningSubfolders || !store.visiblePhotos.contains(where: { $0.relativePath == "notes/plan.md" }) {
      try await Task.sleep(for: .milliseconds(5))
    }
    XCTAssertFalse(store.visiblePhotos.contains { FrameReservedNames.isReserved(path: $0.relativePath) }, note, file: file, line: line)
    XCTAssertTrue(store.visiblePhotos.contains { $0.relativePath == "notes/plan.md" }, note, file: file, line: line)
    // The library search covers every folder by name and Markdown by text; it finds none of Frame's own files.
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
    try await store.previews.setPlugin(FramePlugins.comments, enabled: false)
    try await assertHidden(store, "plugin off")
    // The scanners themselves leave it out.
    let rootID = UUID()
    XCTAssertFalse(try FileScanner.directory(rootURL: root, rootID: rootID, path: "").rootFolder.children.contains { $0.name == ".frame" })
    XCTAssertFalse(try FileScanner.directory(rootURL: root, rootID: rootID, path: "notes").files.contains { FrameReservedNames.isReserved(path: $0.relativePath) })
    XCTAssertThrowsError(try FileScanner.directory(rootURL: root, rootID: rootID, path: "notes/.frame/comments"))
    XCTAssertThrowsError(try FileScanner.scan(rootURL: root.appendingPathComponent(".frame"), rootID: rootID))
    let scan = try FileScanner.scan(rootURL: root, rootID: rootID)
    XCTAssertFalse(scan.files.contains { FrameReservedNames.isReserved(path: $0.relativePath) })
    await store.shutdown()
  }

  func testRemoteListingsLeaveItOut() async throws {
    let source = BridgeSource(id: String(repeating: "c", count: 64), name: "Fixture")
    let client = RelayRemoteClient(transport: { request in
      var response = BridgeResponse(); response.listingID = UUID()
      response.entries = [".frame", ".cache", "notes"].map { BridgeEntry(name: $0, path: "/docs/" + $0, directory: true, size: 0, modified: "") }
        + ["report.md", ".frame.md"].map { BridgeEntry(name: $0, path: "/docs/" + $0, directory: false, size: 4, modified: "") }
      return request.operation == "list" ? response : BridgeResponse()
    })
    do {
      _ = try await client.list(source: source, path: "/docs/.Frame/comments")
      XCTFail("A manually entered reserved folder opened")
    } catch { XCTAssertTrue(error.localizedDescription.contains("stores comments")) }
    let result = try await client.list(source: source, path: "/docs")
    XCTAssertEqual(result.rootFolder.children.map(\.name).sorted(), [".cache", "notes"], "other dot folders are still listed for the Show row")
    XCTAssertEqual(result.files.map(\.name).sorted(), [".frame.md", "report.md"])
  }
}
