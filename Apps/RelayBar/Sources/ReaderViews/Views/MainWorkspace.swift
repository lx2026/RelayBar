import PreviewSupport
import AVKit
import HouseStyle
import ReaderCore
import ReaderKit
import SwiftUI
import WebKit

/// What the start of the reader's top row holds while the library column is hidden.
enum LeadingControls {
  case none
  /// Room for the window controls, then the show-folders button and the mode switch.
  case windowControls
  /// The show-folders button and the mode switch only, in full screen.
  case controls
}

/// The right column: one top row, then the file or the folder, then a strip while a file operation runs.
struct ReaderColumn: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  @EnvironmentObject private var transfers: Transfers
  let leading: LeadingControls

  var body: some View {
    let strip = fileWork.isFileOperation || transfers.transfer != nil
    VStack(spacing: 0) {
      content
      if strip {
        OperationStrip(store: store).transition(.move(edge: .bottom).combined(with: .opacity))
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(ReaderPalette.paper)
    .clipped()
    .overlay(alignment: .bottom) {
      if let notice = store.notice {
        NoticeView(notice: notice, store: store)
          .padding(.bottom, strip ? 48 : 16).padding(.horizontal, ReaderMetrics.inset)
          .transition(Motion.floating())
      }
    }
    // The strip slides up from the bottom, and a notice above it moves up with it rather than jumping (Task 119).
    .animation(Motion.movement(Motion.space), value: strip)
  }

  @ViewBuilder private var content: some View {
    if store.rootUnavailable {
      MessageRow(store: store, leading: leading)
      WorkspaceMessage(symbol: "folder.badge.questionmark", title: "\(store.rootName) is unavailable",
        detail: "Reconnect the drive, or locate this folder to keep its pins.") {
        HStack(spacing: 10) {
          Button("Locate Folder…", action: store.locateRoot).buttonStyle(FilledButtonStyle()).disabled(!store.canOpenLocalFolder)
          Button("Remove from Recents", action: store.removeUnavailableFromRecents)
            .buttonStyle(FilledButtonStyle(prominent: false)).disabled(fileWork.isFileOperation)
        }
      }
    } else if store.isReadingFolder {
      MessageRow(store: store, leading: leading)
      ReadingFolderView(store: store)
    } else if let error = store.remoteError {
      MessageRow(store: store, leading: leading)
      WorkspaceMessage(symbol: "network", title: RemoteFolderFailure.title, detail: error) {
        FailedFolderActions(store: store)
      }
    } else if store.folderReadError != nil {
      MessageRow(store: store, leading: leading)
      EmptyFilesView(store: store)
    } else if store.viewMode == .contactSheet {
      IconsWorkspace(store: store, leading: leading)
    } else if let photo = store.selectedPhoto {
      FileRow(store: store, photo: photo, leading: leading)
      FileView(store: store, photo: photo)
    } else {
      MessageRow(store: store, leading: leading)
      EmptyFilesView(store: store)
    }
  }
}

/// Beside Retry on a remote folder that failed to open: Remove from Recents when it came from the recent folders, and
/// Dismiss, which goes back to the folder shown before or to the start page (Task 109).
struct FailedFolderActions: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  var body: some View {
    HStack(spacing: 10) {
      Button(RemoteFolderFailure.retry, action: store.refresh).buttonStyle(FilledButtonStyle())
      if store.failedRecentLocation != nil {
        Button(RemoteFolderFailure.removeFromRecents) { Task { await store.removeFailedFromRecents() } }
          .buttonStyle(FilledButtonStyle(prominent: false)).disabled(fileWork.isFileOperation)
      }
      Button(RemoteFolderFailure.dismiss, action: store.dismissFolderError).buttonStyle(FilledButtonStyle(prominent: false))
        .disabled(fileWork.isFileOperation)
    }
  }
}

/// "Reading folder…" while the folder on show is listed. Once that has lasted `cancelDelay` it offers Cancel,
/// which goes back to the library shown before, or to the start page.
struct ReadingFolderView: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  /// Tests shorten it.
  static var cancelDelay: Duration = .seconds(5)
  @State private var offersCancel = false
  var body: some View {
    VStack(spacing: 14) {
      ProgressView("Reading folder…")
      // Room is kept for the button, so the spinner does not move when it appears.
      ZStack {
        if offersCancel {
          Button("Cancel", action: store.cancelReading).buttonStyle(FilledButtonStyle(prominent: false))
            .help("Go back to the folder shown before")
        }
      }
      .frame(height: 30)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    // Each folder read starts the wait again.
    .task(id: "\(store.activeRootID?.uuidString ?? "")|\(store.remoteSource?.id ?? "")|\(store.selectedFolderPath)") {
      offersCancel = false
      try? await Task.sleep(for: Self.cancelDelay)
      offersCancel = !Task.isCancelled
    }
  }
}

/// The start of a top row: nothing beside the library column, or the window controls' room and the
/// column's own controls when it is hidden.
struct LeadingRowControls: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var searchState: LibrarySearchState
  let leading: LeadingControls
  var body: some View {
    switch leading {
    case .none: EmptyView()
    case .windowControls, .controls:
      HStack(spacing: 6) {
        if leading == .windowControls { Color.clear.frame(width: ReaderMetrics.windowControlsWidth - ReaderMetrics.inset - 6) }
        SidebarButton(store: store)
        if store.activeRootID != nil { BackButton(store: store) }
        ModeSwitch(store: store)
      }
      .padding(.trailing, 18)
    }
  }
}

