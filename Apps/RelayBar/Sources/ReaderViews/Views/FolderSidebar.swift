import PreviewSupport
import AppKit
import ReaderKit
import SwiftUI

/// The left column: the Files/Icons switch beside the window controls, search, the tree (or, while a query is typed,
/// the results) and the filters.
struct LibraryColumn: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  private var hasLibrary: Bool { store.activeRootID != nil && !store.rootUnavailable }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        Color.clear.frame(width: ReaderMetrics.windowControlsWidth - ReaderMetrics.inset + 6)
        ModeSwitch(store: store)
        Spacer(minLength: 6)
        if hasLibrary || store.isReadingFolder { BackButton(store: store) }
        SidebarButton(store: store)
      }
      .padding(.leading, ReaderMetrics.inset).padding(.trailing, 10)
      .frame(height: ReaderMetrics.topRowHeight)
      .background(WindowDragArea())
      if hasLibrary {
        SearchBar(store: store).padding(.horizontal, 8).padding(.bottom, 6)
        if searchState.isSearching {
          SearchResultsColumn(store: store).disabled(fileWork.isFileOperation)
        } else {
          FileTree(store: store).disabled(fileWork.isFileOperation)
        }
        LibraryFooter(store: store)
      } else {
        Spacer(minLength: 0)
      }
    }
    .background(ReaderPalette.panel)
  }
}

private struct SearchBar: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  var body: some View {
    HStack(spacing: 4) {
      LibrarySearchField(store: store)
    }
    .padding(.leading, 3).padding(.trailing, 2)
    .frame(height: 28)
    .background(ReaderPalette.fill, in: RoundedRectangle(cornerRadius: ReaderMetrics.radius, style: .continuous))
    .disabled(fileWork.isFileOperation)
  }
}

/// The kind filter, favourites only and Archive.
private struct LibraryFooter: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  var body: some View {
    let favoritesOnly = store.filter == .favorites
    let archive = store.filter == .archive
    HStack(spacing: 4) {
      KindFilterMenu(store: store)
      Spacer(minLength: 0)
      Button(action: store.refresh) { Image(systemName: "arrow.clockwise") }
        .buttonStyle(IconButtonStyle())
        .disabled(!store.canRefresh)
        .accessibilityLabel("Refresh folder")
        .help("Refresh folder (⌘R)")
      Button { store.setFilter(favoritesOnly ? .all : .favorites) } label: {
        Image(systemName: favoritesOnly ? "pin.fill" : "pin")
      }
      .buttonStyle(IconButtonStyle(tint: favoritesOnly ? ReaderPalette.amber : ReaderPalette.muted, isOn: favoritesOnly))
      .disabled(archive)
      .accessibilityLabel("Show pinned items only").accessibilityAddTraits(favoritesOnly ? .isSelected : [])
      .help("Show pinned items only")
      Button { store.setFilter(archive ? .all : .archive) } label: { Image(systemName: "archivebox") }
        .buttonStyle(IconButtonStyle(tint: archive ? ReaderPalette.ink : ReaderPalette.muted, isOn: archive))
        .disabled(!archive && !store.canShowArchive)
        .accessibilityLabel("Archive").accessibilityAddTraits(archive ? .isSelected : [])
        .help(archive ? "Leave Archive" : "Show Archive")
    }
    .padding(.horizontal, 8)
    .frame(height: ReaderMetrics.footerHeight)
    .overlay(alignment: .top) { Hairline() }
    .disabled(fileWork.isFileOperation)
  }
}

