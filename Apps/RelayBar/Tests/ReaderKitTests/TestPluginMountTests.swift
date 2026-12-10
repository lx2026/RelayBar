import Composition
import CompositionUI
import Foundation
import ReaderCore
import SwiftData
import XCTest
@testable import ReaderKit
@testable import ReaderViews

/// The test-only plugin mounted through the reader's own plugins input, as RelayBar mounts its list
/// (`RelayBarComposition.plugins`): a file of its kind is listed with the plugin's chip, words and icon, and
/// counted under its group. Opening it in the plugin's own viewer needs the stage to take viewers that plugins
/// contribute (Task 120, design §3, stage step 2); until then that check is an expected failure.
@MainActor
extension XCTestCase {
  /// A library over `files`, in a reader given `plugins`.
  func openLibrary(plugins: [Plugin], files: [String: Data]) async throws -> LibraryStore {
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
}

@MainActor
final class TestPluginMountTests: XCTestCase {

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
  /// The plugin's file action, in its smallest form, given by its own feature through the same plugins input: it appears
  /// last in a row's menu for a file of its kind, in a group of its own, and runs from there; its shortcut, which no menu
  /// bar item carries, is taken by the window's key monitor for a file of its kind on show. No file of RelayBar names it,
  /// and without the plugin it is nowhere.
  func testATestOnlyPluginsFileActionAppearsInTheMenusItsPlacementsName() async throws {
    let name = "notes." + SampleKindPlugin.ext
    let files = [name: Data("sample".utf8), "plain.txt": Data("text".utf8)]
    let store = try await openLibrary(plugins: ReaderTestHost.plugins + [SampleKindPlugin.plugin], files: files)
    try await waitUntil(seconds: 10) { store.photos.contains { $0.name == name } }
    let sample = try XCTUnwrap(store.photos.first { $0.name == name })
    let plain = try XCTUnwrap(store.photos.first { $0.name == "plain.txt" })
    try await waitUntil(seconds: 10) {
      store.previews.fileActions(remote: false).entries.contains { $0.id == SampleKindPlugin.action.id }
    }

    let tree = FileTree.Coordinator(store)
    let row = tree.rowActions(node(sample))
    XCTAssertEqual(row.map(\.title).last, "Sample Action")
    XCTAssertEqual(row.last?.separatorBefore, true)
    XCTAssertFalse(tree.rowActions(node(plain)).contains { $0.title == "Sample Action" })
    let before = SampleKindPlugin.runs
    row.last?.run()
    XCTAssertEqual(SampleKindPlugin.runs, before + 1)

    // ⌃⌥⌘S through the window's key monitor, as a press reaches it: taken for a file of its kind, passed on otherwise.
    let window = QuietWindow(size: NSSize(width: 400, height: 300))
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    window.contentView = content
    defer { window.contentView = nil }
    window.makeFirstResponder(content)
    let monitor = MediaKeyboardShortcuts.Coordinator(store: store)
    let press = try XCTUnwrap(GoldenSurfaces.keyEvent(1, [.control, .option, .command]))
    store.showFile(sample)
    XCTAssertNil(monitor.handle(press, in: window), "the window takes it")
    XCTAssertEqual(SampleKindPlugin.runs, before + 2)
    store.showFile(plain)
    XCTAssertTrue(monitor.handle(press, in: window) === press, "not for a file of another kind")
    XCTAssertEqual(SampleKindPlugin.runs, before + 2)
    let items = ReaderMenus(store: store).menus().compactMap(\.submenu).flatMap(\.items)
    XCTAssertFalse(items.contains { $0.representedObject as? String == SampleKindPlugin.action.id }, "no menu bar item")

    let without = try await openLibrary(plugins: ReaderTestHost.plugins, files: files)
    try await waitUntil(seconds: 10) { without.photos.contains { $0.name == name } }
    let other = try XCTUnwrap(without.photos.first { $0.name == name })
    XCTAssertFalse(FileTree.Coordinator(without).rowActions(node(other)).contains { $0.title == "Sample Action" })
    without.showFile(other)
    XCTAssertTrue(MediaKeyboardShortcuts.Coordinator(store: without).handle(press, in: window) === press)
  }

