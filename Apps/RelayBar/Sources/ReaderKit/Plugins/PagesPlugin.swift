import AppKit
import Combine
import Composition
import PreviewSupport
import ReaderCore
import WebKit

extension Plugin {
    /// The reader's built-in pages kinds, with their Settings > Previews rows, and in each place a document format in
    /// the shared renderer for each row that is on: Markdown, HTML, text and other files.
    public static let pages = Plugin(builtIn: "page", parts: [BuiltInKinds.pagesExtension], nodes: [
        .at(MacReaderSites.Formats.self) { site in
            BuiltInKinds.pagesExtension.settings.compactMap { row in
                site.format(row.id).map { format in
                    FeatureNode("preview.\(row.id)") { DocumentPreviewFormat(descriptor: format) }
                }
            }
        }
    ])
}

extension BuiltInKinds {
    // The pages kinds, their viewer and their reader part with their Settings > Previews rows.
    public static let markdown = FileKindDefinition(
        id: "markdown", extensions: PreviewFileTypes.markdown, viewer: .page, title: "Markdown",
        typeName: { _ in "Markdown" }, words: { _ in "Markdown document" }, chip: { _ in "MD" }, symbol: "doc.text",
        listGlyph: "doc.text", group: .documents, scanned: true, archivedWithCompanions: true,
        assetNoun: AssetNoun("Markdown", "Markdown"))
    public static let html = FileKindDefinition(
        id: "html", extensions: PreviewFileTypes.html, viewer: .page, title: "HTML", typeName: { _ in "HTML" },
        words: { _ in "HTML document" }, symbol: "globe", listGlyph: "chevron.left.forwardslash.chevron.right",
        group: .documents, scanned: true, archivedWithCompanions: true, assetNoun: AssetNoun("HTML", "HTML"))
    /// Text, with JSON and delimited tables, which read as text on this Mac.
    public static let text = FileKindDefinition(
        id: "text", extensions: PreviewFileTypes.text.union(PreviewFileTypes.json).union(PreviewFileTypes.table),
        viewer: .page, title: "Text files", typeName: { _ in "Text" }, words: { "\($0) text" }, symbol: "doc.text",
        listGlyph: "doc.text", group: .documents)
    public static let file = FileKindDefinition(
        id: .file, extensions: [], viewer: .page, title: "Other files", typeName: { _ in "File" },
        words: { "\($0) file" }, symbol: "doc", listGlyph: "doc", group: .other)

    /// Markdown, HTML, text and any other file, in WebKit.
    public static let page = FileViewerDefinition(
        id: .page, kinds: ["markdown", "html", "text", .file],
        capabilities: { kind in
            var capabilities: ViewerCapabilities = [.find, .pageTools, .readingProgress, .history, .refreshReloads]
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
        makeSession: { PageViewerSession($0) })
    public static let pagesExtension = ReaderExtension(id: "page", settings: [
        setting("markdown", "Markdown", Int64(PreviewLimits.document), 2),
        setting("html", "HTML", Int64(PreviewLimits.document), 3),
        setting("text", "Text files", Int64(PreviewLimits.document), 4),
        setting("file", "Other files", Int64(PreviewLimits.document), 6)
    ], kinds: [markdown, html, text, file], viewers: [page])
}

/// The page viewer's session: WebKit draws the page outside the window's own picture, so the page as it is on show is
/// pictured into it.
@MainActor final class PageViewerSession: WindowViewerSession {
    let viewer: ViewerID = .page
    private weak var renderer: DocumentRenderer?
    init(_ context: ViewerContext) { renderer = context.service(DocumentRenderer.self) }
    var changes: AnyPublisher<Void, Never> { Empty().eraseToAnyPublisher() }
    func heldPicture(in root: NSView) async -> (image: NSImage, frame: NSRect)? {
        guard let page = renderer?.webView, page.window === root.window else { return nil }
        let frame = page.convert(page.bounds, to: root)
        let snapshot: NSImage? = await withCheckedContinuation { done in
            page.takeSnapshot(with: nil) { image, _ in done.resume(returning: image) }
        }
        return snapshot.map { ($0, frame) }
    }
}