/// Every filter on the files a folder shows, apart from search and Archive.
struct KindFilterMenu: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  var body: some View {
    Menu {
      Picker("Kind", selection: Binding(get: { store.fileTypeFilter }, set: store.setFileTypeFilter)) {
        ForEach(FileTypeFilter.allCases) { Text($0.kindTitle).tag($0) }
      }.pickerStyle(.inline).labelsHidden()
      Divider()
      Toggle("Hide Pinned Items", isOn: Binding(get: { store.filter == .notFavorited },
        set: { store.setFilter($0 ? .notFavorited : .all) }))
        .disabled(store.filter == .archive)
      Divider()
      Toggle("Show Sidecar Files", isOn: Binding(get: { store.showsSidecarFiles }, set: store.setShowsSidecarFiles))
      Divider()
      Button("Clear Filters", action: store.clearFileFilters)
        .disabled(!store.hasFileFilters)
    } label: {
      HStack(spacing: 4) {
        Text(store.fileTypeFilter.kindTitle + (store.filter == .notFavorited ? " · Hide pinned items" : ""))
          .font(.system(size: 12)).lineLimit(1)
        Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
      }
      .foregroundStyle(store.hasFileFilters ? ReaderPalette.ink : ReaderPalette.muted)
    }
    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    .padding(.leading, 8).padding(.trailing, 6).frame(height: 24)
    .accessibilityLabel("File filter: \(store.fileFilterLabel)")
    .help("Filter by file type and pins")
    .disabled(fileWork.isFileOperation)
  }
}