  /// An action placed on every surface of the Mac's viewer shows on each, after the app's own, through the views' own
  /// lists and keys: the Media menu, the top row and More; S in the viewer runs it while it is enabled and never while
  /// it is not, as a plugin's keys respect whether it can act.
  func testAnActionOnTheViewersSurfacesShowsOnEachAndItsKeyRunsOnlyWhileEnabled() async throws {
    let name = "notes." + SampleKindPlugin.ext
    let files = [name: Data("sample".utf8), "plain.txt": Data("text".utf8)]
    let store = try await openLibrary(plugins: ReaderTestHost.plugins + [SampleKindPlugin.plugin, SurfacesActionPlugin.plugin],
                                      files: files)
    try await waitUntil(seconds: 10) { store.photos.contains { $0.name == name } }
    let sample = try XCTUnwrap(store.photos.first { $0.name == name })
    let plain = try XCTUnwrap(store.photos.first { $0.name == "plain.txt" })
    try await waitUntil(seconds: 10) {
      store.previews.fileActions(remote: false).entries.contains { $0.id == SurfacesActionPlugin.action.id }
    }
    let menus = ReaderMenus(store: store)
    let media = try XCTUnwrap(menus.menus().first { $0.title == "Media" }?.submenu)
    let item = try XCTUnwrap(media.items.first { $0.representedObject as? String == SurfacesActionPlugin.action.id })
    XCTAssertEqual(media.items.last, item, "after the app's own")
    XCTAssertTrue(try XCTUnwrap(media.items.dropLast().last).isSeparatorItem, "in a group of its own")
    store.showFile(plain)
    _ = menus.validateMenuItem(item)
    XCTAssertTrue(item.isHidden, "not for a file of another kind")
    store.showFile(sample)
    XCTAssertTrue(menus.validateMenuItem(item))
    XCTAssertFalse(item.isHidden)
    XCTAssertEqual(item.title, "Surfaces Action")
    let before = SurfacesActionPlugin.runs
    menus.performCommand(item)
    XCTAssertEqual(SurfacesActionPlugin.runs, before + 1)

    let bar = PlacedActions.shown(store, at: .viewerBar(order: 0))
    XCTAssertEqual(bar.last?.action.id, SurfacesActionPlugin.action.id, "the top row, after the app's own")
    XCTAssertEqual(bar.last.map { $0.action.symbol?($0.context) }, "testtube.2")
    let more = PlacedActions.shown(store, at: .viewerMenu(order: 0, separatorBefore: false))
    XCTAssertEqual(more.last?.action.id, SurfacesActionPlugin.action.id, "More, after the app's own")
    XCTAssertEqual(more.last?.placement.separatorBefore, true)
    for enabled in [true, false] {
      SurfacesActionPlugin.enabled = enabled
      let key = try XCTUnwrap(LibraryActionHost(store: store).viewerKey("s"), "the viewer's S is the action's")
      XCTAssertEqual(key.action.id, SurfacesActionPlugin.action.id)
      let runs = SurfacesActionPlugin.runs
      key.action.press(key.context)
      XCTAssertEqual(SurfacesActionPlugin.runs, runs + (enabled ? 1 : 0), "a disabled action's key does nothing")
    }
    SurfacesActionPlugin.enabled = true
    store.showFile(plain)
    XCTAssertFalse(PlacedActions.shown(store, at: .viewerBar(order: 0)).contains { $0.action.id == SurfacesActionPlugin.action.id })
    XCTAssertNil(LibraryActionHost(store: store).viewerKey("s"), "not for a file of another kind")
  }

