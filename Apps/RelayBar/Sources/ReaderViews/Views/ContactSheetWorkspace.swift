import PreviewSupport
import AppKit
import ReaderCore
import Combine
import ReaderKit
import HouseStyle
import SwiftUI

/// Icons mode: the folder on show as one grid of folder tiles and thumbnails, under a row with its filters,
/// size and the selection's actions.
struct IconsWorkspace: View {
  @ObservedObject var store: LibraryStore
  /// Observed here; the body reads them through `store`, so the file-actions golden can read it without a window.
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  let leading: LeadingControls
  var body: some View {
    let _ = ViewEvaluations.note("IconsWorkspace")
    VStack(spacing: 0) {
      IconsRow(store: store, leading: leading)
      let empty = store.visiblePhotos.isEmpty && store.gridFolders.isEmpty
      NativeContactSheet(store: store)
        .allowsHitTesting(!empty)
        .accessibilityHidden(empty)
        .overlay { if empty { EmptyFilesView(store: store) } }
      let hidden = store.searchState.isSearching ? 0 : store.hiddenCount(in: store.selectedFolderPath)
      if hidden > 0, store.filter != .archive, !store.searchState.isSearching {
        HStack {
          Text(FolderListing.hiddenLabel(hidden))
          Spacer()
          Button(FolderListing.show) { store.revealHidden(in: store.selectedFolderPath) }
            .accessibilityLabel(FolderListing.revealLabel(hidden))
        }.padding(8)
      }
    }
  }
}

private struct IconsRow: View {
  @ObservedObject var store: LibraryStore
  /// Observed here; the body reads them through `store`, so the file-actions golden can read it without a window.
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  let leading: LeadingControls
  @State private var showsScanDetails = false
  var body: some View {
    HStack(spacing: 6) {
      LeadingRowControls(store: store, leading: leading)
      Text(store.searchState.isSearching ? "Search Results" : store.shownFolderName).font(.system(size: 13, weight: .semibold))
        .lineLimit(1).truncationMode(.middle).padding(.trailing, 2)
        .help(store.searchState.isSearching ? "" : store.shownFolderPath ?? "")
      // Only the optional labels need alternate layouts. Keep one slider and one set of actions. The folder's path
      // comes first when there is room (Task 109).
      ViewThatFits(in: .horizontal) {
        if let path = store.searchState.isSearching ? nil : store.shownFolderPath {
          HStack(spacing: 6) { folderPath(path); itemCount; KindChips(store: store) }.fixedSize()
        }
        HStack(spacing: 6) { itemCount; KindChips(store: store) }.fixedSize()
        itemCount
        Color.clear.frame(width: 0, height: 1)
      }
      Spacer(minLength: 12)
      subfolders
      // Select, or Done while files are being chosen.
      PlacedActions(store: store, place: .choosing(order: 0))
      // Rounded by hand: a stepped slider draws a tick for every step.
      Slider(value: Binding(get: { store.thumbnailWidth }, set: { value in
        Task { await store.setThumbnailWidth((value / 10).rounded() * 10) }
      }), in: ContactSheetMetrics.thumbnailRange)
        .controlSize(.small).frame(width: 84).padding(.leading, 4)
        .accessibilityLabel("Thumbnail size")
        .accessibilityValue("\(Int(store.thumbnailWidth)) points").disabled(store.fileWork.isFileOperation)
      if !store.actionPhotos.isEmpty {
        Hairline(vertical: true).frame(height: 18).padding(.horizontal, 6)
        if let count = store.selectionCountLabel {
          Text(count).font(.system(size: 12, weight: .medium)).lineLimit(1).fixedSize().padding(.trailing, 4)
        }
        FileActions(store: store)
      }
    }
    .padding(.leading, leading == .none ? ReaderMetrics.readerLeading : ReaderMetrics.inset)
    .padding(.trailing, ReaderMetrics.readerTrailing)
    .frame(height: ReaderMetrics.topRowHeight)
    .background(WindowDragArea())
  }

  private func folderPath(_ path: String) -> some View {
    Text(path).font(.system(size: 12, design: .monospaced)).foregroundStyle(ReaderPalette.muted)
      .lineLimit(1).fixedSize().padding(.trailing, 6).accessibilityLabel("Path \(path)")
  }

  private var itemCount: some View {
    Text(itemsLabel).font(.system(size: 12).monospacedDigit()).foregroundStyle(ReaderPalette.muted)
      .lineLimit(1).fixedSize().padding(.trailing, 10)
  }

  private var itemsLabel: String {
    let files = store.visiblePhotos.count
    // While a search is active the count, like the chips, describes the results.
    if store.searchState.isSearching {
      let count = store.searchState.searchResultCount
      return files < count ? "\(files) of \(count) results" : "\(count) \(count == 1 ? "result" : "results")"
    }
    if store.hasFileFilters { return "\(files) of \(store.folderFileCount) items" }
    let total = files + store.gridFolders.count
    return "\(total) \(total == 1 ? "item" : "items")"
  }

  @ViewBuilder private var subfolders: some View {
    // A search covers the whole library, whatever Subfolders shows.
    if store.filter != .archive, !store.searchState.isSearching {
      HStack(spacing: 6) {
        Toggle("Subfolders", isOn: Binding(get: { store.scans.includesSubfolders }, set: { value in Task { await store.scans.setIncludesSubfolders(value) } }))
          .toggleStyle(.checkbox).controlSize(.small).disabled(store.fileWork.isFileOperation).fixedSize()
        if store.scans.isScanningSubfolders {
          ProgressView().controlSize(.mini)
          Button("Stop", action: store.scans.stopSubfolderScan).buttonStyle(.plain).help("Stop scanning (Escape)")
        } else if store.scans.subfolderScanIssue != nil {
          Button { showsScanDetails.toggle() } label: { Image(systemName: "exclamationmark.circle") }
            .buttonStyle(.plain).help("Some subfolders have not been read").accessibilityLabel("Scan incomplete")
            .popover(isPresented: $showsScanDetails) {
              VStack(alignment: .leading, spacing: 12) {
                Text(store.scans.subfolderScanIssue ?? "").textSelection(.enabled)
                Button("Retry") { showsScanDetails = false; store.refresh() }
              }.font(.callout).padding(16).frame(width: 320)
            }
        }
      }
      .font(.system(size: 12)).padding(.trailing, 4)
    }
  }
}

