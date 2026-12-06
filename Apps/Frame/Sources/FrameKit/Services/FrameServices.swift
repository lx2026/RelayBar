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

/// A session assembled from whichever capabilities a fixture supplies.
/// A missing capability reports that it is unavailable.
public struct PartialRemoteSession: RemoteAssetServing, RemoteTransferServing, RemoteHostServing {
    private let library: (any RemoteLibraryServing)?
    private let files: (any RemoteFileReading)?
    private let previews: (any RemotePreviewServing)?
    private let actions: (any RemoteActionServing)?
    private let transfers: (any RemoteTransferServing)?
    private let hosts: (any RemoteHostServing)?
    public init(library: (any RemoteLibraryServing)? = nil, files: (any RemoteFileReading)? = nil,
                previews: (any RemotePreviewServing)? = nil, actions: (any RemoteActionServing)? = nil,
                transfers: (any RemoteTransferServing)? = nil, hosts: (any RemoteHostServing)? = nil) {
        self.library = library; self.files = files; self.previews = previews; self.actions = actions
        self.transfers = transfers; self.hosts = hosts
    }
    private func missing(_ what: String) -> BridgeError { BridgeError("\(what) is unavailable.") }

    public func catalog() async throws -> BridgeResponse {
        guard let library else { throw missing("Remote library") }; return try await library.catalog()
    }
    public func list(source: BridgeSource, path: String) async throws -> ScanResult {
        guard let library else { throw missing("Remote library") }; return try await library.list(source: source, path: path)
    }
    public func resolve(_ photo: PhotoItem, includeCompanions: Bool, allowVideo: Bool, priority: Int) async throws -> PhotoItem {
        guard let files else { throw missing("Remote file access") }
        return try await files.resolve(photo, includeCompanions: includeCompanions, allowVideo: allowVideo, priority: priority)
    }
    public func documentStats(source: BridgeSource, root: String, paths: [String]) async throws -> [BridgeEntry] {
        guard let files else { throw missing("Remote file access") }
        return try await files.documentStats(source: source, root: root, paths: paths)
    }
    public func cachedMedia(_ photo: PhotoItem) async -> PhotoItem? { await files?.cachedMedia(photo) }
    public func companionText(_ photo: PhotoItem) async -> [BridgeCompanionText] { await files?.companionText(photo) ?? [] }
    public func pin(_ photo: PhotoItem?) async { await files?.pin(photo) }
    public func preview(_ photo: PhotoItem, pixels: Int, priority: Int) async throws -> BridgeAssetResult {
        guard let previews else { throw missing("Remote preview") }
        return try await previews.preview(photo, pixels: pixels, priority: priority)
    }
    public func mutate(_ photo: PhotoItem, action: String, root: String) async throws -> UUID? {
        guard let actions else { throw missing("Remote action") }
        return try await actions.mutate(photo, action: action, root: root)
    }
    public func delete(_ photos: [PhotoItem], root: String) async -> [FileActionFailure] {
        guard let actions else { return photos.map { FileActionFailure(photo: $0, reason: "Remote action is unavailable.") } }
        return await actions.delete(photos, root: root)
    }
    public func archivedAssets(source: BridgeSource, root: String) async throws -> [PhotoItem] {
        guard let actions else { throw missing("Remote action") }
        return try await actions.archivedAssets(source: source, root: root)
    }
    public func upload(_ file: URL, source: BridgeSource, folder: String, replacing: Bool,
                       progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
        guard let transfers else { throw missing("Remote transfer") }
        try await transfers.upload(file, source: source, folder: folder, replacing: replacing, progress: progress)
    }
    public func download(source: BridgeSource, path: String, directory: Bool, to destination: URL,
                         progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
        guard let transfers else { throw missing("Remote transfer") }
        try await transfers.download(source: source, path: path, directory: directory, to: destination, progress: progress)
    }
    public func addHost(name: String, sshHost: String) async throws -> BridgeSource {
        guard let hosts else { throw missing("Adding a host") }
        return try await hosts.addHost(name: name, sshHost: sshHost)
    }
    public func removeHost(_ source: BridgeSource) async throws {
        guard let hosts else { throw missing("Removing a host") }
        try await hosts.removeHost(source)
    }
    public func recordOpen(source: BridgeSource, path: String) async { await hosts?.recordOpen(source: source, path: path) }
}

/// What the app that hosts the reader does for it. The app offers it to the runtime while the reader is open, and
/// the reader asks the runtime for it, so neither side reaches into the other.
public struct ReaderHostActions {
    /// Shows the app's Remote Files window, for uploads, downloads and files the reader does not take.
    public let openRemoteFiles: @MainActor () -> Void
    public init(openRemoteFiles: @escaping @MainActor () -> Void) { self.openRemoteFiles = openRemoteFiles }
}

public enum ReaderHost: ServiceKey { public typealias Value = ReaderHostActions }
