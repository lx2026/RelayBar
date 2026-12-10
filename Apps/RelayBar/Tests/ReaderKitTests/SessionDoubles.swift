import RemoteHostContracts
import Composition
import Foundation
@testable import ReaderKit

/// RelayBar's side for a reader under test. While the reader asks for a session and this is present, a feature opens
/// one with `open`, offers its six contracts and closes it when it unloads, as RelayBar's own session feature does.
@MainActor
final class HostOffer {
    typealias Session = (host: RemoteHost, close: @MainActor () -> Void)
    private let open: @MainActor () -> Session
    private(set) var present = true
    weak var reader: ReaderComposition?
    fileprivate var withdrawals: [@MainActor () -> Void] = []

    /// Every session is `host`.
    init(_ host: RemoteHost) { open = { (host, {}) } }
    /// Each session is a new one from `open`.
    init(open: @escaping @MainActor () -> Session) { self.open = open }

    /// RelayBar's side as a plugin of the reader's list: its contracts, placed by the reader's tree beside the session
    /// while remote folders are shown, as RelayBar's own `readerHostSession` is, and while this side is present.
    var plugin: Plugin {
        Plugin(builtIn: "test-host-offer", nodes: [
            .at(MacReaderSites.RemoteSession.self) { [self] _ in
                if present { FeatureNode("host.session") { HostOfferFeature(offer: self) } }
            }
        ])
    }

    /// RelayBar's side goes: every remote feature stops admitting work before this returns.
    func withdraw() {
        present = false
        let current = withdrawals; withdrawals.removeAll()
        current.forEach { $0() }
        try? reader?.setTreeAgain()
    }

    /// RelayBar's side is there again; the reader's next session is a new one.
    func restore() { present = true; try? reader?.setTreeAgain() }

    fileprivate func session() -> Session { open() }
}

private struct HostOfferFeature: Feature {
    @Constant var offer: HostOffer
    @Offer(RemoteHostServices.Catalog.self) var catalog
    @Offer(RemoteHostServices.Browsing.self) var browsing
    @Offer(RemoteHostServices.MediaPreview.self) var previews
    @Offer(RemoteHostServices.AssetMutation.self) var mutations
    @Offer(RemoteHostServices.Transfer.self) var transfers
    @Offer(RemoteHostServices.Review.self) var review

    func run(_ context: FeatureContext) async throws {
        let session = offer.session()
        try context.effect("fixture session") { session.close() }
        let slots = (catalog, browsing, previews, mutations, transfers, review)
        offer.withdrawals.append {
            slots.0.clear(); slots.1.clear(); slots.2.clear(); slots.3.clear(); slots.4.clear(); slots.5.clear()
        }
        catalog.set(session.host.catalog); browsing.set(session.host.browsing); previews.set(session.host.previews)
        mutations.set(session.host.mutations); transfers.set(session.host.transfers); review.set(session.host.review)
    }
}

/// The reader's session supplied directly, in place of the one it makes over RelayBar's contracts. Every key is
/// offered; a capability a test does not give refuses as unavailable, as the reader's partial fixture always did.
/// Withdrawing takes every key away at once, so every remote feature stops admitting work before it returns.
@MainActor
final class SessionDoubles {
    let library: any RemoteLibraryServing
    let files: any RemoteFileReading
    let previews: any RemotePreviewServing
    let actions: any RemoteActionServing
    let transfers: any RemoteTransferring
    let hosts: any RemoteHostServing
    let review: any RemoteReviewing
    fileprivate var withdrawal: (@MainActor () -> Void)?
    fileprivate var restoral: (@MainActor () -> Void)?

    nonisolated init(library: (any RemoteLibraryServing)? = nil, files: (any RemoteFileReading)? = nil,
                     previews: (any RemotePreviewServing)? = nil, actions: (any RemoteActionServing)? = nil,
                     transfers: (any RemoteTransferring)? = nil, hosts: (any RemoteHostServing)? = nil,
                     review: (any RemoteReviewing)? = nil) {
        let missing = MissingCapabilities(library: library)
        self.library = library ?? missing; self.files = files ?? missing; self.previews = previews ?? missing
        self.actions = actions ?? missing; self.transfers = transfers ?? missing; self.hosts = hosts ?? missing
        self.review = review ?? missing
    }

    /// Every capability from one client, as the reader's own session offers it.
    nonisolated convenience init(_ client: RelayRemoteClient) {
        self.init(library: client, files: client, previews: client, actions: client, transfers: client, hosts: client, review: client)
    }

    /// The node the reader mounts in place of its own session.
    var node: FeatureNode {
        let doubles = self
        return FeatureNode("relay.link") { SessionDoublesFeature(doubles: doubles) }
    }

    /// The session ends as RelayBar's side going would end it: every remote feature stops admitting work first.
    func withdraw() { withdrawal?() }
    func restore() { restoral?() }
}