/// A top row carrying only the leading controls, above a message.
private struct MessageRow: View {
  @ObservedObject var store: LibraryStore
  let leading: LeadingControls
  var body: some View {
    HStack(spacing: 0) {
      LeadingRowControls(store: store, leading: leading)
      Spacer(minLength: 0)
    }
    .padding(.leading, leading == .none ? 0 : ReaderMetrics.inset)
    .frame(height: ReaderMetrics.topRowHeight)
    .background(WindowDragArea())
  }
}

/// Files mode's one top row: the name and kind, Previous and Next with the position, then the file's actions.
private struct FileRow: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  let photo: PhotoItem
  let leading: LeadingControls
  var body: some View {
    HStack(spacing: 6) {
      LeadingRowControls(store: store, leading: leading)
      Text(photo.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
        .help("\(store.rootName) / \(store.documentPath(photo))").accessibilityLabel(photo.relativePath)
        .padding(.trailing, 2)
      KindChip(text: photo.kindChip)
      if ReaderComposition.showsSourceSwitch(photo) {
        SourceSwitch(store: store, renderer: store.documentRenderer).padding(.leading, 12)
      } else {
        StructuredSourceSwitch(store: store, renderer: store.documentRenderer, path: store.documentPath(photo))
      }
      if store.previews.showsReadingProgress(photo) {
        DocumentProgress(renderer: store.documentRenderer, path: store.documentPath(photo), location: store.documentLocation)
      }
      Spacer(minLength: 12)
      if store.previews.showsCommentsButton(photo) {
        CommentsButton(comments: store.previews.comments, documentPath: store.documentPath(photo))
      }
      if store.isSelecting {
        Button("Done", action: store.toggleSelectMode).buttonStyle(TextButtonStyle(isOn: true))
          .disabled(fileWork.isFileOperation)
        Button(action: store.toggleCurrentSelection) {
          Image(systemName: store.batchSelection.ids.contains(photo.id) ? "checkmark.circle.fill" : "circle")
        }.buttonStyle(IconButtonStyle())
          .help("Toggle selection (Space)").disabled(!store.hasAvailableSelection)
          .accessibilityLabel(store.batchSelection.ids.contains(photo.id) ? "Selected" : "Select")
      }
      Button { store.navigate(by: -1) } label: { Image(systemName: "chevron.left") }
        .buttonStyle(IconButtonStyle())
        .help("Previous file (← in viewer)").accessibilityLabel("Previous file")
        .disabled(!store.hasAvailableSelection)
      Text(position).font(.system(size: 12).monospacedDigit()).foregroundStyle(ReaderPalette.muted)
        .lineLimit(1).fixedSize().padding(.horizontal, 2)
      Button { store.navigate(by: 1) } label: { Image(systemName: "chevron.right") }
        .buttonStyle(IconButtonStyle())
        .help("Next file (→ in viewer)").accessibilityLabel("Next file")
        .disabled(!store.hasAvailableSelection)
      Hairline(vertical: true).frame(height: 18).padding(.horizontal, 6)
      // In Select mode the actions reach every checked file, not only the one on show.
      if let count = store.selectionCountLabel {
        Text(count).font(.system(size: 12, weight: .medium)).lineLimit(1).fixedSize().padding(.trailing, 4)
      }
      FileActions(store: store)
    }
    .padding(.leading, leading == .none ? ReaderMetrics.readerLeading : ReaderMetrics.inset)
    .padding(.trailing, ReaderMetrics.readerTrailing)
    .frame(height: ReaderMetrics.topRowHeight)
    .background(WindowDragArea())
  }
  private var position: String {
    let items = store.visiblePhotos
    return "\(items.firstIndex { $0.id == photo.id }.map { String($0 + 1) } ?? "–") of \(items.count)"
  }
}

/// Favorite, Archive, Move to Trash and More: what used to sit in the toolbar and the selection bar. In Icons
/// mode they act on the selection.
struct FileActions: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  @EnvironmentObject private var transfers: Transfers
  var body: some View {
    let favorite = store.allActionPhotosFavorite
    let count = store.actionPhotos.count
    let restoring = store.filter == .archive
    HStack(spacing: 6) {
      Button(action: store.toggleFavorite) { Image(systemName: favorite ? "pin.fill" : "pin") }
        .buttonStyle(IconButtonStyle(tint: favorite ? ReaderPalette.amber : ReaderPalette.muted))
        .help(favorite ? "Unpin and next (F)" : "Pin and next (F)")
        .accessibilityLabel(favorite ? "Unpin this item" : "Pin this item")
        .disabled(!store.canFavorite)
      Button(action: mutations.archiveSelected) { Image(systemName: restoring ? "arrow.uturn.backward" : "archivebox") }
        .buttonStyle(IconButtonStyle())
        .help(mutations.groupedActionHelp ?? (restoring ? "Restore selected groups" : "Move selected groups to Archive"))
        .accessibilityLabel(restoring ? "Restore" : "Archive")
        .disabled(!mutations.canArchive)
      Button(action: mutations.deleteSelected) { Image(systemName: "trash") }
        .buttonStyle(IconButtonStyle(tint: ReaderPalette.red))
        .help(mutations.deleteHelp)
        .accessibilityLabel(mutations.deleteTitle + (store.isSelecting || count > 1 ? " \(count)" : ""))
        .disabled(!mutations.canDelete)
      IconMenu(systemImage: "ellipsis", label: "More actions") { MoreActions(store: store) }
    }
  }
}

