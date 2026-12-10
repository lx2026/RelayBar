import AppKit
import ReaderCore
import RemoteHostContracts
import SwiftData
import SwiftUI
import XCTest
@testable import ReaderKit
@testable import ReaderViews

/// Every place RelayBar's reader offers a file action, recorded for a matrix of states: the menu bar's File, Edit, View,
/// Media and Verification menus, a sidebar row's menu for a file and a folder, the sidebar's library menu, the top row's
/// buttons and its More menu, and the keys the viewer and the tree take. Each item is written with its title, shortcut,
/// enabled state and visibility, in order, and compared with `Tests/Golden/file-actions.txt`, recorded from the reader as
/// it was before its actions were drawn from one registry. Nothing here performs an action, so no panel can open.
@MainActor
final class FileActionsGoldenTests: XCTestCase {
  private static let golden = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Golden/file-actions.txt")
  private var catalogs: [ModelContainer] = []

  func testEveryPlaceOffersTheSameActionsAsRecorded() async throws {
    try XCTSkipUnless(mounts("pdf") && mounts("comments"), "recorded with the PDF and Comments plugins mounted")
    var lines: [String] = [], findBar: [String] = []
    // Sections added after the first record, appended so no earlier line moves: see `GoldenSurfaces`.
    var views: [String] = [], keyEquivalents: [String] = [], added: [String] = []
    for state in LocalState.allCases {
      let store = try await localStore(opening: state != .start)
      try await state.apply(to: store)
      lines += Self.describe(store, state: "local." + state.rawValue)
      views += GoldenSurfaces.describeViews(store, state: "local." + state.rawValue)
      if LocalState.keyEquivalentStates.contains(state) {
        keyEquivalents += GoldenSurfaces.describeKeyEquivalents(store, state: "local." + state.rawValue)
      }
      if state == .page {
        findBar = Self.describeFindBar(store)
        store.revealFind()
        views += GoldenSurfaces.describeFindBarView(Self.findBarView(store))
        store.documentRenderer.find.close()
      }
      await store.shutdown()
    }
    for state in RemoteState.allCases + RemoteState.added {
      let store = try await remoteStore()
      try await state.apply(to: store)
      if RemoteState.added.contains(state) {
        added += Self.describe(store, state: "remote." + state.rawValue)
      } else {
        lines += Self.describe(store, state: "remote." + state.rawValue)
      }
      views += GoldenSurfaces.describeViews(store, state: "remote." + state.rawValue)
      if state == .folder { keyEquivalents += GoldenSurfaces.describeKeyEquivalents(store, state: "remote.folder") }
      await store.shutdown()
    }
    let keys = try await localStore(opening: true)
    lines += try Self.describeKeys(keys)
    await keys.shutdown()
    lines += findBar
    lines += added + views + keyEquivalents
    let local = try await localStore(opening: true)
    lines += try await GoldenSurfaces.describeTree(local, label: "local", rows: ["a.png", "data.bin", "sub"])
    lines += try await GoldenSurfaces.describeDoubleClick(local, label: "local", rows: ["a.png", "notes.md", "sub"])
    lines += try await GoldenSurfaces.describeWindowKeys(local, files: ["notes.md", "a.png", "clip.mov"])
    var grid = try await GoldenSurfaces.describeGrid(local, label: "local", tiles: ["sub", "a.png", "data.bin"])
    var unavailable = try await GoldenSurfaces.describeUnavailable(local, label: "local", files: ["notes.md", "doc.pdf", "a.png", "clip.mov"])
    await local.shutdown()
    let remote = try await remoteStore()
    lines += try await GoldenSurfaces.describeTree(remote, label: "remote", rows: ["notes.md", "data.bin"])
    lines += try await GoldenSurfaces.describeDoubleClick(remote, label: "remote", rows: ["notes.md", "data.bin", "sub"])
    grid += try await GoldenSurfaces.describeGrid(remote, label: "remote", tiles: ["sub", "notes.md", "data.bin"])
    unavailable += try await GoldenSurfaces.describeUnavailable(remote, label: "remote", files: ["notes.md", "data.bin"])
    await remote.shutdown()
    let large = try await remoteStore(path: GoldenHost.large, count: GoldenHost.largeFiles.count)
    unavailable += try await GoldenSurfaces.describeUnavailable(large, label: "remote over the limits",
                                                          files: GoldenHost.largeFiles.keys.sorted())
    await large.shutdown()
    lines += grid + unavailable
    let text = lines.joined(separator: "\n") + "\n"
    if ProcessInfo.processInfo.environment["RECORD_FILE_ACTIONS"] == "1" {
      try text.write(to: Self.golden, atomically: true, encoding: .utf8)
    }
    let recorded = try String(contentsOf: Self.golden, encoding: .utf8)
    let expected = recorded.components(separatedBy: "\n"), actual = text.components(separatedBy: "\n")
    for (index, line) in expected.enumerated() where index >= actual.count || actual[index] != line {
      XCTFail("line \(index + 1) differs:\nexpected \(line)\nactual   \(index < actual.count ? actual[index] : "<none>")")
      break
    }
    XCTAssertEqual(expected.count, actual.count, "line count")
  }

