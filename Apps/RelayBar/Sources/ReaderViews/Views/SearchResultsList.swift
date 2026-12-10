import AppKit
import ReaderKit
import PreviewSupport
import SwiftUI

/// What the library column shows below the field while a query is typed: a line with the count and any notice,
/// the results, and a line when more exist than the list shows.
struct SearchResultsColumn: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  var body: some View {
    let _ = ViewEvaluations.note("SearchResultsColumn")
    let summary = searchState.searchSummary
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 2) {
        Text(summary.line).foregroundStyle(ReaderPalette.ink)
        ForEach(summary.notices, id: \.self) { Text($0).foregroundStyle(ReaderPalette.muted) }
      }
      .font(.system(size: 11).monospacedDigit()).lineLimit(2)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, ReaderMetrics.inset).padding(.top, 2).padding(.bottom, 6)
      .accessibilityElement(children: .combine)
      SearchResultsList(store: store)
      if let more = summary.more {
        Text(more).font(.system(size: 11)).foregroundStyle(ReaderPalette.muted).lineLimit(2)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, ReaderMetrics.inset).padding(.vertical, 6)
      }
    }
  }
}

/// The results as rows like the tree's: the kind icon and the name, the folder below in muted text, and for a text
/// match the line it was found on, with the query's words emphasised. Arrow keys move through the rows, Return or a
/// click opens one, and Escape ends the search with the focus back in the empty field.
struct SearchResultsList: NSViewRepresentable {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  func makeCoordinator() -> Coordinator { Coordinator(store) }
  func makeNSView(context: Context) -> NSScrollView {
    let scroll = OverlayScrollView(), table = SearchResultsTable()
    table.identifier = TypingGuard.searchResultsIdentifier
    table.headerView = nil
    table.intercellSpacing = .zero
    table.backgroundColor = .clear
    table.style = .plain
    table.selectionHighlightStyle = .regular
    table.focusRingType = .none
    table.allowsEmptySelection = true
    table.setAccessibilityLabel("Search results")
    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("result"))
    column.resizingMask = .autoresizingMask
    table.addTableColumn(column)
    table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
    let coordinator = context.coordinator
    table.dataSource = coordinator; table.delegate = coordinator
    table.target = coordinator; table.action = #selector(Coordinator.clicked(_:))
    table.onOpen = { [weak coordinator] in coordinator?.openSelected() }
    table.onEscape = { [weak coordinator] in coordinator?.leave(clearing: true) }
    table.onAboveTop = { [weak coordinator] in coordinator?.leave(clearing: false) }
    scroll.documentView = table; scroll.hasVerticalScroller = true; scroll.drawsBackground = false
    scroll.automaticallyAdjustsContentInsets = false
    scroll.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 8, right: 0)
    coordinator.table = table
    coordinator.update(store)
    return scroll
  }
  func updateNSView(_ view: NSScrollView, context: Context) { ViewEvaluations.note("SearchResultsList"); context.coordinator.update(store) }

  @MainActor final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    var store: LibraryStore
    weak var table: SearchResultsTable?
    private(set) var hits: [SearchHit] = []
    private var words: [String] = []
    private var shownFile: PhotoItem.ID?
    /// The row the keyboard is on, kept by file across new results.
    private var highlighted: PhotoItem.ID?
    private var focusRequests: Int
    private var updating = false
    init(_ store: LibraryStore) {
      self.store = store
      focusRequests = store.searchState.searchResultsFocusRequests
    }

    func update(_ store: LibraryStore) {
      let stage = ReaderStage.start()
      defer { ReaderStage.end("resultTable", stage) }
      self.store = store
      guard let table else { return }
      updating = true
      defer { updating = false }
      let next = store.searchState.searchResults
      let nextWords = store.searchState.searchQuery.split(whereSeparator: \.isWhitespace).map(String.init)
      if next != hits || nextWords != words {
        let previous = hits, emphasisChanged = nextWords != words
        hits = next; words = nextWords
        ReaderStage.measure("rowReload") {
          if previous.count != next.count { table.noteNumberOfRowsChanged() }
          var changed = IndexSet(), resized = IndexSet()
          for index in 0..<min(previous.count, next.count) {
            if previous[index].isTextMatch != next[index].isTextMatch { resized.insert(index) }
            if emphasisChanged || previous[index] != next[index] { changed.insert(index) }
          }
          if !resized.isEmpty { table.noteHeightOfRows(withIndexesChanged: resized) }
          table.enumerateAvailableRowViews { _, index in
            guard changed.contains(index), next.indices.contains(index),
                  let cell = table.view(atColumn: 0, row: index, makeIfNecessary: false) as? ResultCell else { return }
            let hit = next[index]
            cell.configure(hit, folder: hit.folder.isEmpty ? store.searchState.searchRootLabel : hit.folder, words: nextWords)
          }
        }
      }
      // The highlight follows the file on show when that changes, or when it becomes a result; otherwise it stays on
      // the row the keyboard chose.
      if store.selectionID != shownFile { shownFile = store.selectionID; highlighted = nil }
      if highlighted.map({ id in !hits.contains { $0.id == id } }) ?? true,
         let shownFile, hits.contains(where: { $0.id == shownFile }) { highlighted = shownFile }
      select(highlighted)
      if focusRequests != store.searchState.searchResultsFocusRequests, let window = table.window {
        if window.makeFirstResponder(table) {
          focusRequests = store.searchState.searchResultsFocusRequests
          if table.selectedRow < 0, !hits.isEmpty { highlighted = hits[0].id; select(highlighted) }
        }
      }
    }

    private func select(_ id: PhotoItem.ID?) {
      guard let table else { return }
      guard let id, let row = hits.firstIndex(where: { $0.id == id }) else {
        if table.selectedRow >= 0 { table.deselectAll(nil) }
        return
      }
      if table.selectedRow != row {
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.scrollRowToVisible(row)
      }
    }

    @objc func clicked(_ sender: NSTableView) {
      let row = sender.clickedRow
      guard hits.indices.contains(row) else { return }
      highlighted = hits[row].id
      store.searchState.openSearchResult(hits[row])
    }
    func openSelected() {
      guard let table, hits.indices.contains(table.selectedRow) else { return }
      store.searchState.openSearchResult(hits[table.selectedRow])
    }
    /// Back to the field: Escape also ends the search, Up Arrow on the first row only moves there.
    func leave(clearing: Bool) {
      if clearing { store.searchState.clearSearch() }
      store.searchState.focusSearch()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { hits.count }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
      hits.indices.contains(row) && hits[row].isTextMatch ? ResultMetrics.textRowHeight : ResultMetrics.nameRowHeight
    }
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
      (tableView.makeView(withIdentifier: ResultRowView.identifier, owner: self) as? ResultRowView) ?? ResultRowView()
    }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
      guard hits.indices.contains(row) else { return nil }
      let cell = (tableView.makeView(withIdentifier: ResultCell.identifier, owner: self) as? ResultCell) ?? ResultCell()
      let hit = hits[row]
      cell.configure(hit, folder: hit.folder.isEmpty ? store.searchState.searchRootLabel : hit.folder, words: words)
      return cell
    }
    func tableViewSelectionDidChange(_ notification: Notification) {
      guard !updating, let table, hits.indices.contains(table.selectedRow) else { return }
      highlighted = hits[table.selectedRow].id
    }
  }
}