/// All, Documents, Images and Video: the same kind filter as the footer's menu, with the folder's counts.
private struct KindChips: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  var body: some View {
    let counts = store.kindCounts
    let folders = scans.includesSubfolders || searchState.isSearching ? 0 : store.subfolders.count
    HStack(spacing: 2) {
      chip(.all, "All", (counts[.all] ?? 0) + folders)
      chip(.documents, "Documents", counts[.documents] ?? 0)
      chip(.images, "Images", counts[.images] ?? 0)
      chip(.videos, "Video", counts[.videos] ?? 0)
    }
    .disabled(fileWork.isFileOperation)
  }
  @ViewBuilder private func chip(_ kind: FileTypeFilter, _ title: String, _ count: Int) -> some View {
    let isOn = store.fileTypeFilter == kind
    if isOn || kind == .all || count > 0 {
      Button { store.setFileTypeFilter(kind) } label: {
        HStack(spacing: 4) {
          Text(title).font(.system(size: 12, weight: isOn ? .semibold : .regular))
          Text("\(count)").font(.system(size: 11).monospacedDigit()).opacity(0.85)
        }
        .foregroundStyle(isOn ? ReaderPalette.paper : ReaderPalette.muted)
        .padding(.horizontal, 9).frame(height: 22)
        .background(Capsule().fill(isOn ? ReaderPalette.ink : .clear))
        .contentShape(Capsule())
        .fixedSize()
      }
      .buttonStyle(.plain)
      .accessibilityLabel("\(title), \(count)").accessibilityAddTraits(isOn ? .isSelected : [])
    }
  }
}

/// A small text button in a top row, filled while it is on.
struct TextButtonStyle: ButtonStyle {
  var isOn = false
  func makeBody(configuration: Configuration) -> some View {
    TextButtonBody(configuration: configuration, isOn: isOn)
  }
}

private struct TextButtonBody: View {
  let configuration: ButtonStyleConfiguration
  let isOn: Bool
  @Environment(\.isEnabled) private var enabled
  @State private var hovered = false
  var body: some View {
    configuration.label
      .font(.system(size: 12, weight: isOn ? .semibold : .regular))
      .foregroundStyle(isOn ? ReaderPalette.ink : ReaderPalette.muted)
      .padding(.horizontal, 8).frame(height: 24)
      .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
        .fill(isOn || (enabled && (hovered || configuration.isPressed)) ? ReaderPalette.fill : .clear))
      .contentShape(Rectangle())
      .opacity(enabled ? 1 : 0.4)
      .onHover { hovered = $0 }
  }
}

struct EmptyFilesView: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  private var title: String {
    if store.isReadingFolder { return "Reading folder…" }
    if store.folderReadError != nil { return "Folder unavailable" }
    if searchState.isSearching { return searchState.searchSummary.line.hasPrefix("Searching") ? "Searching…" : "No results" }
    if scans.isScanningSubfolders { return "Scanning…" }
    if store.hasFileFilters { return "No matching files" }
    return store.filter == .archive ? "Archive is empty" : "No files in this folder"
  }
  private var detail: String {
    if store.isReadingFolder { return "" }
    if let error = store.folderReadError { return error }
    if searchState.isSearching { return store.hasFileFilters ? "Change the search or the filter to see other files." : "" }
    if store.hasFileFilters { return "Change the filter to see other files." }
    if store.filter != .archive, !scans.includesSubfolders, store.folderContainsSubfolders {
      return "Choose a subfolder in the sidebar, or include subfolders."
    }
    return ""
  }
  var body: some View {
    WorkspaceMessage(symbol: store.filter == .archive ? "archivebox" : "folder", title: title, detail: detail) {
      if store.folderReadError != nil, !store.isReadingFolder {
        Button("Retry", action: store.retrySelectedFolder).buttonStyle(FilledButtonStyle())
      } else if searchState.isSearching {
        Button("Clear Search", action: searchState.clearSearch).buttonStyle(FilledButtonStyle())
      } else if store.hasFileFilters, !store.isReadingFolder {
        Button("Show all files", action: store.clearFileFilters).buttonStyle(FilledButtonStyle())
      }
    }
  }
}

/// Reusable native cells keep selection, marquee, scrolling and range anchors in AppKit. Subfolders come first
/// as tiles that open the folder; they take the keyboard focus but never join the selection.
struct NativeContactSheet: NSViewRepresentable {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  func makeCoordinator() -> Coordinator { Coordinator(store: store) }
  func makeNSView(context: Context) -> NSScrollView {
    let scroll = OverlayScrollView()
    scroll.hasVerticalScroller = true
    scroll.drawsBackground = false
    let grid = MediaCollectionView()
    grid.isSelectable = true
    grid.allowsMultipleSelection = true
    grid.allowsEmptySelection = true
    // A collection view keeps its background as a layer colour that only light and dark refresh, so it is given the
    // active form's paper, and given it again whenever the form changes.
    grid.backgroundColors = [HousePalette.paper.nsColor(in: HousePalette.form)]
    context.coordinator.paperObservation = NotificationCenter.default.publisher(for: HousePalette.didChangeNotification)
      .sink { [weak grid] _ in grid?.backgroundColors = [HousePalette.paper.nsColor(in: HousePalette.form)] }
    grid.collectionViewLayout = ContactSheetLayout()
    grid.register(MediaCell.self, forItemWithIdentifier: MediaCell.identifier)
    grid.delegate = context.coordinator
    context.coordinator.grid = grid
    grid.dataSource = context.coordinator
    grid.onPreview = { [weak coordinator = context.coordinator] index in coordinator?.preview(index) }
    grid.onPrimary = { [weak coordinator = context.coordinator] index in coordinator?.primary(index) }
    grid.onKey = { [weak coordinator = context.coordinator] key, modifiers, index in
      coordinator?.takeKey(key, modifiers: modifiers, at: index) ?? false
    }
    grid.onFocusChange = { [weak coordinator = context.coordinator] in coordinator?.updateVisibleThumbnails() }
    grid.onClear = { [weak coordinator = context.coordinator] in coordinator?.clear() }
    grid.onLayoutChange = { [weak coordinator = context.coordinator] in coordinator?.updateVisibleThumbnails() }
    grid.preferredThumbnailWidth = store.thumbnailWidth
    scroll.documentView = grid
    return scroll
  }
  func updateNSView(_ view: NSScrollView, context: Context) {
    ViewEvaluations.note("NativeContactSheet")
    let stage = ReaderStage.start()
    defer { ReaderStage.end("gridUpdate", stage) }
    let coordinator = context.coordinator
    coordinator.store = store
    guard let grid = coordinator.grid else { return }
    let photos = store.visiblePhotos
    let folders = store.gridFolders
    coordinator.synchronizing = true
    let scope = store.gridScopeKey
    if scope != coordinator.scopeKey {
      if let old = coordinator.scopeKey { store.gridScrollPositions[old] = view.contentView.bounds.origin.y }
      coordinator.scopeKey = scope
      coordinator.restoreScroll = true
    }
    if photos != coordinator.photos || folders != coordinator.folders {
      coordinator.apply(photos, folders: folders, preservingViewport: !coordinator.restoreScroll)
    }
    grid.blocked = fileWork.isFileOperation
    grid.selectionMode = store.isSelecting
    grid.preferredThumbnailWidth = store.thumbnailWidth
    coordinator.synchronizeSelection()
    coordinator.synchronizing = false
    if coordinator.restoreScroll {
      coordinator.restoreScroll = false
      let offset = store.gridScrollPositions[scope] ?? 0
      DispatchQueue.main.async {
        guard coordinator.scopeKey == scope else { return }
        view.contentView.scroll(to: NSPoint(x: 0, y: offset))
        view.reflectScrolledClipView(view.contentView)
      }
    }
  }
  static func dismantleNSView(_ view: NSScrollView, coordinator: Coordinator) {
    if let key = coordinator.scopeKey { coordinator.store.gridScrollPositions[key] = view.contentView.bounds.origin.y }
    for item in coordinator.grid?.visibleItems() ?? [] { (item as? MediaCell)?.cancelLoad() }
  }
  @MainActor final class Coordinator: NSObject, NSCollectionViewDelegate, NSCollectionViewDataSource {
    var store: LibraryStore
    var photos: [PhotoItem] = []
    var folders: [FolderTile] = []
    var indexes: [String: Int] = [:]
    weak var grid: MediaCollectionView?
    var paperObservation: AnyCancellable?
    var synchronizing = false
    var applyingSnapshot = false
    private func id(at index: Int) -> String {
      index < offset ? Self.folderID(folders[index]) : photos[index - offset].id
    }
    /// A grid needs positions only for selected files and a viewport anchor. Remember
    /// those lookups; ordinary cells already have their position from the collection view.
    private func position(of id: String) -> Int? {
      if let saved = indexes[id] { return saved }
      return ReaderStage.measure("indexTable") {
        let index = folders.firstIndex { Self.folderID($0) == id } ?? photos.firstIndex { $0.id == id }.map { offset + $0 }
        indexes[id] = index
        return index
      }
    }
    var lastPreviewID: String?
    var scopeKey: String?
    var restoreScroll = true
    init(store: LibraryStore) { self.store = store }
    /// Folder identifiers cannot collide with file identifiers, which always start with the root's UUID.
    static func folderID(_ tile: FolderTile) -> String { "folder\u{1F}" + tile.path }
    private var offset: Int { folders.count }
    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
      folders.count + photos.count
    }