  // MARK: States

  enum LocalState: String, CaseIterable {
    case start, icons, image, imagePinned, page, video, pdf, other, imageInfo, selecting, iconsTwo, archive, typing, covered, busy
    /// The states whose menu bar key equivalents are recorded.
    static let keyEquivalentStates: [Self] = [.image, .page, .typing, .covered, .busy, .selecting]
    @MainActor func apply(to store: LibraryStore) async throws {
      func show(_ name: String) throws {
        store.showFile(try XCTUnwrap(store.visiblePhotos.first { $0.name == name }, name))
      }
      switch self {
      case .start: break
      case .icons: store.viewMode = .contactSheet
      case .image: try show("a.png")
      case .imagePinned:
        try show("a.png"); store.toggleFavorite(); try show("a.png")
      case .page: try show("notes.md")
      case .video: try show("clip.mov")
      case .pdf: try show("doc.pdf")
      case .other: try show("data.bin")
      case .imageInfo: try show("a.png"); store.toggleInfo()
      case .selecting: try show("a.png"); store.toggleSelectMode(); store.toggleCurrentSelection()
      case .iconsTwo:
        let ids = store.visiblePhotos.filter { ["a.png", "b.png"].contains($0.name) }.map(\.id)
        store.viewMode = .contactSheet
        store.updateGridSelection(Set(ids), currentID: ids.first)
      case .archive: store.viewMode = .contactSheet; store.filter = .archive
      case .typing: try show("notes.md"); store.previews.pageTools.first(DocumentComments.self)?.editorHasFocus = true
      case .covered: try show("a.png"); store.startPageCoversLibrary = true
      case .busy: try show("a.png"); store.fileWork.isFileOperation = true
      }
    }
  }

  enum RemoteState: String, CaseIterable {
    case folder, page, other, selecting
    /// A host's archived files, in Icons mode with the Archive filter: recorded after the first record.
    case archive
    static let allCases: [Self] = [.folder, .page, .other, .selecting]
    static let added: [Self] = [.archive]
    @MainActor func apply(to store: LibraryStore) async throws {
      func show(_ name: String) throws {
        store.showFile(try XCTUnwrap(store.visiblePhotos.first { $0.name == name }, name))
      }
      switch self {
      case .folder: break
      case .page: try show("notes.md")
      case .other: try show("data.bin")
      case .selecting: try show("notes.md"); store.toggleSelectMode(); store.toggleCurrentSelection()
      case .archive: store.viewMode = .contactSheet; store.filter = .archive
      }
    }
  }

  /// The find bar over a document, as the reader's document view makes it.
  static func findBarView(_ store: LibraryStore) -> some View { DocumentFindBar(find: store.documentRenderer.find, store: store) }

