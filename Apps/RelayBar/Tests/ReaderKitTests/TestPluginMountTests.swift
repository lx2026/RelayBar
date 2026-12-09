import Composition
import CompositionUI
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

    // The viewer's top row and More draw it, and S in the viewer runs it, through the views' own lists and keys.
    store.showFile(sample)
    let bar = PlacedActions.shown(store, at: .viewerBar(order: 0))
    XCTAssertEqual(bar.last?.action.id, SampleKindPlugin.action.id, "the top row, after the app's own")
    XCTAssertEqual(bar.last.map { $0.action.symbol?($0.context) }, "testtube.2")
    let more = PlacedActions.shown(store, at: .viewerMenu(order: 0, separatorBefore: false, keyed: false))
    XCTAssertEqual(more.last?.action.id, SampleKindPlugin.action.id, "More, after the app's own")
    XCTAssertEqual(more.last?.placement.separatorBefore, true)
    let key = try XCTUnwrap(LibraryActionHost(store: store).viewerKey("s"))
    XCTAssertEqual(key.action.id, SampleKindPlugin.action.id)
    key.action.start(key.context)
    XCTAssertEqual(SampleKindPlugin.runs, before + 2)
    store.showFile(plain)
    XCTAssertFalse(PlacedActions.shown(store, at: .viewerBar(order: 0)).contains { $0.action.id == SampleKindPlugin.action.id })
    XCTAssertNil(LibraryActionHost(store: store).viewerKey("s"), "not for a file of another kind")

    let without = try await openLibrary(plugins: BuiltInKinds.plugins, files: files)
    try await waitUntil(seconds: 10) { without.photos.contains { $0.name == name } }
    let others = ReaderMenus(store: without).menus().compactMap(\.submenu).flatMap(\.items)
    XCTAssertFalse(others.contains { $0.representedObject as? String == SampleKindPlugin.action.id })
  }

  /// Two actions that would answer one key in one place clash, as an id given twice does: the plugin that comes later
  /// fails, its reason is the trouble the Plugins screen shows under it, and the app's own action keeps the key. One
  /// clash for a menu's key equivalent (⌘F, Find's), one for a viewer's key (G, the contact sheet's).
  func testAPluginWhoseActionTakesAKeyAnotherHoldsFailsWithItsReason() async throws {
    for clash in ClashingActionPlugin.allCases {
      let store = try await openLibrary(plugins: BuiltInKinds.plugins + [clash.plugin], files: ["plain.txt": Data("text".utf8)])
      try await waitUntil(seconds: 10) { store.photos.contains { $0.name == "plain.txt" } }
      let runtime = store.previews.runtime
      await runtime.settled()
      let composer = PluginComposer(runtime: runtime, plugins: [clash.descriptor], isEnabled: { _ in true },
                                    setEnabled: { _, _ in })
      let trouble = try XCTUnwrap(composer.trouble(of: clash.descriptor), "\(clash): the Plugins screen shows trouble")
      guard case .failed(let reason) = trouble.phase else { return XCTFail("\(clash): \(trouble.phase)") }
      XCTAssertTrue(reason.contains(clash.claim) && reason.contains("is already given by"), reason)
      XCTAssertFalse(store.previews.fileActions(remote: false).entries.contains { $0.id == clash.action.id })

      let plain = try XCTUnwrap(store.photos.first { $0.name == "plain.txt" })
      store.showFile(plain)
      switch clash {
      case .menuKeyEquivalent:
        let items = ReaderMenus(store: store).menus().compactMap(\.submenu).flatMap(\.items)
          .filter { $0.keyEquivalent == "f" && $0.keyEquivalentModifierMask == .command }
        XCTAssertEqual(items.map { $0.representedObject as? String }, ["find"], "Find keeps ⌘F")
      case .viewerKey:
        store.viewMode = .contactSheet
        XCTAssertEqual(LibraryActionHost(store: store).viewerKey("g")?.action.id, "contact-sheet", "the contact sheet keeps G")
      }
    }
  }

  /// An action that needs the session of the viewer on show is not offered while the host has none: not in More, the
  /// top row or the viewer's keys. The viewer stage gives the host that session (Task 120, stage step 2); until then
  /// such an action is offered nowhere, which is the expected failure here.
  func testAnActionThatNeedsTheViewersSessionIsNotOfferedUntilTheStageGivesOne() async throws {
    let store = try await openLibrary(plugins: BuiltInKinds.plugins + [SessionActionPlugin.plugin],
                                      files: ["plain.txt": Data("text".utf8)])
    try await waitUntil(seconds: 10) {
      store.photos.contains { $0.name == "plain.txt" }
        && store.previews.fileActions(remote: false).entries.contains { $0.id == SessionActionPlugin.action.id }
    }
    store.showFile(try XCTUnwrap(store.photos.first { $0.name == "plain.txt" }))
    let host = LibraryActionHost(store: store)
    let more = PlacedActions.shown(store, at: .viewerMenu(order: 0, separatorBefore: false, keyed: false))
    XCTAssertFalse(more.contains { $0.action.id == SessionActionPlugin.action.id }, "not offered without a session")
    XCTAssertFalse(PlacedActions.shown(store, at: .viewerBar(order: 0)).contains { $0.action.id == SessionActionPlugin.action.id })
    XCTAssertNil(host.viewerKey("k"))
    XCTAssertEqual(SessionActionPlugin.action.unmetNeeds(host.context(.viewerMenu(order: 0, separatorBefore: false, keyed: false))),
                   ["the viewer's session"])
    XCTExpectFailure("Task 120 stage step 2 (design §3): the stage gives the host the session of the viewer on show") {
      XCTAssertTrue(more.contains { $0.action.id == SessionActionPlugin.action.id })
    }
  }

  /// An action that asks first asks through the app's panels, from its menu item: the question with its button,
  /// destructive where the action is. No leaves it undone; yes runs it. The panels answer here, so nothing is shown.
  func testAnActionThatAsksFirstAsksThroughTheAppsPanelsAndStopsAtTheDecision() async throws {
    let store = try await openLibrary(plugins: BuiltInKinds.plugins + [ConfirmingActionPlugin.plugin],
                                      files: ["plain.txt": Data("text".utf8)])
    try await waitUntil(seconds: 10) {
      store.photos.contains { $0.name == "plain.txt" }
        && store.previews.fileActions(remote: false).entries.contains { $0.id == ConfirmingActionPlugin.action.id }
    }
    store.showFile(try XCTUnwrap(store.photos.first { $0.name == "plain.txt" }))
    var asked: [ActionConfirmation] = [], answer = false
    store.panels = ReaderPanels(
      chooseUploadFile: { nil }, confirmUploadReplacement: { _ in false }, chooseFolderDownload: { _ in nil },
      chooseExportFile: { _ in nil }, chooseExportFolder: { _ in nil }, confirmExportReplacement: { _ in false },
      confirmAction: { asked.append($0); return answer })
    let menus = ReaderMenus(store: store)
    let item = try XCTUnwrap(menus.menus().compactMap(\.submenu).flatMap(\.items)
      .first { $0.representedObject as? String == ConfirmingActionPlugin.action.id })
    XCTAssertTrue(menus.validateMenuItem(item))
    let before = ConfirmingActionPlugin.runs
    for yes in [false, true] {
      answer = yes
      menus.performCommand(item)
      try await waitUntil(seconds: 5) { asked.count == (yes ? 2 : 1) }
      try await waitUntil(seconds: 5) { ConfirmingActionPlugin.runs == before + (yes ? 1 : 0) }
    }
    XCTAssertEqual(asked, [ConfirmingActionPlugin.question, ConfirmingActionPlugin.question])
    XCTAssertEqual(ConfirmingActionPlugin.runs, before + 1, "no leaves it undone; yes runs it")
  }

  /// No two items of the app's menus that can be enabled together answer one key equivalent.
  func testNoTwoMenuItemsShareAKeyEquivalent() async throws {
    let store = try await openLibrary(plugins: BuiltInKinds.plugins + [SampleKindPlugin.plugin], files: ["plain.txt": Data("text".utf8)])
    try await waitUntil(seconds: 10) {
      store.previews.fileActions(remote: false).entries.contains { $0.id == SampleKindPlugin.action.id }
    }
    var seen: [String: String] = [:]
    for item in ReaderMenus(store: store).menus().compactMap(\.submenu).flatMap(\.items) where !item.keyEquivalent.isEmpty {
      let key = "\(item.keyEquivalentModifierMask.rawValue) \(item.keyEquivalent)"
      XCTAssertNil(seen[key], "\(item.title) and \(seen[key] ?? "") answer one key equivalent")
      seen[key] = item.title
    }
    XCTAssertFalse(seen.isEmpty)
  }
}

