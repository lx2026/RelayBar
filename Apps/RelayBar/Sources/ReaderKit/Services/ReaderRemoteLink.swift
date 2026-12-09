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
    /// "Connecting…", however long the start takes while it goes on; when RelayBar offers no session they say so, as
    /// they did when the reader could open none.
    ///
    /// The wait ends when the start has ended and nothing is loading any more, so what uses the session has landed
    /// with it; without a session then, RelayBar offers none. The one fault that ends it early is a start that stops
    /// moving: no feature begins or lands for `connectLimit`, as when a load never returns. Once the session has
    /// arrived, that too ends the wait with the session, so a feature still loading never fails it. No load the start
    /// runs waits on a person; a first SSH connection, a key's touch or a passphrase come with the calls the session
    /// carries, after it has arrived. Should the session arrive after the views said it was unavailable, what was
    /// waiting for it loads then (`LibraryStore`).
    public func connect() async throws {
        guard !hidden else { throw HostError(message) }
        if !isConnected { state = .connecting }
        let started = ensureStarted, runtime = runtime, limit = connectLimit, sleep = connectSleep
        let outcome = ConnectOutcome()
        let starting = Task { @MainActor in
            do { try await started?() } catch { outcome.finish(.failed(error)); return }
            await runtime?.settled()
            outcome.finish(.settled)
        }
        // The fault: the start stops moving. Each feature that begins or lands starts the count again.
        var stall: Task<Void, Never>?
        func restartStall() {
            stall?.cancel()
            stall = Task { do { try await sleep(limit) } catch { return }; outcome.finish(.stalled) }
        }
        restartStall()
        var watches: [AnyCancellable] = []
        if let runtime { watches.append(runtime.$statuses.dropFirst().sink { _ in restartStall() }) }

        let result = await withTaskCancellationHandler { await outcome.value() } onCancel: { starting.cancel() }
        stall?.cancel(); watches.removeAll()
        switch result {
        case .failed(let error):
            if state == .connecting { state = .idle }
            throw error
        case .settled, .stalled:
            guard isConnected else {
                if state == .connecting { state = .unavailable(Self.noSessionMessage) }
                throw HostError(message)
            }
        }
    }

    /// How long the start may go without any feature beginning or landing before it counts as stuck.
    var connectLimit: Duration = .seconds(20)
    /// How `connect` waits out its limit; cancelled when the start moves. Tests move a clock of their own.
    var connectSleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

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
    @Offer(ReaderServices.RemoteAccess.self) var access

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
        access.set(ReaderRemoteAccess(context, library: client, files: client))
        token.value = link.sessionStarted()
    }
}

/// The session a client belongs to, known once the session has started.
@MainActor
private final class Token: Sendable {
    var value = UUID()
}

/// The shell's access to the session's listings and files. A call made through it is owned by the session's feature,
/// so the session is not released while the call is in flight, and a result that arrives after withdrawal is never
/// returned.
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

/// What the document renderer reads remote pages with: a folder's listing, a file and a batch of stats, each as work
/// the session's feature owns, so the session is not released while a read is in flight and a result that arrives
/// after it ended is never returned. With no session the read is refused in the words the views show.
extension ReaderRemoteLink: RemoteDocumentReading {
    func use<Result>(_ body: @escaping @MainActor (ReaderRemoteAccess) async throws -> Result) async throws -> Result {
        guard let access = runtime?.service(ReaderServices.RemoteAccess.self) else { throw HostError(message, reason: .ended) }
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

/// How a wait for the session ended: the first answer counts, later ones are ignored.
@MainActor
private final class ConnectOutcome {
    enum Value { case settled, stalled, failed(Error) }
    private var outcome: Value?
    private var waiter: CheckedContinuation<Value, Never>?
    func finish(_ value: Value) {
        guard outcome == nil else { return }
        outcome = value
        waiter?.resume(returning: value); waiter = nil
    }
    func value() async -> Value {
        if let outcome { return outcome }
        return await withCheckedContinuation { waiter = $0 }
    }
}
