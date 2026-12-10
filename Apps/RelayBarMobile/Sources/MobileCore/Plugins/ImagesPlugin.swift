import Composition
import PreviewSupport
import ReaderCore

extension Plugin {
  /// The reader's built-in image kind, and its format in each place.
  package static let images = Plugin(builtIn: "image", parts: [BuiltInKinds.imageExtension, BuiltInFormats([.image])])
}

extension BuiltInKinds {
  // The image kind, its viewer and its reader part.
  static let image = FileKindDefinition(
    id: "image", extensions: PreviewFileTypes.coreImages, viewer: .image, title: "Image",
    typeName: { ext in ext == "png" ? "PNG" : PreviewFileTypes.coreImages.contains(ext) ? "JPEG" : "Image" },
    words: { "\($0) image" }, symbol: "photo", listGlyph: "photo", group: .images, pairing: .media, scanned: true,
    ownsCaptureDetails: "Capture")
  static let imageViewer = FileViewerDefinition(
    id: .image, kinds: ["image"], capabilities: { _ in [.thumbnails] }, presentation: .stage, rail: .media,
    limits: ViewerLimits(maximumBytes: ["image": Int64(PreviewLimits.original)]),
    remote: RemoteLoadPolicy(fetch: .wholeOriginal, cacheVersion: .content),
    // A host's image up to the thumbnail source limit shows a small picture of itself.
    tiles: { _ in TilePolicy(local: .thumbnail, remote: .thumbnail, remoteThumbnailLimit: Int64(DocumentCache.thumbnailSourceLimit)) },
    makeSession: { _ in throw ReaderCoreError("The image viewer is not on the stage yet.") })
  package static let imageExtension = ReaderExtension(id: "image", kinds: [image])
}
