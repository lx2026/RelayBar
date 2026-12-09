import Composition
import PreviewSupport
import DocumentReview
import ReaderCore

extension Plugin {
  /// The reader's built-in video kind, and its format in each place.
  package static let video = Plugin(builtIn: "video", parts: [BuiltInKinds.videoExtension, BuiltInFormats([.video])])
}

extension BuiltInKinds {
  // The video kind, its viewer and its reader part.
  static let video = FileKindDefinition(
    id: "video", extensions: PreviewFileTypes.video, viewer: .video, title: "Video", typeName: { $0.uppercased() },
    words: { "\($0) video" }, symbol: "play.rectangle", listGlyph: "film", group: .videos, pairing: .media,
    scanned: true, ownsCaptureDetails: "Video")
  /// A video is not read into the cache: it is fetched for the player, by its own limit.
  static let videoViewer = FileViewerDefinition(
    id: .video, kinds: ["video"], capabilities: { _ in [.playback] }, presentation: .stage, readiness: .whenOpened,
    rail: .media, limits: ViewerLimits(maximumBytes: ["video": Int64(StructuredPreview.limit)]),
    remote: RemoteLoadPolicy(fetch: .playerFile, cacheVersion: .content),
    tiles: { _ in TilePolicy(local: .glyph, remote: .glyph) },
    makeSession: { _ in throw ReaderCoreError("The video viewer is not on the stage yet.") })
  package static let videoExtension = ReaderExtension(id: "video", kinds: [video])
}
