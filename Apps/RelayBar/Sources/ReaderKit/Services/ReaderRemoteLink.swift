import RemoteHostContracts
import Combine
import Composition
import Foundation
import ReaderCore

/// What the views read of the session with RelayBar's remote files, and the way to ask for one. The session itself is
/// a feature, `RemoteSessionFeature`: it needs RelayBar's six contracts through the runtime and offers the reader's
/// client while they are there. Everything remote depends on what it offers; nothing outside drives it.
@MainActor
public final class ReaderRemoteLink: ObservableObject {
    public enum State: Equatable {
        /// `connecting`: the reader asked for its session and is waiting for it, as while it opened one with RelayBar.
        case idle, connecting, connected, hidden
        /// RelayBar said the session is over, in these words, as when it is closing.
        case unavailable(String)
    }

    @Published public private(set) var state: State = .idle
    public var isConnected: Bool { state == .connected }
    public var message: String {
        switch state {
        case .hidden: return Self.hiddenMessage
        case .connecting: return "Connecting…"
        case .unavailable(let message): return message
        default: return "Remote folders are unavailable. Retry in a moment."
        }
    }
    public static let hiddenMessage = "Remote folders are hidden. Enable them in Settings."
    /// What the views say when the reader asked for a session and RelayBar offered none.
    public static let noSessionMessage = "Remote folders are unavailable."
    public var didWithdraw: ((String) -> Void)?
    /// Told how far each original being fetched has got, by item id, and nil when it ends.
    let progress: @Sendable (String, String?) -> Void
    private var hidden = false
    /// The reader is stopping: its session ends by its own doing, not RelayBar's.
    var readerStopping = false
    weak var runtime: FeatureRuntime?
    /// Starts the composition if a view asks to connect before it has.
    var ensureStarted: (@MainActor () async throws -> Void)?

    public init(progress: @escaping @Sendable (String, String?) -> Void = { _, _ in }) { self.progress = progress }

    /// Presentation only: whether the session exists is decided by the tree.
    func setHidden(_ hidden: Bool) {
        self.hidden = hidden
        if hidden { if state != .connected { state = .hidden } }
        else if state == .hidden { state = .idle }
    }

    /// Names the session that is running, so a late word from an earlier one is ignored.
    private var session = UUID()

    fileprivate func sessionStarted() -> UUID {
        session = UUID()
        state = .connected
        return session
    }

    /// RelayBar said the session is over: the views say so in its words until a new session starts or the session's
    /// feature unloads.
    fileprivate func sessionRefused(_ error: HostError, session token: UUID) {
        guard token == session, state == .connected else { return }
        state = .unavailable(error.message)
        didWithdraw?(message)
    }

    /// The session's feature is being withdrawn: remote folders were hidden, the reader is stopping or its feature
    /// is reloading, or RelayBar withdrew its contracts. Every remote feature stops admitting work before this returns.
    /// When RelayBar withdrew them, the views say so at once in RelayBar's words, without a call, as when RelayBar told
    /// the reader its session had ended.
    fileprivate func sessionEnded() {
        session = UUID()
        let wasConnected = state == .connected
        if hidden { state = .hidden }
        else if !readerStopping, runtime?.service(RemoteHostServices.Catalog.self) == nil { state = .unavailable(HostError.closing) }
        else { state = .idle }
        if wasConnected { didWithdraw?(message) }
    }

    /// Returns once the session is there, starting the reader first if it has not started. Until then the views say
    /// "Connecting…"; when RelayBar offers no session they say so, as they did when the reader could open none.
    public func connect() async throws {
        guard !hidden else { throw HostError(message) }
        if !isConnected { state = .connecting }
        do { try await ensureStarted?() } catch {
            if state == .connecting { state = .idle }
            throw error
        }
        await runtime?.settled()
        guard isConnected else {
            if state == .connecting { state = .unavailable(Self.noSessionMessage) }
            throw HostError(message)
        }
    }

    /// Returns once remote features have finished loading or unloading.
    public func settle() async { await runtime?.settled() }
}