/// A test-only plugin whose action takes a key one of the app's own actions holds.
enum ClashingActionPlugin: CaseIterable {
  case menuKeyEquivalent, viewerKey

  var descriptor: PluginDescriptor {
    PluginDescriptor(id: "test-clash-\(self)", title: "Clash", summary: "Takes a key the app holds.", symbol: "testtube.2",
                     isOnByDefault: true, group: "Test")
  }
  /// The claim the kernel names in its reason.
  var claim: String { self == .menuKeyEquivalent ? "shortcut ⌘F" : "key G at viewer" }
  var action: FileActionContribution {
    switch self {
    case .menuKeyEquivalent:
      FileActionContribution(id: "test-clash-menu", placements: [.appMenu(.edit, group: 9, order: 0)],
                             shortcut: KeyShortcut("f", modifiers: [.command]), title: { _ in "Clash" }, act: { _ in })
    case .viewerKey:
      FileActionContribution(id: "test-clash-viewer", placements: [.viewerBar(order: 9)],
                             keys: [ActionKey("g", at: .viewer)], title: { _ in "Clash" }, act: { _ in })
    }
  }
  var plugin: ReaderPlugin {
    let descriptor = descriptor, which = self
    return ReaderPlugin(shared: ReaderExtension(id: descriptor.id), appFeatures: { place in
      place == .localRoot ? [.plugin(descriptor, enabled: true) { FeatureNode("\(descriptor.id).action") { ClashingActionFeature(which: which) } }] : []
    })
  }
}

