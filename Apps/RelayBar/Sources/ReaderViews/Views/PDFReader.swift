import AppKit
import Combine
import DocumentReview
import HouseStyle
import MarkdownRendering
import PDFKit
import PreviewSupport
import ReaderKit
import SwiftUI

/// A PDF filling the column (Task 118): its pages in one continuous column on the reader's paper, the find bar above
/// them, and its outline in "On this page" beside them when it has one and there is room. Nothing else of PDFKit's
/// own is shown: no toolbar and no thumbnails.
struct PDFReader: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  @EnvironmentObject private var transfers: Transfers
  let photo: PhotoItem
  let showsRail: Bool
  @StateObject private var model = PDFReaderModel()
  @EnvironmentObject private var previews: ReaderComposition
  /// Told when the first page is drawn or the PDF has failed, so the viewer before can give way (Task 119).
  @Environment(\.contentSwap) private var contentSwap
  @State private var retry = 0

  /// What stands beside the pages: the outline with the details under it when the PDF on show has one and there is
  /// room, else the details alone, as the PDF had before it had a viewer.
  /// Retry is offered for a PDF that failed, on this Mac or a host, as the page viewer offers it for any document,
  /// except one that is locked: reading it again cannot help, so Open in Default App leads there.
  static let offersRetry = true

  static func rail(showsRail: Bool, outline: Bool, shown: Bool, width: CGFloat) -> PDFRail {
    guard showsRail else { return .none }
    return outline && shown && width >= DocumentReader.outlineRoom ? .outline : .details
  }

  var body: some View {
    let find = store.documentRenderer.find
    VStack(spacing: 0) {
      DocumentFindBar(find: find)
      GeometryReader { geometry in
        // The file on show, or the one before while it is held as a picture (Task 119).
        let live = model.shownFile == photo.id && model.failure == nil
        let holding = model.swap.isHolding && model.outgoing != nil
        // The outline with the details under it when it has one and there is room, else the details alone, as the PDF
        // had before it had a viewer.
        let rail = Self.rail(showsRail: showsRail, outline: !model.outline.isEmpty, shown: live || holding,
                             width: geometry.size.width)
        HStack(alignment: .top, spacing: 0) {
          ZStack {
            PDFPages(model: model, store: store, onShow: live)
              .accessibilityValue(model.capsule.value ?? "")
              .overlay { PageCapsuleView(model.capsule) }
              .opacity(live ? 1 : 0)
              .allowsHitTesting(live)
              .accessibilityHidden(!live)
            if let outgoing = model.outgoing {
              // The PDF before, as a picture that takes no clicks or keys, until this one is ready or the wait ends.
              Image(nsImage: outgoing)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(ReaderPalette.paper)
                .opacity(holding ? 1 : 0)
                .allowsHitTesting(false).accessibilityHidden(true)
            }
            if let failure = model.failure, model.loaded == photo.fileStamp {
              let retries = Self.offersRetry && !model.failureIsLocked
              WorkspaceMessage(symbol: "doc.richtext", title: PDFReaderModel.failureTitle, detail: failure) {
                HStack(spacing: 10) {
                  if retries {
                    Button("Retry") { retry += 1 }.buttonStyle(FilledButtonStyle())
                  }
                  if store.exceedsViewingLimit(photo) {
                    Button("Export Exact Copy…", action: transfers.exportSelected).buttonStyle(FilledButtonStyle(prominent: false))
                      .disabled(!transfers.canExport)
                  }
                  Button("Open in Default App", action: store.openSelectedInDefaultApp)
                    .buttonStyle(FilledButtonStyle(prominent: !retries))
                    .disabled(!store.canOpenSelectedInDefaultApp)
                }
              }
              .background(ReaderPalette.paper)
              .transition(Motion.appearing)
            } else if model.swap.phase == .waiting, model.loaded != photo.fileStamp {
              // As the page viewer: the spinner after the wait, with how far a host's file has come.
              VStack(spacing: 8) {
                ProgressView().accessibilityLabel("Loading document")
                FetchProgressLine(transfers: previews.transfers, id: photo.id)
              }
              .transition(Motion.appearing)
            }
          }
          .animation(Motion.fade(Motion.content, .arrive), value: model.swap.phase)
          switch rail {
          case .outline:
            OutlineRail(rows: model.outline.map { OutlineRow(title: $0.title, nested: $0.level > 1) },
                        active: model.activeEntry, choose: model.go,
                        location: "\(store.rootName) / \(store.documentPath(photo))",
                        changed: ChangeTracking.modificationDate(of: photo).map(ReaderFormat.relative.string(from:)),
                        details: AnyView(DetailsRail(photo: photo, store: store, embedded: true)))
              .allowsHitTesting(live)
              .frame(width: ReaderMetrics.outlineWidth)
              .padding(.leading, 16).padding(.trailing, 36).padding(.top, 16)
              .transition(.opacity)
          case .details:
            DetailsRail(photo: photo, store: store)
              .frame(width: ReaderMetrics.railWidth)
              .padding(.leading, 24).padding(.trailing, ReaderMetrics.readerLeading)
              .transition(.opacity)
          case .none:
            EmptyView()
          }
        }
        .animation(Motion.movement(Motion.space), value: rail)
      }
    }
    .animation(Motion.movement(Motion.space), value: find.isOpen)
    .animation(Motion.fade(Motion.content, .arrive), value: model.failure != nil)
    .clipped()
    // Read again only when the file itself changes: a change elsewhere in the folder, or Refresh, leaves it as it is.
    .task(id: "\(photo.fileStamp)|\(previews.settingsID(for: photo))|\(retry)") {
      await model.load(photo, previews: previews, find: find)
      if !Task.isCancelled { contentSwap.ready() }
    }
    // Refresh, or any new reading of the folder, tries a PDF that failed again; one on show is left as it is.
    .onChange(of: store.documentRevision) { _, _ in
      if model.failure != nil, model.loaded == photo.fileStamp { retry += 1 }
    }
    .onDisappear { model.close(find: find) }
  }
}

