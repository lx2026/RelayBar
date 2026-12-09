import Composition
import Foundation
import ReaderCore
import SwiftData
import XCTest
@testable import ReaderKit

/// The test-only plugin mounted through the reader's own plugins input, as RelayBar mounts its list
/// (`RelayBarComposition.readerPlugins`): a file of its kind is listed with the plugin's chip, words and icon, and
/// counted under its group. Opening it in the plugin's own viewer needs the stage to take viewers that plugins
/// contribute (Task 120, design §3, stage step 2); until then that check is an expected failure.
@MainActor
final class TestPluginMountTests: XCTestCase {
  private func openLibrary(plugins: [Plugin], files: [String: Data]) async throws -> LibraryStore {
    let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let root = temporary.appendingPathComponent("Plugin")
    addTeardownBlock { try? FileManager.default.removeItem(at: temporary) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    for (name, data) in files { try data.write(to: root.appendingPathComponent(name)) }
    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    addTeardownBlock { withExtendedLifetime(model) {} }
    let id = UUID()
    let bookmark = try root.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    model.mainContext.insert(LibraryRootRecord(id: id, displayName: root.lastPathComponent, bookmarkData: bookmark))
    try model.mainContext.save()
    let suite = "TestPluginMount.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    let preferences = temporary.appendingPathComponent("preferences.json")
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let store = LibraryStore(defaults: defaults,
                             previews: ReaderComposition(plugins: plugins, preferencesURL: preferences).startingWith(subfolders: false))
    await store.start(modelContext: model.mainContext)
    addTeardownBlock { await store.shutdown() }
    await store.openRecent(id)
    return store
  }

  func testAFileOfATestOnlyPluginsKindIsListedAsThatKind() async throws {
    let name = "notes." + SampleKindPlugin.ext
    let added = "picture." + SampleKindPlugin.addedExt
    let files = [name: Data("sample".utf8), "plain.txt": Data("text".utf8), added: Data("picture".utf8)]
    let store = try await openLibrary(plugins: ReaderTestHost.plugins + [SampleKindPlugin.plugin], files: files)
    try await waitUntil(seconds: 10) { store.photos.contains { $0.name == name } }
    let file = try XCTUnwrap(store.photos.first { $0.name == name })
    XCTAssertEqual(file.kind, SampleKindPlugin.kind.id)
    XCTAssertEqual(file.kindChip, "SMPL")
    XCTAssertEqual(file.kindDescription, "SMPL sample")
    XCTAssertEqual(file.facts.symbol, "testtube.2")
    XCTAssertEqual(file.facts.listGlyph, "testtube.2")
    XCTAssertTrue(FileTypeFilter.documents.includes(file))
    XCTAssertEqual(store.previews.kinds.kind(forExtension: SampleKindPlugin.ext), SampleKindPlugin.kind.id)
    // The plugin's addition to the image kind lists its file as an image in the folder's rows.
    try await waitUntil(seconds: 10) { store.photos.contains { $0.name == added } }
    XCTAssertEqual(store.photos.first { $0.name == added }?.kind, "image")

    // Opening it: the stage still chooses among its own four viewers, so the plugin's viewer is not the one shown.
    store.showFile(file)
    XCTExpectFailure("Task 120 stage step 2 (design §3): the stage shows a viewer a plugin contributes") {
      XCTAssertEqual(store.selectedPhoto?.viewer.rawValue, SampleKindPlugin.viewer.rawValue)
    }

    // Without the plugin in the list, the same file is another file.
    let without = try await openLibrary(plugins: ReaderTestHost.plugins, files: files)
    try await waitUntil(seconds: 10) { without.photos.contains { $0.name == name } }
    XCTAssertEqual(without.photos.first { $0.name == name }?.kind, .file)

    // What the file shows is read from the catalog of the mounted plugins: the same facts the reader's catalog gives.
    XCTAssertTrue(file.facts === store.previews.kinds.facts(forName: name), "the mounted catalog's facts")

    try assertNoProductionCodeReadsTheBuiltInCatalogAlone()
    try SampleKindPlugin.assertNoProductionFileNamesIt(
      sources: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources"))
  }

  /// No production code builds or reads a catalog of the built-in extensions alone: every answer about a file's kind
  /// comes from the catalog of the plugins the reader mounts (`ReaderComposition.kinds`).
  private func assertNoProductionCodeReadsTheBuiltInCatalogAlone() throws {
    let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Sources")
    let files = (FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? [])
      .filter { $0.pathExtension == "swift" }
    XCTAssertGreaterThan(files.count, 30)
    let reads = try files.filter { url in
      let text = try String(contentsOf: url, encoding: .utf8)
      return text.range(of: #"BuiltInKinds\.catalog|KindCatalog\(extensions:\s*BuiltInKinds"#, options: .regularExpression) != nil
    }.map(\.lastPathComponent)
    XCTAssertEqual(reads, [], "production code reads the built-in catalog alone")
  }
}