/// Row geometry: the name line in a 26-point band like a tree row, then 15 points for each further line.
enum ResultMetrics {
  static let nameBand: CGFloat = 26
  static let lineHeight: CGFloat = 15
  static let nameRowHeight: CGFloat = nameBand + lineHeight + 5
  static let textRowHeight: CGFloat = nameBand + 2 * lineHeight + 6
  static let inset: CGFloat = 8
  /// Where the kind icon and the text start, as in the tree's outermost level.
  static let iconX: CGFloat = 16
  static let textX: CGFloat = 38
}

/// The results table: arrow keys and paging move through the rows, Return or Enter opens the chosen one, Escape
/// leaves, and no other key does anything, so nothing typed here reaches a shortcut.
final class SearchResultsTable: NSTableView {
  var onOpen: (() -> Void)?
  var onEscape: (() -> Void)?
  var onAboveTop: (() -> Void)?
  override func keyDown(with event: NSEvent) {
    let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
    switch event.keyCode {
    case 36 where modifiers.isEmpty, 76 where modifiers.isEmpty: onOpen?()
    case 53: onEscape?()
    case 126 where modifiers.isEmpty && selectedRow <= 0: onAboveTop?()
    case 125, 126, 115, 119, 116, 121, 48: super.keyDown(with: event)
    default: if modifiers.contains(.command) { super.keyDown(with: event) }
    }
  }
  /// The kind icon starts where the tree's outermost icons do.
  override func frameOfCell(atColumn column: Int, row: Int) -> NSRect {
    let rowRect = rect(ofRow: row)
    return NSRect(x: ResultMetrics.iconX, y: rowRect.minY,
                  width: max(0, rowRect.width - ResultMetrics.iconX - ResultMetrics.inset), height: rowRect.height)
  }
}

