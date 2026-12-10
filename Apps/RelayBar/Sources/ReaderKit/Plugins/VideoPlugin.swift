import Composition
import PreviewSupport
import ReaderCore

extension Plugin {
    /// The reader's built-in video kinds, with their Settings > Previews rows, and in each place while the Video row is
    /// on its poster preview and its playback through the shared player.
    public static let video = Plugin(builtIn: "video", parts: [BuiltInKinds.videoExtension], nodes: [
        .at(MacReaderSites.Formats.self) { site in
            if let format = site.format("video") {
                FeatureNode("preview.video") { MediaPreviewFormat(descriptor: format) }
                FeatureNode("playback.video") { VideoPlaybackFormat(descriptor: format) }
            }
        }
    ])
}

extension BuiltInKinds {
    // The video kind, its viewer and its reader part with its Settings > Previews row.
    public static let video = FileKindDefinition(
        id: "video", extensions: PreviewFileTypes.video, viewer: .video, title: "Video", typeName: { $0.uppercased() },
        words: { "\($0) video" }, symbol: "play.rectangle", listGlyph: "film", group: .videos, pairing: .media,
        scanned: true, ownsCaptureDetails: "Video", archivedWithCompanions: true, assetNoun: AssetNoun("video", "videos"))
    public static let videoViewer = FileViewerDefinition(
        id: .video, kinds: ["video"], capabilities: { _ in [.thumbnails, .playback] }, presentation: .stage,
        readiness: .afterWait, rail: .media,
        limits: ViewerLimits(maximumBytes: ["video": Int64.max], remoteViewing: .fixed(Int64(PreviewLimits.video))),
        remote: RemoteLoadPolicy(fetch: .playerFile, cacheVersion: .listing),
        tiles: { _ in TilePolicy(local: .thumbnail, remote: .thumbnail) },
        makeSession: { _ in throw ReaderCoreError("The video viewer is not on the stage yet.") })
    public static let videoExtension = ReaderExtension(id: "video", settings: [setting("video", "Video", Int64.max, 1)], kinds: [video])
}
