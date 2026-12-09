import RemoteHostContracts
import Combine
import Composition
import Foundation
import ReaderCore

/// Discovery and the session, owned by one feature. While that feature runs, the link opens a session when the
/// reader first asks for a remote folder, fills the session slot once the catalog answers, and clears it the moment
/// the session ends. Everything remote depends on that slot; nothing outside drives it.
@MainActor
public final class ReaderRemoteLink: ObservableObject {
    public enum State: Equatable {
        case idle, connecting, connected, hidden
        case unavailable(String)
    }

    /// A session with the app's remote-file service: its six contracts and how to end it.
    public struct Connection {
        public let host: RemoteHost
        public let close: @MainActor () -> Void
        public init(host: RemoteHost, close: @escaping @MainActor () -> Void) { self.host = host; self.close = close }
    }
    /// Opens a session with the app's remote-file service, or nil when there is none. `ended` is called once if the
    /// service ends it.
    public typealias Connector = @MainActor (_ ended: @escaping @MainActor (HostError) -> Void) -> Connection?

    /// One load of the link feature.
    @MainActor
    private final class Active {
        let context: FeatureContext
        let slot: Slot<any RemoteSessionServing>
        var client: RelayRemoteClient?
        var host: Connection?
        /// Identifies one authenticated session, so a late result from an earlier one is ignored.
        var session = UUID()
        var probe: Task<Void, Never>?
        var retiring: [(client: RelayRemoteClient, host: Connection?)] = []
        var releases: [UUID: Task<Void, Never>] = [:]
        init(context: FeatureContext, slot: Slot<any RemoteSessionServing>) { self.context = context; self.slot = slot }
    }

    @Published public private(set) var state: State = .idle
    public var isConnected: Bool { state == .connected && active?.client != nil }
    public var message: String {
        switch state {
        case .hidden: return Self.hiddenMessage
        case .connecting: return "Connecting…"
        case .unavailable(let message): return message
        default: return "Remote folders are unavailable. Retry in a moment."
        }
    }
    public static let hiddenMessage = "Remote folders are hidden. Enable them in Settings."
    public var didWithdraw: ((String) -> Void)?
    private let connector: Connector
    private let progress: @Sendable (String, String?) -> Void
    private var active: Active?
    private var hidden = false
    weak var runtime: FeatureRuntime?
    /// The catalog of the reader's plugins, set by the reader that owns the link; a session opens only with it.
    var kinds: KindCatalog?
    /// Starts the composition if a view asks to connect before it has.
    var ensureStarted: (@MainActor () async throws -> Void)?

    /// `progress` is told how far each original being fetched has got, by item id, and nil when it ends.
    public init(connector: @escaping Connector, progress: @escaping @Sendable (String, String?) -> Void = { _, _ in }) {
        self.connector = connector; self.progress = progress
    }

    /// A link with no remote-file service behind it: every session fails as unavailable.
    public static func unavailable() -> ReaderRemoteLink { ReaderRemoteLink(connector: { _ in nil }) }

    /// Presentation only: whether the feature exists is decided by the tree.
    func setHidden(_ hidden: Bool) {
        self.hidden = hidden
        if hidden { if active == nil { state = .hidden } }
        else if state == .hidden { state = .idle }
    }

    // MARK: Feature body

    fileprivate func run(_ context: FeatureContext, slot: Slot<any RemoteSessionServing>) throws {
        let active = Active(context: context, slot: slot)
        try context.effect("relay session", cancel: { [weak self] in self?.detach(active) }) {
            // The link unloads after everything that used its session, so the clients can be released here.
            for retired in active.retiring { await retired.client.shutdown(); retired.host?.close() }
            active.retiring.removeAll()
        }
        self.active = active
        state = .idle
    }