/// The session with RelayBar's remote files: the reader's client over RelayBar's six contracts, present while they
/// are. The features that use the client unload before it is shut down.
struct RemoteSessionFeature: Feature {
    @Constant var link: ReaderRemoteLink
    /// The catalog of the reader's plugins, which decides what each listed file is.
    @Constant var kinds: KindCatalog
    @Need(RemoteHostServices.Catalog.self) var catalog
    @Need(RemoteHostServices.Browsing.self) var browsing
    @Need(RemoteHostServices.MediaPreview.self) var previews
    @Need(RemoteHostServices.AssetMutation.self) var mutations
    @Need(RemoteHostServices.Transfer.self) var transfers
    @Need(RemoteHostServices.Review.self) var review
    @Offer(ReaderServices.SessionLibrary.self) var library
    @Offer(ReaderServices.SessionFiles.self) var files
    @Offer(ReaderServices.SessionPreviews.self) var previewing
    @Offer(ReaderServices.SessionActions.self) var actions
    @Offer(ReaderServices.SessionTransfers.self) var copying
    @Offer(ReaderServices.SessionHosts.self) var hosts
    @Offer(ReaderServices.SessionReview.self) var reviewing

    func run(_ context: FeatureContext) async throws {
        let link = link
        let token = Token()
        let client = RelayRemoteClient(kinds: kinds, host: RemoteHost(catalog: catalog, browsing: browsing, previews: previews,
                                                         mutations: mutations, transfers: transfers, review: review),
                                       progress: link.progress,
                                       ended: { @MainActor [weak link] error in link?.sessionRefused(error, session: token.value) })
        try context.effect("relay session", cancel: { link.sessionEnded() }) { await client.shutdown() }
        library.set(client); files.set(client); previewing.set(client); actions.set(client)
        copying.set(client); hosts.set(client); reviewing.set(client)
        token.value = link.sessionStarted()
    }
}

/// The session a client belongs to, known once the session has started.
@MainActor
private final class Token: Sendable {
    var value = UUID()
}

/// The shell's access to the session's listings and files. A call made through it is owned by this feature, so the
/// session is not released while the call is in flight, and a result that arrives after withdrawal is never returned.
@MainActor
final class ReaderRemoteAccess {
    private let context: FeatureContext
    let library: any RemoteLibraryServing
    let files: any RemoteFileReading
    init(_ context: FeatureContext, library: any RemoteLibraryServing, files: any RemoteFileReading) {
        self.context = context; self.library = library; self.files = files
    }
    func perform<Result>(_ body: @escaping @MainActor (ReaderRemoteAccess) async throws -> Result) async throws -> Result {
        try await context.perform("remote call") { [self] in try await body(self) }
    }
}

struct RemoteAccessFeature: Feature {
    @Need(ReaderServices.SessionLibrary.self) var library
    @Need(ReaderServices.SessionFiles.self) var files
    @Offer(ReaderServices.RemoteAccess.self) var access

    func run(_ context: FeatureContext) async throws { access.set(ReaderRemoteAccess(context, library: library, files: files)) }
}

/// What the document renderer reads remote pages with: a folder's listing, a file and a batch of stats. UI and pure
/// readers receive this, never the client.
@MainActor
public final class ComposedRemoteAccess: RemoteDocumentReading {
    let link: ReaderRemoteLink
    let access: ServicePort<ReaderRemoteAccess>
    init(link: ReaderRemoteLink, access: ServicePort<ReaderRemoteAccess>) { self.link = link; self.access = access }

    /// Runs `body` as work the access feature owns, or refuses with the link's message while there is no session.
    func use<Result>(_ body: @escaping @MainActor (ReaderRemoteAccess) async throws -> Result) async throws -> Result {
        guard let access = access.value else { throw HostError(link.message, reason: .ended) }
        return try await access.perform(body)
    }
    public func listing(source: HostSource, path: String, notBefore date: Date) async throws -> ScanResult {
        try await use { try await $0.library.listing(source: source, path: path, notBefore: date) }
    }
    public func resolve(_ photo: PhotoItem, allowVideo: Bool) async throws -> PhotoItem {
        if photo.remote == nil { return photo }
        return try await use { try await $0.files.resolve(photo, includeCompanions: false, allowVideo: allowVideo, priority: 0) }
    }
    public func documentStats(source: HostSource, root: String, paths: [String]) async throws -> [HostEntry] {
        try await use { try await $0.files.documentStats(source: source, root: root, paths: paths) }
    }
}