    func collectionView(_ collection: NSCollectionView, itemForRepresentedObjectAt path: IndexPath) -> NSCollectionViewItem {
      let item = collection.makeItem(withIdentifier: MediaCell.identifier, for: path) as! MediaCell
      configure(item, at: path.item)
      item.onActivate = { [weak self, weak item] in
        guard let self, let item, let index = grid?.indexPath(for: item)?.item else { return }
        grid?.activateItem(at: index)
      }
      item.onToggle = { [weak self, weak item] in
        guard let self, let item, let index = grid?.indexPath(for: item)?.item,
              photos.indices.contains(index - offset) else { return }
        store.select(photos[index - offset]); store.toggleCurrentSelection()
      }
      return item
    }
    /// The focused tile: a folder the keyboard moved to, otherwise the file on show.
    private func isActive(_ index: Int) -> Bool {
      if let current = grid?.currentIndex, current < offset { return index == current }
      let photoIndex = index - offset
      return photos.indices.contains(photoIndex) && photos[photoIndex].id == store.selectionID
    }
    func apply(_ next: [PhotoItem], folders nextFolders: [FolderTile], preservingViewport: Bool) {
      guard let grid, let scroll = grid.enclosingScrollView else { return }
      let sameOrder = ReaderStage.measure("orderedIDs") {
        next.count == photos.count && nextFolders.count == folders.count &&
          zip(nextFolders, folders).allSatisfy { $0.path == $1.path } && zip(next, photos).allSatisfy { $0.id == $1.id }
      }
      if sameOrder {
        photos = next
        folders = nextFolders
        return
      }
      let oldPhotos = photos, oldFolders = folders
      let top = grid.indexPathsForVisibleItems().min { $0.item < $1.item }
      let oldTop = top.flatMap { $0.item < folders.count + photos.count ? id(at: $0.item) : nil }
      let offsetY = top.flatMap { grid.collectionViewLayout?.layoutAttributesForItem(at: $0) }
        .map { scroll.contentView.bounds.minY - $0.frame.minY } ?? 0
      photos = next
      folders = nextFolders
      grid.folderCount = nextFolders.count
      indexes.removeAll(keepingCapacity: true)
      grid.resetAnchor()
      if oldPhotos.count + oldFolders.count != next.count + nextFolders.count {
        applyingSnapshot = true
        ReaderStage.measure("gridReload") { grid.reloadData() }
        applyingSnapshot = false
      }
      if preservingViewport, !next.isEmpty || !nextFolders.isEmpty, let oldTop, let top {
        var anchorIndex = position(of: oldTop)
        if anchorIndex == nil {
          // Only a removed viewport anchor needs the successor in the previous order.
          let surviving = Set(next.lazy.map(\.id)).union(nextFolders.map(Self.folderID))
          func previousID(at index: Int) -> String {
            index < oldFolders.count ? Self.folderID(oldFolders[index]) : oldPhotos[index - oldFolders.count].id
          }
          let after = (top.item + 1)..<(oldFolders.count + oldPhotos.count)
          let before = (0..<top.item).reversed()
          let anchor = after.lazy.map(previousID).first(where: surviving.contains)
            ?? before.lazy.map(previousID).first(where: surviving.contains)
          anchorIndex = anchor.flatMap(position)
        }
        if let index = anchorIndex,
           let attributes = grid.collectionViewLayout?.layoutAttributesForItem(at: IndexPath(item: index, section: 0)) {
          let y = min(max(0, attributes.frame.minY + offsetY), max(0, grid.bounds.height - scroll.contentSize.height))
          scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
          scroll.reflectScrolledClipView(scroll.contentView)
        }
      }
    }
    func synchronizeSelection() {
      guard !applyingSnapshot, let grid else { return }
      let offset = offset
      let indexes = Set(store.batchSelection.ids.compactMap { self.position(of: $0).map { IndexPath(item: $0, section: 0) } })
      if grid.selectionIndexPaths != indexes { grid.selectionIndexPaths = indexes }
      let folderFocused = grid.currentIndex.map { $0 < offset } ?? false
      if !folderFocused || lastPreviewID != store.selectionID {
        grid.currentIndex = store.selectionID.flatMap(position)
      }
      if lastPreviewID != store.selectionID {
        lastPreviewID = store.selectionID
        if let index = grid.currentIndex,
           let attributes = grid.collectionViewLayout?.layoutAttributesForItem(at: IndexPath(item: index, section: 0)) {
          grid.scrollToVisible(attributes.frame)
        }
      }
      updateVisibleThumbnails()
    }
    func collectionView(_ collectionView: NSCollectionView, shouldSelectItemsAt indexPaths: Set<IndexPath>) -> Set<IndexPath> {
      indexPaths.filter { $0.item >= offset }
    }
    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) { syncSelection() }
    func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) { syncSelection() }
    func collectionView(_ collectionView: NSCollectionView, didEndDisplaying item: NSCollectionViewItem, forRepresentedObjectAt indexPath: IndexPath) {
      (item as? MediaCell)?.cancelLoad()
    }
    func collectionView(_ collectionView: NSCollectionView, willDisplay item: NSCollectionViewItem, forRepresentedObjectAt indexPath: IndexPath) {
      configure(item as? MediaCell, at: indexPath.item)
    }
    private func configure(_ cell: MediaCell?, at index: Int) {
      guard let cell else { return }
      if folders.indices.contains(index) {
        cell.configureFolder(folders[index], active: isActive(index))
      } else if photos.indices.contains(index - offset) {
        let photo = photos[index - offset]
        cell.configure(photo, favorite: store.isFavorite(photo), changed: store.scans.isChanged(photo), active: isActive(index),
          selecting: store.isSelecting, pixelSize: grid?.thumbnailPixels ?? 384, previews: store.previews,
          companion: store.companionDescription(photo), cacheImage: !store.searchState.isSearching || photo.remote != nil)
      }
    }
    func updateVisibleThumbnails() {
      let stage = ReaderStage.start()
      defer { ReaderStage.end("visibleCells", stage) }
      guard !applyingSnapshot, let grid else { return }
      for path in grid.indexPathsForVisibleItems() { configure(grid.item(at: path) as? MediaCell, at: path.item) }
    }
    func syncSelection() {
      guard !synchronizing, !applyingSnapshot, let grid, !store.fileWork.isFileOperation else { return }
      let offset = offset
      let ids = Set(grid.selectionIndexPaths.compactMap { path -> String? in
        photos.indices.contains(path.item - offset) ? photos[path.item - offset].id : nil
      })
      let current = grid.currentIndex.flatMap { photos.indices.contains($0 - offset) ? photos[$0 - offset].id : nil }
      store.updateGridSelection(ids, currentID: current)
    }
    func preview(_ index: Int) {
      guard photos.indices.contains(index - offset), let grid else { return }
      grid.currentIndex = index
      syncSelection()
    }
    /// The folder of the tile at `index`, if it is a folder's.
    private func folder(_ index: Int?) -> String? {
      guard let index, folders.indices.contains(index) else { return nil }
      return folders[index].path
    }
    /// A double click on a tile runs the action that takes `.primary` for it: a folder's opens it, a file's opens the
    /// viewer.
    func primary(_ index: Int?) {
      let host = LibraryActionHost(store: store, surface: .grid)
      let folder = folder(index)
      // A folder's tile the grid has since lost does nothing.
      if index != nil, folder == nil { return }
      if let primary = host.registry.primary({ host.context($0, tile: folder) }) { primary.action.start(primary.context) }
    }
    /// A key on the grid's current tile, by the actions' keys at `.fileGrid`: Escape, Return, G and F. A key an action
    /// owns is taken even when it cannot act on the tile, as G on a folder always was.
    func takeKey(_ key: Key, modifiers: KeyModifiers, at index: Int?) -> Bool {
      let host = LibraryActionHost(store: store, surface: .grid)
      if let found = host.gridKey(key, modifiers: modifiers, folder: folder(index)) {
        found.action.press(found.context)
        return true
      }
      return host.owns(key, modifiers: modifiers, at: .fileGrid)
    }
    func clear() { grid?.deselectAll(nil); syncSelection() }
  }
}

