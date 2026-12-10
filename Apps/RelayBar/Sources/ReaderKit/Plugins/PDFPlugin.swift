import Composition
import PreviewSupport
import ReaderCore

extension Plugin {
    /// The reader's built-in PDF kind, with its Settings > Previews row, and while that row is on its preview format in
    /// each place and the search of a PDF's text on this Mac, as before it had a viewer.
    public static let pdf = Plugin(builtIn: "pdf", parts: [BuiltInKinds.pdfExtension], nodes: [
        .at(MacReaderSites.Formats.self) { site in
            if let format = site.format("pdf") {
                FeatureNode("preview.pdf") { PDFPreviewFormat(descriptor: format) }
            }
        },
        .at(MacReaderSites.Documents.self) { site in
            if site.place == .localRoot, site.isOn("pdf") {
                FeatureNode("search.pdf") { PDFTextFeature() }
            }
        }
    ])
}

extension BuiltInKinds {
    // The PDF kind, its viewer and its reader part with its Settings > Previews row.
    /// A PDF is its own kind, listed beside the media and never paired with them; with PDF off in Settings it is
    /// another file, as it was before it had a viewer, and stays among the other files.
    public static let pdf = FileKindDefinition(
        id: "pdf", extensions: PreviewFileTypes.pdf, viewer: .pdf, fallback: .file, title: "PDF",
        typeName: { _ in "PDF" }, words: { "\($0) file" }, symbol: "doc.richtext", listGlyph: "doc.richtext", group: .other,
        archivedWithCompanions: false)
    /// A PDF's pages in PDFKit: its outline and its own find. A host's PDF shows the glyph on its tile, since its
    /// first page would need the whole file (Task 118).
    public static let pdfViewer = FileViewerDefinition(
        id: .pdf, kinds: ["pdf"], capabilities: { _ in [.find, .outline, .refreshReloads, .thumbnails] },
        presentation: .column, heldDrawing: .faint, rail: .outline,
        limits: ViewerLimits(maximumBytes: ["pdf": Int64(PreviewLimits.pdf)], remoteViewing: .settings),
        remote: RemoteLoadPolicy(fetch: .wholeOriginal, cacheVersion: .content),
        tiles: { _ in TilePolicy(local: .thumbnail, remote: .glyph, chip: true) },
        makeSession: { _ in throw ReaderCoreError("The PDF viewer is not on the stage yet.") })

    public static let pdfExtension = ReaderExtension(
        id: "pdf", settings: [setting("pdf", "PDF", Int64(PreviewLimits.pdf), 5)], kinds: [pdf])
}
