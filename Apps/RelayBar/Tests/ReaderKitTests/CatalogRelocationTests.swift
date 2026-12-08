import SwiftData
import XCTest
@testable import ReaderKit

/// A folder carried over from the reader's earlier, separate app is kept by that app's bookmark, which the catalog's
/// own form does not resolve. It is found again the first time it is used and kept in the catalog's form from then
/// on; one that cannot be found stays unavailable until it can be. Each outcome is told once per root, in fixed words.
@MainActor
final class CatalogRelocationTests: XCTestCase {
  private final class Lines { var all: [String] = [] }

  /// Replaces the system log for this test and gives back what is told.
  private func capture() -> Lines {
    let lines = Lines(), saved = ReaderCatalogStore.rootLog
    ReaderCatalogStore.rootLog = { lines.all.append($0) }
    addTeardownBlock { @MainActor in ReaderCatalogStore.rootLog = saved }
    return lines
  }
  private func folder(_ name: String) throws -> URL {
    let parent = FileManager.default.temporaryDirectory.appendingPathComponent("CatalogRelocation-\(UUID())", isDirectory: true)
    let folder = parent.appendingPathComponent(name, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("fixture".utf8).write(to: folder.appendingPathComponent("cover.png"))
    addTeardownBlock { try? FileManager.default.removeItem(at: parent) }
    return folder
  }
  /// A reader whose catalog holds one root, kept by `bookmark`, before it starts.
  private func reader(root id: UUID, name: String, bookmark: Data) async throws -> (LibraryStore, ReaderCatalogFeature, LibraryRootRecord) {
    let suite = "CatalogRelocation.\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let container = try ModelContainer(for: ReaderCatalogStore.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let record = LibraryRootRecord(id: id, displayName: name, bookmarkData: bookmark)
    container.mainContext.insert(record)
    try container.mainContext.save()
    let store = LibraryStore(defaults: defaults)
    await store.start(modelContext: container.mainContext)
    addTeardownBlock { _ = container; await store.shutdown() }
    return (store, try XCTUnwrap(store.previews.library.catalog), record)
  }
  private func path(_ url: URL?) -> String? { url?.resolvingSymlinksInPath().standardizedFileURL.path }
  /// Resolves in the catalog's own form only.
  private func catalogForm(_ bookmark: Data) throws -> URL {
    var stale = false
    return try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
  }

  func testAFolderFromTheEarlierAppIsFoundOnFirstUseAndKeptInTheCatalogsFormAfter() async throws {
    let lines = capture()
    let folder = try folder("Studio Shots"), earlier = try folder.bookmarkData(), id = UUID()
    XCTAssertThrowsError(try catalogForm(earlier), "the catalog's own form does not resolve the earlier app's bookmark")

    // The start page lists the recent folders: the first use.
    let (store, catalog, record) = try await reader(root: id, name: "Studio Shots", bookmark: earlier)
    let recent = try XCTUnwrap(store.recentFolders.first)
    XCTAssertEqual(path(recent.path.map(URL.init(fileURLWithPath:))), path(folder))
    XCTAssertTrue(recent.available)
    XCTAssertEqual(lines.all, ["root result=relocated"])
    XCTAssertNotEqual(record.bookmarkData, earlier, "the bookmark is remade")
    XCTAssertEqual(path(try catalogForm(record.bookmarkData)), path(folder), "and resolves in the catalog's own form")

    // From then on the catalog's form resolves it, and nothing more is told.
    let remade = record.bookmarkData
    XCTAssertEqual(try catalog.recents().first?.available, true)
    await store.openRecent(id)
    XCTAssertEqual(path(store.rootURL), path(folder))
    XCTAssertEqual(record.bookmarkData, remade)
    XCTAssertEqual(lines.all, ["root result=relocated"])
  }

  func testAFolderThatCannotBeFoundStaysUnavailableAndIsFoundOnceItIsThere() async throws {
    let lines = capture()
    let folder = try folder("Moved Away"), earlier = try folder.bookmarkData(), id = UUID()
    try FileManager.default.removeItem(at: folder)

    let (_, catalog, record) = try await reader(root: id, name: "Moved Away", bookmark: earlier)
    let missing = try XCTUnwrap(try catalog.recents().first)
    XCTAssertEqual(missing.parentPath, "Location unavailable")
    XCTAssertFalse(missing.available)
    XCTAssertNil(missing.path)
    _ = try catalog.recents()
    XCTAssertEqual(lines.all, ["root result=unreadable"], "told once however often it is listed")
    XCTAssertEqual(record.bookmarkData, earlier, "the bookmark is kept until the folder is found")

    // The folder comes back where it was: it is found at its next use and remade in the catalog's form.
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let found = try XCTUnwrap(try catalog.recents().first)
    XCTAssertEqual(path(found.path.map(URL.init(fileURLWithPath:))), path(folder))
    XCTAssertTrue(found.available)
    XCTAssertEqual(lines.all, ["root result=unreadable", "root result=relocated"])
    XCTAssertEqual(path(try catalogForm(record.bookmarkData)), path(folder))
  }

  /// A bookmark nothing can be read from keeps its record, is listed as unavailable and is told once.
  func testABookmarkThatCannotBeReadIsUnavailable() async throws {
    let lines = capture()
    let (_, catalog, record) = try await reader(root: UUID(), name: "Broken Drive", bookmark: Data("not a bookmark".utf8))
    XCTAssertEqual(try catalog.recents().first?.parentPath, "Location unavailable")
    XCTAssertEqual(record.bookmarkData, Data("not a bookmark".utf8))
    XCTAssertEqual(lines.all, ["root result=unreadable"])
  }
}