/// Gives a clashing plugin's action.
struct ClashingActionFeature: Feature {
  let which: ClashingActionPlugin
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws { try actions.add(which.action.offered(by: context)) }
}

/// A test-only plugin whose action needs the session of the viewer on show.
enum SessionActionPlugin {
  static let action = FileActionContribution(
    id: "test-session-action", placements: [.viewerMenu(order: 12, separatorBefore: true, keyed: false), .viewerBar(order: 10)],
    keys: [ActionKey("k", at: .viewer)], needs: [.session], title: { _ in "Session Action" }, symbol: { _ in "testtube.2" },
    act: { _ in })
  static let descriptor = PluginDescriptor(id: "test-session", title: "Session", summary: "Needs the viewer's session.",
                                           symbol: "testtube.2", isOnByDefault: true, group: "Test")
  static let plugin = ReaderPlugin(shared: ReaderExtension(id: descriptor.id), appFeatures: { place in
    place == .localRoot ? [.plugin(descriptor, enabled: true) { FeatureNode("test-session.action") { SessionActionFeature() } }] : []
  })
}

/// Gives the session plugin's action.
struct SessionActionFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws { try actions.add(SessionActionPlugin.action.offered(by: context)) }
}

/// A test-only plugin whose action asks a destructive question first.
enum ConfirmingActionPlugin {
  static let question = ActionConfirmation(title: "Erase the sample?", subject: "plain.txt", confirm: "Erase", isDestructive: true)
  @MainActor static var runs = 0
  static let action = FileActionContribution(
    id: "test-confirming-action", placements: [.appMenu(.media, group: 4, order: 0)], role: .destructive,
    title: { _ in "Erase Sample" }, confirmation: { _ in question }, perform: { _ in runs += 1 })
  static let descriptor = PluginDescriptor(id: "test-confirming", title: "Confirming", summary: "Asks first.",
                                           symbol: "testtube.2", isOnByDefault: true, group: "Test")
  static let plugin = ReaderPlugin(shared: ReaderExtension(id: descriptor.id), appFeatures: { place in
    place == .localRoot
      ? [.plugin(descriptor, enabled: true) { FeatureNode("test-confirming.action") { ConfirmingActionFeature() } }] : []
  })
}

/// Gives the confirming plugin's action.
struct ConfirmingActionFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws { try actions.add(ConfirmingActionPlugin.action.offered(by: context)) }
}
