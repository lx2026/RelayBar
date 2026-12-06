import BridgeProtocol
import Composition
import Foundation
import PreviewSupport

/// The services Frame's features exchange. Local features live at the root of the tree. The same
/// media features are mounted again inside the `remote` realm, which isolates the keys marked below,
/// so one definition serves both worlds.
enum FrameServices {
    /// The session with the app's remote-file service. Filled and cleared by the link while it runs.
    enum RelaySession: ServiceKey { typealias Value = any RemoteAssetServing }
    /// The shell's owned access to the session: calls made through it are joined before the session is released.
    enum RemoteAccess: ServiceKey { typealias Value = FrameRemoteAccess }
    enum LocalAccess: ServiceKey { typealias Value = FrameLocalAccessFeature }

    // Isolated per realm.
    enum MediaSource: ServiceKey { typealias Value = FrameMediaSource }
    enum Thumbnails: ServiceKey { typealias Value = FrameThumbnailsFeature }
    enum Metadata: ServiceKey { typealias Value = FrameMetadataFeature }
    enum Previews: ServiceKey { typealias Value = FrameComposition.Registry }
    enum PlaybackPreviews: ServiceKey { typealias Value = FrameComposition.Registry }
    /// The text library search reads for an image or a video in this realm, present while Prompt Search is on.
    enum PromptSearch: ServiceKey { typealias Value = FramePromptSearchFeature }
    static let isolatedInRemoteRealm: [any ServiceKey.Type] = [
        MediaSource.self, Thumbnails.self, Metadata.self, Previews.self, PlaybackPreviews.self, PromptSearch.self
    ]

    // Shared by both worlds: one player and one document renderer follow the selection.
    enum Playback: ServiceKey { typealias Value = FramePlaybackFeature }
    enum Documents: ServiceKey { typealias Value = DocumentRendererOwner }
    /// The text library search reads for Markdown and plain-text files on this Mac. Core, local only.
    enum DocumentText: ServiceKey { typealias Value = FrameDocumentTextFeature }

    // Local only.
    enum Catalog: ServiceKey { typealias Value = FrameCatalogFeature }
    enum Favorites: ServiceKey { typealias Value = FrameFavoritesFeature }
    enum Scanning: ServiceKey { typealias Value = FrameScanningFeature }
    enum Trash: ServiceKey { typealias Value = FrameTrashFeature }
    enum Archive: ServiceKey { typealias Value = FrameArchiveFeature }
    enum Export: ServiceKey { typealias Value = FrameExportFeature }
    /// Comments beside local documents, present while its plugin is on.
    enum Comments: ServiceKey { typealias Value = FrameCommentsFeature }

    // Remote only.
    enum RemoteComments: ServiceKey { typealias Value = FrameRemoteComments }
    enum RemoteLibrary: ServiceKey { typealias Value = FrameRemoteLibraryFeature }
    enum HelperMetadata: ServiceKey { typealias Value = FrameMetadataFeature }
    enum Originals: ServiceKey { typealias Value = FrameOriginalsFeature }
    enum RemoteDelete: ServiceKey { typealias Value = FrameRemoteDeleteFeature }
    enum RemoteArchive: ServiceKey { typealias Value = FrameRemoteArchiveFeature }
    enum RemoteTransfers: ServiceKey { typealias Value = FrameRemoteTransfersFeature }
}

/// Where a realm's media comes from. A media feature is written once against this.
enum FrameMediaSource {
    case local(FrameLocalAccessFeature)
    case remote(any RemoteAssetServing)

    var isRemote: Bool { if case .remote = self { return true }; return false }
    var access: FrameLocalAccessFeature? { if case .local(let access) = self { return access }; return nil }
    var session: (any RemoteAssetServing)? { if case .remote(let session) = self { return session }; return nil }
}
