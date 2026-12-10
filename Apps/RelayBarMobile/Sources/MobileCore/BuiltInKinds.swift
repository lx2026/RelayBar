import DocumentReview
import Foundation
import PreviewSupport
import ReaderCore

/// The kinds and viewers the mobile reader has built in, declared as extensions declare them. `Format`'s viewer,
/// registration and offline limit are read from here; `Format` keeps its cases only until every place reads the
/// catalog instead.
package enum BuiltInKinds {
  // Each built-in kind, its viewer and its reader part are written in its plugin's own file, as an extension of this
  // type (`Plugins/PagesPlugin.swift`, `ImagesPlugin.swift`, `VideoPlugin.swift`, `PDFPlugin.swift`, and Notebook
  // Preview's and Table Preview's files). The extensions are parts of their plugins, the same value as on the Mac.

  /// More Image Formats: WebP, HEIC, GIF, TIFF and BMP read as images while its plugin is on for the host.
  static let moreImages = KindAddition.moreImages

  static func page(
    _ id: FileKindID, _ extensions: Set<String>, title: String, typeName: String, glyph: String, group: FileTypeGroup,
    fallback: FileKindID? = nil
  ) -> FileKindDefinition {
    FileKindDefinition(
      id: id, extensions: extensions, viewer: .page, fallback: fallback, title: title, typeName: { _ in typeName },
      words: { "\($0) \(typeName)" }, symbol: "doc.text", listGlyph: glyph, group: group)
  }

  // MARK: Extensions and the catalog

  /// Every built-in extension, in the catalog's order.
  package static let extensions: [ReaderExtension] = [
    pageExtension, imageExtension, videoExtension, notebookExtension, tableExtension, pdfExtension,
    SharedPlugins.moreImagesExtension,
  ]
  static let viewers: [FileViewerDefinition] = [pageViewer, imageViewer, videoViewer, pdfViewer]

  /// The most of an image a page's asset may read: the image viewer's own limit.
  static let imageLimit = imageViewer.limits.maximumBytes["image"] ?? Int64(PreviewLimits.original)

  /// The viewer that shows a kind in the catalog of the mounted reader plugins; the page for a kind no viewer names.
  static func viewer(for kind: FileKindID, in kinds: KindCatalog) -> FileViewerDefinition {
    let id = kinds.definition(kind).viewer
    return viewers.first { $0.id == id } ?? pageViewer
  }
}