  /// Two actions that would answer one key press in one state of one screen clash, whatever realm, place or placement
  /// each came from, as an id given twice does: the plugin that comes later fails, its reason is the trouble the Plugins
  /// screen shows under it, and the app's own action keeps the key. A menu's key equivalent (⌘F, Find's); a viewer's
  /// key (G, the contact sheet's); a window key against that viewer key, as the window's monitor answers a press in the
  /// viewer first; a window key against Find's menu shortcut; a plugin in the remote realm, whose collectors see the
  /// app's actions beside its own. An action placed where it is drawn by its symbol, with none, is refused.
  func testAPluginWhoseActionTakesAKeyAnotherHoldsFailsWithItsReason() async throws {
    for clash in ClashingActionPlugin.allCases {
      let store = try await openLibrary(plugins: ReaderTestHost.plugins + [clash.plugin], files: ["plain.txt": Data("text".utf8)])
      try await waitUntil(seconds: 10) { store.photos.contains { $0.name == "plain.txt" } }
      let runtime = store.previews.runtime
      await runtime.settled()
      let composer = PluginComposer(runtime: runtime, isEnabled: { _ in true },
                                    setEnabled: { _, _ in })
      let trouble = try XCTUnwrap(composer.trouble(of: clash.descriptor), "\(clash): the Plugins screen shows trouble")
      guard case .failed(let reason) = trouble.phase else { return XCTFail("\(clash): \(trouble.phase)") }
      XCTAssertTrue(reason.contains(clash.reason), "\(clash): \(reason)")
      if let sentence = clash.sentence {
        let node = try XCTUnwrap(runtime.graph.nodes.first { $0.plugin == clash.descriptor.id && $0.refusal != nil })
        XCTAssertEqual(composer.state(of: node).reason, sentence, "\(clash)")
      }
      XCTAssertFalse(store.previews.fileActions(remote: clash == .remoteRealm).entries.contains { $0.id == clash.action.id })

      let plain = try XCTUnwrap(store.photos.first { $0.name == "plain.txt" })
      store.showFile(plain)
      switch clash {
      case .menuKeyEquivalent, .windowAgainstMenu, .remoteRealm:
        let items = ReaderMenus(store: store).menus().compactMap(\.submenu).flatMap(\.items)
          .filter { $0.keyEquivalent == "f" && $0.keyEquivalentModifierMask == .command }
        XCTAssertEqual(items.map { $0.representedObject as? String }, ["find"], "Find keeps ⌘F")
      case .viewerKey, .windowAgainstViewer:
        store.viewMode = .contactSheet
        XCTAssertEqual(LibraryActionHost(store: store).viewerKey("g")?.action.id, "contact-sheet", "the contact sheet keeps G")
      case .noSymbol, .menuBarOnly:
        break
      }
    }
  }

  /// An action that needs the session of the viewer on show is not offered while the host has none: not in More, the
  /// top row or the viewer's keys. The viewer stage gives the host that session (Task 120, stage step 2); until then
  /// such an action is offered nowhere, which is the expected failure here.
  func testAnActionThatNeedsTheViewersSessionIsNotOfferedUntilTheStageGivesOne() async throws {
    let store = try await openLibrary(plugins: ReaderTestHost.plugins + [SessionActionPlugin.plugin],
                                      files: ["plain.txt": Data("text".utf8)])
    try await waitUntil(seconds: 10) {
      store.photos.contains { $0.name == "plain.txt" }
        && store.previews.fileActions(remote: false).entries.contains { $0.id == SessionActionPlugin.action.id }
    }
    store.showFile(try XCTUnwrap(store.photos.first { $0.name == "plain.txt" }))
    let host = LibraryActionHost(store: store)
    let more = PlacedActions.shown(store, at: .viewerMenu(order: 0, separatorBefore: false))
    XCTAssertFalse(more.contains { $0.action.id == SessionActionPlugin.action.id }, "not offered without a session")
    XCTAssertFalse(PlacedActions.shown(store, at: .viewerBar(order: 0)).contains { $0.action.id == SessionActionPlugin.action.id })
    XCTAssertNil(host.viewerKey("k"))
    XCTAssertEqual(SessionActionPlugin.action.unmetNeeds(host.context(.viewerMenu(order: 0, separatorBefore: false))),
                   ["the viewer's session"])
    XCTExpectFailure("Task 120 stage step 2: the host's `session` gives the `ViewerSession` on show, which an action reads with `ViewerSessions.shown(in: context.host)`; an action keeps the session it started with if the file on show changes while it runs; this check and its twin in the other app then pass") {
      XCTAssertTrue(more.contains { $0.action.id == SessionActionPlugin.action.id })
    }
  }