/// Everything else a file offers, in one menu.
struct MoreActions: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  @EnvironmentObject private var transfers: Transfers
  var body: some View {
    Button(transfers.isExporting ? "Exporting…" : "Export Exact Copy…", action: transfers.exportSelected)
      .disabled(!transfers.canExport).help(store.exportHelp)
    if let photo = store.selectedPhoto, photo.remote != nil, photo.isImage {
      Button("Original", action: store.loadOriginal)
        .disabled(store.isLoadingOriginal || store.originalPreview != nil || !store.hasAvailableSelection)
        .help("Download full-resolution original")
    }
    Button("Full Screen", action: store.toggleFullScreen).disabled(!store.canInspect)
    if store.viewMode == .inspect, let photo = store.selectedPhoto, store.previews.showsPageHistory(photo) {
      DocumentHistoryItems(renderer: store.documentRenderer)
    }
    Button("Open in Default App", action: store.openSelectedInDefaultApp).disabled(!store.canOpenSelectedInDefaultApp)
    Divider()
    Button(store.showsInfo ? "Hide Details" : "Show Details", action: store.toggleInfo)
      .disabled(store.selectedPhoto == nil)
  }
}

/// The file itself: documents in the reading view, images and video centred with the details rail.
struct FileView: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  let photo: PhotoItem
  private var showsRail: Bool { store.showsInfo && !store.isFocusMode && !store.selectionMissing }
  /// The file on show. A file of the same kind is shown at once; one of the other kind waits the few milliseconds it
  /// takes to picture the viewer on show, so the picture is of the file before.
  @State private var current: PhotoItem?
  /// A picture of the viewer before, kept over the viewer of the other kind until it says it is ready or the wait
  /// for a spinner ends, then faded out (Task 119).
  @State private var held: (image: NSImage, id: Int)?
  @State private var holds = 0
  /// A view filling the file's place, for the window and the area to picture.
  @State private var anchor = ViewAnchor()
  private var shown: PhotoItem {
    guard let current, place(current) != place(photo) else { return photo }
    return current
  }
  /// Where a file is shown: the page viewer, the stage or the PDF viewer. A change of place is what the held picture
  /// covers.
  enum Place: String { case reader, stage, pdf }
  static func place(_ photo: PhotoItem, previews: ReaderComposition) -> Place {
    switch photo.viewer {
    case .page: .reader
    case .image, .video: .stage
    // With PDF off in Settings, a PDF is another file in the page viewer, as before Task 118.
    case .pdf: previews.showsPDF(photo) ? .pdf : .reader
    }
  }
  private func place(_ photo: PhotoItem) -> Place { Self.place(photo, previews: store.previews) }

  /// How the picture held over the next viewer is taken from the viewer before: the window's own picture, with a page's
  /// WebKit snapshot or the PDF's pages drawn into it, since `cacheDisplay` leaves both out.
  enum HeldPicture: String { case window, pageSnapshot, pdfPages }
  static func heldPicture(for place: Place) -> HeldPicture {
    switch place {
    case .reader: .pageSnapshot
    case .stage: .window
    case .pdf: .pdfPages
    }
  }

  /// When the viewer of a file says it is ready, lifting the picture before: once it has drawn, or never, for a video,
  /// whose stage the picture before covers until the wait for a spinner ends.
  static func readiness(_ photo: PhotoItem, previews: ReaderComposition) -> ViewerReadiness {
    switch photo.viewer {
    case .page, .image, .pdf: .afterDrawing
    case .video: .afterWait
    }
  }
  var body: some View {
    ZStack {
      switch place(shown) {
      case .reader:
        DocumentReader(store: store, renderer: store.documentRenderer, photo: shown, showsRail: showsRail)
      case .stage:
        MediaStage(photo: shown, store: store, showsRail: showsRail)
      case .pdf:
        PDFReader(store: store, photo: shown, showsRail: showsRail)
      }
      if let held {
        Image(nsImage: held.image).resizable().frame(maxWidth: .infinity, maxHeight: .infinity)
          .allowsHitTesting(false).accessibilityHidden(true)
          .transition(.asymmetric(insertion: .identity, removal: .opacity))
      }
    }
    .environment(\.contentSwap, Self.readiness(shown, previews: store.previews) == .afterWait
                 ? ContentSwapSlot(ready: {}) : ContentSwapSlot { [holds] in release(holds) })
    .background(AnchorView(anchor: anchor))
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    // Being displayed here is what opening a file means for the changed marker.
    .onAppear { current = photo; store.noteDisplayed(photo) }
    .onChange(of: photo.contentID) { _, _ in store.noteDisplayed(photo) }
    .onChange(of: photo.id) { _, _ in
      guard let before = current, place(before) != place(photo), Motion.fade(Motion.content) != nil,
            let area = anchor.view, let root = area.window?.contentView else { current = photo; return }
      Task { await hold(from: place(before), area: area.convert(area.bounds, to: root), in: root, before: before) }
    }
  }

  /// Pictures the viewer on show, then lets the new viewer in beneath the picture.
  private func hold(from old: Place, area: CGRect, in root: NSView, before: PhotoItem) async {
    defer { if current?.id == before.id { current = photo } }
    let rect = area.intersection(root.bounds)
    guard rect.width > 1, rect.height > 1, let bitmap = root.bitmapImageRepForCachingDisplay(in: rect) else { return }
    root.cacheDisplay(in: rect, to: bitmap)
    let picture = NSImage(size: rect.size)
    picture.addRepresentation(bitmap)
    // `cacheDisplay` leaves a page out; WebKit pictures it in a few milliseconds.
    // PDFKit draws its pages into tiled layers, which `cacheDisplay` leaves out too; the part on show is drawn as
    // PDFKit prints it.
    let source = Self.heldPicture(for: old)
    if source == .pdfPages, let (image, frame) = Self.pdfPages(in: root) {
      picture.lockFocusFlipped(true)
      image.draw(in: frame.offsetBy(dx: -rect.minX, dy: -rect.minY), from: .zero, operation: .sourceOver,
                 fraction: 1, respectFlipped: true, hints: nil)
      picture.unlockFocus()
    }
    if source == .pageSnapshot, let page = store.documentRenderer.webView as WKWebView?, page.window === root.window {
      let frame = page.convert(page.bounds, to: root)
      let snapshot: NSImage? = await withCheckedContinuation { done in
        page.takeSnapshot(with: nil) { image, _ in done.resume(returning: image) }
      }
      if let snapshot {
        picture.lockFocusFlipped(true)
        snapshot.draw(in: frame.offsetBy(dx: -rect.minX, dy: -rect.minY), from: .zero, operation: .sourceOver,
                      fraction: 1, respectFlipped: true, hints: nil)
        picture.unlockFocus()
      }
    }
    guard current?.id == before.id else { return }
    holds += 1
    let id = holds
    held = (picture, id)
    current = photo
    try? await Task.sleep(for: .seconds(Motion.spinnerDelay))
    release(id)
  }

  private static func pdfView(in view: NSView) -> ReaderPDFView? {
    (view as? ReaderPDFView) ?? view.subviews.lazy.compactMap(pdfView).first
  }

  /// The PDF's pages as they are on screen and where they are in `root`; nil when no pages are on show, as behind a
  /// message for a locked or damaged file or under the picture of the PDF before, so the picture is of what was on
  /// screen.
  static func pdfPages(in root: NSView) -> (NSImage, NSRect)? {
    guard let pages = pdfView(in: root), pages.seen, let image = pages.picture() else { return nil }
    return (image, pages.convert(pages.bounds, to: root))
  }

  private func release(_ id: Int) {
    guard held?.id == id else { return }
    Motion.withFade(Motion.content, .leave) { held = nil }
  }
}

