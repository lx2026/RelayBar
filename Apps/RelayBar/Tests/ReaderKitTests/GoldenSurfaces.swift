import AppKit
import SwiftUI
import XCTest
@testable import ReaderKit
@testable import ReaderViews

/// The sections of the file action golden data that are read through what a person's click, key or menu goes
/// through: the views' own values, AppKit's matching of a menu's key equivalents, the sidebar tree's key handler and
/// double click, and the window's key monitor. The same code records them at `8e6d4d5` and now, so the golden lines
/// prove the two alike. Nothing is shown: windows stay off screen and never become key, every panel answers no, and a
/// deletion goes to a folder of the test's own and is undone.
@MainActor
enum GoldenSurfaces {
  // MARK: Views

  /// The views whose bodies hold the reader's file controls; any other view (a chip, a switch, the file itself) is
  /// not read.
  static let reader = ViewReader(
    opening: ["ReaderColumn", "IconsWorkspace", "IconsRow", "FileRow", "FileActions", "MoreActions", "IconMenu",
              "DocumentHistoryItems", "PlacedActions", "ActionButton", "DocumentFindBar"],
    colour: { colour in
      if colour == ReaderPalette.amber { return "amber" }
      if colour == ReaderPalette.red { return "red" }
      if colour == ReaderPalette.muted { return "muted" }
      return "other"
    })

  /// The top row and its More menu as the reader's column draws them for the store's state.
  static func describeViews(_ store: LibraryStore, state: String) -> [String] {
    ["# view.\(state)"] + reader.read(ReaderColumn(store: store, leading: .none)).map { line($0) }
  }

  /// The find bar over a page, open, as its view draws it.
  static func describeFindBarView(_ bar: some View) -> [String] {
    ["# view.find bar"] + reader.read(bar).map { line($0, place: "findbar") }
  }

  static func line(_ control: ViewReader.Control, place: String? = nil) -> String {
    let place = place ?? (control.inMenu ? "more" : "top")
    var text = "view \(place)"
    switch control.kind {
    case .divider: return text + " ---"
    case .menu: text += " menu"
    case .button: break
    }
    if let symbol = control.symbol { text += " symbol=\(symbol)" } else if let title = control.title { text += " \(title)" }
    if let style = control.style { text += " style=\(style)" }
    if let tint = control.tint { text += " tint=\(tint)" }
    if let help = control.help, !help.isEmpty { text += " help=\(help)" }
    if let label = control.label { text += " label=\(label)" }
    if control.disabled { text += " disabled" }
    return text
  }

  // MARK: Key equivalents

  /// Which menu bar item each of the menus' key equivalents fires, as AppKit matches and validates it: every item is
  /// pointed at a recorder that validates as the menus do and notes the item it is sent, so nothing runs.
  static func describeKeyEquivalents(_ store: LibraryStore, state: String) -> [String] {
    var lines = ["# keyeq.\(state)"]
    _ = NSApplication.shared
    let menus = ReaderMenus(store: store)
    let tops = menus.menus().compactMap(\.submenu)
    let recorder = MenuRecorder(menus: menus)
    var keys: [(String, NSEvent.ModifierFlags)] = []
    for menu in tops {
      menu.delegate?.menuNeedsUpdate?(menu)
      for item in menu.items where !item.isSeparatorItem {
        item.target = recorder
        let key = (item.keyEquivalent, item.keyEquivalentModifierMask.intersection([.command, .shift, .option, .control]))
        if !item.keyEquivalent.isEmpty, !keys.contains(where: { $0.0 == key.0 && $0.1 == key.1 }) { keys.append(key) }
      }
    }
    for (key, modifiers) in keys {
      recorder.fired = []
      guard let event = keyEvent(keyCode(key), modifiers) else { continue }
      var taken = false
      for menu in tops where !taken { taken = menu.performKeyEquivalent(with: event) }
      lines.append("keyeq \(FileActionsGoldenTests.shortcut(key, modifiers)) -> "
                   + (recorder.fired.isEmpty ? (taken ? "taken, nothing sent" : "none") : recorder.fired.joined(separator: ", ")))
    }
    return lines
  }

