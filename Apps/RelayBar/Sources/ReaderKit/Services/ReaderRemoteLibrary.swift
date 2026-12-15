import RemoteHostContracts
import Composition
import Foundation

@MainActor
final class ReaderRemoteLibraryFeature {
    private weak var context: FeatureContext?
    private let session: any RemoteLibraryServing
    private let hostChanges: any RemoteHostServing
    private let review: any RemoteReviewing
    private var indexes: [UUID: RemoteFolderIndex] = [:]
    private var closed = false
    var isActive: Bool { !closed && context?.isActive == true }
    init(_ context: FeatureContext, session: any RemoteLibraryServing, hosts: any RemoteHostServing, review: any RemoteReviewing) {
        self.context = context; self.session = session; hostChanges = hosts; self.review = review
    }
    func catalog() async throws -> HostCatalog {
        guard let context, !closed else { throw CompositionError("Remote library is unavailable.") }
        let session = session
        return try await context.perform { try await session.catalog() }
    }
    private func hosts() throws -> (FeatureContext, any RemoteHostServing) {
        guard let context, !closed else { throw CompositionError("Hosts are kept in RelayBar, which is unavailable.") }
        return (context, hostChanges)
    }
    /// Add SSH Host: RelayBar checks and saves it.
    func addHost(name: String, sshHost: String) async throws -> HostSource {
        let (context, hosts) = try hosts()
        return try await context.perform { try await hosts.addHost(name: name, sshHost: sshHost) }
    }
    func connectHost(_ target: HostTarget, folder: String?) async throws -> (HostLocation, RemoteFolderIndex) {
        let (context, hosts) = try hosts()
        let asked = Date()
        let (location, result) = try await context.perform { try await hosts.connectHost(target, folder: folder) }
        try Task.checkCancellation()
        let tree = try makeIndex(source: location.source, path: location.path)
        do { try tree.installRoot(result, asked: asked) }
        catch { tree.stop(); throw error }
        return (location, tree)
    }
    func removeHost(_ source: HostSource) async throws {
        let (context, hosts) = try hosts()
        try await context.perform { try await hosts.removeHost(source) }
    }
    /// The folder the reader opened goes into RelayBar's history.
    func recordOpen(source: HostSource, path: String) async {
        guard let (context, hosts) = try? hosts() else { return }
        _ = try? await context.perform { await hosts.recordOpen(source: source, path: path) }
    }
    func removeRecent(_ location: HostLocation) async throws {
        let (context, hosts) = try hosts()
        try await context.perform { try await hosts.removeRecent(location) }
    }
    func clearRecents() async throws {
        let (context, hosts) = try hosts()
        try await context.perform { try await hosts.clearRecents() }
    }
    /// Add Path…: a host's home folder.
    func home(_ source: HostSource) async throws -> String {
        guard let context, !closed else { throw CompositionError("Remote library is unavailable.") }
        let session = session
        return try await context.perform { try await session.home(source) }
    }
    /// Add Path…: the names of the folders in `path` on a host, as the reader's own listing of it calls folders.
    func folders(_ source: HostSource, path: String) async throws -> [String] {
        guard let context, !closed else { throw CompositionError("Remote library is unavailable.") }
        let session = session
        return try await context.perform { try await session.list(source: source, path: path).rootFolder.children.map(\.name) }
    }
    /// Refresh or Retry on a host with no Python 3: its next listing tries the helper again.
    func recheckHelper(_ source: HostSource) async {
        guard let context, isActive else { return }
        let session = session
        _ = try? await context.perform { await session.recheckHelper(source) }
    }
    func owns(_ index: RemoteFolderIndex) -> Bool { indexes.values.contains { $0 === index } && !index.isStopped }
    /// Walks the subfolders of `path` in one of this feature's own trees; any other index is no longer active.
    func scan(_ folders: any FolderIndex, path: String, publish: @escaping @MainActor (RemoteScanSnapshot) -> Void) async throws {
        guard let context, !closed, let index = indexes.values.first(where: { $0 === folders }), owns(index) else {
            throw CompositionError("Remote folder is no longer active.")
        }
        try await context.perform {
            try await RemoteSubfolderScan.run(index: index, path: path) { snapshot in
                guard context.isActive else { return }
                publish(snapshot)
            }
        }
    }
    func names(_ library: RemoteReviewLibrary) async throws -> HostNames {
        guard let context, isActive else { throw CancellationError() }
        let review = review
        return try await context.perform { try await review.names(library) }
    }
    func search(_ library: RemoteReviewLibrary, query: String) async throws -> SearchProgress {
        guard let context, isActive else { throw CancellationError() }
        let review = review
        return try await context.perform { try await review.searchLibrary(library, query: query) }
    }
    /// Every file the library's search walk reaches, for the search text sources.
    func searchFiles(_ library: RemoteReviewLibrary) async throws -> HostSearchWalk {
        guard let context, isActive else { throw CancellationError() }
        let review = review
        return try await context.perform { try await review.searchFiles(library) }
    }
    /// The bytes of files the walk listed, each only while it is the file the walk saw.
    func searchRead(_ library: RemoteReviewLibrary, _ reads: [HostSearchRead]) async throws -> [Data?] {
        guard let context, isActive else { throw CancellationError() }
        let review = review
        return try await context.perform { try await review.searchRead(library, reads) }
    }
    func makeIndex(source: HostSource, path: String) throws -> RemoteFolderIndex {
        guard let context, !closed else { throw CompositionError("Remote library is unavailable.") }
        try context.checkActive()
        let session = session, review = review
        let index = RemoteFolderIndex(source: source, path: path, listings: session.listings, authorize: { [weak context] in
            guard let context else { throw CancellationError() }
            try context.checkActive()
        }, rootLoader: { source, path in
            try await review.openReviewLibrary(source: source, path: path)
        }, loader: { [weak context] source, path in
            guard let context else { throw CancellationError() }
            try await MainActor.run { try context.checkActive() }
            let value = try await session.list(source: source, path: path)
            try await MainActor.run { try context.checkActive() }
            return value
        })
        let id = UUID()
        indexes[id] = index
        index.didShutdown = { [weak self] in self?.indexes.removeValue(forKey: id) }
        return index
    }
    func stop() {
        closed = true
        for index in indexes.values { index.stop() }
    }
    func shutdown() async {
        stop()
        let pending = Array(indexes.values)
        for index in pending { await index.shutdown() }
        indexes.removeAll()
    }
}

/// Catalog calls, folder indexes and recursive scans against the session.
struct RemoteLibraryFeature: Feature {
    @Need(ReaderServices.RelaySession.self) var session
    @Offer(ReaderServices.RemoteLibrary.self) var library

    func run(_ context: FeatureContext) async throws {
        let feature = ReaderRemoteLibraryFeature(context, session: session.library, hosts: session.hosts, review: session.review)
        try context.effect("remote library", cancel: { feature.stop() }) { await feature.shutdown() }
        library.set(feature)
    }
}

/// The shell's view of the remote library: present while the session is.
@MainActor
public final class ReaderRemoteLibrary {
    private var port: ServicePort<ReaderRemoteLibraryFeature>?
    func attach(_ runtime: FeatureRuntime) { port = runtime.port(ReaderServices.RemoteLibrary.self) }
    var feature: ReaderRemoteLibraryFeature? { port?.value }
    public var isAvailable: Bool { feature?.isActive == true }
}