/// Holds the AppKit view behind a SwiftUI view, to find its window and place.
private final class ViewAnchor {
  weak var view: NSView?
}

private struct AnchorView: NSViewRepresentable {
  let anchor: ViewAnchor
  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    anchor.view = view
    return view
  }
  func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
}

/// Rendered or Source for a notebook or a table, once Notebook Preview or Table Preview has rendered it; not for one
/// that reads as text.
private struct StructuredSourceSwitch: View {
  @ObservedObject var store: LibraryStore
  @ObservedObject var renderer: DocumentRenderer
  let path: String
  var body: some View {
    if let shown = renderer.displayedDocument, shown.path == path, shown.rendersStructured {
      SourceSwitch(store: store, renderer: store.documentRenderer).padding(.leading, 12)
    }
  }
}

/// Rendered or Source, for Markdown, HTML, and a rendered notebook or table.
private struct SourceSwitch: View {
  @ObservedObject var store: LibraryStore
  @ObservedObject var renderer: DocumentRenderer
  var body: some View {
    HStack(spacing: 2) {
      segment("Rendered", isOn: !renderer.showsSource) { store.setShowsDocumentSource(false) }
      segment("Source", isOn: renderer.showsSource) { store.setShowsDocumentSource(true) }
    }
    .padding(2)
    .background(ReaderPalette.fill, in: RoundedRectangle(cornerRadius: ReaderMetrics.radius, style: .continuous))
    .fixedSize()
    .animation(Motion.fade(Motion.state), value: renderer.showsSource)
    .accessibilityElement(children: .contain).accessibilityLabel("Document view")
  }
  private func segment(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).font(.system(size: 12, weight: isOn ? .medium : .regular))
        .foregroundStyle(isOn ? ReaderPalette.ink : ReaderPalette.muted)
        .padding(.horizontal, 10).frame(height: 22)
        .background {
          if isOn {
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(ReaderPalette.card)
              .shadow(color: .black.opacity(0.1), radius: 0.75, y: 1)
              .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(ReaderPalette.line, lineWidth: 0.5))
          }
        }
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}

