import Foundation
import PreviewSupport
import ReaderCore

/// The kinds and viewers RelayBar's reader has built in, declared as an extension would declare them. Every answer
/// about a file's kind (its viewer, symbol, words, chip, filter group, whether a scan finds it) is read from here
/// through `catalog`; `PhotoFormat` keeps its cases only until every place reads the catalog instead.
public enum BuiltInKinds {
    // MARK: Kinds, in the order a file's extension is claimed: media a scan finds, then documents, then text.

    public static let image = FileKindDefinition(
        id: "image", extensions: PreviewFileTypes.coreImages, viewer: .image, title: "Images",
        typeName: { ext in ext == "png" ? "PNG" : PreviewFileTypes.coreImages.contains(ext) ? "JPEG" : "Image" },
        words: { "\($0) image" }, symbol: "photo", listGlyph: "photo", group: .images, pairing: .media, scanned: true,
        ownsCaptureDetails: "Capture")
    public static let video = FileKindDefinition(
        id: "video", extensions: PreviewFileTypes.video, viewer: .video, title: "Video", typeName: { $0.uppercased() },
        words: { "\($0) video" }, symbol: "play.rectangle", listGlyph: "film", group: .videos, pairing: .media,
        scanned: true, ownsCaptureDetails: "Video")
    public static let markdown = FileKindDefinition(
        id: "markdown", extensions: PreviewFileTypes.markdown, viewer: .page, title: "Markdown",
        typeName: { _ in "Markdown" }, words: { _ in "Markdown document" }, chip: { _ in "MD" }, symbol: "doc.text",
        listGlyph: "doc.text", group: .documents, scanned: true)
    public static let html = FileKindDefinition(
        id: "html", extensions: PreviewFileTypes.html, viewer: .page, title: "HTML", typeName: { _ in "HTML" },
        words: { _ in "HTML document" }, symbol: "globe", listGlyph: "chevron.left.forwardslash.chevron.right",
        group: .documents, scanned: true)
    /// A PDF is its own kind, listed beside the media and never paired with them; with PDF off in Settings it is
    /// another file, as it was before it had a viewer, and stays among the other files.
    public static let pdf = FileKindDefinition(
        id: "pdf", extensions: PreviewFileTypes.pdf, viewer: .pdf, fallback: .file, title: "PDF",
        typeName: { _ in "PDF" }, words: { "\($0) file" }, symbol: "doc.richtext", listGlyph: "doc.richtext", group: .other)
    /// Text, with JSON and delimited tables, which read as text on this Mac.
    public static let text = FileKindDefinition(
        id: "text", extensions: PreviewFileTypes.text.union(PreviewFileTypes.json).union(PreviewFileTypes.table),
        viewer: .page, title: "Text files", typeName: { _ in "Text" }, words: { "\($0) text" }, symbol: "doc.text",
        listGlyph: "doc.text", group: .documents)
    public static let file = FileKindDefinition(
        id: .file, extensions: [], viewer: .page, title: "Other files", typeName: { _ in "File" },
        words: { "\($0) file" }, symbol: "doc", listGlyph: "doc", group: .other)

    // MARK: Viewers

