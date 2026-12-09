import Foundation
import ReaderCore
import SwiftData
import XCTest
@testable import ReaderKit
@testable import ReaderViews

/// The test-only plugin mounted through the reader's own plugins input, as RelayBar mounts its list
/// (`RelayBarComposition.readerPlugins`): a file of its kind is listed with the plugin's chip, words and icon, and
/// counted under its group. Opening it in the plugin's own viewer needs the stage to take viewers that plugins
/// contribute (Task 120, design §3, stage step 2); until then that check is an expected failure.
@MainActor
final class TestPluginMountTests: XCTestCase {
  private func openLibrary(plugins: [ReaderPlugin], files: [String: Data]) async throws -> LibraryStore {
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
    let files = [name: Data("sample".utf8), "plain.txt": Data("text".utf8)]
    let store = try await openLibrary(plugins: BuiltInKinds.plugins + [SampleKindPlugin.plugin], files: files)
    try await waitUntil(seconds: 10) { store.photos.contains { $0.name == name } }
    let file = try XCTUnwrap(store.photos.first { $0.name == name })
    XCTAssertEqual(file.kind, SampleKindPlugin.kind.id)
    XCTAssertEqual(file.kindChip, "SMPL")
    XCTAssertEqual(file.kindDescription, "SMPL sample")
    XCTAssertEqual(file.facts.symbol, "testtube.2")
    XCTAssertEqual(file.facts.listGlyph, "testtube.2")
    XCTAssertTrue(FileTypeFilter.documents.includes(file))
    XCTAssertEqual(store.previews.kinds.kind(forExtension: SampleKindPlugin.ext), SampleKindPlugin.kind.id)

    // Opening it: the stage still chooses among its own four viewers, so the plugin's viewer is not the one shown.
    store.showFile(file)
    XCTExpectFailure("Task 120 stage step 2 (design §3): the stage shows a viewer a plugin contributes") {
      XCTAssertEqual(store.selectedPhoto?.viewer.rawValue, SampleKindPlugin.viewer.rawValue)
    }

    // Without the plugin in the list, the same file is another file.
    let without = try await openLibrary(plugins: BuiltInKinds.plugins, files: files)
    try await waitUntil(seconds: 10) { without.photos.contains { $0.name == name } }
    XCTAssertEqual(without.photos.first { $0.name == name }?.kind, .file)

    try SampleKindPlugin.assertNoProductionFileNamesIt(
      sources: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources"))
  }

  /// The plugin's file action, given by its own feature through the same plugins input, appears in the Media menu and a
  /// row's menu for a file of its kind and runs from there; no file of RelayBar names it, and without the plugin it is
  /// nowhere.
  func testATestOnlyPluginsFileActionAppearsInTheMenusItsPlacementsName() async throws {
    let name = "notes." + SampleKindPlugin.ext
    let files = [name: Data("sample".utf8), "plain.txt": Data("text".utf8)]
    let store = try await openLibrary(plugins: BuiltInKinds.plugins + [SampleKindPlugin.plugin], files: files)
    try await waitUntil(seconds: 10) { store.photos.contains { $0.name == name } }
    let sample = try XCTUnwrap(store.photos.first { $0.name == name })
    let plain = try XCTUnwrap(store.photos.first { $0.name == "plain.txt" })
    try await waitUntil(seconds: 10) {
      store.previews.fileActions(remote: false).entries.contains { $0.id == SampleKindPlugin.action.id }
    }

    let menus = ReaderMenus(store: store)
    let media = try XCTUnwrap(menus.menus().first { $0.title == "Media" }?.submenu)
    let item = try XCTUnwrap(media.items.first { $0.representedObject as? String == SampleKindPlugin.action.id })
    XCTAssertEqual(media.items.last, item, "after the app's own")
    XCTAssertTrue(try XCTUnwrap(media.items.dropLast().last).isSeparatorItem, "in a group of its own")
    store.showFile(plain)
    _ = menus.validateMenuItem(item)
    XCTAssertTrue(item.isHidden, "not for a file of another kind")
    store.showFile(sample)
    XCTAssertTrue(menus.validateMenuItem(item))
    XCTAssertFalse(item.isHidden)
    XCTAssertEqual(item.title, "Sample Action")
    let before = SampleKindPlugin.runs
    menus.performCommand(item)
    XCTAssertEqual(SampleKindPlugin.runs, before + 1)

    let tree = FileTree.Coordinator(store)
    func node(_ file: PhotoItem) -> FileTree.Coordinator.Node {
      let node = FileTree.Coordinator.Node(path: file.relativePath, name: file.name)
      node.file = file
      return node
    }
    let row = tree.rowActions(node(sample))
    XCTAssertEqual(row.map(\.title).last, "Sample Action")
    XCTAssertEqual(row.last?.separatorBefore, true)
    XCTAssertFalse(tree.rowActions(node(plain)).contains { $0.title == "Sample Action" })

    let without = try await openLibrary(plugins: BuiltInKinds.plugins, files: files)
    try await waitUntil(seconds: 10) { without.photos.contains { $0.name == name } }
    let others = ReaderMenus(store: without).menus().compactMap(\.submenu).flatMap(\.items)
    XCTAssertFalse(others.contains { $0.representedObject as? String == SampleKindPlugin.action.id })
  }
}
