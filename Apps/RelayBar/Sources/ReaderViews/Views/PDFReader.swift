import AppKit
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
  let photo: PhotoItem
  let showsRail: Bool
  @StateObject private var model = PDFReaderModel()
  @EnvironmentObject private var previews: ReaderComposition
  /// Told when the first page is drawn or the PDF has failed, so the viewer before can give way (Task 119).
  @Environment(\.contentSwap) private var contentSwap
  @State private var retry = 0

  var body: some View {
    let find = store.documentRenderer.find
    VStack(spacing: 0) {
      DocumentFindBar(find: find)
      GeometryReader { geometry in
        let rail = showsRail && !model.outline.isEmpty && model.shown == photo.fileStamp
          && geometry.size.width >= DocumentReader.outlineRoom
        HStack(alignment: .top, spacing: 0) {
          ZStack {
            PDFPages(model: model, store: store)
              .opacity(model.shown != nil && model.failure == nil ? 1 : 0)
              .accessibilityHidden(model.shown == nil || model.failure != nil)
            if let failure = model.failure, model.loaded == photo.fileStamp {
              WorkspaceMessage(symbol: "doc.richtext", title: PDFReaderModel.failureTitle, detail: failure) {
                HStack(spacing: 10) {
                  if photo.remote != nil {
                    Button("Retry") { retry += 1 }.buttonStyle(FilledButtonStyle())
                  }
                  if store.exceedsViewingLimit(photo) {
                    Button("Export Exact Copy…", action: store.exportSelected).buttonStyle(FilledButtonStyle(prominent: false))
                      .disabled(!store.canExport)
                  }
                  Button("Open in Default App", action: store.openSelectedInDefaultApp)
                    .buttonStyle(FilledButtonStyle(prominent: photo.remote == nil))
                    .disabled(!store.canOpenSelectedInDefaultApp)
                }
              }
              .background(ReaderPalette.paper)
              .transition(Motion.appearing)
            } else if model.loaded != photo.fileStamp, model.shown == nil {
              AfterLoadingWait {
                VStack(spacing: 8) {
                  ProgressView().controlSize(.small).accessibilityLabel("Loading document")
                  FetchProgressLine(transfers: previews.transfers, id: photo.id)
                }
              }
            }
          }
          if rail {
            OutlineRail(rows: model.outline.map { OutlineRow(title: $0.title, nested: $0.level > 1) },
                        active: model.activeEntry, choose: model.go,
                        location: "\(store.rootName) / \(store.documentPath(photo))",
                        changed: ChangeTracking.modificationDate(of: photo).map(ReaderFormat.relative.string(from:)))
              .frame(width: ReaderMetrics.outlineWidth)
              .padding(.leading, 16).padding(.trailing, 36).padding(.top, 16)
              .transition(.opacity)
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
    .onDisappear { model.close(find: find) }
  }
}

/// What the PDF viewer has on show: the PDF read, its outline and find, the page being read, or why it failed.
@MainActor final class PDFReaderModel: ObservableObject {
  static let failureTitle = "Can’t display this PDF"
  /// The file whose PDF is on show (by `fileStamp`), and the one last loaded or failed.
  @Published private(set) var shown: String?
  @Published private(set) var loaded: String?
  @Published private(set) var failure: String?
  @Published private(set) var outline: [PDFOutlineEntry] = []
  @Published private(set) var page = 0
  /// The file on show by its id, which a change to the file leaves the same.
  private var shownFile: String?
  let view = ReaderPDFView()
  private var session: PreviewSession<ReaderPreviewContent>?
  private var finder: PDFFind?
  private var pageObserver: NSObjectProtocol?

  init() {
    pageObserver = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: view, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.notePage() }
    }
  }

  deinit { if let pageObserver { NotificationCenter.default.removeObserver(pageObserver) } }

  /// The outline row of the page being read: the last that starts on it or before it.
  var activeEntry: Int? { outline.lastIndex { $0.page <= page } }

  func load(_ photo: PhotoItem, previews: ReaderComposition, find: DocumentFind) async {
    let id = photo.fileStamp
    if loaded != id { failure = nil }
    do {
      let session = try await previews.pdf(photo)
      guard !Task.isCancelled, !session.isClosed, let reading = session.content.pdf else { await session.close(); return }
      let old = self.session
      self.session = session
      // The same file read again after it changed keeps its page, zoom and match where they still exist.
      let again = shownFile == photo.id
      let place = again ? PDFPlace(view) : nil
      let match = again ? self.finder?.reading.position : nil
      let finder = PDFFind(reading: reading)
      finder.show = { [weak self] current, matches, reveal in self?.mark(current, matches, reveal: reveal) }
      finder.resume = match.flatMap { $0 > 0 ? $0 : nil }
      self.finder = finder
      view.document = reading.document
      view.layoutDocumentView()
      place?.restore(in: view)
      outline = reading.outline
      notePage()
      if place == nil { page = 0 }
      shown = id; loaded = id; failure = nil; shownFile = photo.id
      find.show(viewer: finder)
      old?.invalidate()
      if let old { await old.close() }
    } catch {
      guard !Task.isCancelled else { return }
      failure = error.localizedDescription
      loaded = id
      if shown != id { shown = nil; shownFile = nil }
      find.show(viewer: nil)
    }
  }

  func close(find: DocumentFind) {
    find.show(viewer: nil)
    let session = session
    self.session = nil
    session?.invalidate()
    if let session { Task { await session.close() } }
  }

  func go(_ index: Int) {
    guard outline.indices.contains(index), let document = view.document, let page = document.page(at: outline[index].page) else { return }
    let entry = outline[index]
    if let point = entry.point { view.go(to: PDFDestination(page: page, at: point)) } else { view.go(to: page) }
  }

  private func mark(_ current: PDFSelection?, _ matches: [PDFSelection], reveal: Bool) {
    for match in matches { match.color = NSColor.findHighlightColor.withAlphaComponent(0.45) }
    let place = reveal ? nil : PDFPlace(view)
    view.highlightedSelections = matches.isEmpty ? nil : matches
    view.setCurrentSelection(current, animate: false)
    if let current, reveal { view.go(to: current) }
    place?.restore(in: view)
  }

  private func notePage() {
    guard let document = view.document, let current = view.currentPage else { return }
    page = document.index(for: current)
  }
}

/// PDFKit's view as the reader shows it: one continuous column of pages that scales to fit, on the reader's paper. A
/// link is followed only as a link in a host's page is (`PDFLinkPolicy`).
final class ReaderPDFView: PDFView {
  let links = PDFLinkPolicy()
  var refuse: (String) -> Void {
    get { links.refuse }
    set { links.refuse = newValue }
  }

  override init(frame: NSRect) {
    super.init(frame: frame)
    displayMode = .singlePageContinuous
    displayDirection = .vertical
    displaysPageBreaks = true
    autoScales = true
    acceptsDraggedFiles = false
    delegate = links
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

/// What a clicked link in a PDF does: a web or email link goes to the system, as a clicked link in a host's page does,
/// and any other is refused with the reader's notice. PDFKit asks before following any link that leaves the document.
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
  func makeNSView(context: Context) -> ReaderPDFView {
    let view = model.view
    view.refuse = { [weak store] message in store?.refuseLink(message) }
    return view
  }
  func updateNSView(_ view: ReaderPDFView, context: Context) {
    // Read while drawing the body, so a change of appearance or of Paper Appearance draws the paper again.
    _ = ReaderPalette.paper
    view.backgroundColor = HousePalette.paper.nsColor
    view.needsDisplay = true
  }
}