/// Equal-sized tiles have an arithmetic position. Ask AppKit for cells only in the rows intersecting its rect.
@MainActor private final class ContactSheetLayout: NSCollectionViewLayout {
  var metrics = ContactSheetMetrics(preferredWidth: ContactSheetMetrics.defaultThumbnailWidth, viewportWidth: 1000)
  private var count: Int { collectionView?.numberOfItems(inSection: 0) ?? 0 }
  private var rowHeight: CGFloat { metrics.height + ContactSheetMetrics.rowGap }
  override var collectionViewContentSize: NSSize {
    let rows = (count + metrics.columns - 1) / metrics.columns
    return NSSize(width: collectionView?.bounds.width ?? 0, height: ContactSheetMetrics.topInset +
      CGFloat(rows) * rowHeight - (rows == 0 ? 0 : ContactSheetMetrics.rowGap) + ContactSheetMetrics.bottomInset)
  }
  override func layoutAttributesForItem(at path: IndexPath) -> NSCollectionViewLayoutAttributes? {
    guard path.item < count else { return nil }
    let attr = NSCollectionViewLayoutAttributes(forItemWith: path)
    let column = path.item % metrics.columns, row = path.item / metrics.columns
    let width = collectionView?.bounds.width ?? 0
    let gap = metrics.columns > 1 ? max(ContactSheetMetrics.columnGap,
      (width - 2 * ContactSheetMetrics.inset - CGFloat(metrics.columns) * metrics.width) / CGFloat(metrics.columns - 1)) : 0
    attr.frame = NSRect(x: ContactSheetMetrics.inset + CGFloat(column) * (metrics.width + gap),
      y: ContactSheetMetrics.topInset + CGFloat(row) * rowHeight, width: metrics.width, height: metrics.height)
    return attr
  }
  override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
    guard count > 0 else { return [] }
    let rows = CGFloat((count + metrics.columns - 1) / metrics.columns)
    let first = Int(min(rows, max(0, floor((rect.minY - ContactSheetMetrics.topInset) / rowHeight)))) * metrics.columns
    let end = min(count, Int(min(rows, max(0, ceil((rect.maxY - ContactSheetMetrics.topInset) / rowHeight)))) * metrics.columns)
    guard first < end else { return [] }
    return (first..<end).compactMap { layoutAttributesForItem(at: IndexPath(item: $0, section: 0)) }
  }
}

