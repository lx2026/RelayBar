import DocumentReview
import Foundation
import PreviewSupport
import ReaderCore

/// The kinds and viewers the mobile reader has built in, declared as extensions declare them. `Format`'s viewer,
/// registration and offline limit are read from here; `Format` keeps its cases only until every place reads the
/// catalog instead.
package enum BuiltInKinds {
  // MARK: Kinds

  static let markdown = page(
    "markdown", PreviewFileTypes.markdown, title: "Markdown", typeName: "Markdown", glyph: "doc.text", group: .documents)
  static let text = page("text", PreviewFileTypes.text, title: "Text", typeName: "Text", glyph: "doc.text", group: .documents)
  static let json = page("json", PreviewFileTypes.json, title: "Json", typeName: "JSON", glyph: "curlybraces", group: .documents)
  static let image = FileKindDefinition(
    id: "image", extensions: PreviewFileTypes.coreImages, viewer: .image, title: "Image",
    typeName: { ext in ext == "png" ? "PNG" : PreviewFileTypes.coreImages.contains(ext) ? "JPEG" : "Image" },
    words: { "\($0) image" }, symbol: "photo", listGlyph: "photo", group: .images, pairing: .media, scanned: true,
    ownsCaptureDetails: "Capture")
  static let html = page(
    "html", PreviewFileTypes.html, title: "Html", typeName: "HTML", glyph: "chevron.left.forwardslash.chevron.right",
    group: .documents)
  static let video = FileKindDefinition(
    id: "video", extensions: PreviewFileTypes.video, viewer: .video, title: "Video", typeName: { $0.uppercased() },
    words: { "\($0) video" }, symbol: "play.rectangle", listGlyph: "film", group: .videos, pairing: .media,
    scanned: true, ownsCaptureDetails: "Video")
  /// Read rendered while Notebook Preview is on for the host; off, it has no preview there.
  static let notebook = page(
    "notebook", PreviewFileTypes.notebook, title: "Notebook", typeName: "Notebook", glyph: "doc", group: .other,
    fallback: .file)
  /// Read as a table while Table Preview is on for the host; off, it reads as text.
  static let table = page("table", PreviewFileTypes.table, title: "Table", typeName: "Table", glyph: "doc", group: .other,
                          fallback: "text")
  /// A PDF, read whole into the document cache so a saved one opens offline (Task 118).
  static let pdf = FileKindDefinition(
    id: "pdf", extensions: PreviewFileTypes.pdf, viewer: .pdf, fallback: .file, title: "PDF", typeName: { _ in "PDF" },
    words: { "\($0) file" }, symbol: "doc.richtext", listGlyph: "doc.richtext", group: .other)

  /// More Image Formats: WebP, HEIC, GIF, TIFF and BMP read as images while its plugin is on for the host.
  static let moreImages = KindAddition.moreImages

  private static func page(
    _ id: FileKindID, _ extensions: Set<String>, title: String, typeName: String, glyph: String, group: FileTypeGroup,
    fallback: FileKindID? = nil
  ) -> FileKindDefinition {
    FileKindDefinition(
      id: id, extensions: extensions, viewer: .page, fallback: fallback, title: title, typeName: { _ in typeName },
      words: { "\($0) \(typeName)" }, symbol: "doc.text", listGlyph: glyph, group: group)
  }

  // MARK: Viewers

  /// Markdown, text, JSON, HTML, notebooks and tables in WebKit. JSON over the formatting limit still opens, as text.
  static let pageViewer = FileViewerDefinition(
    id: .page, kinds: ["markdown", "text", "json", "html", "notebook", "table"],
    capabilities: { kind in
      var capabilities: ViewerCapabilities = [.find, .comments]
      if kind == "markdown" { capabilities.insert(.outline) }
      return capabilities
    },
    presentation: .column, rail: .outline,
    limits: ViewerLimits(maximumBytes: [
      "markdown": Int64(PreviewLimits.document), "html": Int64(PreviewLimits.document),
      "text": Int64(PreviewLimits.document), "json": Int64(PreviewLimits.document),
      "notebook": Int64(StructuredPreview.limit), "table": Int64(StructuredPreview.limit),
    ]),
    remote: RemoteLoadPolicy(fetch: .wholeOriginal, cacheVersion: .content),
    // A folder's grid shows a Markdown or text file's excerpt, and any other page's glyph.
    tiles: { kind in
      let picture: TilePolicy.Picture = kind == "markdown" || kind == "text" ? .page : .glyph
      return TilePolicy(local: picture, remote: picture)
    },
    makeSession: { _ in throw ReaderCoreError("The page viewer is not on the stage yet.") })
  static let imageViewer = FileViewerDefinition(
    id: .image, kinds: ["image"], capabilities: { _ in [.thumbnails] }, presentation: .stage, rail: .media,
    limits: ViewerLimits(maximumBytes: ["image": Int64(PreviewLimits.original)]),
    remote: RemoteLoadPolicy(fetch: .wholeOriginal, cacheVersion: .content),
    // A host's image up to the thumbnail source limit shows a small picture of itself.
    tiles: { _ in TilePolicy(local: .thumbnail, remote: .thumbnail, remoteThumbnailLimit: Int64(DocumentCache.thumbnailSourceLimit)) },
    makeSession: { _ in throw ReaderCoreError("The image viewer is not on the stage yet.") })
  /// A video is not read into the cache: it is fetched for the player, by its own limit.
  static let videoViewer = FileViewerDefinition(
    id: .video, kinds: ["video"], capabilities: { _ in [.playback] }, presentation: .stage, readiness: .whenOpened,
    rail: .media, limits: ViewerLimits(maximumBytes: ["video": Int64(StructuredPreview.limit)]),
    remote: RemoteLoadPolicy(fetch: .playerFile, cacheVersion: .content),
    tiles: { _ in TilePolicy(local: .glyph, remote: .glyph) },
    makeSession: { _ in throw ReaderCoreError("The video viewer is not on the stage yet.") })
  /// A PDF over 64 MiB opens while connected but is not saved, so one file cannot push nearly every other saved
  /// document out of the 256 MiB cache.
  static let pdfViewer = FileViewerDefinition(
    id: .pdf, kinds: ["pdf"], capabilities: { _ in [.find, .outline] }, presentation: .column, heldDrawing: .faint,
    rail: .outline, limits: ViewerLimits(maximumBytes: ["pdf": Int64(PreviewLimits.pdf)]),
    remote: RemoteLoadPolicy(fetch: .wholeOriginal, cacheVersion: .content, keepsOfflineAtMost: 64 << 20),
    tiles: { _ in TilePolicy(local: .glyph, remote: .glyph) },
    makeSession: { _ in throw ReaderCoreError("The PDF viewer is not on the stage yet.") })

  // MARK: Extensions and the catalog

  /// The built-in extensions: one per viewer, Notebook Preview and Table Preview with their plugins, and More Image
  /// Formats, which adds to the image kind.
  package static let extensions: [ReaderExtension] = [
    ReaderExtension(id: "page", kinds: [markdown, text, json, html]),
    ReaderExtension(id: "image", kinds: [image]),
    ReaderExtension(id: "video", kinds: [video]),
    ReaderExtension(id: "notebook", plugin: PreviewPlugins.notebook, kinds: [notebook]),
    ReaderExtension(id: "table", plugin: PreviewPlugins.table, kinds: [table]),
    ReaderExtension(id: "pdf", kinds: [pdf]),
    ReaderExtension(id: "more-images", plugin: PreviewPlugins.moreImages, additions: [moreImages]),
  ]
  /// The built-in extensions as the plugins the mobile reader mounts, in the same order, then the reader's file actions.
  package static let plugins: [ReaderPlugin] = extensions.map { ReaderPlugin(shared: $0) } + [MobileActions.plugin]
  static let viewers: [FileViewerDefinition] = [pageViewer, imageViewer, videoViewer, pdfViewer]

  package static let catalog = KindCatalog(extensions: extensions)
  /// The image kind's extensions as the catalog gives them, with More Image Formats' addition and without it.
  private static let allImages = catalog.extensions(of: "image", additionIsOn: { _ in true })
  private static let plainImages = catalog.extensions(of: "image", additionIsOn: { _ in false })
  package static func images(extended: Bool) -> Set<String> { extended ? allImages : plainImages }

  /// The viewer that shows a kind; the page for a kind no viewer names.
  static func viewer(for kind: FileKindID) -> FileViewerDefinition {
    let id = catalog.definition(kind).viewer
    return viewers.first { $0.id == id } ?? pageViewer
  }
}
