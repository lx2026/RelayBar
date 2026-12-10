import CoreGraphics
import Foundation

extension ViewerID {
    /// A PDF's pages in PDFKit: its outline and its own find.
    public static let pdf: ViewerID = "pdf"
}

/// The PDF kind and its viewer as both apps declare them (Task 118). Each app's PDF plugin gives the viewer what is
/// its own: what it can do there, its tiles, what it keeps offline and the session it opens.
public enum PDFDeclarations {
    public static let extensions: Set<String> = ["pdf"]
    /// The largest PDF either reader shows, from this Mac or from a host: it is read whole, as an original is.
    public static let maximumBytes: Int64 = 100 << 20

    /// A PDF is its own kind, listed beside the media and never paired with them; with its viewer off it is another
    /// file, as it was before it had a viewer, and stays among the other files. A local one's tile is its first page.
    public static let kind = FileKindDefinition(
        id: "pdf", extensions: extensions, viewer: .pdf, fallback: .file, title: "PDF", typeName: { _ in "PDF" },
        words: { "\($0) file" }, symbol: "doc.richtext", listGlyph: "doc.richtext", group: .other,
        drawsTile: { url, pixels in PDFReading.firstPage(url: url, maxPixels: pixels) })

    /// The viewer: its own column, held faintly while it draws, with "On this page" for its outline.
    public static func viewer(capabilities: ViewerCapabilities, tiles: TilePolicy, keepsOfflineAtMost: Int? = nil,
                              makeSession: @escaping @MainActor @Sendable (ViewerContext) -> any ViewerSession)
        -> FileViewerDefinition {
        FileViewerDefinition(
            id: .pdf, kinds: [kind.id], capabilities: { _ in capabilities }, presentation: .column, heldDrawing: .faint,
            rail: .outline, limits: ViewerLimits(maximumBytes: [kind.id: maximumBytes], remoteViewing: .settings),
            remote: RemoteLoadPolicy(fetch: .wholeOriginal, cacheVersion: .content, keepsOfflineAtMost: keepsOfflineAtMost),
            tiles: { _ in tiles }, makeSession: makeSession)
    }
}