/// The library's folders and files in one outline. Rows are built for expanded folders only, from listings the
/// store keeps by folder, so a tree change costs what is on show rather than everything a scan found.
struct FileTree: NSViewRepresentable {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  @EnvironmentObject private var transfers: Transfers
  func makeCoordinator() -> Coordinator { Coordinator(store) }
  func makeNSView(context: Context) -> NSScrollView {
    let scroll = OverlayScrollView(), outline = FileOutline()
    outline.identifier = NSUserInterfaceItemIdentifier("ReaderFileTree")
    outline.headerView = nil
    outline.rowHeight = TreeMetrics.rowHeight
    outline.indentationPerLevel = TreeMetrics.indent
    outline.intercellSpacing = .zero
    outline.backgroundColor = .clear
    outline.style = .plain
    outline.selectionHighlightStyle = .regular
    outline.focusRingType = .none
    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
    column.resizingMask = .autoresizingMask; outline.addTableColumn(column); outline.outlineTableColumn = column
    outline.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
    outline.dataSource = context.coordinator; outline.delegate = context.coordinator
    outline.onDelete = { [weak coordinator = context.coordinator] in coordinator?.deleteCurrent() }
    outline.onRevealHidden = { [weak coordinator = context.coordinator] in
      coordinator?.revealSelectedHiddenRow() ?? false
    }
    outline.onOpen = { [weak coordinator = context.coordinator] in coordinator?.openSelected() }
    // A row's right-click menu acts on that row, as the Remote Files window's rows did (Task 109).
    let rowMenu = NSMenu()
    rowMenu.delegate = context.coordinator
    outline.menu = rowMenu
    outline.target = context.coordinator
    outline.doubleAction = #selector(Coordinator.doubleClicked(_:))
    scroll.documentView = outline; scroll.hasVerticalScroller = true; scroll.drawsBackground = false
    scroll.automaticallyAdjustsContentInsets = false
    scroll.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 8, right: 0)
    context.coordinator.outline = outline; context.coordinator.update(store)
    return scroll
  }
  func updateNSView(_ view: NSScrollView, context: Context) { context.coordinator.update(store) }

  @MainActor final class Coordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate {
    final class Node {
      let path: String
      var name: String
      var file: PhotoItem?
      var children: [Node] = []
      var hiddenCount = 0
      var isHiddenRow: Bool { hiddenCount > 0 }
      var isRoot = false
      init(path: String, name: String) { self.path = path; self.name = name }
    }
    var store: LibraryStore
    weak var outline: FileOutline?
    private var nodes: [String: Node] = [:]
    private var root: Node?
    private var signature = ""
    private var expansion: Set<String> = []
    private var decoration = ""
    private weak var lastSelectedNode: Node?
    private var updating = false
    init(_ store: LibraryStore) { self.store = store }
    /// How long the last rebuild of the rows took, for the tests.
    private(set) var lastRebuild: Duration?
    func update(_ store: LibraryStore) {
      self.store = store
      guard let outline else { return }
      let expanded = store.remoteFolders?.expanded ?? store.localFolders?.expanded ?? [""]
      let key = "\(store.activeRootID?.uuidString ?? "")|\(store.remoteFolders?.rootPath ?? "")|\(store.localFolders?.revision ?? store.remoteFolders?.revision ?? 0)|\(store.showsSidecarFiles)|\(String(describing: store.revealedFolder))|\(expanded.hashValue)|\(expanded.count)|\(store.mutations.deletionHidden.hashValue)"
      updating = true
      defer { updating = false }
      if key != signature {
      let started = ContinuousClock.now
      var retained: Set<String> = []
      func node(_ path: String, _ name: String, file: PhotoItem? = nil) -> Node {
        let key = (file == nil ? "d:" : "f:") + path
        let value = nodes[key] ?? Node(path: path, name: name)
        nodes[key] = value; value.file = file; value.name = name; value.isRoot = false; retained.insert(key)
        return value
      }
      func build(_ path: String, _ name: String, depth: Int) -> Node {
        let value = node(path, name)
        // A collapsed folder gets its rows when it is expanded.
        guard depth < 64, expanded.contains(path) else { value.children = []; return value }
        let folders = store.folderListing(in: path)
        let files = store.fileListing(in: path)
        value.children = folders.shown.map { build($0.path, $0.name, depth: depth + 1) }
          + files.shown.map { node($0.relativePath, $0.name, file: $0) }
        let count = folders.hidden + files.hidden
        if count > 0 {
          let row = Node(path: path, name: FolderListing.hiddenLabel(count))
          row.hiddenCount = count
          value.children.append(row)
        }
        return value
      }
      let rootPath = store.remoteFolders?.rootPath ?? ""
      root = build(rootPath, store.isRemote ? (rootPath == "/" ? "/" : (rootPath as NSString).lastPathComponent) : store.rootName, depth: 0)
      root?.isRoot = true
      nodes = nodes.filter { retained.contains($0.key) }
        let y = outline.enclosingScrollView?.contentView.bounds.origin ?? .zero
        signature = key; outline.reloadData()
        expansion = []
        outline.enclosingScrollView?.contentView.scroll(to: y)
        lastRebuild = started.duration(to: .now)
      }
      if expanded != expansion {
        for path in expanded.sorted(by: { $0.count < $1.count }) {
          if let value = nodes["d:" + path] { outline.expandItem(value) }
        }
        expansion = expanded
      }
      // Pins, the root row's actions and its progress are drawn by the cells; refresh them in place.
      let state = "\(store.favorites.hashValue)|\(store.scans.openedTimes.hashValue)|\(store.scans.folderBaselines.hashValue)|\(store.scans.isScanning || store.scans.isScanningSubfolders)|\(store.fileWork.isFileOperation)|\(store.canRefresh)|\(store.transfers.canUpload)|\(store.remotePath)"
      if state != decoration {
        decoration = state
        let rows = outline.rows(in: outline.visibleRect)
        if rows.length > 0 {
          outline.reloadData(forRowIndexes: IndexSet(integersIn: rows.location..<(rows.location + rows.length)), columnIndexes: [0])
        }
      }
      // Icons mode shows a folder, so the tree marks the folder; Files mode marks the file on show.
      let showsFolder = store.folderIsSelected || store.viewMode == .contactSheet || store.selectedPhoto == nil
      let selectedNode = store.filter == .archive ? nil : showsFolder ? nodes["d:" + store.selectedFolderPath]
        : store.selectedPhoto.flatMap { nodes["f:" + $0.relativePath] }
      let focusedOnShow = (outline.item(atRow: outline.selectedRow) as? Node)?.isHiddenRow == true
      if selectedNode === lastSelectedNode, focusedOnShow { return }
      lastSelectedNode = selectedNode
      if let item = selectedNode {
        let row = outline.row(forItem: item)
        if row >= 0, outline.selectedRow != row {
          outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
          outline.scrollRowToVisible(row)
        }
      } else if store.filter == .archive, outline.selectedRow >= 0 {
        outline.deselectAll(nil)
      }
    }
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { (item as? Node)?.children.count ?? (root == nil ? 0 : 1) }
    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { (item as? Node)?.children[index] ?? root! }
    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { (item as? Node)?.file == nil && (item as? Node)?.isHiddenRow == false }
    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
      (outlineView.makeView(withIdentifier: TreeRowView.identifier, owner: self) as? TreeRowView) ?? TreeRowView()
    }
    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
      guard let node = item as? Node else { return nil }
      if node.isHiddenRow {
        let button = NSButton(title: FolderListing.show, target: self, action: #selector(showHidden(_:)))
        button.setAccessibilityLabel(FolderListing.revealLabel(node.hiddenCount))
        return NSStackView(views: [NSTextField(labelWithString: node.name), button])
      }
      let cell = (outlineView.makeView(withIdentifier: TreeCell.identifier, owner: self) as? TreeCell) ?? TreeCell()
      let error = store.remoteFolders?.nodes[node.path]?.error ?? store.localFolders?.errors[node.path]
      let symbol = error != nil ? "exclamationmark.circle" : node.file?.facts.symbol ?? "folder"
      cell.configure(name: node.name, symbol: symbol, symbolDescription: error != nil ? "Retry" : node.file?.format.rawValue ?? "Folder",
                     isRoot: node.isRoot, favorite: node.file.map(store.isFavorite) ?? false,
                     changed: node.file.map(store.scans.isChanged) ?? false,
                     detail: node.file.map(LibraryStore.treeDetail))
      if node.isRoot {
        cell.showActions(menu: libraryMenu(), scanning: store.scans.isScanning || store.scans.isScanningSubfolders)
      }
      let companion = node.file.flatMap(store.companionDescription)
      cell.toolTip = error ?? (node.path + (companion.map { "\n" + $0 } ?? ""))
      cell.setAccessibilityLabel(node.name + (companion.map { ", " + $0 } ?? "")
                                 + (node.file.map { ", " + LibraryStore.treeDetail($0) } ?? ""))
      cell.setAccessibilityCustomActions(rowActions(node).filter(\.enabled).map { action in
        NSAccessibilityCustomAction(name: action.title) { action.run(); return true }
      })
      return cell
    }

    /// What a row offers in its right-click menu and as accessibility actions: Open, then Export Exact Copy… for a file
    /// or Download Folder… for a folder on a host, then Move to Trash or Delete for a file.
    struct RowAction {
      let title: String
      let enabled: Bool
      let run: () -> Void
    }
    func rowActions(_ node: Node) -> [RowAction] {
      guard !node.isHiddenRow else { return [] }
      let store = store
      if let file = node.file {
        return [RowAction(title: "Open", enabled: !store.fileWork.isFileOperation) { store.showFile(file) },
                RowAction(title: "Export Exact Copy…", enabled: store.transfers.canExport(file)) { store.transfers.exportFile(file) },
                RowAction(title: store.mutations.deleteTitle, enabled: store.mutations.canDelete(file)) { store.mutations.deleteFile(file) }]
      }
      let path = node.path
      var actions = [RowAction(title: "Open", enabled: !store.fileWork.isFileOperation) { store.selectFolder(path) }]
      if store.isRemote {
        actions.append(RowAction(title: "Download Folder…", enabled: store.transfers.canDownloadFolder(at: path)) {
          store.transfers.downloadFolder(path)
        })
      }
      return actions
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
      menu.removeAllItems()
      menu.autoenablesItems = false
      guard let outline, outline.clickedRow >= 0, let node = outline.item(atRow: outline.clickedRow) as? Node else { return }
      for (index, action) in rowActions(node).enumerated() {
        if index == 2 { menu.addItem(.separator()) }
        let item = ClosureMenuItem(title: action.title, action: action.run)
        item.isEnabled = action.enabled
        menu.addItem(item)
      }
    }
    /// ⌘↓ opens the selected row: a folder is expanded and shown, a file is shown (Task 109).
    func openSelected() {
      guard let outline, let node = outline.item(atRow: outline.selectedRow) as? Node, !node.isHiddenRow else { return }
      if let file = node.file { store.showFile(file); return }
      if !outline.isItemExpanded(node) { outline.expandItem(node) }
      store.selectFolder(node.path)
    }
    /// A double click on a file the reader cannot show offers Export Exact Copy…, as the Remote Files window offered
    /// its download (Task 109).
    @objc func doubleClicked(_ sender: NSOutlineView) {
      guard sender.clickedRow >= 0, let file = (sender.item(atRow: sender.clickedRow) as? Node)?.file else { return }
      store.exportIfNoPreview(file)
    }
    /// The library actions that used to sit in the toolbar. The main menu keeps their shortcuts.
    private func libraryMenu() -> NSMenu {
      let menu = NSMenu()
      menu.autoenablesItems = false
      func add(_ title: String, key: String, modifiers: NSEvent.ModifierFlags = .command, enabled: Bool, action: @escaping () -> Void) {
        let item = ClosureMenuItem(title: title, keyEquivalent: key, action: action)
        item.keyEquivalentModifierMask = modifiers
        item.isEnabled = enabled
        menu.addItem(item)
      }
      add("Open…", key: "o", enabled: !store.fileWork.isFileOperation) { [weak self] in self?.store.presentOpenChooser() }
      if store.isRemote {
        add("Parent Folder", key: String(utf16CodeUnits: [unichar(NSUpArrowFunctionKey)], count: 1), enabled: store.remotePath != "/" && !store.fileWork.isFileOperation) { [weak self] in
          self?.store.remoteParent()
        }
      }
      add("Refresh", key: "r", enabled: store.canRefresh) { [weak self] in self?.store.refresh() }
      if store.showsRemoteFolders {
        add("Add Path…", key: "", enabled: store.canAddPath) { [weak self] in self?.store.presentAddPath() }
      }
      if store.isRemote {
        menu.addItem(.separator())
        add("Upload…", key: "", enabled: store.transfers.canUpload) { [weak self] in self?.store.transfers.uploadFile() }
        add("Download Folder…", key: "", enabled: store.transfers.canDownloadFolder) { [weak self] in self?.store.transfers.downloadFolder() }
      }
      return menu
    }
    func outlineViewSelectionDidChange(_ notification: Notification) {
      guard !updating, let outline, let node = outline.item(atRow: outline.selectedRow) as? Node else { return }
      guard !node.isHiddenRow else { return }
      if let file = node.file { store.showFile(file) }
      else { store.selectFolder(node.path) }
    }
    func revealSelectedHiddenRow() -> Bool {
      guard let outline, let node = outline.item(atRow: outline.selectedRow) as? Node, node.isHiddenRow else { return false }
      store.revealHidden(in: node.path)
      return true
    }
    @objc private func showHidden(_ sender: NSButton) {
      guard let outline, let node = outline.item(atRow: outline.row(for: sender)) as? Node else { return }
      store.revealHidden(in: node.path)
    }
    func deleteCurrent() {
      guard let outline, let file = (outline.item(atRow: outline.selectedRow) as? Node)?.file,
            store.selectionID == file.id else { return }
      store.mutations.deleteSelected()
    }
    func outlineViewItemDidExpand(_ notification: Notification) { expansion(notification, expanded: true) }
    func outlineViewItemDidCollapse(_ notification: Notification) { expansion(notification, expanded: false) }
    private func expansion(_ notification: Notification, expanded: Bool) {
      guard !updating, let node = notification.userInfo?["NSObject"] as? Node else { return }
      if store.remoteFolders != nil {
        store.setRemoteFolderExpanded(node.path, expanded)
      } else if let tree = store.localFolders, tree.expanded.contains(node.path) != expanded { tree.toggle(node.path) }
    }
  }
}

