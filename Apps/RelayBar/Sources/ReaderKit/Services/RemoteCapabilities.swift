import RemoteHostContracts
import Foundation

public protocol RemoteLibraryServing: Sendable {
    /// What the session last listed in each folder, shared by everything that reads its listings.
    var listings: RemoteListings { get }
    func catalog() async throws -> HostCatalog
    func list(source: HostSource, path: String) async throws -> ScanResult
    /// The login's home folder on `source`, as an absolute path.
    func home(_ source: HostSource) async throws -> String
    /// The next listing from `source` tries the host's helper again, after this session found it has no Python 3.
    func recheckHelper(_ source: HostSource) async
}

public protocol RemoteFileReading: Sendable {
    func resolve(_ photo: PhotoItem, includeCompanions: Bool, allowVideo: Bool, priority: Int) async throws -> PhotoItem
    func documentStats(source: HostSource, root: String, paths: [String]) async throws -> [HostEntry]
    func cachedMedia(_ photo: PhotoItem) async -> PhotoItem?
    func companionText(_ photo: PhotoItem) async -> [HostCompanionText]
    func pin(_ photo: PhotoItem?) async
}

public extension RemoteFileReading {
    func resolve(_ photo: PhotoItem, includeCompanions: Bool = false, allowVideo: Bool = false) async throws -> PhotoItem {
        try await resolve(photo, includeCompanions: includeCompanions, allowVideo: allowVideo, priority: 0)
    }
}

public protocol RemotePreviewServing: Sendable {
    func preview(_ photo: PhotoItem, pixels: Int, priority: Int) async throws -> HostPreview
}
public extension RemotePreviewServing {
    func preview(_ photo: PhotoItem, pixels: Int) async throws -> HostPreview {
        try await preview(photo, pixels: pixels, priority: 0)
    }
}

public protocol RemoteActionServing: Sendable {
    func mutate(_ photo: PhotoItem, _ change: HostChange, root: String) async throws -> UUID?
    func delete(_ photos: [PhotoItem], root: String) async -> [FileActionFailure]
    func archivedAssets(source: HostSource, root: String) async throws -> [PhotoItem]
}

/// What a remote page is read with: a folder's listing, a file's bytes and a batch of stats.
public protocol RemoteDocumentReading: Sendable {
    /// The session's listing of `path` if it was made at or after `date`, otherwise the host's, which is kept.
    func listing(source: HostSource, path: String, notBefore date: Date) async throws -> ScanResult
    func resolve(_ photo: PhotoItem, allowVideo: Bool) async throws -> PhotoItem
    func documentStats(source: HostSource, root: String, paths: [String]) async throws -> [HostEntry]
}

extension RemoteLibraryServing {
    /// The session's listing of `path` if it was made at or after `date`, otherwise the host's, which is kept.
    public func listing(source: HostSource, path: String, notBefore date: Date) async throws -> ScanResult {
        if let kept = listings.listing(source: source.id, path: path, notBefore: date) { return kept }
        let asked = Date()
        let result = try await list(source: source, path: path)
        listings.record(result, source: source.id, path: path, askedAt: asked)
        return result
    }
}

extension RelayRemoteClient: RemoteDocumentReading {
    public func resolve(_ photo: PhotoItem, allowVideo: Bool) async throws -> PhotoItem {
        try await resolve(photo, includeCompanions: false, allowVideo: allowVideo, priority: 0)
    }
}
