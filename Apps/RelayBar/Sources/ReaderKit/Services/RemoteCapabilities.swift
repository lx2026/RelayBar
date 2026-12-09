import RemoteHostContracts
import Foundation

public protocol RemoteLibraryServing: Sendable {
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
    func list(source: HostSource, path: String) async throws -> ScanResult
    func resolve(_ photo: PhotoItem, allowVideo: Bool) async throws -> PhotoItem
    func documentStats(source: HostSource, root: String, paths: [String]) async throws -> [HostEntry]
}

extension RelayRemoteClient: RemoteDocumentReading {
    public func resolve(_ photo: PhotoItem, allowVideo: Bool) async throws -> PhotoItem {
        try await resolve(photo, includeCompanions: false, allowVideo: allowVideo, priority: 0)
    }
}
