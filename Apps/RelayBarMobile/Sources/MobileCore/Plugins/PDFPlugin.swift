import Combine
import Composition
import PreviewSupport
import ReaderCore

extension Plugin {
  /// The reader's built-in PDF kind, read whole into the document cache so a saved one opens offline (Task 118), and
  /// its format in each place.
  package static let pdf = Plugin(builtIn: "pdf", parts: [BuiltInKinds.pdfExtension, BuiltInFormats([.pdf])])
}

extension BuiltInKinds {
  // The PDF kind, its viewer and its reader part.
  /// A PDF, read whole into the document cache so a saved one opens offline (Task 118).
  static let pdf = FileKindDefinition(
    id: "pdf", extensions: PreviewFileTypes.pdf, viewer: .pdf, fallback: .file, title: "PDF", typeName: { _ in "PDF" },
    words: { "\($0) file" }, symbol: "doc.richtext", listGlyph: "doc.richtext", group: .other)

  /// A PDF over 64 MiB opens while connected but is not saved, so one file cannot push nearly every other saved
  /// document out of the 256 MiB cache.
  static let pdfViewer = FileViewerDefinition(
    id: .pdf, kinds: ["pdf"], capabilities: { _ in [.find, .outline] }, presentation: .column, heldDrawing: .faint,
    rail: .outline, limits: ViewerLimits(maximumBytes: ["pdf": Int64(PreviewLimits.pdf)]),
    remote: RemoteLoadPolicy(fetch: .wholeOriginal, cacheVersion: .content, keepsOfflineAtMost: 64 << 20),
    tiles: { _ in TilePolicy(local: .glyph, remote: .glyph) },
    makeSession: { _ in PDFViewerSession() })

  package static let pdfExtension = ReaderExtension(id: "pdf", kinds: [pdf], viewers: [pdfViewer])
}

/// The PDF viewer's session: the shared reader of the PDF on show, its outline and the page being read.
@MainActor package final class PDFViewerSession: ReaderViewerSession, OutlineModel {
  package let viewer: ViewerID = .pdf
  package let pdf = ReaderPDF()
  package private(set) var document: ReadDocument?
  package var changes: AnyPublisher<Void, Never> { pdf.objectWillChange.map { _ in }.eraseToAnyPublisher() }
  package func show(_ doc: ReadDocument) { document = doc }
  /// "On this page" while the PDF has an outline.
  package var outline: (any OutlineModel)? { pdf.outline.isEmpty ? nil : self }
  package var entries: [OutlineEntry] { pdf.outline.map { OutlineEntry(title: $0.title, level: $0.level) } }
  package var active: Int? { pdf.activeEntry }
  package var label: String? { pdf.pageLabel }
  package func go(_ index: Int) { pdf.go(index) }
  package func close() { pdf.close() }
}