/// What stands beside a PDF's pages: its outline with its details under it, its details alone, or nothing.
enum PDFRail { case none, details, outline }

/// What the PDF viewer has on show: the PDF read, its outline and find, the page being read, or why it failed.
@MainActor final class PDFReaderModel: ObservableObject {
  static let failureTitle = "Can’t display this PDF"
  /// The longest a PDF read waits for its first page to be drawn before it says it is ready.
  nonisolated static let drawWait = Duration.milliseconds(Int(Motion.spinnerDelay * 1000))
  /// The file whose PDF is on show (by `fileStamp`), and the one last loaded or failed.
  @Published private(set) var shown: String?
  @Published private(set) var loaded: String?
  @Published private(set) var failure: String?
  /// True when the failure on show is a password: Retry is not offered for it.
  @Published private(set) var failureIsLocked = false
  @Published private(set) var outline: [PDFOutlineEntry] = []
  @Published private(set) var page = 0
  /// The file on show by its id, which a change to the file leaves the same.
  @Published private(set) var shownFile: String?
  /// A picture of the PDF before, held while the next is read, as the page viewer holds a page (Task 119).
  @Published private(set) var outgoing: NSImage?
  /// The PDF wanted and the one on show; the picture stays while `holding`, the spinner shows once `waiting`.
  let swap: ContentSwap<String>
  /// The longest this model waits for the page on show to be drawn; tests lengthen it.
  private let drawWait: Duration
  let view = ReaderPDFView()
  /// "Page 3 of 12" over the pages while the page on show changes.
  let capsule: PageCapsule
  private var session: PreviewSession<ReaderPreviewContent>?
  private var finder: PDFFind?
  private var pageObserver: NSObjectProtocol?
  private var swapChanges: AnyCancellable?
  private var valueChanges: AnyCancellable?
  private var pictures = 0