@MainActor final class MediaCollectionView: NSCollectionView {
  var onPreview: ((Int) -> Void)?
  /// A double click: a folder's tile by its index, or nil for the file on show.
  var onPrimary: ((Int?) -> Void)?
  /// A key on the current tile, at its index; true when an action took it.
  var onKey: ((Key, KeyModifiers, Int?) -> Bool)?
  var onFocusChange: (() -> Void)?
  var onClear: (() -> Void)?
  var onLayoutChange: (() -> Void)?
  /// Folder tiles lead the grid; they are focused and opened, never selected.
  var folderCount = 0
  var preferredThumbnailWidth: Double = ContactSheetMetrics.defaultThumbnailWidth {
    didSet { if preferredThumbnailWidth != oldValue { resizeThumbnails() } }
  }
  private var layoutGeneration = 0
  private var metrics: ContactSheetMetrics {
    ContactSheetMetrics(preferredWidth: preferredThumbnailWidth, viewportWidth: bounds.width)
  }
  var thumbnailPixels: Int { metrics.thumbnailPixels(scale: Double(window?.backingScaleFactor ?? 2)) }
  var currentIndex: Int?
  private var rangeAnchor = SelectionRangeAnchor()
  private var doubleClickSelection: (indexes: Set<IndexPath>, index: Int, time: TimeInterval)?
  var blocked = false
  var selectionMode = false
  func resetAnchor() {
    layoutGeneration += 1 // A queued resize must not restore an anchor from a previous scope.
    rangeAnchor.reset(); currentIndex = nil; doubleClickSelection = nil
  }
  func activateItem(at index: Int) {
    guard !blocked, (0..<numberOfItems(inSection: 0)).contains(index) else { return }
    window?.makeFirstResponder(self)
    if index < folderCount { onPrimary?(index); return }
    choose(index, extending: false, previewOnly: selectionMode)
  }
  override var acceptsFirstResponder: Bool { true }
  override func setFrameSize(_ newSize: NSSize) {
    let changed = newSize.width != frame.width
    super.setFrameSize(newSize)
    if changed { resizeThumbnails() }
  }
  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    onLayoutChange?()
  }
  private func resizeThumbnails() {
    guard bounds.width > 0, let layout = collectionViewLayout as? ContactSheetLayout else { return }
    guard layout.metrics != metrics else { return }
    let top = indexPathsForVisibleItems().min { $0.item < $1.item }
    let offset = top.flatMap { layout.layoutAttributesForItem(at: $0) }.map {
      (enclosingScrollView?.contentView.bounds.minY ?? 0) - $0.frame.minY
    } ?? 0
    layout.metrics = metrics
    layout.invalidateLayout()
    layoutGeneration += 1
    let generation = layoutGeneration
    DispatchQueue.main.async { [weak self] in
      guard let self, generation == layoutGeneration else { return }
      layoutSubtreeIfNeeded()
      if let top, top.item < numberOfItems(inSection: 0), let scroll = enclosingScrollView,
         let attributes = layout.layoutAttributesForItem(at: top) {
        let y = min(max(0, attributes.frame.minY + offset), max(0, bounds.height - scroll.contentSize.height))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
      }
      onLayoutChange?()
    }
  }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    // A grid rebuilt while someone types elsewhere must not take the keyboard from that text control or the results.
    guard let window, TypingGuard.field(for: window.firstResponder) == nil else { return }
    window.makeFirstResponder(self)
  }
  override func mouseDown(with event: NSEvent) {
    guard !blocked else { return }
    window?.makeFirstResponder(self)
    let index = indexPathForItem(at: convert(event.locationInWindow, from: nil))?.item
    if let index, index < folderCount {
      doubleClickSelection = nil
      if event.clickCount >= 2 { onPrimary?(index); return }
      currentIndex = index
      onFocusChange?()
      return
    }
    if let index {
      if event.clickCount == 2, let previous = doubleClickSelection, previous.index == index,
         event.timestamp - previous.time <= NSEvent.doubleClickInterval {
        selectionIndexPaths = previous.indexes
        currentIndex = index
        onPreview?(index)
        doubleClickSelection = nil
        onPrimary?(nil)
        return
      }
      if event.clickCount == 1 && selectionIndexPaths.count > 1
        && selectionIndexPaths.contains(IndexPath(item: index, section: 0))
        && !event.modifierFlags.contains(.command) && !event.modifierFlags.contains(.shift) {
        doubleClickSelection = (selectionIndexPaths, index, event.timestamp)
      } else { doubleClickSelection = nil }
      choose(index, extending: event.modifierFlags.contains(.shift), toggling: event.modifierFlags.contains(.command),
        previewOnly: selectionMode && !event.modifierFlags.contains(.shift) && !event.modifierFlags.contains(.command))
      if event.clickCount == 2 { onPrimary?(nil) }
    } else {
      super.mouseDown(with: event) // Native marquee and blank-space behavior.
    }
  }
  private func choose(_ index: Int, extending: Bool, toggling: Bool = false, previewOnly: Bool = false) {
    if index < folderCount {
      currentIndex = index
      onFocusChange?()
      return
    }
    if !previewOnly {
      if extending {
        guard let bounds = rangeAnchor.range(to: index, current: currentIndex, count: numberOfItems(inSection: 0)) else { return }
        let range = Set(bounds.filter { $0 >= folderCount }.map { IndexPath(item: $0, section: 0) })
        selectionIndexPaths = toggling ? selectionIndexPaths.union(range) : range
      } else if toggling {
        var selection = selectionIndexPaths
        let path = IndexPath(item: index, section: 0)
        if selection.contains(path) { selection.remove(path) } else { selection.insert(path) }
        selectionIndexPaths = selection
        rangeAnchor.set(index)
      } else {
        selectionIndexPaths = [IndexPath(item: index, section: 0)]
        rangeAnchor.set(index)
      }
    }
    currentIndex = index
    onPreview?(index)
  }
  override func keyDown(with event: NSEvent) {
    guard !blocked else { return }
    let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
    let onFolder = currentIndex.map { $0 < folderCount } ?? false
    // Escape, Return, G and F: the actions' keys on the grid.
    if let key = MediaKeyAction.key(event),
       onKey?(key, MediaKeyAction.modifiers(event.modifierFlags), onFolder ? currentIndex : nil) == true { return }
    if event.charactersIgnoringModifiers?.lowercased() == "a", flags == [.command, .shift] { onClear?(); return }
    if event.charactersIgnoringModifiers?.lowercased() == "a", flags == .command {
      let count = numberOfItems(inSection: 0)
      selectionIndexPaths = Set((min(folderCount, count)..<count).map { IndexPath(item: $0, section: 0) })
      if count > folderCount { onPreview?(currentIndex.map { $0 < folderCount ? folderCount : $0 } ?? folderCount) }
      return
    }
    if event.keyCode == 49 { return } // Browse is a static preview; AVKit owns playback in Files mode.
    if [123, 124, 125, 126, 115, 119, 116, 121].contains(event.keyCode) {
      let count = numberOfItems(inSection: 0)
      guard count > 0 else { return }
      let columns = metrics.columns
      let rows = metrics.visibleRows(in: Double(enclosingScrollView?.contentView.bounds.height ?? 400))
      let current = currentIndex ?? 0
      let index: Int
      switch event.keyCode {
      case 123: index = current - 1
      case 124: index = current + 1
      case 125: index = current + columns
      case 126: index = current - columns
      case 115: index = 0
      case 119: index = count - 1
      case 116: index = current - columns * rows
      default: index = current + columns * rows
      }
      let destination = min(count - 1, max(0, index))
      choose(destination, extending: flags.contains(.shift), toggling: flags.contains(.command) && flags.contains(.shift),
        previewOnly: selectionMode && flags.isEmpty)
      scrollToItems(at: [IndexPath(item: destination, section: 0)], scrollPosition: .nearestVerticalEdge)
      return
    }
    super.keyDown(with: event)
  }
  override func drawFocusRingMask() { bounds.fill() }
  override var focusRingMaskBounds: NSRect { bounds }
}