  private func localStore(opening: Bool) async throws -> LibraryStore {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("FileActionsGolden-\(UUID())")
    try FileManager.default.createDirectory(at: root.appendingPathComponent("sub"), withIntermediateDirectories: true)
    for name in ["a.png", "b.png", "clip.mov", "notes.md", "page.html", "data.bin", "doc.pdf", "sub/inner.md"] {
      try Data("fixture".utf8).write(to: root.appendingPathComponent(name))
    }
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    let suite = "FileActionsGolden.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    catalogs.append(model)
    let preferences = root.deletingLastPathComponent().appendingPathComponent("FileActionsGolden-\(UUID()).json")
    addTeardownBlock { try? FileManager.default.removeItem(at: preferences) }
    // Move to Trash moves into a folder of the test's own, so a recorded ⌫ touches nothing outside it and is undone.
    let trash = root.deletingLastPathComponent().appendingPathComponent("FileActionsGoldenTrash-\(UUID())")
    try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: trash) }
    var operations = ReaderLocalFileOperations()
    operations.trash = { photos, progress in
      await BatchTrash.move(photos, operation: { source in
        let destination = trash.appendingPathComponent(UUID().uuidString + "-" + source.lastPathComponent)
        try FileManager.default.moveItem(at: source, to: destination)
        return destination
      }, progress: progress)
    }
    let store = LibraryStore(defaults: defaults, previews: ReaderComposition(
      preferencesURL: preferences, fileFeatures: ReaderFileFeatures(operations: operations)).startingWith(subfolders: false))
    store.transfers.panels = Self.refusingPanels
    await store.start(modelContext: model.mainContext)
    guard opening else { return store }
    await store.openRoot(root)
    try await waitUntil(seconds: 10) { store.localFolders?.results[""] != nil && !store.scans.isScanning && store.visiblePhotos.count == 7 }
    return store
  }

  private func remoteStore(path: String = "/photos", count: Int = 2) async throws -> LibraryStore {
    let host = GoldenHost()
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost.doubles(browsing: BrowsingDouble(list: { _, path, _, _ in await host.list(path) })))
    let store = makeRemoteStore(defaults: UserDefaults(suiteName: "FileActionsGolden.\(UUID())")!,
                                remoteFolderLoader: { try await client.list(source: $0, path: $1) })
    store.transfers.panels = Self.refusingPanels
    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    catalogs.append(model)
    addTeardownBlock { await client.shutdown() }
    await store.start(modelContext: model.mainContext)
    await store.openRemote(GoldenHost.source, path: path)
    try await waitUntil(seconds: 10) { store.visiblePhotos.count == count && !store.isReadingFolder }
    return store
  }

  /// Every panel answers no, so nothing a test reaches can show one.
  static let refusingPanels = ReaderPanels(
    chooseUploadFile: { nil }, confirmUploadReplacement: { _ in false }, chooseFolderDownload: { _ in nil },
    chooseExportFile: { _ in nil }, chooseExportFolder: { _ in nil }, confirmExportReplacement: { _ in false })

  // MARK: Description

  static func describe(_ store: LibraryStore, state: String) -> [String] {
    var lines = ["# \(state)"]
    let menus = ReaderMenus(store: store)
    for top in menus.menus() {
      guard let menu = top.submenu else { continue }
      menu.delegate?.menuNeedsUpdate?(menu)
      for item in menu.items {
        if item.isSeparatorItem { lines.append("menu.\(top.title) ---" + (item.isHidden ? " hidden" : "")); continue }
        let enabled = item.action == #selector(ReaderMenus.performCommand(_:)) ? menus.validateMenuItem(item) : true
        lines.append("menu.\(top.title) " + describe(item, enabled: enabled))
      }
    }
    let tree = FileTree.Coordinator(store)
    for node in rowNodes(store) {
      for action in tree.rowActions(node) {
        lines.append("row.\(node.name) \(action.title)" + (action.enabled ? "" : " disabled"))
      }
      if let cell = tree.outlineView(FileOutline(), viewFor: nil, item: node) {
        lines.append("row.\(node.name) accessibility " + (cell.accessibilityCustomActions()?.map(\.name) ?? []).joined(separator: ", "))
      }
    }
    for item in tree.libraryMenu().items {
      lines.append(item.isSeparatorItem ? "library ---" : "library " + describe(item, enabled: item.isEnabled))
    }
    lines += TopRow.describe(store)
    lines += ViewerKeys.describe(store)
    return lines
  }

  private static func rowNodes(_ store: LibraryStore) -> [FileTree.Coordinator.Node] {
    var nodes: [FileTree.Coordinator.Node] = []
    for name in ["a.png", "notes.md", "data.bin"] {
      guard let file = store.visiblePhotos.first(where: { $0.name == name }) else { continue }
      let node = FileTree.Coordinator.Node(path: file.relativePath, name: name)
      node.file = file
      nodes.append(node)
    }
    let folder = store.isRemote ? "/photos/sub" : "sub"
    nodes.append(FileTree.Coordinator.Node(path: folder, name: "sub"))
    return nodes
  }

  static func describe(_ item: NSMenuItem, enabled: Bool) -> String {
    var text = item.title
    if !item.keyEquivalent.isEmpty { text += " [" + shortcut(item.keyEquivalent, item.keyEquivalentModifierMask) + "]" }
    if !enabled { text += " disabled" }
    if item.isHidden { text += " hidden" }
    if item.state == .on { text += " checked" }
    return text
  }

  static func shortcut(_ key: String, _ modifiers: NSEvent.ModifierFlags) -> String {
    var text = ""
    if modifiers.contains(.control) { text += "⌃" }
    if modifiers.contains(.option) { text += "⌥" }
    if modifiers.contains(.shift) { text += "⇧" }
    if modifiers.contains(.command) { text += "⌘" }
    let names = ["\u{F700}": "↑", "\u{F701}": "↓", "\u{F702}": "←", "\u{F703}": "→", " ": "Space", "\r": "Return"]
    return text + (names[key] ?? key)
  }

  /// The find bar's step buttons, as `DocumentFindBar` draws them from the actions at `.findBar`: each is enabled
  /// exactly while the find bar can step, and the menu bar keeps their shortcuts.
  static func describeFindBar(_ store: LibraryStore) -> [String] {
    ["# find bar"] + PlacedActions.shown(store, at: .findBar(order: 0)).map { item in
      let (action, context) = (item.action, item.context)
      let enabled = action.isEnabled(context)
      return "findbar \(action.title(context)) symbol=\(action.symbol?(context) ?? "") help=\(action.help?(context) ?? "")"
        + " enabled=" + (enabled == store.documentRenderer.find.canStep ? "canStep" : "\(enabled)")
    }
  }

  /// The action the window's key handler takes for each key, in every mode, as `LibraryActionHost.windowKey` answers it
  /// for the store in that mode: the window's keys for delete, previous, next, the selection and Pin.
  static func describeKeys(_ store: LibraryStore) throws -> [String] {
    var lines = ["# keys"]
    let codes: [(UInt16, String)] = [(51, "⌫"), (117, "⌦"), (49, "Space"), (3, "F"), (5, "G"), (123, "←"), (124, "→"), (36, "Return")]
    let modifierSets: [(NSEvent.ModifierFlags, String)] = [([], ""), (.command, "⌘"), (.shift, "⇧"), (.option, "⌥")]
    let image = try XCTUnwrap(store.visiblePhotos.first { $0.name == "a.png" })
    func set(viewing: Bool, selecting: Bool) {
      store.showFile(image)
      if store.isSelecting != selecting { store.toggleSelectMode() }
      if selecting, store.batchSelection.ids.isEmpty { store.toggleCurrentSelection() }
      if !viewing {
        store.viewMode = .contactSheet
        store.updateGridSelection([image.id], currentID: image.id)
      }
    }
    for (code, name) in codes {
      for (modifiers, prefix) in modifierSets {
        for viewing in [false, true] {
          for selecting in [false, true] {
            set(viewing: viewing, selecting: selecting)
            XCTAssertEqual(store.viewMode == .inspect, viewing)
            XCTAssertEqual(store.isSelecting, selecting)
            for editing in [false, true] {
              let key = LibraryActionHost(store: store).windowKey(keyCode: code, modifiers: modifiers, editingText: editing)
              guard let action = key.map({ ViewerKeys.names[$0.action.id] ?? $0.action.id }) else { continue }
              lines.append("key \(prefix)\(name) viewing=\(viewing) selecting=\(selecting) editing=\(editing) -> \(action)")
            }
          }
        }
      }
    }
    return lines
  }
}