/// Row geometry from the design: 26-point rows, 16 points of indent, an 8-point inset on either side.
private enum TreeMetrics {
  static let rowHeight: CGFloat = 26
  static let indent: CGFloat = 16
  static let rowInset: CGFloat = 8
  /// Where the disclosure chevron's 10-point glyph starts at the outermost level.
  static let chevronX: CGFloat = 16
  /// Where the kind icon starts at the outermost level: after the chevron and a 6-point gap.
  static let iconX: CGFloat = 32
}

final class FileOutline: NSOutlineView {
  var onDelete: (() -> Void)?
  var onRevealHidden: (() -> Bool)?
  var onOpen: (() -> Void)?
  override func keyDown(with event: NSEvent) {
    let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
    // ⌘↓ opens the selected row.
    if modifiers == .command, event.keyCode == 125 { onOpen?(); return }
    // Space, Return and the numeric keypad Enter activate the selected Show row.
    if modifiers.isEmpty, [49, 36, 76].contains(event.keyCode), onRevealHidden?() == true { return }
    if [51, 117].contains(event.keyCode), modifiers.isEmpty || modifiers == .command { onDelete?(); return }
    super.keyDown(with: event)
  }
  override func frameOfOutlineCell(atRow row: Int) -> NSRect {
    let frame = super.frameOfOutlineCell(atRow: row)
    guard !frame.isEmpty else { return frame }
    let level = CGFloat(level(forRow: row))
    let width = frame.width
    return NSRect(x: TreeMetrics.chevronX + TreeMetrics.indent * level + 5 - width / 2, y: frame.minY,
                  width: width, height: frame.height)
  }
  override func frameOfCell(atColumn column: Int, row: Int) -> NSRect {
    let rowRect = rect(ofRow: row)
    let x = TreeMetrics.iconX + TreeMetrics.indent * CGFloat(max(0, level(forRow: row)))
    return NSRect(x: x, y: rowRect.minY, width: max(0, rowRect.maxX - TreeMetrics.rowInset - x), height: rowRect.height)
  }
}