@MainActor private final class MediaCell: NSCollectionViewItem {
  static let identifier = NSUserInterfaceItemIdentifier("ReaderMediaCell")
  private var task: Task<Void, Never>?
  private var contentID: String?
  private var previewSettingsID: String?
  private var renderedPhoto: PhotoItem?
  private var renderedCompanion: String?
  private var previewSession: PreviewSession<ReaderPreviewContent>?
  private var requestedPixels = 0
  private var loadedPixels = 0
  private var card: ThumbnailCard { view as! ThumbnailCard }
  var onActivate: (() -> Void)? {
    get { card.onActivate }
    set { card.onActivate = newValue }
  }
  var onToggle: (() -> Void)? {
    get { card.onToggle }
    set { card.onToggle = newValue }
  }
  override func loadView() { view = ThumbnailCard() }
  override var isSelected: Bool { didSet { card.selected = isSelected } }
  override func prepareForReuse() { super.prepareForReuse(); cancelLoad(); renderedPhoto = nil; contentID = nil; loadedPixels = 0 }
  func cancelLoad() {
    task?.cancel(); task = nil; requestedPixels = 0
    let session = previewSession; previewSession = nil; session?.invalidate()
    if let session { Task { await session.close() } }
  }
  func configureFolder(_ tile: FolderTile, active: Bool) {
    renderedPhoto = nil
    if contentID != nil || card.kind != .folder {
      cancelLoad(); contentID = nil; loadedPixels = 0
      card.picture = nil
    }
    card.kind = .folder
    card.title = tile.name
    card.favorite = false
    card.changed = false
    card.chip = nil
    card.marker = nil
    card.selecting = false
    card.active = active
    card.setAccessibilityLabel("\(tile.name), folder")
    card.toolTip = tile.path
  }
  func configure(_ photo: PhotoItem, favorite: Bool, changed: Bool, active: Bool, selecting: Bool, pixelSize: Int,
                 previews: ReaderComposition, companion: String?, cacheImage: Bool = true) {
    let settingsID = previews.settingsID(for: photo)
    let drawsPage = previews.drawsPageTile(photo)
    let glyph = previews.drawsGlyphTile(photo)
    if renderedPhoto == photo, renderedCompanion == companion, previewSettingsID == settingsID,
       card.favorite == favorite, card.changed == changed, card.selecting == selecting, card.active == active,
       drawsPage || glyph || max(loadedPixels, requestedPixels) >= pixelSize { return }
    renderedPhoto = photo
    renderedCompanion = companion
    card.favorite = favorite
    card.changed = changed
    card.selecting = selecting
    card.active = active
    card.title = photo.name
    card.setAccessibilityLabel(photo.name + (companion.map { ", " + $0 } ?? "") + (photo.companions.isEmpty ? "" : ", \(photo.companions.count) companion files")
      + (changed ? ", Changed since last opened" : "") + (active ? ", active preview" : ""))
    card.check.setAccessibilityLabel("Select \(photo.name)")
    card.toolTip = photo.exportMembers.map(\.relativePath).joined(separator: "\n")
    if let companion { card.toolTip = (card.toolTip ?? "") + "\n" + companion }
    card.marker = photo.companionOwnerID != nil ? "Companion" : photo.companions.isEmpty ? nil : "{ }"
    if contentID != photo.contentID || previewSettingsID != settingsID {
      cancelLoad()
      contentID = photo.contentID
      previewSettingsID = settingsID
      loadedPixels = 0
      card.picture = nil
      card.chip = ReaderComposition.firstTileChip(photo)
    }
    if drawsPage {
      cancelLoad()
      card.kind = .document(ThumbnailCard.Page(photo))
      card.chip = .kind(photo.kindChip)
      card.picture = nil
      return
    }
    card.kind = .media
    if glyph {
      cancelLoad()
      card.picture = nil
      card.placeholder = photo.facts.symbol
      return
    }
    guard loadedPixels < pixelSize, requestedPixels < pixelSize else { return }
    task?.cancel()
    requestedPixels = pixelSize
    task = Task { [weak self] in
      // Keep the previous pixels visible while dragging; decode only after resizing settles.
      try? await Task.sleep(for: .milliseconds(80))
      guard !Task.isCancelled else { return }
      let session = try? await previews.image(photo, pixels: pixelSize, priority: 1, cacheImage: cacheImage)
      guard !Task.isCancelled, session?.isClosed != true, let self, contentID == photo.contentID, previewSettingsID == settingsID else { await session?.close(); return }
      let old = previewSession; previewSession = session; old?.invalidate(); await old?.close()
      guard !Task.isCancelled, session?.isClosed != true, contentID == photo.contentID, previewSettingsID == settingsID else { await session?.close(); return }
      let id = session?.id
      session?.onClose = { [weak self] in
        guard let self, self.previewSession?.id == id else { return }
        self.previewSession = nil; self.loadedPixels = 0; self.requestedPixels = 0; self.card.picture = nil
      }
      loadedPixels = session == nil ? 0 : pixelSize
      card.picture = session?.content.image.map { NSImage(cgImage: $0, size: .zero) }
      // A host with no Python 3 makes no thumbnails: its tiles show the file's kind, not a failed preview.
      if card.picture == nil {
        card.placeholder = ReaderComposition.missingPictureSymbol(photo)
      }
      if photo.isVideo {
        let info = try? await previews.media.videoInfo(photo)
        guard !Task.isCancelled, contentID == photo.contentID else { return }
        card.chip = .duration(info?.durationLabel)
      }
    }
  }
}