/// The top row of Files and Icons mode and its More menu, as `FileRow`, `FileActions` and `PlacedActions` draw them
/// from the registry: the buttons in order with what each shows and says.
@MainActor
enum TopRow {
  /// The names the golden file gives the buttons, where they differ from the action's id.
  private static let names = ["toggle-selection": "select", "pin-and-next": "pin"]

  static func describe(_ store: LibraryStore) -> [String] {
    var lines: [String] = []
    // Files mode draws `FileRow` for the file on show; Icons mode draws the actions only while something is chosen.
    let filesRow = store.viewMode == .inspect && store.selectedPhoto != nil
    guard filesRow || !store.actionPhotos.isEmpty else { return ["top none"] }
    if filesRow {
      lines += buttons(store, .choosing(order: 0)) + buttons(store, .navigation(order: 0))
    }
    lines += buttons(store, .viewerBar(order: 0))
    lines.append("top more symbol=ellipsis label=More actions")
    for (index, item) in PlacedActions.shown(store, at: .viewerMenu(order: 0, separatorBefore: false)).enumerated() {
      if item.placement.separatorBefore, index > 0 { lines.append("more ---") }
      lines.append("more \(item.action.title(item.context))" + (item.action.help?(item.context).map { " help=\($0)" } ?? "")
                   + (item.action.isEnabled(item.context) ? "" : " disabled"))
    }
    return lines
  }