  /// An action that asks first asks through the app's panels on every surface that runs it: its Media menu item, a row's
  /// menu, the library's menu, the viewer's top row and More, and its key in the viewer. The question has its button,
  /// destructive where the action is. No leaves it undone; yes runs it. The panels answer here, so nothing is shown.
  func testAnActionThatAsksFirstAsksThroughTheAppsPanelsOnEverySurface() async throws {
    let store = try await openLibrary(plugins: ReaderTestHost.plugins + [ConfirmingActionPlugin.plugin],
                                      files: ["plain.txt": Data("text".utf8)])
    try await waitUntil(seconds: 10) {
      store.photos.contains { $0.name == "plain.txt" }
        && store.previews.fileActions(remote: false).entries.contains { $0.id == ConfirmingActionPlugin.action.id }
    }
    let plain = try XCTUnwrap(store.photos.first { $0.name == "plain.txt" })
    store.showFile(plain)
    var asked: [ActionConfirmation] = [], answer = false
    store.transfers.panels = ReaderPanels(
      chooseUploadFile: { nil }, confirmUploadReplacement: { _ in false }, chooseFolderDownload: { _ in nil },
      chooseExportFile: { _ in nil }, chooseExportFolder: { _ in nil }, confirmExportReplacement: { _ in false },
      confirmAction: { asked.append($0); return answer })
    let id = ConfirmingActionPlugin.action.id, title = "Erase Sample"
    let menus = ReaderMenus(store: store)
    let menuItem = try XCTUnwrap(menus.menus().compactMap(\.submenu).flatMap(\.items).first { $0.representedObject as? String == id })
    let tree = FileTree.Coordinator(store)
    let surfaces: [(String, () throws -> Void)] = [
      ("Media menu", {
        let item = menuItem
        XCTAssertTrue(menus.validateMenuItem(item))
        menus.performCommand(item)
      }),
      ("row menu", { try XCTUnwrap(tree.rowActions(self.node(plain)).first { $0.title == title }).run() }),
      ("library menu", {
        let menu = tree.libraryMenu()
        let index = try XCTUnwrap(menu.items.firstIndex { $0.title == title })
        menu.performActionForItem(at: index)
      }),
      ("top row", {
        let item = try XCTUnwrap(PlacedActions.shown(store, at: .viewerBar(order: 0)).first { $0.action.id == id })
        item.action.start(item.context)
      }),
      ("More", {
        let item = try XCTUnwrap(PlacedActions.shown(store, at: .viewerMenu(order: 0, separatorBefore: false))
          .first { $0.action.id == id })
        item.action.start(item.context)
      }),
      ("viewer key", {
        let key = try XCTUnwrap(LibraryActionHost(store: store).viewerKey("e"))
        key.action.press(key.context)
      }),
    ]
    for (surface, run) in surfaces {
      for yes in [false, true] {
        answer = yes
        let (questions, runs) = (asked.count, ConfirmingActionPlugin.runs)
        try run()
        try await waitUntil(seconds: 5) { asked.count == questions + 1 }
        try await waitUntil(seconds: 5) { ConfirmingActionPlugin.runs == runs + (yes ? 1 : 0) }
        XCTAssertEqual(asked.last, ConfirmingActionPlugin.question, surface)
        XCTAssertEqual(ConfirmingActionPlugin.runs, runs + (yes ? 1 : 0), "\(surface): no leaves it undone; yes runs it")
      }
    }
  }

  private func node(_ file: PhotoItem) -> FileTree.Coordinator.Node {
    let node = FileTree.Coordinator.Node(path: file.relativePath, name: file.name)
    node.file = file
    return node
  }