  /// The ANSI key code of a key equivalent's character.
  static func keyCode(_ key: String) -> UInt16 {
    let codes: [String: UInt16] = ["a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11,
                                   "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "[": 33, "i": 34,
                                   "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, "\u{F700}": 126, "\u{F701}": 125,
                                   "\u{F702}": 123, "\u{F703}": 124]
    return codes[key.lowercased()] ?? 0
  }

  // MARK: The sidebar tree

  /// The tree's keys on a file row, the file with nothing to show and a folder row, through the outline's own key
  /// handler, and what each did: the file on show, the folder shown, whether the folder is expanded, the selected row,
  /// and whether the file went to the Trash, which is then undone.
  static func describeTree(_ store: LibraryStore, label: String, rows: [String]) async throws -> [String] {
    var lines = ["# tree.\(label)"]
    let host = NSHostingView(rootView: LibraryColumn(store: store).observingParts(of: store).frame(width: 260, height: 700))
    let window = QuietWindow(size: NSSize(width: 260, height: 700))
    window.contentView = host
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    host.layoutSubtreeIfNeeded()
    let outline = try XCTUnwrap(outline(in: host))
    let coordinator = try XCTUnwrap(outline.dataSource as? FileTree.Coordinator)
    coordinator.update(store)
    let keys: [(UInt16, NSEvent.ModifierFlags, String)] = [
      (125, .command, "⌘↓"), (51, [], "⌫"), (117, [], "⌦"), (51, .command, "⌘⌫"), (117, .command, "⌘⌦"),
      (51, .shift, "⇧⌫"),
    ]
    for (code, modifiers, name) in keys {
      for row in rows {
        try await reset(store, listing: rows[0])
        store.showFile(try XCTUnwrap(store.visiblePhotos.first { $0.name == rows[0] }))
        try await collapse(row: "sub", store: store, outline: outline, coordinator: coordinator)
        guard let index = rowIndex(row, in: outline) else { lines.append("tree \(name) on \(row) -> no row"); continue }
        outline.selectRowIndexes([index], byExtendingSelection: false)
        try await settle(store)
        let before = snapshot(store, outline)
        guard let event = keyEvent(code, modifiers) else { continue }
        outline.keyDown(with: event)
        try await settle(store)
        coordinator.update(store)
        let after = snapshot(store, outline)
        lines.append("tree \(name) on \(row) -> " + change(before, after))
        try await undoDeletion(store, listing: before.files)
      }
    }
    return lines
  }

  /// A double click on each row, through the tree's own double click: which export it asks for, if any.
  static func describeDoubleClick(_ store: LibraryStore, label: String, rows: [String]) async throws -> [String] {
    var lines = ["# doubleclick.\(label)"]
    var asked: [String] = []
    let panels = store.transfers.panels
    store.transfers.panels = ReaderPanels(chooseUploadFile: { nil }, confirmUploadReplacement: { _ in false },
                                chooseFolderDownload: { _ in nil }, chooseExportFile: { asked.append("file \($0.name)"); return nil },
                                chooseExportFolder: { asked.append("folder \($0.name)"); return nil },
                                confirmExportReplacement: { _ in false })
    defer { store.transfers.panels = panels }
    let coordinator = FileTree.Coordinator(store)
    for row in rows {
      try await reset(store, listing: rows[0])
      store.showFile(try XCTUnwrap(store.visiblePhotos.first { $0.name == rows[0] }))
      asked = []
      let node: FileTree.Coordinator.Node
      if let file = store.visiblePhotos.first(where: { $0.name == row }) {
        // Export Exact Copy… of a file on this Mac asks with its own save panel, which a test may not open.
        XCTAssertFalse(!store.isRemote && store.hasNoPreview(file), "\(row) would open a save panel")
        guard store.isRemote || !store.hasNoPreview(file) else { continue }
        node = FileTree.Coordinator.Node(path: file.relativePath, name: row)
        node.file = file
      } else {
        node = FileTree.Coordinator.Node(path: store.isRemote ? "/photos/\(row)" : row, name: row)
      }
      let clicked = ClickedOutline()
      clicked.node = node
      coordinator.doubleClicked(clicked)
      try await settle(store)
      lines.append("doubleclick \(row) -> " + (asked.isEmpty ? "nothing" : "asks " + asked.joined(separator: ", "))
                   + " shown=\(store.selectedPhoto?.name ?? "none")")
    }
    return lines
  }

  // MARK: The window's keys

  /// Keys through the window's key monitor, with the focus on the window itself: whether each is taken, and what it
  /// changed. ⇧F opens Find in a document that can be searched; the others are the window's file keys.
  static func describeWindowKeys(_ store: LibraryStore, files: [String]) async throws -> [String] {
    var lines = ["# window keys"]
    let window = QuietWindow(size: NSSize(width: 400, height: 300))
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    window.contentView = content
    defer { window.contentView = nil }
    let monitor = MediaKeyboardShortcuts.Coordinator(store: store)
    let keys: [(UInt16, NSEvent.ModifierFlags, String)] = [
      (3, .shift, "⇧F"), (3, [], "F"), (124, [], "→"), (123, [], "←"), (49, [], "Space"), (51, [], "⌫"), (5, [], "G"),
      (53, [], "Escape"),
    ]
    for (code, modifiers, name) in keys {
      for file in files {
        try await reset(store, listing: files[0])
        store.showFile(try XCTUnwrap(store.visiblePhotos.first { $0.name == file }))
        try await settle(store)
        window.makeFirstResponder(content)
        let before = snapshot(store, nil)
        guard let event = keyEvent(code, modifiers) else { continue }
        let taken = monitor.handle(event, in: window) == nil
        try await settle(store)
        let after = snapshot(store, nil)
        lines.append("window \(name) on \(file) -> " + (taken ? "taken" : "passed") + " " + change(before, after))
        store.documentRenderer.find.close()
        if store.viewMode != .inspect { store.viewMode = .inspect }
        if store.favorites != before.pins, let pinned = store.visiblePhotos.first(where: { $0.name == file }) {
          // Pin and Next pinned the file and moved on: show it again and unpin it.
          store.showFile(pinned)
          store.toggleFavorite()
        }
        try await undoDeletion(store, listing: before.files)
      }
    }
    return lines
  }

  // MARK: The icon grid's keys

  /// Keys on the icon grid through the grid's own key handler, on a folder's tile and two files' tiles, and what each
  /// changed. The grid stays off screen; Return on a file and G open the viewer, as they did.
  static func describeGrid(_ store: LibraryStore, label: String, tiles: [String]) async throws -> [String] {
    var lines = ["# grid.\(label)"]
    store.viewMode = .contactSheet
    try await settle(store)
    let host = NSHostingView(rootView: NativeContactSheet(store: store).observingParts(of: store).frame(width: 700, height: 500))
    let window = QuietWindow(size: NSSize(width: 700, height: 500))
    window.contentView = host
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    host.layoutSubtreeIfNeeded()
    let grid = try XCTUnwrap(view(MediaCollectionView.self, in: host))
    let coordinator = try XCTUnwrap(grid.delegate as? NativeContactSheet.Coordinator)
    let keys: [(UInt16, NSEvent.ModifierFlags, String)] = [(36, [], "Return"), (5, [], "G"), (3, [], "F"), (53, [], "Escape")]
    for (code, modifiers, name) in keys {
      for tile in tiles {
        try await reset(store, listing: tiles[1])
        store.viewMode = .contactSheet
        try await settle(store)
        host.layoutSubtreeIfNeeded()
        let index: Int
        if let folder = coordinator.folders.firstIndex(where: { ($0.path as NSString).lastPathComponent == tile }) {
          index = folder
        } else if let file = coordinator.photos.firstIndex(where: { $0.name == tile }) {
          index = coordinator.folders.count + file
          coordinator.preview(index)
        } else {
          lines.append("grid \(name) on \(tile) -> no tile"); continue
        }
        grid.currentIndex = index
        try await settle(store)
        let before = snapshot(store, nil)
        guard let event = keyEvent(code, modifiers) else { continue }
        grid.keyDown(with: event)
        try await settle(store)
        let after = snapshot(store, nil)
        lines.append("grid \(name) on \(tile) -> " + change(before, after))
        // Pin and Next pinned the file on show and moved on: pin back exactly what was pinned before.
        for photo in store.visiblePhotos where store.favorites.contains(photo.id) != before.pins.contains(photo.id) {
          store.showFile(photo)
          store.toggleFavorite()
        }
      }
    }
    store.viewMode = .inspect
    return lines
  }

  // MARK: What a viewer offers in place of a file

  /// The buttons a viewer offers in place of a file it cannot show, after its own Retry, as the view that holds them
  /// draws them: plain over a page, filled in a message with the last one prominent when there is no Retry.
  static func describeUnavailable(_ store: LibraryStore, label: String, files: [String]) async throws -> [String] {
    var lines = ["# unavailable.\(label)"]
    let reader = ViewReader(opening: ["UnavailableActions"], colour: { _ in "other" })
    func describe(_ name: String) {
      for (label, style) in [("plain", UnavailableActions.Style.plain), ("filled", .filled(retries: false)),
                             ("filled after Retry", .filled(retries: true))] {
        let buttons = reader.read(UnavailableActions(store: store, style: style)).map { control in
          (control.title ?? "") + (control.prominent == true ? " prominent" : "") + (control.disabled ? " disabled" : "")
        }
        lines.append("unavailable \(name) \(label) -> " + (buttons.isEmpty ? "none" : buttons.joined(separator: " | ")))
      }
    }
    for name in files {
      let photo = try XCTUnwrap(store.visiblePhotos.first { $0.name == name }, name)
      store.showFile(photo)
      store.playback.clear()
      describe(name)
      guard photo.isVideo else { continue }
      // The same video once it failed to play, through the playback's own preparation, whose load fails.
      store.playback.prepare(photo, downloadOriginal: true, load: { _ in throw CocoaError(.fileReadCorruptFile) })
      for _ in 0..<1_000 where store.playback.failure == nil { try await Task.sleep(for: .milliseconds(2)) }
      describe(name + " after it failed to play")
      store.playback.clear()
    }
    return lines
  }

  // MARK: Helpers

  struct Snapshot: Equatable {
    var shown: String
    var folder: String
    var expanded: Bool
    var row: String
    var files: Int
    var pending: Int
    var find: Bool
    var pins: Set<String>
    var mode: String
    var chosen: Int
  }

  static func snapshot(_ store: LibraryStore, _ outline: NSOutlineView?) -> Snapshot {
    let row = outline.flatMap { outline in (outline.item(atRow: outline.selectedRow) as? FileTree.Coordinator.Node)?.name } ?? "-"
    let expanded = store.remoteFolders.map { $0.expanded.contains("/photos/sub") } ?? store.localFolders?.expanded.contains("sub") ?? false
    return Snapshot(shown: store.selectedPhoto?.name ?? "none", folder: store.selectedFolderPath, expanded: expanded, row: row,
                    files: store.photos.count, pending: store.mutations.pendingDeletionItems.count,
                    find: store.documentRenderer.find.isOpen, pins: store.favorites, mode: "\(store.viewMode)",
                    chosen: store.batchSelection.ids.count)
  }

  static func change(_ before: Snapshot, _ after: Snapshot) -> String {
    var changes: [String] = []
    if before.shown != after.shown { changes.append("shown=\(after.shown)") }
    if before.folder != after.folder { changes.append("folder=\(after.folder)") }
    if before.expanded != after.expanded { changes.append("expanded=\(after.expanded)") }
    if before.row != after.row { changes.append("row=\(after.row)") }
    if before.files != after.files { changes.append("files \(before.files)->\(after.files)") }
    if before.pending != after.pending { changes.append("pending deletion \(after.pending)") }
    if before.find != after.find { changes.append("find=\(after.find)") }
    if before.pins != after.pins { changes.append("pins \(before.pins.count)->\(after.pins.count)") }
    if before.mode != after.mode { changes.append("mode=\(after.mode)") }
    if before.chosen != after.chosen { changes.append("chosen \(before.chosen)->\(after.chosen)") }
    return changes.isEmpty ? "no change" : changes.joined(separator: " ")
  }

  static func settle(_ store: LibraryStore) async throws {
    for _ in 0..<200 {
      await Task.yield()
      if !store.fileWork.isFileOperation, !store.scans.isScanning, !store.isReadingFolder { break }
      try await Task.sleep(for: .milliseconds(5))
    }
    try await Task.sleep(for: .milliseconds(20))
  }

  /// Back to the library's top folder, as each recorded step starts, once `name` is listed there.
  static func reset(_ store: LibraryStore, listing name: String) async throws {
    let top = store.isRemote ? "/photos" : ""
    if store.selectedFolderPath != top || !store.visiblePhotos.contains(where: { $0.name == name }) { store.selectFolder(top) }
    for _ in 0..<1_000 where !store.visiblePhotos.contains(where: { $0.name == name }) || store.isReadingFolder {
      try await Task.sleep(for: .milliseconds(5))
    }
    try await settle(store)
  }

  /// A key as the keyboard sends it: its characters come from the key code, the modifiers and the keyboard layout.
  static func keyEvent(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags) -> NSEvent? {
    guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true) else { return nil }
    var flags: CGEventFlags = []
    if modifiers.contains(.command) { flags.insert(.maskCommand) }
    if modifiers.contains(.shift) { flags.insert(.maskShift) }
    if modifiers.contains(.option) { flags.insert(.maskAlternate) }
    if modifiers.contains(.control) { flags.insert(.maskControl) }
    event.flags = flags
    return NSEvent(cgEvent: event)
  }