  init(capsule: PageCapsule? = nil, drawWait: Duration = PDFReaderModel.drawWait,
       swapDelay: TimeInterval = Motion.spinnerDelay) {
    self.drawWait = drawWait
    swap = ContentSwap<String>(delay: swapDelay)
    self.capsule = capsule ?? PageCapsule()
    view.capsule = self.capsule
    view.model = self
    pageObserver = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: view, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.notePage() }
    }
    swapChanges = swap.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    // The page on show in words is the pages' value for VoiceOver.
    valueChanges = self.capsule.$value.removeDuplicates().sink { [weak self] _ in self?.objectWillChange.send() }
  }

  deinit { if let pageObserver { NotificationCenter.default.removeObserver(pageObserver) } }

  /// The PDF on show, read.
  var reading: PDFReading? { finder?.reading }

  /// The outline row of the page being read: the last that starts on it or before it.
  var activeEntry: Int? { outline.lastIndex { $0.page <= page } }

  func load(_ photo: PhotoItem, previews: ReaderComposition, find: DocumentFind) async {
    let id = photo.fileStamp
    let again = shownFile == photo.id
    if !again { leave(for: id, find: find) }
    if loaded != id { failure = nil }
    // However the load ends, done, failed or cut short, the PDF read before is let go once it is out of the view.
    defer { letGoOfHidden() }
    do {
      let session = try await previews.pdf(photo)
      guard !Task.isCancelled, !session.isClosed, let reading = session.content.pdf else { await session.close(); return }
      let old = self.session
      self.session = session
      // The same file read again after it changed keeps its page, zoom and match where they still exist.
      let place = again ? PDFPlace(view, fit: view.fit) : nil
      let match = again ? self.finder?.reading.position : nil
      self.finder?.cancel()
      let finder = PDFFind(reading: reading)
      finder.show = { [weak self] current, matches, reveal in self?.mark(current, matches, reveal: reveal) }
      finder.resume = match.flatMap { $0 > 0 ? $0 : nil }
      self.finder = finder
      view.document = reading.document
      // The PDF before is out of the view now, whether the load goes on to show this one or is cut short.
      if let old { Self.release(old) }
      view.layoutDocumentView()
      // PDFKit's layout goes back to the top of the page itself; a PDF just opened shows the paper above it.
      if let place { place.restore(in: view) } else { view.showTop() }
      outline = reading.outline
      if place == nil { page = 0 }
      // Shown once as a PDF of more than one page opens; the same file read again keeps it as it was.
      capsule.open(page: place?.page ?? 0, count: reading.pageCount, quietly: again)
      notePage()
      shown = id; loaded = id; failure = nil; shownFile = photo.id
      find.show(viewer: finder)
      // Ready once PDFKit has drawn the page on show, or after the spinner's wait at most, so the PDF before, or the
      // viewer before, never gives way to blank paper (Task 119).
      if let first = view.currentPage ?? reading.document.page(at: 0) {
        _ = await reading.waitUntilDrawn(first, timeout: drawWait) { [view] in view.window != nil }
      }
      guard !Task.isCancelled else { return }
      swap.show(id, ready: true)
      dropOutgoing()
    } catch {
      guard !Task.isCancelled else { return }
      failure = error.localizedDescription
      failureIsLocked = (error as? PDFReadingFailure) == .locked
      loaded = id
      if shown != id { shown = nil; shownFile = nil }
      find.show(viewer: nil)
      capsule.close()
      swap.abandon()
      outgoing = nil
    }
  }

  /// Another file replaces the one on show: its pages become a picture that takes no clicks or keys, find lets go of
  /// it, and the wait for the spinner starts, as in the page viewer.
  private func leave(for id: String, find: DocumentFind) {
    pictures += 1
    // The picture is of what the person last saw: the pages when they were on show, else the picture still held over
    // them, as when this PDF was left while the one before was held over it.
    if !covered { outgoing = shownFile != nil && failure == nil ? view.picture() : nil }
    if view.document != nil { view.document = nil }
    finder?.cancel()
    finder = nil
    shown = nil; shownFile = nil
    capsule.close()
    find.detach()
    swap.show(id)
  }

  /// Closes the PDF read before unless its pages are the ones in the view: the session is kept only while its document
  /// is on show, or held behind a message for the same file read again.
  private func letGoOfHidden() {
    guard let session, session.content.pdf?.document !== view.document else { return }
    self.session = nil
    Self.release(session)
  }

  private static func release(_ session: PreviewSession<ReaderPreviewContent>) {
    session.invalidate()
    Task { await session.close() }
  }

  /// True while the picture of the PDF before is held over the pages, so they are not what the person sees.
  var covered: Bool { swap.isHolding && outgoing != nil }

  /// The picture stays while the new PDF fades in over it, then goes.
  private func dropOutgoing() {
    guard outgoing != nil else { return }
    pictures += 1
    let id = pictures
    Task { @MainActor [weak self] in
      try? await Task.sleep(for: .seconds(Motion.content))
      if let self, self.pictures == id { self.outgoing = nil }
    }
  }

  func close(find: DocumentFind) {
    finder?.cancel()
    capsule.close()
    find.show(viewer: nil)
    if let session { Self.release(session) }
    self.session = nil
  }

  func go(_ index: Int) {
    guard outline.indices.contains(index), let document = view.document, let page = document.page(at: outline[index].page) else { return }
    let entry = outline[index]
    if let point = entry.point { view.go(to: PDFDestination(page: page, at: point)) } else { view.go(to: page) }
  }

  private func mark(_ current: PDFSelection?, _ matches: [PDFSelection], reveal: Bool) {
    for match in matches { match.color = NSColor.findHighlightColor.withAlphaComponent(0.45) }
    let place = reveal ? nil : PDFPlace(view, fit: view.fit)
    view.highlightedSelections = matches.isEmpty ? nil : matches
    view.setCurrentSelection(current, animate: false)
    if let current, reveal { view.go(to: current) }
    place?.restore(in: view)
  }

  private func notePage() {
    guard let document = view.document, let current = view.currentPage else { return }
    page = document.index(for: current)
    capsule.turn(to: page)
  }
}