  /// No two items of the app's menus that can be enabled together answer one key equivalent.
  func testNoTwoMenuItemsShareAKeyEquivalent() async throws {
    let store = try await openLibrary(plugins: ReaderTestHost.plugins + [SampleKindPlugin.plugin], files: ["plain.txt": Data("text".utf8)])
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

/// A test-only plugin whose action takes a key one of the app's own actions holds, or is placed where it is drawn by a
/// symbol and gives none.
enum ClashingActionPlugin: CaseIterable {
  case menuKeyEquivalent, viewerKey, windowAgainstViewer, windowAgainstMenu, remoteRealm, noSymbol, menuBarOnly

  var descriptor: PluginDescriptor {
    PluginDescriptor(id: "test-clash-\(self)", title: "Clash", summary: "Takes a key the app holds.", symbol: "testtube.2",
                     isOnByDefault: true, group: PluginHeading(title: "Tests", position: 100), position: 10)
  }
  /// What the kernel's reason says.
  var reason: String {
    switch self {
    case .menuKeyEquivalent, .windowAgainstMenu, .remoteRealm: "(claiming ⌘F) is already given by"
    case .viewerKey, .windowAgainstViewer: "(claiming G) is already given by"
    case .noSymbol: "is refused: it is placed at viewerBar, where an action is drawn by its symbol, and gives none."
    case .menuBarOnly: "is refused: its shortcut ⌃⌥⌘J reaches only a menu bar, which only the app's own actions may."
    }
  }
  /// The one sentence the Plugins screen shows for a refusal over a key, the same in both apps; nil for the others.
  var sentence: String? {
    switch self {
    case .menuKeyEquivalent, .windowAgainstMenu, .remoteRealm: "The app keeps ⌘F for itself."
    case .viewerKey, .windowAgainstViewer: "The app keeps G for itself."
    case .noSymbol, .menuBarOnly: nil
    }
  }
  var action: FileActionContribution {
    switch self {
    case .menuKeyEquivalent:
      FileActionContribution(id: "test-clash-menu", placements: [.appMenu(.edit, group: 9, order: 0)],
                             shortcut: KeyShortcut("f", modifiers: [.command]), title: { _ in "Clash" }, act: { _ in })
    case .viewerKey:
      FileActionContribution(id: "test-clash-viewer", placements: [.viewerBar(order: 9)],
                             keys: [ActionKey("g", at: .viewer)], title: { _ in "Clash" }, symbol: { _ in "testtube.2" },
                             act: { _ in })
    case .windowAgainstViewer:
      FileActionContribution(id: "test-clash-window", placements: [.appMenu(.media, group: 9, order: 0)],
                             keys: [ActionKey("g", at: .window)], title: { _ in "Clash" }, act: { _ in })
    case .windowAgainstMenu:
      FileActionContribution(id: "test-clash-window-menu", placements: [.appMenu(.media, group: 9, order: 0)],
                             keys: [ActionKey("f", modifiers: .command, at: .window)], title: { _ in "Clash" }, act: { _ in })
    case .remoteRealm:
      FileActionContribution(id: "test-clash-remote", placements: [.rowMenu(order: 9, separatorBefore: true)],
                             shortcut: KeyShortcut("f", modifiers: [.command]), title: { _ in "Clash" }, act: { _ in })
    case .noSymbol:
      FileActionContribution(id: "test-no-symbol", placements: [.viewerBar(order: 9)], title: { _ in "Clash" }, act: { _ in })
    case .menuBarOnly:
      FileActionContribution(id: "test-menu-bar-only", placements: [.appMenu(.media, group: 9, order: 0)],
                             shortcut: KeyShortcut("j", modifiers: [.control, .option, .command], reach: .appMenu),
                             title: { _ in "Clash" }, act: { _ in })
    }
  }
  var plugin: Plugin {
    let descriptor = descriptor, which = self
    return Plugin(describedBy: descriptor, nodes: [
      .at(ReaderSite.self) { place in
        if place == (which == .remoteRealm ? .remoteRealm : .localRoot) {
          FeatureNode("\(descriptor.id).action") { ClashingActionFeature(which: which) }
        }
      }
    ])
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
    id: "test-session-action", placements: [.viewerMenu(order: 12, separatorBefore: true), .viewerBar(order: 10)],
    keys: [ActionKey("k", at: .viewer)], needs: [.session], title: { _ in "Session Action" }, symbol: { _ in "testtube.2" },
    act: { _ in })
  static let descriptor = PluginDescriptor(id: "test-session", title: "Session", summary: "Needs the viewer's session.",
                                           symbol: "testtube.2", isOnByDefault: true, group: PluginHeading(title: "Tests", position: 100), position: 10)
  static let plugin = Plugin(describedBy: descriptor, nodes: [
    .at(ReaderSite.self) { place in if place == .localRoot { FeatureNode("test-session.action") { SessionActionFeature() } } }
  ])
}

/// Gives the session plugin's action.
struct SessionActionFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws { try actions.add(SessionActionPlugin.action.offered(by: context)) }
}

/// A test-only plugin whose action asks a destructive question first, on every surface the Mac draws.
enum ConfirmingActionPlugin {
  static let question = ActionConfirmation(title: "Erase the sample?", subject: "plain.txt", confirm: "Erase", isDestructive: true)
  @MainActor static var runs = 0
  static let action = FileActionContribution(
    id: "test-confirming-action",
    placements: [.appMenu(.media, group: 4, order: 0), .rowMenu(order: 9, separatorBefore: true),
                 .listMenu(order: 9, separatorBefore: true), .viewerBar(order: 12),
                 .viewerMenu(order: 14, separatorBefore: true)],
    keys: [ActionKey("e", at: .viewer)], role: .destructive, title: { _ in "Erase Sample" }, symbol: { _ in "testtube.2" },
    confirmation: { _ in question }, perform: { _ in runs += 1 })
  static let descriptor = PluginDescriptor(id: "test-confirming", title: "Confirming", summary: "Asks first.",
                                           symbol: "testtube.2", isOnByDefault: true, group: PluginHeading(title: "Tests", position: 100), position: 10)
  static let plugin = Plugin(describedBy: descriptor, nodes: [
    .at(ReaderSite.self) { place in if place == .localRoot { FeatureNode("test-confirming.action") { ConfirmingActionFeature() } } }
  ])
}

/// Gives the confirming plugin's action.
struct ConfirmingActionFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws { try actions.add(ConfirmingActionPlugin.action.offered(by: context)) }
}

/// A test-only plugin whose action sits on every surface of the Mac's viewer, for files of the sample kind, with S in
/// the viewer, and can be switched off.
enum SurfacesActionPlugin {
  @MainActor static var runs = 0
  @MainActor static var enabled = true
  static let action = FileActionContribution(
    id: "test-surfaces-action",
    placements: [.appMenu(.media, group: 3, order: 0), .viewerBar(order: 9), .viewerMenu(order: 11, separatorBefore: true)],
    shortcut: KeyShortcut("t", modifiers: [.control, .option, .command]), keys: [ActionKey("s", at: .viewer)],
    title: { _ in "Surfaces Action" }, symbol: { _ in "testtube.2" },
    isVisible: { context in context.targets.contains { $0.file?.kind == SampleKindPlugin.kind.id } },
    isEnabled: { _ in enabled }, act: { _ in runs += 1 })
  static let descriptor = PluginDescriptor(id: "test-surfaces", title: "Surfaces", summary: "On the viewer's surfaces.",
                                           symbol: "testtube.2", isOnByDefault: true, group: PluginHeading(title: "Tests", position: 100), position: 10)
  static let plugin = Plugin(describedBy: descriptor, nodes: [
    .at(ReaderSite.self) { place in if place == .localRoot { FeatureNode("test-surfaces.action") { SurfacesActionFeature() } } }
  ])
}

/// Gives the surfaces plugin's action.
struct SurfacesActionFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws { try actions.add(SurfacesActionPlugin.action.offered(by: context)) }
}