/// The selected row is a rounded accent fill with white text, as in the tree.
private final class ResultRowView: NSTableRowView {
  static let identifier = NSUserInterfaceItemIdentifier("ReaderResultRow")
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
    NSBezierPath(roundedRect: bounds.insetBy(dx: ResultMetrics.inset, dy: 1), xRadius: 6, yRadius: 6).fill()
  }
  override var interiorBackgroundStyle: NSView.BackgroundStyle { isSelected ? .emphasized : .normal }
}

private final class ResultCell: NSTableCellView {
  static let identifier = NSUserInterfaceItemIdentifier("ReaderResultCell")
  private let icon = NSImageView()
  private let name = NSTextField(labelWithString: "")
  private let folder = NSTextField(labelWithString: "")
  private let snippet = NSTextField(labelWithString: "")
  private var hit: SearchHit?
  private var folderText = ""
  private var words: [String] = []
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    identifier = Self.identifier
    for label in [name, folder, snippet] {
      label.lineBreakMode = .byTruncatingMiddle
      label.cell?.truncatesLastVisibleLine = true
      label.maximumNumberOfLines = 1
    }
    snippet.lineBreakMode = .byTruncatingTail
    icon.imageScaling = .scaleProportionallyDown
    icon.symbolConfiguration = .init(pointSize: 13, weight: .regular)
    for view in [icon, name, folder, snippet] as [NSView] { addSubview(view) }
    textField = name
    imageView = icon
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  func configure(_ hit: SearchHit, folder: String, words: [String]) {
    self.hit = hit; folderText = folder; self.words = words
    icon.image = NSImage(systemSymbolName: hit.photo.facts.symbol, accessibilityDescription: hit.photo.format.rawValue)
    snippet.isHidden = !hit.isTextMatch
    applyColors()
    var label = hit.photo.name + ", in " + folder
    if case .text(let text, _) = hit.match { label += ", " + text }
    setAccessibilityLabel(label)
    toolTip = hit.folder.isEmpty ? hit.photo.name : hit.folder + "/" + hit.photo.name
    needsLayout = true
  }

  override var backgroundStyle: NSView.BackgroundStyle { didSet { if oldValue != backgroundStyle { applyColors() } } }

  private func applyColors() {
    guard let hit else { return }
    let selected = backgroundStyle == .emphasized
    let ink = selected ? NSColor.white : ReaderColors.ink
    let muted = selected ? NSColor.white.withAlphaComponent(0.85) : ReaderColors.muted
    icon.contentTintColor = selected ? .white : ReaderColors.muted
    name.attributedStringValue = Self.emphasised(hit.photo.name, words: words, size: 13, color: ink, emphasis: ink)
    folder.attributedStringValue = NSAttributedString(string: folderText, attributes: [
      .font: NSFont.systemFont(ofSize: 11), .foregroundColor: muted])
    if case .text(let text, _) = hit.match {
      snippet.attributedStringValue = Self.emphasised(text, words: words, size: 11.5, color: muted, emphasis: ink)
    }
  }

  /// `text` with every occurrence of the query's words in semibold, found ignoring case and diacritics.
  static func emphasised(_ text: String, words: [String], size: CGFloat, color: NSColor, emphasis: NSColor) -> NSAttributedString {
    let result = NSMutableAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: color])
    let bold: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: emphasis]
    for word in words where !word.isEmpty {
      var start = text.startIndex
      while start < text.endIndex,
            let range = text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive], range: start..<text.endIndex) {
        result.addAttributes(bold, range: NSRange(range, in: text))
        start = range.upperBound
      }
    }
    return result
  }

  override func layout() {
    super.layout()
    let width = bounds.width
    let x = ResultMetrics.textX - ResultMetrics.iconX
    // Rows are drawn top-down in a flipped table, but the cell itself is not flipped.
    let top = bounds.height
    icon.frame = NSRect(x: 0, y: top - (ResultMetrics.nameBand + 16) / 2, width: 16, height: 16)
    let textWidth = max(0, width - x - ResultMetrics.inset)
    name.frame = NSRect(x: x, y: top - (ResultMetrics.nameBand + 17) / 2, width: textWidth, height: 17)
    folder.frame = NSRect(x: x, y: top - ResultMetrics.nameBand - ResultMetrics.lineHeight + 3, width: textWidth, height: 14)
    snippet.frame = NSRect(x: x, y: top - ResultMetrics.nameBand - 2 * ResultMetrics.lineHeight + 2, width: textWidth, height: 15)
  }
}