    /// The link feature itself is being withdrawn: hidden in Settings, or the app is closing.
    private func detach(_ active: Active) {
        guard self.active === active else { return }
        let wasConnected = isConnected
        if let client = active.client { active.retiring.append((client, active.host)) }
        active.client = nil; active.host = nil; active.session = UUID()
        self.active = nil
        state = hidden ? .hidden : .idle
        if wasConnected { didWithdraw?(message) }
    }

    // MARK: Session

    public func connect() async throws {
        guard !hidden else { throw HostError(message) }
        try await ensureStarted?()
        guard active != nil else { throw HostError(message) }
        if !isConnected { await check() }
        await runtime?.settled()
        guard isConnected else { throw HostError(message) }
    }

    /// Ends the session at once. Every remote feature stops admitting work before this returns;
    /// the client is released after they have finished unloading.
    public func withdraw(_ message: String) {
        guard let active else {
            if !hidden { state = .unavailable(message) }
            return
        }
        let old = active.client, host = active.host, wasConnected = old != nil && state == .connected
        active.client = nil; active.host = nil; active.session = UUID()
        state = hidden ? .hidden : .unavailable(message)
        if wasConnected { didWithdraw?(message) }
        active.slot.clear()
        guard let old else { return }
        active.retiring.append((old, host))
        let id = UUID()
        active.releases[id] = try? active.context.task("retire relay session") {
            await active.slot.drained()
            await old.shutdown()
            host?.close()
            active.retiring.removeAll { $0.client === old }
            active.releases[id] = nil
        }
    }

    /// Returns once remote features have finished loading or unloading and every ended session's client is released.
    public func settle() async {
        await runtime?.settled()
        while let release = active?.releases.values.first {
            await release.value
            await runtime?.settled()
        }
    }

    private func check() async {
        guard let active, active.context.isActive else { return }
        if let probe = active.probe { await probe.value; return }
        let token = active.session, existing = active.client
        // A new session is opened afresh; RelayBar ending it ends the session at once.
        let kinds = kinds
        let host = existing == nil && kinds != nil ? connector { [weak self] error in self?.failed(error, session: token) } : nil
        guard let client = existing ?? host.flatMap({ host in kinds.map { RelayRemoteClient(kinds: $0, host: host.host, progress: progress,
            sessionFailure: { [weak self] error in await self?.failed(error, session: token) }) } }) else {
            withdraw("Remote folders are unavailable.")
            return
        }
        if existing == nil { state = .connecting }
        let task = try? active.context.task("relay probe") { [weak self] in
            do {
                _ = try await client.catalog()
                guard let self, self.active === active, active.context.isActive, active.session == token, !Task.isCancelled else {
                    if existing == nil { await client.shutdown(); host?.close() }
                    return
                }
                if existing == nil {
                    active.client = client; active.host = host
                    state = .connected
                    active.slot.set(client)
                }
            } catch {
                if let self, self.active === active, active.session == token, !Task.isCancelled {
                    withdraw(error.localizedDescription)
                }
                if existing == nil { await client.shutdown(); host?.close() }
            }
        }
        active.probe = task
        await task?.value
        active.probe = nil
    }

    private func failed(_ error: HostError, session token: UUID) {
        guard active?.session == token else { return }
        withdraw(error.localizedDescription)
    }
}

/// Owns discovery and the session. Present while remote folders are shown.
struct RelayLinkFeature: Feature {
    @Constant var link: ReaderRemoteLink
    @Offer(ReaderServices.RelaySession.self) var session

    func run(_ context: FeatureContext) async throws { try link.run(context, slot: session) }
}

/// A session supplied directly instead of through the app's service, for fixtures.
@MainActor
public final class FixedRemoteSession {
    let value: any RemoteSessionServing
    fileprivate var slot: Slot<any RemoteSessionServing>?
    public init(_ value: any RemoteSessionServing) { self.value = value }
    /// Ends the session as the service would: every remote feature stops admitting work before this returns.
    public func withdraw() { slot?.clear() }
    public func restore() { slot?.set(value) }
}