  private static func buttons(_ store: LibraryStore, _ place: FileActionPlacement) -> [String] {
    PlacedActions.shown(store, at: place).map { item in
      let (action, context) = (item.action, item.context)
      let disabled = action.isEnabled(context) ? "" : " disabled"
      guard let symbol = action.symbol?(context) else { return "top \(action.title(context))" + disabled }
      var text = "top \(names[action.id] ?? action.id) symbol=\(symbol)"
      switch action.tint?(context) {
      case .muted?: text += " tint=muted"
      case .highlighted?: text += " tint=amber"
      case .destructive?: text += " tint=red"
      case .standard?, nil: break
      }
      if let help = action.help?(context) { text += " help=\(help)" }
      return text + " label=\(action.accessibilityLabel?(context) ?? action.title(context))" + disabled
    }
  }
}

/// The keys the viewer takes while it has the focus, as `MediaStage` answers them from the actions' keys, and the
/// window's keys.
@MainActor
enum ViewerKeys {
  static func describe(_ store: LibraryStore) -> [String] {
    guard store.selectedPhoto != nil, store.viewMode == .inspect else { return [] }
    let host = LibraryActionHost(store: store)
    return [(" ", "Space"), ("\r", "Return"), ("\u{1B}", "Escape"), ("f", "F"), ("g", "G"), ("x", "X")].map { key, name in
      "stage \(name) -> \(host.viewerKey(key).map { stageNames[$0.action.id] ?? $0.action.id } ?? "ignored")"
    }
  }

  /// The names the golden file gives the window's keys, recorded from the enum the reader had before.
  static let names = ["pin-and-next": "favorite", "toggle-selection": "toggleSelection"]
  /// The names the golden file gives the viewer's keys: the ids the actions had before Pin and Next took its own.
  static let stageNames = ["pin-and-next": "pin"]
}

private actor GoldenHost {
  static let source = HostSource(id: String(repeating: "f", count: 64), name: "Golden")
  /// A folder of files each over the reader's limit for its kind, and an image, which has none.
  static let large = "/large"
  static let largeFiles: [String: Int64] = ["big.md": 1 << 40, "big.mov": 1 << 40, "big.pdf": 1 << 40, "big.png": 1 << 40]
  func list(_ root: String) -> HostListing {
    let files = root == "/photos" ? ["notes.md": Int64(7), "data.bin": 9] : root == Self.large ? Self.largeFiles : [:]
    let folders = root == "/photos" ? ["sub"] : []
    return HostListing(id: UUID(), entries: files.sorted { $0.key < $1.key }.map {
      HostEntry(name: $0.key, path: root + "/" + $0.key, directory: false, size: $0.value, modified: "fixture")
    } + folders.map { HostEntry(name: $0, path: root + "/" + $0, directory: true, size: 0, modified: "fixture") })
  }
}
