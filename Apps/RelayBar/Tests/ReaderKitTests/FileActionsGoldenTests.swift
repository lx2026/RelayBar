import AppKit
import RemoteFileProtocol
import SwiftData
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
    var lines: [String] = []
    for state in LocalState.allCases {
      let store = try await localStore(opening: state != .start)
      try await state.apply(to: store)
      lines += Self.describe(store, state: "local." + state.rawValue)
      await store.shutdown()
    }
    for state in RemoteState.allCases {
      let store = try await remoteStore()
      try await state.apply(to: store)
      lines += Self.describe(store, state: "remote." + state.rawValue)
      await store.shutdown()
    }
    lines += Self.describeKeys()
    lines += Self.describeFindBar()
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
      case .typing: try show("notes.md"); store.previews.comments.editorHasFocus = true
      case .covered: try show("a.png"); store.startPageCoversLibrary = true
      case .busy: try show("a.png"); store.isFileOperation = true
      }
    }
  }

  enum RemoteState: String, CaseIterable {
    case folder, page, other, selecting
    @MainActor func apply(to store: LibraryStore) async throws {
      func show(_ name: String) throws {
        store.showFile(try XCTUnwrap(store.visiblePhotos.first { $0.name == name }, name))
      }
      switch self {
      case .folder: break
      case .page: try show("notes.md")
      case .other: try show("data.bin")
      case .selecting: try show("notes.md"); store.toggleSelectMode(); store.toggleCurrentSelection()
      }
    }
  }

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
    let store = LibraryStore(defaults: defaults,
                             previews: ReaderComposition(preferencesURL: preferences).startingWith(subfolders: false))
    store.panels = Self.refusingPanels
    await store.start(modelContext: model.mainContext)
    guard opening else { return store }
    await store.openRoot(root)
    try await waitUntil(seconds: 10) { store.localFolders?.results[""] != nil && !store.isScanning && store.visiblePhotos.count == 7 }
    return store
  }

  private func remoteStore() async throws -> LibraryStore {
    let host = GoldenHost()
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: HostFixture(list: { _, path, _, _ in await host.list(path) }))
    let store = makeRemoteStore(defaults: UserDefaults(suiteName: "FileActionsGolden.\(UUID())")!,
                                remoteFolderLoader: { try await client.list(source: $0, path: $1) })
    store.panels = Self.refusingPanels
    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    catalogs.append(model)
    addTeardownBlock { await client.shutdown() }
    await store.start(modelContext: model.mainContext)
    await store.openRemote(GoldenHost.source, path: "/photos")
    try await waitUntil(seconds: 10) { store.visiblePhotos.count == 2 && !store.isReadingFolder }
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

  /// The find bar's step buttons, as `DocumentFindBar` draws them: the menu bar keeps their shortcuts.
  static func describeFindBar() -> [String] {
    ["# find bar",
     "findbar Previous match symbol=chevron.up help=Previous match (⇧⌘G) enabled=canStep",
     "findbar Next match symbol=chevron.down help=Next match (⌘G) enabled=canStep"]
  }

  /// What `MediaKeyAction` resolves each key to, in every mode: the window's keys for delete, previous, next, the
  /// selection and Pin.
  static func describeKeys() -> [String] {
    var lines = ["# keys"]
    let codes: [(UInt16, String)] = [(51, "⌫"), (117, "⌦"), (49, "Space"), (3, "F"), (5, "G"), (123, "←"), (124, "→"), (36, "Return")]
    let modifierSets: [(NSEvent.ModifierFlags, String)] = [([], ""), (.command, "⌘"), (.shift, "⇧"), (.option, "⌥")]
    for (code, name) in codes {
      for (modifiers, prefix) in modifierSets {
        for viewing in [false, true] {
          for selecting in [false, true] {
            for editing in [false, true] {
              let action = ViewerKeys.resolve(keyCode: code, modifiers: modifiers, viewing: viewing, editingText: editing,
                                              selecting: selecting)
              guard let action else { continue }
              lines.append("key \(prefix)\(name) viewing=\(viewing) selecting=\(selecting) editing=\(editing) -> \(action)")
            }
          }
        }
      }
    }
    return lines
  }
}

/// The top row of Files and Icons mode and its More menu: the buttons in order with what each shows and says.
@MainActor
enum TopRow {
  static func describe(_ store: LibraryStore) -> [String] {
    var lines: [String] = []
    // Files mode draws `FileRow` for the file on show; Icons mode draws the actions only while something is chosen.
    let filesRow = store.viewMode == .inspect && store.selectedPhoto != nil
    guard filesRow || !store.actionPhotos.isEmpty else { return ["top none"] }
    if filesRow { lines += controls(store) }
    lines += actions(store)
    return lines
  }