struct FixedSessionFeature: Feature {
    @Constant var fixed: FixedRemoteSession
    @Offer(ReaderServices.RelaySession.self) var session

    func run(_ context: FeatureContext) async throws {
        fixed.slot = session
        session.set(fixed.value)
    }
}

/// The shell's access to the session. A call made through it is owned by this feature, so the
/// session is not released while the call is in flight, and a result that arrives after
/// withdrawal is never returned.
@MainActor
final class ReaderRemoteAccess {
    private let context: FeatureContext
    private let session: any RemoteAssetServing
    init(_ context: FeatureContext, session: any RemoteAssetServing) { self.context = context; self.session = session }
    func perform<Result>(_ body: @escaping @MainActor (any RemoteAssetServing) async throws -> Result) async throws -> Result {
        let session = session
        return try await context.perform("remote call") { try await body(session) }
    }
}

struct RemoteAccessFeature: Feature {
    @Need(ReaderServices.RelaySession.self) var session
    @Offer(ReaderServices.RemoteAccess.self) var access

    func run(_ context: FeatureContext) async throws { access.set(ReaderRemoteAccess(context, session: session)) }
}

/// UI and pure readers receive this facade, never the authenticated client.
@MainActor
public final class ComposedRemoteAccess: RemoteAssetServing {
    private let link: ReaderRemoteLink
    private let access: ServicePort<ReaderRemoteAccess>
    init(link: ReaderRemoteLink, access: ServicePort<ReaderRemoteAccess>) { self.link = link; self.access = access }

    private func use<Result>(_ body: @escaping @MainActor (any RemoteAssetServing) async throws -> Result) async throws -> Result {
        guard let access = access.value else { throw HostError(link.message, reason: .ended) }
        return try await access.perform(body)
    }
    public func catalog() async throws -> HostCatalog {
        if access.value == nil { try await link.connect() }
        return try await use { try await $0.catalog() }
    }
    public func list(source: HostSource, path: String) async throws -> ScanResult {
        try await use { try await $0.list(source: source, path: path) }
    }
    public func recheckHelper(_ source: HostSource) async {
        try? await use { await $0.recheckHelper(source) }
    }
    public func home(_ source: HostSource) async throws -> String {
        try await use { try await $0.home(source) }
    }
    public func resolve(_ photo: PhotoItem, includeCompanions: Bool, allowVideo: Bool, priority: Int) async throws -> PhotoItem {
        if photo.remote == nil { return photo }
        return try await use { try await $0.resolve(photo, includeCompanions: includeCompanions, allowVideo: allowVideo, priority: priority) }
    }
    public func documentStats(source: HostSource, root: String, paths: [String]) async throws -> [HostEntry] {
        try await use { try await $0.documentStats(source: source, root: root, paths: paths) }
    }
    public func cachedMedia(_ photo: PhotoItem) async -> PhotoItem? {
        try? await use { await $0.cachedMedia(photo) }
    }
    public func companionText(_ photo: PhotoItem) async -> [HostCompanionText] {
        (try? await use { await $0.companionText(photo) }) ?? []
    }
    public func pin(_ photo: PhotoItem?) async {
        try? await use { await $0.pin(photo) }
    }
    public func preview(_ photo: PhotoItem, pixels: Int, priority: Int) async throws -> HostPreview {
        try await use { try await $0.preview(photo, pixels: pixels, priority: priority) }
    }
    public func mutate(_ photo: PhotoItem, _ change: HostChange, root: String) async throws -> UUID? {
        try await use { try await $0.mutate(photo, change, root: root) }
    }
    public func delete(_ photos: [PhotoItem], root: String) async -> [FileActionFailure] {
        do { return try await use { await $0.delete(photos, root: root) } }
        catch { return photos.map { FileActionFailure(photo: $0, reason: error.localizedDescription) } }
    }
    public func archivedAssets(source: HostSource, root: String) async throws -> [PhotoItem] {
        try await use { try await $0.archivedAssets(source: source, root: root) }
    }
}
