import Foundation
import PreviewSupport
import ReaderCore

/// The kinds and viewers RelayBar's reader has built in, declared as an extension would declare them. Every answer
/// about a file's kind (its viewer, symbol, words, chip, filter group, whether a scan finds it) is read from the
/// catalog of the plugins the reader mounts (`ReaderComposition.kinds`), which these extensions are among; no
/// production code reads a catalog of these alone.
public enum BuiltInKinds {
    // Each built-in kind, its viewer and its reader part are written in its plugin's own file, as an extension of
    // this type: `Plugins/ImagesPlugin.swift`, `VideoPlugin.swift`, `PagesPlugin.swift` and `PDFPlugin.swift`.

    // MARK: Extensions and the catalog

    /// More Image Formats: WebP, HEIC, GIF, TIFF and BMP read as images while its plugin is on.
    public static let moreImages = KindAddition.moreImages

    /// The reader extensions of the plugins RelayBar mounts, in their order: the built-in kinds and More Image Formats'
    /// addition to the image kind.
    public static let extensions: [ReaderExtension] = [imagesExtension, videoExtension, pagesExtension, pdfExtension,
                                                       SharedPlugins.moreImagesExtension]
    public static let viewers: [FileViewerDefinition] = [page, imageViewer, videoViewer, pdfViewer]

    static func setting(_ id: String, _ title: String, _ bytes: Int64, _ order: Int) -> PreviewSetting {
        PreviewSetting(id: id, title: title, maximumBytes: bytes, order: order)
    }
}
