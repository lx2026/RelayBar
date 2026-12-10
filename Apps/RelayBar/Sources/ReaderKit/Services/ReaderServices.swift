import RemoteHostContracts
import Composition
import Foundation
import PreviewSupport
import ReaderCore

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
    /// Every metadata reader of a place, best first: on a host, RelayBar's helper reads images before the plain reader.
    /// The plain reader, `metadata`, is the one the player reads video details through.
    enum MetadataSources: ContributionKey {
        typealias Entry = ReaderMetadataFeature
        static let plainName = "file details reader"
        static let inherits = false
    }
    /// The preview formats of a place, collected by its `previews` feature into the registry the shell opens through.
    enum PreviewFormats: ContributionKey {
        typealias Entry = PreviewFormat<ReaderPreviewRequest, ReaderPreviewContent>
        static let inherits = false
        static let plainName = "file type"
    }
    /// The formats the player opens, collected the same way.
    enum PlaybackFormats: ContributionKey {
        typealias Entry = PreviewFormat<ReaderPreviewRequest, ReaderPreviewContent>
        static let inherits = false
        static let plainName = "video or audio type"
    }
    /// Comments beside documents, while the Comments plugin is on: this Mac's at the root, a host's in its realm.
    enum CommentStores: ContributionKey {
        typealias Entry = any DocumentCommentServing
        static let plainName = "place to keep comments"
        static let inherits = false
    }
    /// Library search in a place: the text sources its features give under `ReaderKeys.SearchTextSources`, with the
    /// place's way to its files.
    enum Search: ServiceKey { typealias Value = ReaderSearchPlace }
    static let isolatedInRemoteRealm: [any CompositionKey.Type] = [
        MediaSource.self, Thumbnails.self, MetadataSources.self, PreviewFormats.self, PlaybackFormats.self,
        ReaderKeys.SearchTextSources.self, ReaderKeys.SearchReads.self, Search.self, RenderedFormats.self, CommentStores.self
    ]
    /// The extensions Notebook Preview and Table Preview render, each place its own.
    enum RenderedFormats: ContributionKey {
        typealias Entry = Set<String>
        static let plainName = "file type"
        static let inherits = false
    }

    // Shared by both worlds: one player and one document renderer follow the selection.
    enum Playback: ServiceKey { typealias Value = ReaderPlaybackFeature }
    enum Documents: ServiceKey { typealias Value = DocumentRendererOwner }

    // Local only.
    enum Catalog: ServiceKey { typealias Value = ReaderCatalogFeature }
    enum Favorites: ServiceKey { typealias Value = ReaderFavoritesFeature }
    enum Scanning: ServiceKey { typealias Value = ReaderScanningFeature }
    enum Trash: ServiceKey { typealias Value = ReaderTrashFeature }
    enum Archive: ServiceKey { typealias Value = ReaderArchiveFeature }
    enum Export: ServiceKey { typealias Value = ReaderExportFeature }

    // Remote only.
    enum RemoteLibrary: ServiceKey { typealias Value = ReaderRemoteLibraryFeature }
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