/// A document filling the column; Markdown read rendered gets its "On this page" outline beside the article
/// when there is room for both.
struct DocumentReader: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  @ObservedObject var renderer: DocumentRenderer
  let photo: PhotoItem
  let showsRail: Bool
  @StateObject private var swap = ContentSwap<DocumentKey>()
  /// "On this page" as last drawn: it stays while the next page loads, so it does not blink between files.
  @State private var heldOutline: [DocumentHeading] = []
  @State private var railShown = false
  /// The reading column's 680 points with the page's own 32-point margins, then the rail and its insets.
  static let outlineRoom: CGFloat = 680 + 64 + ReaderMetrics.outlineWidth + 16 + 36
  var body: some View {
    GeometryReader { geometry in
      let wantsRail = photo.format == .markdown && showsRail && !renderer.showsSource && renderer.hasPageOutline
        && geometry.size.width >= Self.outlineRoom
      HStack(alignment: .top, spacing: 0) {
        DocumentPreview(photo: photo, store: store, swap: swap)
        if photo.format == .markdown || railShown {
          if railShown {
            let headings = renderer.outline.isEmpty || swap.isHolding ? heldOutline : renderer.outline
            let visible = !headings.isEmpty && swap.phase != .waiting
            OutlineRail(rows: headings.map { OutlineRow(title: $0.title, nested: $0.level == 3) },
                        active: renderer.activeHeading, choose: renderer.scrollToHeading, location: "\(store.rootName) / \(store.documentPath(photo))",
                        changed: ChangeTracking.modificationDate(of: photo).map(ReaderFormat.relative.string(from:)))
              .opacity(visible ? 1 : 0)
              .allowsHitTesting(visible && !swap.isHolding)
              .accessibilityHidden(!visible)
              .frame(width: ReaderMetrics.outlineWidth)
              .padding(.leading, 16).padding(.trailing, 36).padding(.top, 16)
              .transition(.opacity)
              .animation(Motion.fade(Motion.content), value: headings.map(\.title))
          }
        } else if showsRail {
          DetailsRail(photo: photo, store: store)
            .frame(width: ReaderMetrics.railWidth)
            .padding(.leading, 24).padding(.trailing, ReaderMetrics.readerLeading)
            .transition(.opacity)
        }
      }
      .animation(Motion.movement(Motion.space), value: showsRail)
      // The rail follows the page: it comes or goes with the page that has it, not while the page before is held.
      .onAppear { railShown = wantsRail }
      .onChange(of: wantsRail) { _, wanted in if !swap.isHolding { Motion.withMovement { railShown = wanted } } }
      .onChange(of: swap.phase) { _, _ in
        if !swap.isHolding, railShown != wantsRail { Motion.withMovement { railShown = wantsRail } }
        if swap.phase == .waiting { heldOutline = [] }
      }
    }
    .onChange(of: renderer.outline) { _, outline in if !outline.isEmpty { heldOutline = outline } }
  }
}

/// A row of "On this page": a heading of a Markdown file or an entry of a PDF's outline, nested one step or not.
struct OutlineRow: Equatable {
  let title: String
  let nested: Bool
}