  /// Takes back a deletion a step made, and waits until its file is listed again.
  static func undoDeletion(_ store: LibraryStore, listing count: Int) async throws {
    if !store.mutations.pendingDeletionItems.isEmpty { store.mutations.undoPendingDeletion() }
    if store.mutations.canUndoTrash { store.mutations.undoTrash() }
    for _ in 0..<1_000 where store.photos.count < count || store.fileWork.isFileOperation || !store.mutations.pendingDeletionItems.isEmpty {
      try await Task.sleep(for: .milliseconds(5))
    }
    try await settle(store)
    XCTAssertGreaterThanOrEqual(store.photos.count, count, "the deleted file is back")
  }

  private static func collapse(row: String, store: LibraryStore, outline: NSOutlineView,
                               coordinator: FileTree.Coordinator) async throws {
    if let remote = store.remoteFolders, remote.expanded.contains("/photos/sub") { store.setRemoteFolderExpanded("/photos/sub", false) }
    if let local = store.localFolders, local.expanded.contains("sub") { local.toggle("sub") }
    coordinator.update(store)
    try await settle(store)
  }

  static func rowIndex(_ name: String, in outline: NSOutlineView) -> Int? {
    (0..<outline.numberOfRows).first { (outline.item(atRow: $0) as? FileTree.Coordinator.Node)?.name == name }
  }

