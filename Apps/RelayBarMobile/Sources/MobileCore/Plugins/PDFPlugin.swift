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
    makeSession: { _ in throw ReaderCoreError("The PDF viewer is not on the stage yet.") })

  package static let pdfExtension = ReaderExtension(id: "pdf", kinds: [pdf])
}