/// "On this page": the Markdown file's second- and third-level headings, or a PDF's outline, the one being read
/// marked, then where the file is and when it changed.
struct OutlineRail: View {
  let rows: [OutlineRow]
  let active: Int?
  let choose: (Int) -> Void
  let location: String
  let changed: String?
  /// A file's details in place of where it is and when it changed, as a PDF's under its outline.
  var details: AnyView?
  var body: some View {
    ScrollView(.vertical) {
      VStack(alignment: .leading, spacing: 0) {
        Text("On this page").font(.system(size: 11, weight: .semibold)).foregroundStyle(ReaderPalette.muted)
          .frame(height: 20).padding(.bottom, 6)
        ForEach(Array(rows.enumerated()), id: \.offset) { index, heading in
          let isOn = active == index
          Button { choose(index) } label: {
            Text(heading.title).font(.system(size: 12.5, weight: isOn ? .semibold : .regular))
              .foregroundStyle(isOn ? ReaderPalette.ink : ReaderPalette.muted)
              .lineLimit(1).truncationMode(.tail)
              .padding(.leading, heading.nested ? 22 : 10)
              .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
              .overlay(alignment: .leading) {
                Rectangle().fill(isOn ? Color(nsColor: .controlAccentColor) : ReaderPalette.line).frame(width: 2)
              }
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .help(heading.title)
          .accessibilityAddTraits(isOn ? .isSelected : [])
        }
        if let details {
          details
        } else {
          VStack(alignment: .leading, spacing: 0) {
            Text(location)
            if let changed { Text(changed) }
          }
          .font(.system(size: 11.5)).lineSpacing(2).foregroundStyle(ReaderPalette.muted)
          .lineLimit(2).truncationMode(.middle)
          .padding(.top, 16)
        }
      }
      .padding(.top, 10).padding(.bottom, 24)
      .frame(maxWidth: .infinity, alignment: .leading)
      .overlayScroller()
    }
  }
}

struct WorkspaceMessage<Actions: View>: View {
  let symbol: String
  let title: String
  let detail: String
  @ViewBuilder var actions: () -> Actions
  var body: some View {
    VStack(spacing: 12) {
      Image(systemName: symbol).font(.largeTitle.weight(.light)).foregroundStyle(ReaderPalette.muted)
      Text(title).font(.title2.weight(.semibold))
      if !detail.isEmpty {
        Text(detail).font(.callout).foregroundStyle(ReaderPalette.muted)
          .multilineTextAlignment(.center).frame(maxWidth: 400)
      }
      actions().padding(.top, 4)
    }.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

/// While a file operation runs: its progress, how far it has got, and Cancel where it can be cancelled. An upload or a
/// download counts bytes, and after a failure keeps its reason with Retry and Dismiss.
struct OperationStrip: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  @EnvironmentObject private var transfers: Transfers
  var body: some View {
    HStack(spacing: 10) {
      if let transfer = transfers.transfer { transferRow(transfer) } else { operationRow }
    }
    .padding(.leading, ReaderMetrics.readerLeading).padding(.trailing, ReaderMetrics.readerTrailing)
    .frame(height: 32)
    .background(ReaderPalette.panel)
    .overlay(alignment: .top) { Hairline() }
  }

  @ViewBuilder private var operationRow: some View {
    ProgressView(value: Double(mutations.operationProgress), total: Double(max(1, mutations.operationTotal)))
      .frame(width: 100).controlSize(.small)
    Text("\(mutations.operationTitle) \(mutations.operationProgress) of \(mutations.operationTotal)")
      .font(.system(size: 12).monospacedDigit()).foregroundStyle(ReaderPalette.muted).lineLimit(1)
    Spacer(minLength: 8)
    if mutations.operationTitle != "Restoring from Trash" && !(store.isRemote && mutations.operationTitle == "Deleting") {
      Button("Cancel", action: mutations.cancelFileOperation).controlSize(.small)
    }
  }

  @ViewBuilder private func transferRow(_ transfer: FileTransfer) -> some View {
    if let failure = transfer.failure {
      Image(systemName: "exclamationmark.triangle").foregroundStyle(ReaderPalette.muted).accessibilityHidden(true)
      Text("\(transfer.title) · \(failure)")
        .font(.system(size: 12)).foregroundStyle(ReaderPalette.ink).lineLimit(1).truncationMode(.middle).help(failure)
      Spacer(minLength: 8)
      Button("Retry", action: transfers.retryTransfer).controlSize(.small)
      Button("Dismiss", action: transfers.dismissTransfer).controlSize(.small)
    } else {
      if let total = transfer.progress.total, total > 0 {
        ProgressView(value: Double(min(transfer.progress.completed, total)), total: Double(total))
          .frame(width: 100).controlSize(.small)
      } else {
        ProgressView().controlSize(.small).frame(width: 100, alignment: .leading)
      }
      Text("\(transfer.title) \(transfer.bytes)")
        .font(.system(size: 12).monospacedDigit()).foregroundStyle(ReaderPalette.muted).lineLimit(1).truncationMode(.middle)
      Spacer(minLength: 8)
      if transfer.phase == .cancelling {
        Button("Canceling…") {}.controlSize(.small).disabled(true)
      } else {
        Button("Cancel", action: transfers.cancelTransfer).controlSize(.small)
      }
    }
  }
}

/// An image centred on the paper with 16 points above it, or the video player, beside the details rail.
private struct MediaStage: View {
  let photo: PhotoItem
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  let showsRail: Bool
  @FocusState private var viewerFocused: Bool
  @State private var loadedSize: (id: String, size: CGSize)?
  @Environment(\.displayScale) private var displayScale
  /// The media's pixel size: what the loaded image reports, else the dimensions its metadata gives.
  private var mediaSize: CGSize? {
    if let loadedSize, loadedSize.id == (store.originalPreview ?? photo).contentID { return loadedSize.size }
    // While the next image loads, the stage keeps the shape of the one still on show, and changes with it (Task 119).
    if let loadedSize, photo.isImage { return loadedSize.size }
    guard let value = store.metadata.identity.first(where: { $0.label == "Dimensions" })?.value else { return nil }
    let parts = value.components(separatedBy: " × ").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
    return parts.count == 2 && parts[0] > 0 && parts[1] > 0 ? CGSize(width: parts[0], height: parts[1]) : nil
  }
  /// The viewer claims the keyboard when it appears or its asset changes, unless the folder tree, the search results
  /// or a text control being edited has it: a file opened from there, or a result arriving while someone types,
  /// must not move the focus.
  private var mayTakeFocus: Bool {
    let responder = store.window()?.firstResponder
    return !(responder is NSTableView) && !TypingGuard.isEditingText(responder)
  }

