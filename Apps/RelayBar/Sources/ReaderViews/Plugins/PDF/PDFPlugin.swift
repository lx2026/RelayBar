import AppKit
import Combine
import Composition
import ReaderCore
import ReaderKit
import SwiftUI

extension Plugin {
    /// The reader's built-in PDF kind (Task 118), with its Settings > Previews row, its view, and while that row is on
    /// its preview format in each place and the search of a PDF's text on this Mac. Without this plugin a PDF is
    /// another file.
    public static let pdf = Plugin(builtIn: "pdf", parts: [PDFPlugin.reader, PDFViewerView.contribution], nodes: [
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

enum PDFPlugin {
    /// A PDF's pages in PDFKit: its outline and its own find. A local PDF's tile is its first page; a host's shows the
    /// glyph, since its first page would need the whole file (Task 118).
    static let viewer = PDFDeclarations.viewer(
        capabilities: [.find, .outline, .refreshReloads, .thumbnails],
        tiles: TilePolicy(local: .thumbnail, remote: .glyph, chip: true), makeSession: { _ in PDFViewerSession() })

    static let reader = ReaderExtension(
        id: "pdf", settings: [PreviewSetting(id: "pdf", title: "PDF", maximumBytes: PDFDeclarations.maximumBytes, order: 5)],
        kinds: [PDFDeclarations.kind], viewers: [viewer])
}

/// The PDF viewer's view: its pages, with the outline or the details beside them.
struct PDFViewerView: View {
    static let contribution = ViewerViewContribution(id: .pdf) { _, chrome in AnyView(PDFViewerView(chrome: chrome)) }
    let chrome: ViewerChrome
    @Environment(\.fileOnShow) private var file
    var body: some View {
        if let file { PDFReader(store: file.store, photo: file.photo, showsRail: chrome.showsRail) }
    }
}

/// A view that draws pages into tiled layers the window's picture leaves out, and can picture the part on show.
@MainActor protocol PicturedPages: NSView {
    /// Whether pages have been on show since the document was set.
    var seen: Bool { get }
    func picture() -> NSImage?
}

/// The PDF viewer's session: PDFKit draws its pages into tiled layers the window's picture leaves out, so the part on
/// show is drawn into the picture as PDFKit prints it.
@MainActor final class PDFViewerSession: WindowViewerSession {
    let viewer: ViewerID = .pdf
    var changes: AnyPublisher<Void, Never> { Empty().eraseToAnyPublisher() }
    func heldPicture(in root: NSView) async -> (image: NSImage, frame: NSRect)? { Self.pages(in: root) }

    /// The PDF's pages as they are on screen and where they are in `root`; nil when no pages are on show, as behind a
    /// message for a locked or damaged file or under the picture of the PDF before, so the picture is of what was on
    /// screen.
    static func pages(in root: NSView) -> (image: NSImage, frame: NSRect)? {
        guard let pages = pagesView(in: root), pages.seen, let image = pages.picture() else { return nil }
        return (image, pages.convert(pages.bounds, to: root))
    }

    private static func pagesView(in view: NSView) -> (any PicturedPages)? {
        (view as? any PicturedPages) ?? view.subviews.lazy.compactMap(pagesView).first
    }
}