  static func view<V: NSView>(_ type: V.Type, in view: NSView) -> V? {
    if let found = view as? V { return found }
    for child in view.subviews { if let found = Self.view(type, in: child) { return found } }
    return nil
  }

  static func outline(in view: NSView) -> NSOutlineView? {
    if let outline = view as? NSOutlineView { return outline }
    for child in view.subviews { if let found = outline(in: child) { return found } }
    return nil
  }
}

/// Takes the menu bar's items' actions in place of their targets, validating as the menus do, and notes what it is sent.
@MainActor
final class MenuRecorder: NSObject, NSMenuItemValidation {
  let menus: ReaderMenus
  var fired: [String] = []
  init(menus: ReaderMenus) { self.menus = menus }
  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    item.action == #selector(ReaderMenus.performCommand(_:)) ? menus.validateMenuItem(item) : true
  }
  @objc func performCommand(_ sender: NSMenuItem) { fired.append(sender.title) }
  @objc func performClose(_ sender: Any?) { fired.append("responder Close") }
  @objc func cut(_ sender: Any?) { fired.append("responder Cut") }
  @objc func copy(_ sender: Any?) { fired.append("responder Copy") }
  @objc func paste(_ sender: Any?) { fired.append("responder Paste") }
  @objc func pasteAsPlainText(_ sender: Any?) { fired.append("responder Paste and Match Style") }
  @objc func delete(_ sender: Any?) { fired.append("responder Delete") }
  @objc func selectAll(_ sender: Any?) { fired.append("responder Select All") }
}

/// An outline whose clicked row is the one a test names, for the tree's double click.
final class ClickedOutline: NSOutlineView {
  var node: Any?
  override var clickedRow: Int { node == nil ? -1 : 0 }
  override func item(atRow row: Int) -> Any? { row == 0 ? node : nil }
}