/// One tile: a 3:4 well on the stage colour with the picture, page or folder, and the name below it.
@MainActor final class ThumbnailCard: NSView {
  /// A drawing of a page, so documents read as documents at a glance.
  enum Page: Equatable {
    case markdown, html, json, text
    init(_ photo: PhotoItem) {
      switch photo.kindChip {
      case "MD": self = .markdown
      case "HTML": self = .html
      case "JSON", "JSONL": self = .json
      default: self = .text
      }
    }
  }
  enum Kind: Equatable { case media, document(Page), folder }
  enum Chip: Equatable { case kind(String), duration(String?) }
  /// The thumbnail, drawn by the card so the chips and the selection ring sit above it.
  var picture: NSImage? {
    didSet {
      placeholder = nil
      guard picture !== oldValue else { return }
      needsDisplay = true
      if oldValue == nil, picture != nil { fadeInPicture() }
    }
  }
  /// How much of the picture is drawn: a thumbnail that arrives fades in over the empty well (Task 119). A sharper
  /// copy of one already on show replaces it at once.
  @objc dynamic var pictureOpacity: CGFloat = 1 { didSet { needsDisplay = true } }
  override static func defaultAnimation(forKey key: NSAnimatablePropertyKey) -> Any? {
    key == "pictureOpacity" ? CABasicAnimation() : super.defaultAnimation(forKey: key)
  }
  private func fadeInPicture() {
    let duration = Motion.fadeDuration(Motion.content)
    guard duration > 0, window != nil else { pictureOpacity = 1; return }
    pictureOpacity = 0
    NSAnimationContext.runAnimationGroup { context in
      context.duration = duration
      context.timingFunction = Motion.timing(.arrive)
      animator().pictureOpacity = 1
    }
  }
  /// The symbol shown where there is no thumbnail. It is made each time it is drawn, so it takes the faint colour of
  /// the palette's active form; a stored tinted image would keep the colour it was made with.
  var placeholder: String? { didSet { if placeholder != oldValue { needsDisplay = true } } }
  let check = NSButton(checkboxWithTitle: "", target: nil, action: nil)
  var onActivate: (() -> Void)?
  var onToggle: (() -> Void)?
  var kind = Kind.media { didSet { if kind != oldValue { needsDisplay = true } } }
  var title = "" { didSet { if title != oldValue { needsDisplay = true } } }
  var favorite = false { didSet { if favorite != oldValue { needsDisplay = true } } }
  /// A dot after the name: the file changed since it was last opened.
  var changed = false { didSet { if changed != oldValue { needsDisplay = true } } }
  var chip: Chip? { didSet { if chip != oldValue { needsDisplay = true } } }
  /// The trailing chip: `{ }` for a file with sidecars, Companion for a sidecar listed on its own.
  var marker: String? { didSet { if marker != oldValue { needsDisplay = true } } }
  var selecting = false { didSet { if selecting != oldValue { needsDisplay = true } } }
  var selected = false { didSet { needsDisplay = true; setAccessibilitySelected(selected) } }
  var active = false { didSet { if oldValue != active { needsDisplay = true } } }
  override var isFlipped: Bool { true }
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    check.target = self; check.action = #selector(toggleChecked)
    check.setAccessibilityLabel("Select item")
    addSubview(check); check.setAccessibilityElement(false)
    setAccessibilityElement(true)
    setAccessibilityRole(.button)
  }
  @objc private func toggleChecked() { onToggle?() }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
  override func accessibilityPerformPress() -> Bool {
    guard let onActivate else { return false }
    onActivate()
    return true
  }
  private var well: NSRect { NSRect(x: 0, y: 0, width: bounds.width, height: max(0, bounds.height - ContactSheetMetrics.captionHeight)) }
  /// Everything inside the well scales with the tile from the design's 180-point tile.
  private var scale: CGFloat { max(0.55, well.width / 180) }
  override func layout() {
    super.layout()
    check.frame = NSRect(x: 8, y: 8, width: 16, height: 16)
  }
  override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
  override func draw(_ dirtyRect: NSRect) {
    let wellPath = NSBezierPath(roundedRect: well, xRadius: 8, yRadius: 8)
    ReaderColors.stage.setFill()
    wellPath.fill()
    // The checkbox belongs to Select mode; otherwise the ring alone marks a selected tile.
    check.isHidden = !selecting || kind == .folder
    check.isEnabled = selecting
    check.state = selected ? .on : .off
    NSGraphicsContext.saveGraphicsState()
    wellPath.addClip()
    switch kind {
    case .media: drawPicture()
    case .document(let page): drawPage(page)
    case .folder: drawFolder()
    }
    NSGraphicsContext.restoreGraphicsState()
    switch chip {
    case .kind(let text): drawChip(text, play: false, trailing: false)
    case .duration(let text): drawChip(text ?? "", play: true, trailing: false)
    case nil: break
    }
    if let marker { drawChip(marker, play: false, trailing: true) }
    if selected {
      NSColor.selectedContentBackgroundColor.setStroke()
      let ring = NSBezierPath(roundedRect: well.insetBy(dx: 1.5, dy: 1.5), xRadius: 7, yRadius: 7)
      ring.lineWidth = 3
      ring.stroke()
    }
    drawCaption()
  }

  private func drawCaption() {
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineBreakMode = .byTruncatingMiddle
    let color = active ? NSColor.white : selected ? ReaderColors.ink : ReaderColors.muted
    let text = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: color,
                                                              .paragraphStyle: paragraph])
    let badgeWidth: CGFloat = (favorite ? 16 : 0) + (changed ? 12 : 0)
    let top = well.maxY + 6
    let textWidth = min(ceil(text.size().width), max(0, bounds.width - badgeWidth - (active ? 12 : 0)))
    // The file on show gets an accent pill behind its name, so it stays distinct inside a multiple selection.
    if active {
      NSColor.selectedContentBackgroundColor.setFill()
      NSBezierPath(roundedRect: NSRect(x: 0, y: top - 1, width: textWidth + badgeWidth + 12, height: 18), xRadius: 5, yRadius: 5).fill()
    }
    let x: CGFloat = active ? 6 : 0
    text.draw(with: NSRect(x: x, y: top + 1, width: textWidth, height: 16), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    if favorite, let pin = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: "Pinned")?
      .withSymbolConfiguration(.init(pointSize: 10, weight: .regular).applying(.init(paletteColors: [active ? .white : ReaderColors.amber]))) {
      let size = pin.size
      pin.draw(in: NSRect(x: x + textWidth + 4, y: top + (16 - size.height) / 2, width: size.width, height: size.height))
    }
    if changed {
      (active ? NSColor.white : NSColor.controlAccentColor).setFill()
      NSBezierPath(ovalIn: NSRect(x: x + textWidth + (favorite ? 20 : 5), y: top + 5, width: 6, height: 6)).fill()
    }
  }

  private func drawChip(_ text: String, play: Bool, trailing: Bool) {
    let font = NSFont.systemFont(ofSize: 9.5, weight: .bold)
    let label = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: ReaderColors.paper, .kern: 0.3])
    let glyph: CGFloat = play ? (text.isEmpty ? 8 : 11) : 0
    let width = ceil(label.size().width) + 10 + glyph
    let rect = NSRect(x: trailing ? well.maxX - 6 - width : well.minX + 6, y: well.maxY - 6 - 16, width: width, height: 16)
    ReaderColors.ink.setFill()
    NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
    if play {
      let triangle = NSBezierPath()
      triangle.move(to: NSPoint(x: rect.minX + 5.5, y: rect.midY - 3.5))
      triangle.line(to: NSPoint(x: rect.minX + 5.5, y: rect.midY + 3.5))
      triangle.line(to: NSPoint(x: rect.minX + 11, y: rect.midY))
      triangle.close()
      ReaderColors.paper.setFill()
      triangle.fill()
    }
    label.draw(at: NSPoint(x: rect.minX + 5 + glyph, y: rect.minY + (16 - label.size().height) / 2))
  }

  private var placeholderImage: NSImage? {
    placeholder.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: "Preview unavailable") }?
      .withSymbolConfiguration(.init(pointSize: 28, weight: .light).applying(.init(paletteColors: [ReaderColors.faint])))
  }

  private func drawPicture() {
    guard let picture = picture ?? placeholderImage, picture.size.width > 0, picture.size.height > 0 else { return }
    let fraction = self.picture == nil ? 1 : pictureOpacity
    let room = well.insetBy(dx: 8, dy: 8)
    let fit = min(room.width / picture.size.width, room.height / picture.size.height)
    let size = NSSize(width: (picture.size.width * fit).rounded(), height: (picture.size.height * fit).rounded())
    let rect = NSRect(x: (room.midX - size.width / 2).rounded(), y: (room.midY - size.height / 2).rounded(), width: size.width, height: size.height)
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3).addClip()
    picture.draw(in: rect, from: .zero, operation: .sourceOver, fraction: fraction, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
    NSGraphicsContext.restoreGraphicsState()
  }

  private func drawFolder() {
    let size = (66 * scale).rounded()
    guard let symbol = NSImage(systemSymbolName: "folder", accessibilityDescription: "Folder")?
      .withSymbolConfiguration(.init(pointSize: size, weight: .ultraLight).applying(.init(paletteColors: [ReaderColors.faint]))) else { return }
    let ratio = symbol.size.width / max(1, symbol.size.height)
    let rect = NSRect(x: well.midX - size / 2, y: well.midY - size / ratio / 2, width: size, height: size / ratio)
    symbol.draw(in: rect)
  }

  private func drawPage(_ page: Page) {
    let s = scale
    let width = (92 * s).rounded()
    let rect = NSRect(x: (well.midX - width / 2).rounded(), y: well.minY + (12 * s).rounded(), width: width, height: well.maxY - (12 * s).rounded())
    let path = NSBezierPath(roundedRect: rect, xRadius: 4 * s, yRadius: 4 * s)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.2)
    shadow.shadowBlurRadius = 3
    shadow.shadowOffset = NSSize(width: 0, height: -1)
    shadow.set()
    ReaderColors.card.setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()
    var y = rect.minY + 12 * s
    let left = rect.minX + 10 * s
    let full = rect.width - 20 * s
    func bar(_ fraction: CGFloat, height: CGFloat, color: NSColor, indent: CGFloat = 0) {
      color.setFill()
      NSBezierPath(roundedRect: NSRect(x: left + indent * s, y: y, width: full * fraction - indent * s, height: height * s),
                   xRadius: 1.5 * s, yRadius: 1.5 * s).fill()
      y += (height + 6) * s
    }
    let title = ReaderColors.ink.withAlphaComponent(0.85)
    let line = ReaderColors.faint.withAlphaComponent(0.7)
    switch page {
    case .markdown:
      bar(0.62, height: 6, color: title)
      for fraction in [1, 0.68, 1, 0.68] as [CGFloat] { bar(fraction, height: 3, color: line) }
    case .json:
      bar(0.68, height: 3, color: line)
      bar(1, height: 3, color: line, indent: 10)
      bar(0.68, height: 3, color: line, indent: 10)
      bar(1, height: 3, color: line, indent: 10)
      bar(0.68, height: 3, color: line)
    case .html:
      NSColor(srgbRed: 0x1f / 255, green: 0x3a / 255, blue: 0x5f / 255, alpha: 1).setFill()
      let header = NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: 22 * s)
      NSBezierPath(roundedRect: header, xRadius: 4 * s, yRadius: 4 * s).fill()
      NSBezierPath(rect: NSRect(x: header.minX, y: header.midY, width: header.width, height: header.height / 2)).fill()
      y = header.maxY + 8 * s
      bar(1, height: 3, color: line)
      bar(0.68, height: 3, color: line)
    case .text:
      for fraction in [1, 1, 0.68, 1, 0.68] as [CGFloat] { bar(fraction, height: 3, color: line) }
    }
  }
}