/// The selected row is a rounded accent fill with white text, whether or not the tree has the focus.
private final class TreeRowView: NSTableRowView {
  static let identifier = NSUserInterfaceItemIdentifier("ReaderTreeRow")
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    identifier = Self.identifier
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
  override var isEmphasized: Bool {
    get { true }
    set {}
  }
  override func drawSelection(in dirtyRect: NSRect) {
    NSColor.selectedContentBackgroundColor.setFill()
    NSBezierPath(roundedRect: bounds.insetBy(dx: TreeMetrics.rowInset, dy: 0), xRadius: 6, yRadius: 6).fill()
  }
  override var interiorBackgroundStyle: NSView.BackgroundStyle { isSelected ? .emphasized : .normal }
}

final class TreeCell: NSTableCellView {
  static let identifier = NSUserInterfaceItemIdentifier("ReaderTreeCell")
  private let icon = NSImageView()
  private let label = NSTextField(labelWithString: "")
  private let pin = NSImageView()
  private let changedDot = ChangedDot()
  private let actions = LibraryActionsButton()
  /// A file's date and size, shown only when the row has room beside the name (Task 109).
  private let detail = NSTextField(labelWithString: "")
  /// The narrowest a row keeps for the name before the date and size are left out.
  static let nameRoom: CGFloat = 140
  private let spinner = NSProgressIndicator()
  private var isRoot = false
  private var isFavorite = false
  private var scanning = false
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    identifier = Self.identifier
    label.font = .systemFont(ofSize: 13)
    label.lineBreakMode = .byTruncatingMiddle
    label.cell?.truncatesLastVisibleLine = true
    icon.imageScaling = .scaleProportionallyDown
    icon.symbolConfiguration = .init(pointSize: 13, weight: .regular)
    pin.image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: "Pinned")
    pin.symbolConfiguration = .init(pointSize: 10, weight: .regular)
    spinner.style = .spinning
    spinner.controlSize = .small
    spinner.isDisplayedWhenStopped = false
    actions.setAccessibilityLabel("Library actions")
    actions.toolTip = "Open, Refresh"
    detail.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    detail.lineBreakMode = .byClipping
    detail.alignment = .right
    for view in [icon, label, pin, changedDot, actions, spinner, detail] as [NSView] { addSubview(view) }
    textField = label
    imageView = icon
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
  func configure(name: String, symbol: String, symbolDescription: String, isRoot: Bool, favorite: Bool, changed: Bool,
                 detail text: String? = nil) {
    label.stringValue = name
    detail.stringValue = text ?? ""
    icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: symbolDescription)
    self.isRoot = isRoot
    isFavorite = favorite
    label.font = .systemFont(ofSize: 13, weight: isRoot ? .semibold : .regular)
    pin.isHidden = !favorite
    changedDot.isHidden = !changed
    actions.isHidden = true
    scanning = false
    spinner.stopAnimation(nil)
    applyColors()
    needsLayout = true
  }
  func showActions(menu: NSMenu, scanning: Bool) {
    actions.isHidden = false
    actions.menu = menu
    self.scanning = scanning
    if scanning { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
    needsLayout = true
  }
  override var backgroundStyle: NSView.BackgroundStyle { didSet { applyColors() } }
  private func applyColors() {
    let selected = backgroundStyle == .emphasized
    label.textColor = selected ? .white : ReaderColors.ink
    icon.contentTintColor = selected ? .white : ReaderColors.muted
    pin.contentTintColor = selected ? .white : ReaderColors.amber
    changedDot.color = selected ? .white : .controlAccentColor
    detail.textColor = selected ? .white : ReaderColors.muted
    actions.contentTintColor = selected ? .white : ReaderColors.muted
  }
  override func layout() {
    super.layout()
    let height = bounds.height
    icon.frame = NSRect(x: 0, y: (height - 16) / 2, width: 16, height: 16)
    var trailing = bounds.width - 8
    if !actions.isHidden {
      actions.frame = NSRect(x: trailing - 20, y: (height - 20) / 2, width: 20, height: 20)
      trailing -= 22
      spinner.frame = NSRect(x: trailing - 16, y: (height - 16) / 2, width: 16, height: 16)
      if scanning { trailing -= 18 }
    }
    if !changedDot.isHidden {
      changedDot.frame = NSRect(x: trailing - 8, y: (height - 6) / 2, width: 6, height: 6)
      trailing -= 12
    }
    if !pin.isHidden {
      pin.frame = NSRect(x: trailing - 11, y: (height - 11) / 2, width: 11, height: 11)
      trailing -= 15
    }
    let x: CGFloat = 22
    // The text field's own inset needs a few points beyond its measured width, or the last letter is clipped.
    let width = detail.stringValue.isEmpty ? 0 : ceil(detail.intrinsicContentSize.width) + 4
    // The date and size show only when the name keeps its room beside them.
    detail.isHidden = width == 0 || trailing - x - width - 10 < Self.nameRoom
    if !detail.isHidden {
      detail.frame = NSRect(x: trailing - width, y: (height - 15) / 2, width: width, height: 15)
      trailing -= width + 10
    }
    label.frame = NSRect(x: x, y: (height - 17) / 2, width: max(0, trailing - x), height: 17)
  }
  /// Whether the date and size are on show, for the tests.
  var showsDetail: Bool { !detail.isHidden }
}

