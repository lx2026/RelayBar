import RemoteFileProtocol
import Composition
import Foundation
import PreviewSupport

/// The services the reader's features exchange. Local features live at the root of the tree. The same
/// media features are mounted again inside the `remote` realm, which isolates the keys marked below,
/// so one definition serves both worlds.
enum ReaderServices {
    /// The session with the app's remote-file service. Filled and cleared by the link while it runs.
    enum RelaySession: ServiceKey { typealias Value = any RemoteSessionServing }
    /// The shell's owned access to the session: calls made through it are joined before the session is released.
    enum RemoteAccess: ServiceKey { typealias Value = ReaderRemoteAccess }
    enum LocalAccess: ServiceKey { typealias Value = ReaderLocalAccessFeature }

    // Isolated per realm.
    enum MediaSource: ServiceKey { typealias Value = ReaderMediaSource }
    enum Thumbnails: ServiceKey { typealias Value = ReaderThumbnailsFeature }
    enum Metadata: ServiceKey { typealias Value = ReaderMetadataFeature }
    enum Previews: ServiceKey { typealias Value = ReaderComposition.Registry }
    enum PlaybackPreviews: ServiceKey { typealias Value = ReaderComposition.Registry }
    /// What library search reads besides names, from each feature that reads some text: document and PDF text on
    /// this Mac, and Prompt Search's in each place. Each place collects its own, under the source's id.
    enum SearchTextSources: ContributionKey {
        typealias Entry = any LibrarySearchTextSource
        static let inherits = false
    }
    /// The text sources of a place, as library search reads them.
    enum Search: ServiceKey { typealias Value = Contributions<any LibrarySearchTextSource> }
    static let isolatedInRemoteRealm: [any CompositionKey.Type] = [
        MediaSource.self, Thumbnails.self, Metadata.self, Previews.self, PlaybackPreviews.self, SearchTextSources.self,
        Search.self, MoreImageFormats.self, RenderedFormats.self
    ]
    /// More Image Formats' extra image extensions, in the place where it is on.
    enum MoreImageFormats: ServiceKey { typealias Value = Set<String> }
    /// The extensions Notebook Preview and Table Preview render, each place its own.
    enum RenderedFormats: ContributionKey {
        typealias Entry = Set<String>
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
    case remote(any RemoteAssetServing)

    var isRemote: Bool { if case .remote = self { return true }; return false }
    var access: ReaderLocalAccessFeature? { if case .local(let access) = self { return access }; return nil }
    var session: (any RemoteAssetServing)? { if case .remote(let session) = self { return session }; return nil }
}