extension ReaderComposition {
  /// What the tile of the viewer that shows the file is, here or on a host: a PDF on this Mac shows its first page,
  /// on a host its glyph, and with PDF off it is another file, drawn as a page, as before.
  private func tile(_ photo: PhotoItem) -> TilePolicy.Picture {
    let tiles = viewer(for: photo).tiles(FileKindID(rawValue: kind(for: photo)))
    return photo.remote == nil ? tiles.local : tiles.remote
  }

  /// A tile drawn as a page rather than a picture.
  func drawsPageTile(_ photo: PhotoItem) -> Bool { tile(photo) == .page }

  /// A tile that shows its kind's glyph, as a PDF's on a host: its first page would need the whole file (Task 118).
  func drawsGlyphTile(_ photo: PhotoItem) -> Bool { tile(photo) == .glyph }

  /// The chip a media tile starts with, before its picture or a video's length is known: a picture of a file that is
  /// not media, such as a PDF's first page, carries its kind.
  static func firstTileChip(_ photo: PhotoItem) -> ThumbnailCard.Chip? {
    photo.isVideo ? .duration(nil) : drawsOwnPicture(photo) ? .kind(photo.kindChip) : nil
  }

  /// The symbol a media tile shows when it has no picture.
  static func missingPictureSymbol(_ photo: PhotoItem) -> String {
    photo.isVideo ? (photo.remote?.limitedHost == true ? "film" : "play.slash")
      : drawsOwnPicture(photo) ? photo.facts.symbol : "photo"
  }

  /// A file that is not media whose kind draws a picture of it for its tile, as a PDF.
  private static func drawsOwnPicture(_ photo: PhotoItem) -> Bool { !photo.isMedia && photo.facts.definition.drawsTile != nil }
}