    /// Markdown, HTML, text and any other file, in WebKit.
    public static let page = FileViewerDefinition(
        id: .page, kinds: ["markdown", "html", "text", .file],
        capabilities: { kind in
            var capabilities: ViewerCapabilities = [.find, .comments, .readingProgress, .history, .refreshReloads]
            if kind == "markdown" { capabilities.insert(.outline) }
            if kind == "markdown" || kind == "html" { capabilities.insert(.sourceToggle) }
            return capabilities
        },
        presentation: .column, rail: .document,
        limits: ViewerLimits(maximumBytes: ["markdown": Int64(PreviewLimits.document), "html": Int64(PreviewLimits.document),
                                            "text": Int64(PreviewLimits.document), .file: Int64(PreviewLimits.document)],
                            remoteViewing: .viewer),
        remote: RemoteLoadPolicy(fetch: .renderer, cacheVersion: .content),
        tiles: { _ in TilePolicy(local: .page, remote: .page, chip: true) },
        makeSession: { _ in throw ReaderCoreError("The page viewer is not on the stage yet.") })
    public static let imageViewer = FileViewerDefinition(
        id: .image, kinds: ["image"], capabilities: { _ in [.thumbnails, .originals] }, presentation: .stage, rail: .media,
        limits: ViewerLimits(maximumBytes: ["image": Int64(PreviewLimits.original)], remoteViewing: .none),
        remote: RemoteLoadPolicy(fetch: .wholeOriginal, cacheVersion: .listing),
        tiles: { _ in TilePolicy(local: .thumbnail, remote: .thumbnail) },
        makeSession: { _ in throw ReaderCoreError("The image viewer is not on the stage yet.") })
    public static let videoViewer = FileViewerDefinition(
        id: .video, kinds: ["video"], capabilities: { _ in [.thumbnails, .playback] }, presentation: .stage,
        readiness: .afterWait, rail: .media,
        limits: ViewerLimits(maximumBytes: ["video": Int64.max], remoteViewing: .fixed(Int64(PreviewLimits.video))),
        remote: RemoteLoadPolicy(fetch: .playerFile, cacheVersion: .listing),
        tiles: { _ in TilePolicy(local: .thumbnail, remote: .thumbnail) },
        makeSession: { _ in throw ReaderCoreError("The video viewer is not on the stage yet.") })
    /// A PDF's pages in PDFKit: its outline and its own find. A host's PDF shows the glyph on its tile, since its
    /// first page would need the whole file (Task 118).
    public static let pdfViewer = FileViewerDefinition(
        id: .pdf, kinds: ["pdf"], capabilities: { _ in [.find, .outline, .refreshReloads, .thumbnails] },
        presentation: .column, heldDrawing: .faint, rail: .outline,
        limits: ViewerLimits(maximumBytes: ["pdf": Int64(PreviewLimits.pdf)], remoteViewing: .settings),
        remote: RemoteLoadPolicy(fetch: .wholeOriginal, cacheVersion: .content),
        tiles: { _ in TilePolicy(local: .thumbnail, remote: .glyph, chip: true) },
        makeSession: { _ in throw ReaderCoreError("The PDF viewer is not on the stage yet.") })

    // MARK: Extensions and the catalog

    /// More Image Formats: WebP, HEIC, GIF, TIFF and BMP read as images while its plugin is on.
    public static let moreImages = KindAddition.moreImages

    /// The built-in extensions, one per viewer, each declaring its kinds and Settings > Previews rows, and More Image
    /// Formats, which adds to the image kind.
    public static let extensions: [ReaderExtension] = [
        ReaderExtension(id: "image", settings: [setting("image", "Images", Int64(PreviewLimits.original), 0)], kinds: [image]),
        ReaderExtension(id: "video", settings: [setting("video", "Video", Int64.max, 1)], kinds: [video]),
        ReaderExtension(id: "page", settings: [
            setting("markdown", "Markdown", Int64(PreviewLimits.document), 2),
            setting("html", "HTML", Int64(PreviewLimits.document), 3),
            setting("text", "Text files", Int64(PreviewLimits.document), 4),
            setting("file", "Other files", Int64(PreviewLimits.document), 6)
        ], kinds: [markdown, html, text, file]),
        ReaderExtension(id: "pdf", settings: [setting("pdf", "PDF", Int64(PreviewLimits.pdf), 5)], kinds: [pdf]),
        ReaderExtension(id: "more-images", plugin: ReaderPlugins.moreImages, additions: [moreImages])
    ]
    /// The built-in extensions as the plugins RelayBar mounts, in the same order, then the reader's file actions.
    public static let plugins: [ReaderPlugin] = extensions.map { ReaderPlugin(shared: $0) } + [LibraryActions.plugin]
    public static let viewers: [FileViewerDefinition] = [page, imageViewer, videoViewer, pdfViewer]

    /// Every built-in kind and addition, as the reader's own plugins declare them. The reader asks the catalog of the
    /// plugins it was given (`ReaderComposition.kinds`); this one answers only for the built-in names of `PhotoFormat`.
    public static let catalog = KindCatalog(extensions: extensions)
    /// The image kind's extensions as the catalog gives them, with More Image Formats' addition and without it.
    private static let allImages = catalog.extensions(of: "image", additionIsOn: { _ in true })
    private static let plainImages = catalog.extensions(of: "image", additionIsOn: { _ in false })
    public static func images(extended: Bool) -> Set<String> { extended ? allImages : plainImages }

    /// The viewer that shows a kind; the page for a kind no viewer names.
    public static func viewer(for kind: FileKindID) -> FileViewerDefinition {
        let id = catalog.definition(kind).viewer
        return viewers.first { $0.id == id } ?? page
    }

    private static func setting(_ id: String, _ title: String, _ bytes: Int64, _ order: Int) -> PreviewSetting {
        PreviewSetting(id: id, title: title, maximumBytes: bytes, order: order)
    }
}