/// The 6-point dot on a file changed since it was last opened.
private final class ChangedDot: NSView {
  var color: NSColor = .controlAccentColor { didSet { needsDisplay = true } }
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    setAccessibilityElement(true)
    setAccessibilityRole(.image)
    setAccessibilityLabel("Changed since last opened")
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
  override func draw(_ dirtyRect: NSRect) {
    color.setFill()
    NSBezierPath(ovalIn: bounds).fill()
  }
}

/// The root row's pull-down. Its shortcuts are shown for reference; the main menu answers them.
private final class LibraryActionsButton: NSButton {
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: "Library actions")
    symbolConfiguration = .init(pointSize: 13, weight: .regular)
    isBordered = false
    imagePosition = .imageOnly
    setButtonType(.momentaryChange)
    target = self
    action = #selector(showMenu)
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
  override func performKeyEquivalent(with event: NSEvent) -> Bool { false }
  @objc private func showMenu() {
    guard let menu else { return }
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.height + 4), in: self)
  }
}

/// A menu item that runs a closure, so a menu can be built in place without a target object per item.
final class ClosureMenuItem: NSMenuItem {
  private let handler: () -> Void
  init(title: String, keyEquivalent: String = "", action handler: @escaping () -> Void) {
    self.handler = handler
    super.init(title: title, action: #selector(run), keyEquivalent: keyEquivalent)
    target = self
  }
  required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
  @objc private func run() { handler() }
}