  var body: some View {
    StageLayout(railWidth: ReaderMetrics.railWidth, gap: 48, aspect: store.selectionMissing ? nil : mediaSize.map { $0.width / $0.height }) {
      Group {
        if store.selectionMissing {
          WorkspaceMessage(symbol: "doc.badge.ellipsis", title: "File missing", detail: "") {
            Button("Retry", action: store.refresh).buttonStyle(FilledButtonStyle())
          }
        } else {
          switch photo.viewer {
          case .video:
            VideoStage(photo: photo, playback: store.playback, store: store)
          case .image:
            GeometryReader { geometry in
              let shown = store.originalPreview ?? photo
              LoadedImageView(photo: shown, maxPixelSize: ContactSheetMetrics.previewPixels(
                width: geometry.size.width, height: geometry.size.height, scale: displayScale), alignment: .top,
                onLoad: { size in Motion.withMovement(Motion.space) { loadedSize = (shown.contentID, size) } })
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
            }
          case .page, .pdf:
            // A page is shown by `DocumentReader` and a PDF by `PDFReader`, never on the stage.
            EmptyView()
          }
        }
      }
      .contentShape(Rectangle())
      .focusable().focusEffectDisabled().focused($viewerFocused)
      .onKeyPress { press in
        guard viewerFocused, press.modifiers.isEmpty else { return .ignored }
        switch press.key {
        case .space:
          guard photo.isVideo else { return .ignored }
          store.togglePlayback()
        case .return: return .ignored
        case .escape: store.escape()
        default:
          if press.characters.lowercased() == "f" { store.toggleFavorite() }
          else if press.characters.lowercased() == "g" { store.toggleContactSheet() }
          else { return .ignored }
        }
        return .handled
      }
      // Only clicks on the image/background claim the viewer; AVKit retains its controls.
      .onTapGesture { if !photo.isVideo { viewerFocused = true } }
      .onAppear { if mayTakeFocus { viewerFocused = true } }
      .onChange(of: photo.id) { _, _ in if mayTakeFocus { viewerFocused = true } }
      if showsRail { DetailsRail(photo: photo, store: store).transition(.opacity) }
    }
    .animation(Motion.movement(Motion.space), value: showsRail)
    .padding(.top, 16).padding(.horizontal, 36).padding(.bottom, 24)
  }
}

/// Places the media and the rail side by side and centres the pair, so the rail sits beside the image rather
/// than at the column's edge. An image reports the size it fits at; a player takes all the room it is given.
private struct StageLayout: Layout {
  let railWidth: CGFloat
  let gap: CGFloat
  /// Width over height of the media, when known; without it the media takes all the room beside the rail.
  let aspect: CGFloat?
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    proposal.replacingUnspecifiedDimensions()
  }
  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    guard let media = subviews.first else { return }
    let rail = subviews.count > 1 ? subviews[1] : nil
    let room = max(0, bounds.width - (rail == nil ? 0 : railWidth + gap))
    let width = aspect.map { min(room, (bounds.height * $0).rounded()) } ?? room
    // A player letterboxes in black, so it gets exactly the video's shape when that is known.
    let height = aspect.map { min(bounds.height, (width / $0).rounded()) } ?? bounds.height
    let total = width + (rail == nil ? 0 : gap + railWidth)
    let x = bounds.minX + max(0, (bounds.width - total) / 2)
    media.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: height))
    rail?.place(at: CGPoint(x: x + width + gap, y: bounds.minY), proposal: ProposedViewSize(width: railWidth, height: bounds.height))
  }
}

struct VideoStage: View {
  let photo: PhotoItem
  @ObservedObject var playback: PlaybackController
  /// Offers Export Exact Copy… when the video is over the reader's limit.
  var store: LibraryStore? = nil
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  @EnvironmentObject private var transfers: Transfers
  @EnvironmentObject private var previews: ReaderComposition
  var body: some View {
    Group {
      if !previews.enabledKinds.contains("video") {
        WorkspaceMessage(symbol: "play.slash", title: "Video preview disabled", detail: "Enable video in Settings.") {}
      } else if let failure = playback.failure {
        WorkspaceMessage(symbol: "play.slash", title: "Video unavailable", detail: failure) {
          if photo.remote == nil {
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([photo.url]) }.buttonStyle(FilledButtonStyle())
          } else {
            HStack(spacing: 10) {
              Button("Retry") { previews.preparePlayback(photo, downloadOriginal: true) }.buttonStyle(FilledButtonStyle())
              if let store, store.exceedsViewingLimit(photo) {
                Button("Export Exact Copy…", action: transfers.exportSelected).buttonStyle(FilledButtonStyle(prominent: false))
                  .disabled(!transfers.canExport)
              }
            }
          }
        }
      } else if let player = playback.player {
        // The first frame fades in; the spinner before it shows only after the wait (Task 119).
        NativeVideoPlayer(player: player).transition(Motion.appearing)
      } else if photo.remote != nil && !playback.isPreparing {
        LoadedImageView(photo: photo, maxPixelSize: 2048)
          .overlay(alignment: .bottom) {
            Button("Play original") { previews.preparePlayback(photo, downloadOriginal: true) }
              .buttonStyle(FilledButtonStyle()).padding(20).help("Download original for playback")
          }
      } else {
        AfterLoadingWait {
          VStack(spacing: 10) {
            ProgressView(TransferProgress.loadingVideo).controlSize(.small)
            FetchProgressLine(transfers: previews.transfers, id: photo.id)
            // A video fetched from a host can be stopped, as in the Remote Files window (Task 109).
            if photo.remote != nil, let store {
              Button("Cancel", action: store.cancelVideoFetch).buttonStyle(FilledButtonStyle(prominent: false))
            }
          }
        }
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
      .onChange(of: previews.playbackSettingsID(for: photo)) { _, _ in
        if previews.enabledKinds.contains("video"), photo.remote == nil || previews.link.isConnected { previews.preparePlayback(photo) }
      }
  }
}

private struct NativeVideoPlayer: NSViewRepresentable {
  let player: AVPlayer
  func makeNSView(context: Context) -> AVPlayerView {
    let view = AVPlayerView()
    view.controlsStyle = .floating
    view.videoGravity = .resizeAspect
    view.showsFullScreenToggleButton = false
    view.player = player
    return view
  }
  func updateNSView(_ view: AVPlayerView, context: Context) {
    if view.player !== player { view.player = player }
  }
  static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) { view.player = nil }
}

