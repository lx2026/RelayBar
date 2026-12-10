import Combine
import Composition
import DocumentReview
import HouseStyle
import ReaderCore
import SwiftUI

extension Plugin {
  /// The reader's built-in PDF kind (Task 118), read whole into the document cache so a saved one opens offline, its
  /// format in each place and its view. Without this plugin a PDF is another file.
  package static let pdf = Plugin(
    builtIn: "pdf", parts: [PDFPlugin.reader, BuiltInFormats(kinds: [PDFDeclarations.kind.id]), PDFViewerView.contribution])
}

enum PDFPlugin {
  /// A PDF over 64 MiB opens while connected but is not saved, so one file cannot push nearly every other saved
  /// document out of the 256 MiB cache.
  static let viewer = PDFDeclarations.viewer(
    capabilities: [.find, .outline], tiles: TilePolicy(local: .glyph, remote: .glyph), keepsOfflineAtMost: 64 << 20,
    makeSession: { _ in PDFViewerSession() })

  static let reader = ReaderExtension(id: "pdf", kinds: [PDFDeclarations.kind], viewers: [viewer])
}

/// The PDF viewer's session: the shared reader of the PDF on show, its outline and the page being read.
@MainActor package final class PDFViewerSession: ReaderViewerSession, OutlineModel {
  package let viewer: ViewerID = .pdf
  package let pdf = ReaderPDF()
  package private(set) var document: ReadDocument?
  package var changes: AnyPublisher<Void, Never> { pdf.objectWillChange.map { _ in }.eraseToAnyPublisher() }
  package func show(_ doc: ReadDocument) { document = doc }
  package func prepare(find: ReaderFind) async { if let document { await pdf.load(document, find: find) } }
  /// "On this page" while the PDF has an outline.
  package var outline: (any OutlineModel)? { pdf.outline.isEmpty ? nil : self }
  package var entries: [OutlineEntry] { pdf.outline.map { OutlineEntry(title: $0.title, level: $0.level) } }
  package var active: Int? { pdf.activeEntry }
  package var label: String? { pdf.pageLabel }
  package func go(_ index: Int) { pdf.go(index) }
  package func close() { pdf.close() }
}

/// The PDF viewer's view: the shared reader's pages, with "On this page" beside them on a wide iPad.
struct PDFViewerView: View {
  nonisolated static let contribution = ViewerViewContribution(id: .pdf) { session, chrome in
    AnyView(PDFViewerView(session: session as! PDFViewerSession, chrome: chrome))
  }
  let session: PDFViewerSession
  let chrome: ViewerChrome
  @Environment(\.readerViewerHost) private var host
  var body: some View {
    if let host, let doc = session.document {
      GeometryReader { geo in
        HStack(alignment: .top, spacing: 0) {
          PDFPane(model: session.pdf, form: host.form, follow: host.follow, shown: chrome.ready)
          if chrome.pad, !chrome.focused, geo.size.width >= 1000, host.hasOutline, !host.galleryOutline {
            Divider()
            host.outline().frame(width: 288)
          }
        }.overlay(alignment: .topTrailing) {
          if chrome.pad && host.galleryOutline {
            host.outline().frame(width: 310, height: 620).background(
              HouseColor.card, in: RoundedRectangle(cornerRadius: 14)
            ).shadow(radius: 6).padding(12)
          }
        }
      }.task(id: doc.id) { await session.pdf.load(doc, find: host.find) }
    }
  }
}