/// PDFKit's view as the reader shows it: one continuous column of pages on the reader's paper, each PDF opened fitted
/// to the column's width with the top of its first page on show, and fitted again as the column changes until the
/// person zooms it (`PDFFit`). A link is followed only as a link in a host's page is (`PDFLinkPolicy`).
final class ReaderPDFView: PDFView {
  let links = PDFLinkPolicy()
  let fit = PDFFit(margins: .reader)
  /// The page-number capsule over these pages, so a picture of them can show it where it stands.
  weak var capsule: PageCapsule?
  /// The model that shows these pages.
  weak var model: PDFReaderModel?
  /// Set by a new document until the view has a width to fit it to and its first page's top is on show.
  private var opening = false
  private var fittedWidth: CGFloat = 0
  /// How many times the pages were fitted to the column, for tests.
  private(set) var fits = 0

  override var document: PDFDocument? {
    didSet {
      guard document !== oldValue else { return }
      opening = document != nil
      fittedWidth = 0
      layoutDocumentView()
      fitToWidth(newDocument: true)
    }
  }

  /// The width the pages may fill: the scroll view's, less a scroller that takes room. With scrollers always shown,
  /// PDFKit's scroll view still hides its vertical scroller while the pages fit; fitting to the width it then leaves
  /// can make the pages taller than the view, which brings the scroller back and narrows the width again, flipping
  /// at every layout. So with scrollers always shown the width is always taken less a scroller.
  var columnWidth: CGFloat {
    guard let scroll = documentView?.enclosingScrollView else { return bounds.width }
    guard scroll.scrollerStyle == .legacy else { return scroll.contentSize.width }
    return NSScrollView.contentSize(forFrameSize: scroll.frame.size, horizontalScrollerClass: nil,
                                    verticalScrollerClass: NSScroller.self, borderType: scroll.borderType,
                                    controlSize: scroll.verticalScroller?.controlSize ?? .regular,
                                    scrollerStyle: .legacy).width
  }