private struct SessionDoublesFeature: Feature {
    @Constant var doubles: SessionDoubles
    @Offer(ReaderServices.SessionLibrary.self) var library
    @Offer(ReaderServices.SessionFiles.self) var files
    @Offer(ReaderServices.SessionPreviews.self) var previews
    @Offer(ReaderServices.SessionActions.self) var actions
    @Offer(ReaderServices.SessionTransfers.self) var transfers
    @Offer(ReaderServices.SessionHosts.self) var hosts
    @Offer(ReaderServices.SessionReview.self) var review
    @Offer(ReaderServices.RemoteAccess.self) var access

    func run(_ context: FeatureContext) async throws {
        let doubles = doubles
        let slots = (library, files, previews, actions, transfers, hosts, review, access)
        doubles.restoral = {
            slots.0.set(doubles.library); slots.1.set(doubles.files); slots.2.set(doubles.previews)
            slots.3.set(doubles.actions); slots.4.set(doubles.transfers); slots.5.set(doubles.hosts)
            slots.6.set(doubles.review)
            // As the session feature does: the shell's access, each call owned by this feature.
            slots.7.set(ReaderRemoteAccess(context, library: doubles.library, files: doubles.files))
        }
        doubles.withdrawal = {
            slots.0.clear(); slots.1.clear(); slots.2.clear(); slots.3.clear(); slots.4.clear(); slots.5.clear(); slots.6.clear()
            slots.7.clear()
        }
        doubles.restoral?()
    }
}

/// What a fixture session does for a capability the test did not give: it refuses with the reason a person would read.
/// Review over a library alone opens a root as a plain listing; its search, names and comments are not there.
private struct MissingCapabilities: RemoteLibraryServing, RemoteFileReading, RemotePreviewServing, RemoteActionServing,
                                    RemoteTransferring, RemoteHostServing, RemoteReviewing {
    let library: (any RemoteLibraryServing)?
    private let kept = RemoteListings()
    var listings: RemoteListings { library?.listings ?? kept }
    private func missing(_ what: String) -> HostError { HostError("\(what) is unavailable.") }

    func catalog() async throws -> HostCatalog { throw missing("Remote library") }
    func list(source: HostSource, path: String) async throws -> ScanResult { throw missing("Remote library") }
    func home(_ source: HostSource) async throws -> String { throw missing("Remote library") }
    func recheckHelper(_ source: HostSource) async {}
    func resolve(_ photo: PhotoItem, includeCompanions: Bool, allowVideo: Bool, priority: Int) async throws -> PhotoItem {
        throw missing("Remote file access")
    }
    func documentStats(source: HostSource, root: String, paths: [String]) async throws -> [HostEntry] {
        throw missing("Remote file access")
    }
    func cachedMedia(_ photo: PhotoItem) async -> PhotoItem? { nil }
    func companionText(_ photo: PhotoItem) async -> [HostCompanionText] { [] }
    func pin(_ photo: PhotoItem?) async {}
    func preview(_ photo: PhotoItem, pixels: Int, priority: Int) async throws -> HostPreview { throw missing("Remote preview") }
    func mutate(_ photo: PhotoItem, _ change: HostChange, root: String) async throws -> UUID? { throw missing("Remote action") }
    func delete(_ photos: [PhotoItem], root: String) async -> [FileActionFailure] {
        photos.map { FileActionFailure(photo: $0, reason: "Remote action is unavailable.") }
    }
    func archivedAssets(source: HostSource, root: String) async throws -> [PhotoItem] { throw missing("Remote action") }
    func upload(_ file: URL, source: HostSource, folder: String, replacing: Bool,
                progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws { throw missing("Remote transfer") }
    func download(source: HostSource, path: String, directory: Bool, to destination: URL,
                  progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws { throw missing("Remote transfer") }
    func addHost(name: String, sshHost: String) async throws -> HostSource { throw missing("Adding a host") }
    func removeHost(_ source: HostSource) async throws { throw missing("Removing a host") }
    func recordOpen(source: HostSource, path: String) async {}
    func removeRecent(_ location: HostLocation) async throws { throw missing("Remote history") }
    func clearRecents() async throws { throw missing("Remote history") }
    func openReviewLibrary(source: HostSource, path: String) async throws -> ScanResult {
        guard let library else { throw missing("Remote library") }
        return try await library.list(source: source, path: path)
    }
    func names(_ library: RemoteReviewLibrary) async throws -> HostNames { throw CancellationError() }
    func searchLibrary(_ library: RemoteReviewLibrary, query: String) async throws -> SearchProgress { throw CancellationError() }
    func searchFiles(_ library: RemoteReviewLibrary) async throws -> HostSearchWalk { throw CancellationError() }
    func searchRead(_ library: RemoteReviewLibrary, _ reads: [HostSearchRead]) async throws -> [Data?] { throw CancellationError() }
    func comments(_ library: RemoteReviewLibrary, path: String, text: String?, expected: String?) async throws -> HostComments {
        throw CancellationError()
    }
}