struct LoadedImageView: View {
  let photo: PhotoItem
  let maxPixelSize: Int
  var alignment: Alignment = .center
  var onLoad: ((CGSize) -> Void)?
  @State private var image: CGImage?
  @State private var loadedID: String?
  @State private var failed = false
  @State private var failureMessage: String?
  @EnvironmentObject private var previews: ReaderComposition
  @State private var retry = 0
  @State private var previewSession: PreviewSession<ReaderPreviewContent>?
  /// The image before stays on show while the next decodes; the spinner comes only after the wait (Task 119).
  @StateObject private var swap = ContentSwap<String>()
  /// The image being replaced, drawn beneath the next one while it fades in, and dropped when the fade ends.
  @State private var outgoing: (image: CGImage, arrival: Int)?
  /// Counts arrivals, so only the fade of the latest one drops the image beneath it.
  @State private var arrivals = 0
  @State private var arrived = true
  /// Told when the image or its failure is on show, for a picture of a viewer of the other kind held over it.
  @Environment(\.contentSwap) private var contentSwap

  var body: some View {
    let current = loadedID == photo.contentID
    ZStack(alignment: alignment) {
      if let outgoing {
        Image(decorative: outgoing.image, scale: 1).resizable().aspectRatio(contentMode: .fit)
          .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
      }
      if let image, !failed {
        Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
          .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
          .opacity(!current && swap.phase == .waiting ? 0 : arrived ? 1 : 0)
      } else if failed && current {
        WorkspaceMessage(symbol: "photo.badge.exclamationmark", title: "Can’t display this image",
          detail: failureMessage ?? "The file may be damaged or unavailable.") {
          if photo.remote == nil {
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([photo.url]) }.buttonStyle(FilledButtonStyle())
          } else {
            Button("Retry") {
              Task {
                do { try await previews.link.connect(); failed = false; retry += 1 }
                catch { failureMessage = error.localizedDescription }
              }
            }.buttonStyle(FilledButtonStyle())
          }
        }
      }
      if !current, swap.phase == .waiting {
        VStack(spacing: 8) {
          ProgressView().controlSize(.small)
          if let message = previews.transfers.messages[photo.id] { Text(message).font(.caption.monospacedDigit()).foregroundStyle(ReaderPalette.muted) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
          .transition(Motion.appearing)
      }
    }
    .animation(Motion.fade(Motion.content, .arrive), value: swap.phase)
    .task(id: "\(photo.contentID)|\(maxPixelSize / 64)|\(retry)|\(previews.settingsID(for: photo))") {
      if loadedID != photo.contentID { failed = false }
      swap.show(photo.contentID, ready: loadedID == photo.contentID)
      try? await Task.sleep(for: .milliseconds(50))
      guard !Task.isCancelled else { return }
      let old = previewSession; previewSession = nil; old?.invalidate(); await old?.close()
      do {
        let session = try await previews.image(photo, pixels: maxPixelSize)
        guard !Task.isCancelled, !session.isClosed else { await session.close(); return }
        previewSession = session
        let id = session.id
        session.onClose = {
          guard previewSession?.id == id else { return }
          previewSession = nil; image = nil; failed = true
          failureMessage = photo.remote != nil && !previews.link.isConnected ? previews.link.message : "Preview disabled."
        }
        let decoded = session.content.image
        // A new image fades in over the one on show, which stays whole beneath it until the fade ends (Task 119).
        if loadedID != photo.contentID, decoded != nil, let before = image, !failed, swap.phase != .waiting,
           Motion.fade(Motion.content) != nil {
          arrivals += 1
          let arrival = arrivals
          outgoing = (before, arrival)
          arrived = false
          Task { @MainActor in
            try? await Task.sleep(for: .seconds(Motion.content))
            if outgoing?.arrival == arrival { outgoing = nil }
          }
        }
        image = decoded; failureMessage = nil; failed = decoded == nil
        loadedID = photo.contentID
        Motion.withFade(Motion.content, .arrive) {
          arrived = true
          swap.ready(photo.contentID)
        }
        contentSwap.ready()
        if let decoded { onLoad?(CGSize(width: decoded.width, height: decoded.height)) }
      } catch {
        guard !Task.isCancelled else { return }
        image = nil; failed = true; failureMessage = error.localizedDescription
        loadedID = photo.contentID
        swap.ready(photo.contentID)
        contentSwap.ready()
      }
    }
    .onDisappear {
      let session = previewSession; previewSession = nil; session?.invalidate()
      if let session { Task { await session.close() } }
    }
  }
}

extension ReaderComposition {
  /// Rendered and Source for Markdown and HTML; any other file has the notebook and table switch, shown only when one
  /// of those renders.
  static func showsSourceSwitch(_ photo: PhotoItem) -> Bool { photo.format == .markdown || photo.format == .html }

  /// A page's reading progress in the top row. A PDF in its viewer has none; with PDF off it is another file, as before.
  func showsReadingProgress(_ photo: PhotoItem) -> Bool {
    switch photo.viewer {
    case .page: true
    case .pdf: !showsPDF(photo)
    case .image, .video: false
    }
  }

  /// The Comments button in the top row: a page, and a PDF while PDF is off in Settings.
  func showsCommentsButton(_ photo: PhotoItem) -> Bool {
    switch photo.viewer {
    case .page: true
    case .pdf: !showsPDF(photo)
    case .image, .video: false
    }
  }

  /// Back and Forward within a page in More: a page, and a PDF while PDF is off in Settings.
  func showsPageHistory(_ photo: PhotoItem) -> Bool {
    switch photo.viewer {
    case .page: true
    case .pdf: !showsPDF(photo)
    case .image, .video: false
    }
  }
}