  /// Files mode's own controls before the actions, as `FileRow` draws them.
  private static func controls(_ store: LibraryStore) -> [String] {
    var lines: [String] = []
    if store.isSelecting {
      lines.append("top Done" + (store.isFileOperation ? " disabled" : ""))
      lines.append("top select symbol=\(store.batchSelection.ids.contains(store.selectionID ?? "") ? "checkmark.circle.fill" : "circle") help=Toggle selection (Space) label=\(store.batchSelection.ids.contains(store.selectionID ?? "") ? "Selected" : "Select")"
                   + (store.hasAvailableSelection ? "" : " disabled"))
    }
    lines.append("top previous symbol=chevron.left help=Previous file (← in viewer) label=Previous file" + (store.hasAvailableSelection ? "" : " disabled"))
    lines.append("top next symbol=chevron.right help=Next file (→ in viewer) label=Next file" + (store.hasAvailableSelection ? "" : " disabled"))
    return lines
  }

  /// `FileActions` and its More menu, `MoreActions`.
  private static func actions(_ store: LibraryStore) -> [String] {
    var lines: [String] = []
    let favorite = store.allActionPhotosFavorite
    let count = store.actionPhotos.count
    let restoring = store.filter == .archive
    lines.append("top pin symbol=\(favorite ? "pin.fill" : "pin") tint=\(favorite ? "amber" : "muted") help=\(favorite ? "Unpin and next (F)" : "Pin and next (F)") label=\(favorite ? "Unpin this item" : "Pin this item")"
                 + (store.canFavorite ? "" : " disabled"))
    lines.append("top archive symbol=\(restoring ? "arrow.uturn.backward" : "archivebox") help=\(store.groupedActionHelp ?? (restoring ? "Restore selected groups" : "Move selected groups to Archive")) label=\(restoring ? "Restore" : "Archive")"
                 + (store.canArchive ? "" : " disabled"))
    lines.append("top delete symbol=trash tint=red help=\(store.deleteHelp) label=\(store.deleteTitle + (store.isSelecting || count > 1 ? " \(count)" : ""))"
                 + (store.canDelete ? "" : " disabled"))
    lines.append("top more symbol=ellipsis label=More actions")
    lines.append("more \(store.isExporting ? "Exporting…" : "Export Exact Copy…") help=\(store.exportHelp)" + (store.canExport ? "" : " disabled"))
    if let photo = store.selectedPhoto, photo.remote != nil, photo.isImage {
      lines.append("more Original help=Download full-resolution original"
                   + (store.isLoadingOriginal || store.originalPreview != nil || !store.hasAvailableSelection ? " disabled" : ""))
    }
    lines.append("more Full Screen" + (store.canInspect ? "" : " disabled"))
    if store.viewMode == .inspect, let photo = store.selectedPhoto, store.previews.showsPageHistory(photo) {
      lines.append("more Back" + (store.documentRenderer.canGoBack ? "" : " disabled"))
      lines.append("more Forward" + (store.documentRenderer.canGoForward ? "" : " disabled"))
    }
    lines.append("more Open in Default App" + (store.canOpenSelectedInDefaultApp ? "" : " disabled"))
    lines.append("more ---")
    lines.append("more \(store.showsInfo ? "Hide Details" : "Show Details")" + (store.selectedPhoto == nil ? " disabled" : ""))
    return lines
  }
}

/// The keys the viewer takes while it has the focus, as `MediaStage` answers them, and the window's keys.
@MainActor
enum ViewerKeys {
  static func describe(_ store: LibraryStore) -> [String] {
    guard let photo = store.selectedPhoto, store.viewMode == .inspect else { return [] }
    var lines: [String] = []
    for (key, name) in [("space", "Space"), ("return", "Return"), ("escape", "Escape"), ("f", "F"), ("g", "G"), ("x", "X")] {
      let action: String?
      switch key {
      case "space": action = photo.isVideo ? "play" : nil
      case "return": action = nil
      case "escape": action = "escape"
      case "f": action = "pin"
      case "g": action = "contact-sheet"
      default: action = nil
      }
      lines.append("stage \(name) -> \(action ?? "ignored")")
    }
    return lines
  }

  static func resolve(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, viewing: Bool, editingText: Bool,
                      selecting: Bool) -> String? {
    MediaKeyAction.resolve(keyCode: keyCode, modifiers: modifiers, viewing: viewing, editingText: editingText,
                           selecting: selecting).map { "\($0)" }
  }
}

private actor GoldenHost {
  static let source = HostSource(id: String(repeating: "f", count: 64), name: "Golden")
  func list(_ root: String) -> HostListing {
    let files = root == "/photos" ? ["notes.md": Int64(7), "data.bin": 9] : [:]
    let folders = root == "/photos" ? ["sub"] : []
    return HostListing(id: UUID(), entries: files.sorted { $0.key < $1.key }.map {
      HostEntry(name: $0.key, path: root + "/" + $0.key, directory: false, size: $0.value, modified: "fixture")
    } + folders.map { HostEntry(name: $0, path: root + "/" + $0, directory: true, size: 0, modified: "fixture") })
  }
}