  override func layout() {
    super.layout()
    fitToWidth(newDocument: false)
  }

  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    needsLayout = true
  }

  private func fitToWidth(newDocument: Bool) {
    guard document != nil else { return }
    let width = columnWidth
    guard newDocument || opening || abs(width - fittedWidth) > 0.5 else { return }
    // A change of scale zooms around the middle of the view; a column at its top stays at its top.
    let atTop = isAtTop
    let fitted = newDocument || opening ? fit.reset(self, width: width) : fit.refit(self, width: width)
    guard fitted else { return }
    fits += 1
    fittedWidth = width
    layoutDocumentView()
    if opening || atTop {
      opening = false
      showTop()
    }
  }

  /// True when the paper above the first page is on show.
  private var isAtTop: Bool {
    guard let documentView, let clip = documentView.enclosingScrollView?.contentView else { return false }
    return documentView.isFlipped ? clip.bounds.minY <= 0.5 : clip.bounds.maxY >= documentView.frame.height - 0.5
  }

  /// Scrolls to the top of the column, with the paper above the first page on show.
  func showTop() {
    guard let documentView, let clip = documentView.enclosingScrollView?.contentView else { return }
    let top = documentView.isFlipped ? 0 : max(documentView.frame.height - clip.bounds.height, 0)
    clip.scroll(to: NSPoint(x: clip.bounds.minX, y: top))
    documentView.enclosingScrollView?.reflectScrolledClipView(clip)
  }
  /// False while the pages are hidden behind a message, so nothing pictures them as on screen.
  var onShow = true
  /// True when the pages are what the person sees: on show and not under the picture of the PDF before.
  var seen: Bool { onShow && model?.covered != true }
  var refuse: (String) -> Void {
    get { links.refuse }
    set { links.refuse = newValue }
  }

  override init(frame: NSRect) {
    super.init(frame: frame)
    displayMode = .singlePageContinuous
    displayDirection = .vertical
    displaysPageBreaks = true
    acceptsDraggedFiles = false
    delegate = links
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  /// The pages on show as a picture, on the view's paper: PDFKit draws its pages into tiled layers, which a view's
  /// cached display leaves out, so the visible part is drawn as PDFKit prints it. Nil with no document or no size.
  func picture() -> NSImage? {
    guard document != nil, let documentView, bounds.width > 1, bounds.height > 1,
          let pages = NSImage(data: documentView.dataWithPDF(inside: documentView.visibleRect)) else { return nil }
    let paper = backgroundColor
    let size = bounds.size
    return NSImage(size: size, flipped: false) { rect in
      paper.setFill()
      rect.fill()
      pages.draw(in: NSRect(origin: .zero, size: size))
      return true
    }
  }
}

/// What a clicked link in a PDF does: a web or email link goes to the system, as a clicked link in a host's page does,
/// at once, without asking, and any other is refused with the reader's notice. PDFKit hands this delegate every link
/// that leaves the document in place of opening it.
final class PDFLinkPolicy: NSObject, PDFViewDelegate {
  var refuse: (String) -> Void = { _ in }
  func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
    if ReaderLinkNotice.externalSchemes.contains(url.scheme?.lowercased() ?? "") { NSWorkspace.shared.open(url) }
    else { refuse(ReaderLinkNotice.refused(url)) }
  }
}

/// The model's one PDF view, in the column, with the paper around the pages in the reader's palette.
private struct PDFPages: NSViewRepresentable {
  @ObservedObject var model: PDFReaderModel
  let store: LibraryStore
  let onShow: Bool
  func makeNSView(context: Context) -> ReaderPDFView {
    let view = model.view
    view.refuse = { [weak store] message in store?.refuseLink(message) }
    return view
  }
  func updateNSView(_ view: ReaderPDFView, context: Context) {
    view.onShow = onShow
    // Read while drawing the body, so a change of appearance or of Paper Appearance draws the paper again.
    _ = ReaderPalette.paper
    view.backgroundColor = HousePalette.paper.nsColor
    view.needsDisplay = true
  }
}
