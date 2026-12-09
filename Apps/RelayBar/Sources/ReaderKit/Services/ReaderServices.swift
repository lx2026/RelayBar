import RemoteHostContracts
import Composition
import Foundation
import PreviewSupport

/// The services the reader's features exchange. Local features live at the root of the tree. The same
/// media features are mounted again inside the `remote` realm, which isolates the keys marked below,
/// so one definition serves both worlds.
enum ReaderServices {
    // The session with RelayBar's remote files, one key for each thing a feature asks of it. The session feature
    // offers them all from one client while RelayBar's contracts are there. The Plugins window names each as the one
    // session it is: a feature waiting for it "Needs RelaySession from relay.link".
    enum SessionLibrary: ServiceKey { typealias Value = any RemoteLibraryServing; static let name = sessionName }
    enum SessionFiles: ServiceKey { typealias Value = any RemoteFileReading; static let name = sessionName }
    enum SessionPreviews: ServiceKey { typealias Value = any RemotePreviewServing; static let name = sessionName }
    enum SessionActions: ServiceKey { typealias Value = any RemoteActionServing; static let name = sessionName }
    enum SessionTransfers: ServiceKey { typealias Value = any RemoteTransferring; static let name = sessionName }
    enum SessionHosts: ServiceKey { typealias Value = any RemoteHostServing; static let name = sessionName }
    enum SessionReview: ServiceKey { typealias Value = any RemoteReviewing; static let name = sessionName }
    static let sessionName = "RelaySession"
    /// The shell's owned access to the session: calls made through it are joined before the session is released.
    enum RemoteAccess: ServiceKey { typealias Value = ReaderRemoteAccess }
    enum LocalAccess: ServiceKey { typealias Value = ReaderLocalAccessFeature }

    // Isolated per realm.
    enum MediaSource: ServiceKey { typealias Value = ReaderMediaSource }
    enum Thumbnails: ServiceKey { typealias Value = ReaderThumbnailsFeature }
    enum Metadata: ServiceKey { typealias Value = ReaderMetadataFeature }
    enum Previews: ServiceKey { typealias Value = ReaderComposition.Registry }
    enum PlaybackPreviews: ServiceKey { typealias Value = ReaderComposition.Registry }
    /// The text library search reads for an image or a video in this realm, present while Prompt Search is on.
    enum PromptSearch: ServiceKey { typealias Value = ReaderPromptSearchFeature }
    static let isolatedInRemoteRealm: [any ServiceKey.Type] = [
        MediaSource.self, Thumbnails.self, Metadata.self, Previews.self, PlaybackPreviews.self, PromptSearch.self
    ]

    // Shared by both worlds: one player and one document renderer follow the selection.
    enum Playback: ServiceKey { typealias Value = ReaderPlaybackFeature }
    enum Documents: ServiceKey { typealias Value = DocumentRendererOwner }
    /// The text library search reads for Markdown and plain-text files on this Mac. Core, local only.
    enum DocumentText: ServiceKey { typealias Value = ReaderDocumentTextFeature }
    enum PDFText: ServiceKey { typealias Value = ReaderPDFTextFeature }

    // Local only.
    enum Catalog: ServiceKey { typealias Value = ReaderCatalogFeature }
    enum Favorites: ServiceKey { typealias Value = ReaderFavoritesFeature }
    enum Scanning: ServiceKey { typealias Value = ReaderScanningFeature }
    enum Trash: ServiceKey { typealias Value = ReaderTrashFeature }
    enum Archive: ServiceKey { typealias Value = ReaderArchiveFeature }
    enum Export: ServiceKey { typealias Value = ReaderExportFeature }
    /// Comments beside local documents, present while its plugin is on.
    enum Comments: ServiceKey { typealias Value = ReaderCommentsFeature }

    // Remote only.
    enum RemoteComments: ServiceKey { typealias Value = ReaderRemoteComments }
    enum RemoteLibrary: ServiceKey { typealias Value = ReaderRemoteLibraryFeature }
    enum HelperMetadata: ServiceKey { typealias Value = ReaderMetadataFeature }
    enum Originals: ServiceKey { typealias Value = ReaderOriginalsFeature }
    enum RemoteDelete: ServiceKey { typealias Value = ReaderRemoteDeleteFeature }
    enum RemoteArchive: ServiceKey { typealias Value = ReaderRemoteArchiveFeature }
    enum RemoteTransfers: ServiceKey { typealias Value = ReaderRemoteTransfersFeature }
}

/// Where a realm's media comes from. A media feature is written once against this.
enum ReaderMediaSource {
    case local(ReaderLocalAccessFeature)
    case remote(ReaderRemoteMedia)

    var isRemote: Bool { if case .remote = self { return true }; return false }
    var access: ReaderLocalAccessFeature? { if case .local(let access) = self { return access }; return nil }
    var session: ReaderRemoteMedia? { if case .remote(let session) = self { return session }; return nil }
}

/// What a media feature in the remote realm reads from the session: originals and the host's previews.
struct ReaderRemoteMedia {
    let files: any RemoteFileReading
    let previews: any RemotePreviewServing
}
