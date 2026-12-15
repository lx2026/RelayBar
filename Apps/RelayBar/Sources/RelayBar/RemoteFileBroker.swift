import DocumentReview
import PreviewSupport
import RemoteHostContracts
import AssetGrouping
import Foundation
import ReaderCore
import Composition

/// Remote-file authority for the reader. RelayBar keeps the hosts and the SSH work; the reader calls one session for
/// each opening, and every call is checked here against the hosts RelayBar keeps and the listings it made.
@MainActor
final class RemoteFileBroker {
    private var retirement: Task<Void, Never>?
    private var stopped = false
    private var servers: [String: RemoteServer] = [:]
    /// One remote file service for every host: its SSH session keeps a master per host, at most eight.
    private var fileService: (any RemoteFileServing)?
    private var serviceEffects = EffectScope()
    private struct OpenLibrary {
        let session: UUID
        let sourceID: String
        let root: String
    }
    private var libraries: [UUID: OpenLibrary] = [:]
    private var listings: [UUID: Listing] = [:]
    // Path-only operations use the newest directory reply, never an arbitrary historical snapshot.
    private struct Folder: Hashable {
        let session: UUID
        let source: String
        let path: PathKey
        let archive: Bool
    }
    private var recent: [Folder: UUID] = [:]
    private var order: [Folder] = []
    static let maximumFolders = 128
    static let maximumEntries = 40_000
    static let maximumPayload = 12 * 1024 * 1024
    var listingCounts: (snapshots: Int, entries: Int) {
        (listings.count, listings.values.reduce(0) { $0 + $1.entries.count })
    }
    private var sessions: [UUID: Session] = [:]
    /// The work of sessions that have ended, until it has finished.
    private var draining: [Task<Void, Never>] = []
    private let catalog: RemoteServerCatalog
    private let tunnels: () -> [Tunnel]
    private let available: () -> Bool
    private let makeService: () -> any RemoteFileServing
    private struct Listing {
        let session: UUID
        let sourceID: String
        let path: String
        let entries: [HostEntry]
        let requested: ContinuousClock.Instant
        var offsets: [PathKey: Int] = [:]

        func entry(_ path: String) -> HostEntry? { offsets[path.pathKey].map { entries[$0] } }

        /// For a listing made over SFTP alone, on a host with no Python 3: each entry as `ls -la` printed it, which
        /// is what the SFTP checks before a copy or a delete compare against.
        var sftp: [PathKey: RemoteFileEntry]? = nil
        /// Each media file's companions, worked out from `entries` when first asked for and kept with the listing.
        var groups: [String: [HostEntry]]? = nil
        weak var lease: HostListingLease?
        // Charge inline records and UTF-8 payload once at insertion. Allocator and dictionary overhead vary.
        var payload = 0
    }
    /// How many times a listing's companions were worked out; a listing's grouping is made once.
    private(set) var groupingsMade = 0

    /// The reader's kinds, whose declarations say which files Archive and Delete act on.
    private let kinds: KindCatalog

    init(catalog: RemoteServerCatalog = .appDefault(),
         kinds: KindCatalog = RelayBarComposition.readerKinds,
         tunnels: @escaping () -> [Tunnel] = { [] },
         available: @escaping () -> Bool = { true },
         makeService: @escaping () -> any RemoteFileServing = {
             SFTPRemoteFileService(standardOutputLimit: 8 * 1_024 * 1_024)
         }) {
        self.catalog = catalog; self.kinds = kinds; self.tunnels = tunnels; self.makeService = makeService
        self.available = available
    }

    /// One reader session, until it is closed or the broker stops.
    func openSession() -> Session {
        let session = Session(broker: self)
        sessions[session.id] = session
        return session
    }

    /// The reader closed its session: its listings and libraries are forgotten and its work stops now.
    private func endSession(_ session: Session) {
        guard sessions.removeValue(forKey: session.id) != nil else { return }
        listings = listings.filter { $0.value.session != session.id }
        order.removeAll { $0.session == session.id }
        recent = recent.filter { $0.key.session != session.id }
        libraries = libraries.filter { $0.value.session != session.id }
        retire(session)
    }

    private func retire(_ session: Session) {
        let work = session.work
        work.invalidate()
        draining.append(Task { await work.dispose() })
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        let open = Array(sessions.values)
        sessions.removeAll()
        open.forEach(retire)
        let service = fileService, effects = serviceEffects
        fileService = nil
        service?.shutdown()
        listings.removeAll(); recent.removeAll(); order.removeAll(); servers.removeAll(); libraries.removeAll()
        let drains = draining
        retirement = Task {
            for drain in drains { await drain.value }
            await effects.dispose()
        }
    }
    func shutdown() async { stop(); await retirement?.value }
    fileprivate static let closing = HostError.closing
    private static let busy = RemoteFileError.busy
    private static let staleDownload = "Refresh this remote folder before downloading."
    private static let staleDelete = "Refresh this remote folder before deleting."
    /// The most one original download may transfer: 512 MiB for a video, 100 MiB for anything else.
    static func originalLimit(_ name: String) -> Int64 { Int64(PreviewLimits.original(named: name)) }

    /// A host's id is a digest of how RelayBar reaches it, so it is the same in every session and every run.
    static func sourceID(_ server: RemoteServer) -> String {
        let identity = ([server.sshHost] + server.additionalArguments).map { "\($0.utf8.count):\($0)" }.joined()
        return ContentDigest.sha256Hex(identity)
    }
    /// Names a host to the reader and remembers it, so calls may use it.
    func source(_ server: RemoteServer) -> HostSource {
        let id = Self.sourceID(server)
        servers[id] = server
        return HostSource(id: id, name: server.name)
    }
    /// The service, made when first needed and kept until the broker stops. A host beyond the eighth with a master
    /// evicts the least recently used idle one; a master a call holds is never evicted.
    private func service() throws -> any RemoteFileServing {
        if let fileService { return fileService }
        guard !stopped else { throw HostError(Self.closing, reason: .ended) }
        let service = makeService()
        try serviceEffects.own { await service.shutdownAndWait() }
        fileService = service
        return service
    }

    private var activeWork: Int { sessions.values.reduce(0) { $0 + $1.work.count } }

    /// Runs `body` on the service as work the session owns: cancelling the caller or ending the session cancels it.
    /// The host's SSH master is held for the whole call, so a call of several steps keeps one connection. At most
    /// four run at once.
    private func run<Value>(_ session: Session, on sourceID: String,
                            _ body: @escaping @MainActor (any RemoteFileServing) async throws -> Value) async throws -> Value {
        guard activeWork < 4 else { throw HostError(Self.busy, reason: .busy) }
        let service = try service()
        return try await session.work.run("remote call") {
            // Every SSH connection is held by a call or still starting: a person reads the same words as when four calls run.
            do { return try await service.holding { try await body(service) } }
            catch RemoteFileError.connectionsInUse { throw HostError(Self.busy, reason: .busy) }
        }
    }

    /// Runs one helper action, which needs Python 3 on the host.
    private func helper(_ session: Session, _ sourceID: String, _ input: HostAssetInput) async throws -> HostAssetResult {
        guard let server = servers[sourceID] else { throw HostError(Self.staleDownload, reason: .staleDownload) }
        guard !session.limited.contains(sourceID) else { throw HostError(ReaderRemoteHelper.missingPython) }
        return try await run(session, on: sourceID) { service in
            do { return try await service.readerAsset(server: server, input: input) }
            catch {
                if error is ReaderHelperMissing { session.limited.insert(sourceID) }
                throw error
            }
        }
    }

    /// Budget only the path cache. A displayed item or pending action keeps its exact snapshot until released.
    private func keep(_ listing: Listing, id: UUID, archive: Bool = false) {
        var listing = listing
        listing.payload = listing.path.utf8.count
        listing.offsets.reserveCapacity(listing.entries.count)
        for (index, entry) in listing.entries.enumerated() {
            let key = entry.path.pathKey
            if listing.offsets[key] == nil { listing.offsets[key] = index }
            listing.payload += MemoryLayout<HostEntry>.stride + MemoryLayout<(PathKey, Int)>.stride
            listing.payload += key.bytes.count * 2 + entry.name.utf8.count + entry.modified.utf8.count
            listing.payload += entry.fingerprint?.utf8.count ?? 0
        }
        if let records = listing.sftp { listing.payload += records.count * MemoryLayout<RemoteFileEntry>.stride }
        listings[id] = listing
        let key = Folder(session: listing.session, source: listing.sourceID, path: listing.path.pathKey, archive: archive)
        // A slow earlier request still serves its own caller but cannot replace a newer folder.
        if let previous = recent[key], let current = listings[previous] {
            guard current.requested <= listing.requested else { return }
            order.removeAll { $0 == key }
        }
        recent[key] = id
        order.append(key)
        var count = recent.values.reduce(0) { $0 + (listings[$1]?.entries.count ?? 0) }
        var bytes = recent.values.reduce(0) { $0 + (listings[$1]?.payload ?? 0) }
        while order.count > 1 && (count > Self.maximumEntries || bytes > Self.maximumPayload || order.count > Self.maximumFolders) {
            if let oldest = recent.removeValue(forKey: order.removeFirst()) {
                count -= listings[oldest]?.entries.count ?? 0
                bytes -= listings[oldest]?.payload ?? 0
            }
        }
        let current = Set(recent.values)
        let expired = listings.keys.filter { !current.contains($0) && listings[$0]?.lease == nil }
        for old in expired { listings.removeValue(forKey: old) }
    }

    private func listed(_ session: UUID, _ sourceID: String, _ path: String, directory: Bool) -> HostEntry? {
        func folder(_ path: String) -> Listing? {
            recent[Folder(session: session, source: sourceID, path: path.pathKey, archive: false)].flatMap { listings[$0] }
        }
        if directory, folder(path) != nil {
            return HostEntry(name: (path as NSString).lastPathComponent, path: path, directory: true, size: 0, modified: "")
        }
        func matchingEntry(in listing: Listing?) -> HostEntry? {
            guard let entry = listing?.entry(path), entry.directory == directory else { return nil }
            return entry
        }
        if let parent = folder((path as NSString).deletingLastPathComponent) {
            return matchingEntry(in: parent)
        }
        // An archive lists stored members of multiple subfolders together.
        for key in order.reversed() where key.archive && key.session == session && key.source == sourceID {
            if let id = recent[key], let entry = matchingEntry(in: listings[id]) { return entry }
        }
        return nil
    }

    /// The listed primary file `name` at `path`, followed by its companions, as the helper is given them.
    private func members(_ session: UUID, _ listingID: UUID, name: String, path: String) throws -> [HostEntry] {
        guard let listing = listings[listingID], listing.session == session,
              let entry = listing.entry(path), !entry.directory, entry.name.isSamePath(name),
              kinds.archivedWithCompanions(name: entry.name) else { throw HostError(Self.staleDownload, reason: .staleDownload) }
        return [entry] + (groups(listingID)?[entry.path] ?? [])
    }

    /// The companions of each media file in a kept listing, worked out once and kept with it.
    private func groups(_ listingID: UUID) -> [String: [HostEntry]]? {
        guard let listing = listings[listingID] else { return nil }
        if let groups = listing.groups { return groups }
        let groups = Self.companionGroups(listing.entries)
        groupingsMade += 1
        listings[listingID]?.groups = groups
        return groups
    }

    private func openLibrary(_ sourceID: String, _ path: String, _ session: UUID) -> UUID {
        if let prior = libraries.first(where: { $0.value.session == session && $0.value.sourceID == sourceID && $0.value.root.isSamePath(path) }) {
            return prior.key
        }
        let id = UUID()
        libraries[id] = OpenLibrary(session: session, sourceID: sourceID, root: path)
        return id
    }

    // MARK: Session

    /// One opening of the reader. Its calls are refused once it closes or RelayBar stops.
    final class Session: RemoteFilesServing {
        let id = UUID()
        private weak var broker: RemoteFileBroker?
        fileprivate let work = EffectScope()
        /// Hosts this session found to have no Python 3. The helper is tried again only in a new session or when the
        /// reader asks to recheck (Refresh, Retry).
        fileprivate var limited: Set<String> = []

        fileprivate init(broker: RemoteFileBroker) { self.broker = broker }

        private func admitted() throws -> RemoteFileBroker {
            guard let broker, !broker.stopped, broker.available(), broker.sessions[id] === self else {
                throw HostError(RemoteFileBroker.closing, reason: .ended)
            }
            return broker
        }

        /// Ends the session: its libraries are forgotten and its work stops now.
        func close() { broker?.endSession(self) }

        func catalog() throws(HostError) -> HostCatalog {
            try HostError.acrossNow {
                let broker = try admitted()
                let tunnels = broker.tunnels()
                let servers = broker.catalog.servers(from: tunnels)
                return HostCatalog(
                    sources: servers.map(broker.source),
                    removableSources: servers.filter { broker.catalog.savedServerID(for: $0) != nil }.map(RemoteFileBroker.sourceID),
                    locations: broker.catalog.recentLocations(from: tunnels).map { location in
                        HostLocation(id: location.id, source: broker.source(location.server), path: location.path)
                    },
                    opened: broker.catalog.recentLocationOpenedDates())
            }
        }

        func home(sourceID: String) async throws(HostError) -> String {
            try await HostError.across {
                let broker = try admitted()
                guard let server = broker.servers[sourceID] else { throw HostError("Choose a saved host.") }
                return try await broker.run(self, on: sourceID) { service in try await service.home(server: server) }
            }
        }

        func list(sourceID: String, path: String, openLibrary: Bool, recheck: Bool) async throws(HostError) -> HostListing {
            try await HostError.across {
                let broker = try admitted()
                guard let server = broker.servers[sourceID], RemoteFileRules.validPath(path) else {
                    throw HostError("Choose a saved host and an absolute folder path.")
                }
                if recheck { limited.remove(sourceID) }
                return try await broker.run(self, on: sourceID) { [self] service in
                    try await listing(service, broker: broker, server: server, sourceID: sourceID, path: path, openLibrary: openLibrary)
                }
            }
        }

        /// A typed host stays local to this request until the first listing succeeds. A catalog choice must still
        /// exist, including its original SSH arguments. Merely viewing the suggestions never calls the service.
        func connectHost(_ target: HostTarget, folder: String?) async throws(HostError) -> (HostLocation, HostListing) {
            try await HostError.across {
                let broker = try admitted()
                let known = broker.catalog.servers(from: broker.tunnels())
                let server: RemoteServer
                let newName: String?
                let start: String?
                switch target {
                case .known(let source):
                    guard let current = known.first(where: { RemoteFileBroker.sourceID($0) == source.id }) else {
                        throw HostError("This host is no longer available. Choose another host.")
                    }
                    server = current
                    newName = nil
                    start = folder
                case .address(let address, let name):
                    // Only :/ starts a folder. Leave colons in IPv6 addresses alone.
                    let host: String
                    if let separator = address.range(of: ":/") {
                        guard !address.contains("://") else { throw RemoteServerCatalogError.invalidHost }
                        host = String(address[..<separator.lowerBound])
                        start = String(address[address.index(after: separator.lowerBound)...])
                    } else {
                        host = address
                        start = folder
                    }
                    let draft = try broker.catalog.candidate(name: name, sshHost: host)
                    let match = known.first { $0.connectionIdentity == draft.connectionIdentity }
                    server = match ?? draft
                    newName = match == nil ? name : nil
                }
                let sourceID = RemoteFileBroker.sourceID(server)
                if let start { try Self.checkFolder(start) }
                return try await broker.run(self, on: sourceID) { [self] service in
                    let requested: String
                    if let start { requested = start }
                    else { requested = try await service.home(server: server) }
                    try Task.checkCancellation()
                    try Self.checkFolder(requested)
                    var path = "/" + requested.pathParts().joined(separator: "/")
                    let first: HostListing
                    do {
                        first = try await listing(service, broker: broker, server: server, sourceID: sourceID,
                                                  path: path, openLibrary: true)
                    } catch let error as HostError {
                        // As in openRemote, follow one verified physical root before saving a new host.
                        guard error.reason != .ended, let target = error.resolvedFolder, target != path else { throw error }
                        try Task.checkCancellation()
                        _ = try admitted()
                        try Self.checkFolder(target)
                        path = target
                        first = try await listing(service, broker: broker, server: server, sourceID: sourceID,
                                                  path: path, openLibrary: true)
                    }
                    try first.validateEntries(in: path)
                    try Task.checkCancellation()
                    _ = try admitted()
                    // The available hosts can change during the handshake. Reuse a concurrently added address
                    // and never recreate a removed host just because its connection finished late.
                    let resolved: RemoteServer
                    if let current = broker.catalog.servers(from: broker.tunnels()).first(where: {
                        $0.connectionIdentity == server.connectionIdentity
                    }) {
                        resolved = current
                    } else if let newName {
                        resolved = try broker.catalog.add(name: newName, sshHost: server.sshHost)
                    } else {
                        throw HostError("This host is no longer available. Choose another host.")
                    }
                    return (HostLocation(id: UUID(), source: broker.source(resolved), path: path), first)
                }
            }
        }

        private static func checkFolder(_ path: String) throws {
            guard RemoteFileRules.validPath(path), !ReaderReservedNames.isReserved(path: path) else {
                throw HostError("Enter an absolute folder path such as /srv/projects.")
            }
        }

        private func listing(_ service: any RemoteFileServing, broker: RemoteFileBroker, server: RemoteServer,
                             sourceID: String, path: String, openLibrary: Bool) async throws -> HostListing {
            let requested = ContinuousClock.now
            var entries: [HostEntry], sftp: [PathKey: RemoteFileEntry]?
            if limited.contains(sourceID) { (entries, sftp) = try await RemoteFileBroker.sftpListing(service, server, path) }
            else {
                do {
                    entries = try await service.readerAsset(server: server, input: HostAssetInput(action: "list", root: path)).entries ?? []
                    sftp = nil
                } catch is ReaderHelperMissing {
                    limited.insert(sourceID)
                    (entries, sftp) = try await RemoteFileBroker.sftpListing(service, server, path)
                }
            }
            try Task.checkCancellation()
            guard entries.count <= PreviewLimits.entries else { throw HostError("This folder exceeds 10,000 entries. Open a smaller folder.") }
            // Search and comments need the helper, so a host without one opens no library.
            let library = sftp == nil && openLibrary && !ReaderReservedNames.isReserved(path: path)
                ? broker.openLibrary(sourceID, path, id) : nil
            let reply = HostListing(id: UUID(), entries: entries, libraryID: library, limited: sftp != nil)
            broker.keep(Listing(session: id, sourceID: sourceID, path: path, entries: entries,
                                requested: requested, sftp: sftp, lease: reply.lease), id: reply.id)
            return reply
        }

        func documentStats(sourceID: String, root: String, paths: [String]) async throws(HostError) -> [HostEntry] {
            try await HostError.across {
                let broker = try admitted()
                guard let server = broker.servers[sourceID], RemoteFileRules.validPath(root), !paths.isEmpty,
                      paths.count <= PreviewLimits.requests,
                      paths.allSatisfy({ RemoteFileRules.validPath($0) && $0.isPath(inside: root) }) else {
                    throw HostError("Invalid document resources.")
                }
                var input = HostAssetInput(action: "documentStat", root: root); input.paths = paths
                let wasLimited = limited.contains(sourceID)
                return try await broker.run(self, on: sourceID) { [self] service in
                    if wasLimited { return try await RemoteFileBroker.sftpStats(service, server, paths) }
                    do { return try await service.readerAsset(server: server, input: input).entries ?? [] }
                    catch is ReaderHelperMissing {
                        limited.insert(sourceID)
                        return try await RemoteFileBroker.sftpStats(service, server, paths)
                    }
                }
            }
        }

        func fetch(listingID: UUID, name: String, path: String, into directory: URL,
                   progress: @escaping @Sendable (Int64) -> Void) async throws(HostError) -> URL {
            try await HostError.across {
                let broker = try admitted()
                // The name becomes a local file name below, so it must be one path component.
                guard directory.isFileURL, let listing = broker.listings[listingID], listing.session == id, RemoteFileRules.validName(name),
                      let entry = listing.entry(path), !entry.directory, entry.name.isSamePath(name),
                      let server = broker.servers[listing.sourceID] else { throw HostError(RemoteFileBroker.staleDownload, reason: .staleDownload) }
                let limit = RemoteFileBroker.originalLimit(entry.name)
                guard entry.size >= 0, entry.size <= limit else {
                    throw HostError("This file exceeds \(limit >> 20) MiB. Use Export Exact Copy… instead.")
                }
                let listed = listing.sftp?[entry.path.pathKey]
                guard listing.sftp == nil || listed?.kind == .file else { throw HostError(RemoteFileBroker.staleDownload, reason: .staleDownload) }
                return try await broker.run(self, on: listing.sourceID) { service in
                    // Refresh exact identity before and after transferring an explicitly requested original.
                    // On a host with no Python 3 the check is an SFTP stat against what `ls -la` printed.
                    var check = HostAssetInput(action: "stat", root: listing.path)
                    check.members = [entry]; check.pixels = 0
                    func unchanged() async throws {
                        if let listed { try await RemoteFileBroker.sftpUnchanged(service, server, listed) }
                        else { _ = try await service.readerAsset(server: server, input: check) }
                    }
                    try await unchanged()
                    let remote = listed ?? RemoteFileEntry(name: entry.name, path: entry.path, kind: .file, size: entry.size, modificationText: entry.modified)
                    let file = try await RemoteFileBroker.original(service, server: server, entry: remote, maximumBytes: limit,
                                                                    progress: progress)
                    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
                    try Task.checkCancellation()
                    try await unchanged()
                    let actual = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
                    guard actual.isRegularFile == true, actual.isSymbolicLink != true, Int64(actual.fileSize ?? -1) == entry.size else {
                        throw HostError("The remote file changed during download. Refresh and retry.")
                    }
                    try Task.checkCancellation()
                    // Moved, not copied: the service has no further use for its file.
                    let destination = directory.appendingPathComponent(name)
                    try FileManager.default.moveItem(at: file, to: destination)
                    return destination
                }
            }
        }

        func preview(listingID: UUID, name: String, path: String, pixels: Int, fingerprint: String?) async throws(HostError) -> HostPreview {
            try await HostError.across {
                let broker = try admitted()
                guard let listing = broker.listings[listingID], listing.session == id else {
                    throw HostError(RemoteFileBroker.staleDownload, reason: .staleDownload)
                }
                guard listing.sftp == nil else { throw HostError(ReaderRemoteHelper.missingPython) }
                var input = HostAssetInput(action: "preview", root: listing.path)
                input.members = try broker.members(id, listingID, name: name, path: path)
                guard AssetCompanionNames.isMedia(name) else { throw HostError(RemoteFileBroker.staleDownload, reason: .staleDownload) }
                input.pixels = pixels; input.fingerprint = fingerprint
                return try await broker.helper(self, listing.sourceID, input).preview
            }
        }

        func change(_ change: HostChange, sourceID: String, root: String, listingID: UUID, name: String, path: String,
                    recordID: UUID?) async throws(HostError) -> UUID? {
            try await HostError.across {
                let broker = try admitted()
                let listing = broker.listings[listingID].flatMap { $0.session == id ? $0 : nil }
                guard RemoteFileRules.validPath(root) else { throw HostError(RemoteFileBroker.staleDownload, reason: .staleDownload) }
                guard listing?.sftp == nil else { throw HostError(ReaderRemoteHelper.missingPython) }
                var input = HostAssetInput(action: change.rawValue, root: root)
                input.recordID = recordID
                switch change {
                case .archive:
                    input.members = try broker.members(id, listingID, name: name, path: path)
                    guard path.isPath(inside: root) else { throw HostError("Asset is outside this folder.") }
                case .restore:
                    guard recordID != nil else { throw HostError("Choose an archived asset.") }
                }
                return try await broker.helper(self, listing?.sourceID ?? sourceID, input).recordID
            }
        }

        func archived(sourceID: String, root: String) async throws(HostError) -> HostArchive {
            try await HostError.across {
                let broker = try admitted()
                guard RemoteFileRules.validPath(root) else { throw HostError(RemoteFileBroker.staleDownload, reason: .staleDownload) }
                let requested = ContinuousClock.now
                let result = try await broker.helper(self, sourceID, HostAssetInput(action: "collection", root: root))
                try Task.checkCancellation()
                guard let records = result.records else { throw HostError("Invalid archive response.") }
                let reply = HostArchive(listingID: UUID(), records: records)
                broker.keep(Listing(session: id, sourceID: sourceID, path: root, entries: records.flatMap(\.members),
                                    requested: requested, lease: reply.lease), id: reply.listingID, archive: true)
                return reply
            }
        }

        func delete(sourceID: String, root: String, targets: [HostDeleteTarget]) async throws(HostError) -> [HostDeleteOutcome] {
            try await HostError.across {
                let broker = try admitted()
                guard let server = broker.servers[sourceID], RemoteFileRules.validPath(root), !targets.isEmpty,
                      targets.count <= RemoteFileRules.maximumBatchAssets, Set(targets.map(\.path)).count == targets.count else {
                    throw HostError("Invalid deletion selection.")
                }
                if limited.contains(sourceID) || targets.contains(where: { broker.listings[$0.listingID]?.sftp != nil }) {
                    return try await broker.sftpDelete(self, sourceID, server, root, targets)
                }
                var batch: [HostAssetInput] = []
                for target in targets {
                    guard let listing = broker.listings[target.listingID], listing.session == id, listing.sourceID == sourceID,
                          let entry = listing.entry(target.path), !entry.directory,
                          broker.kinds.archivedWithCompanions(name: entry.name), entry.path.isPath(inside: root) else {
                        throw HostError(RemoteFileBroker.staleDelete, reason: .staleDelete)
                    }
                    var asset = HostAssetInput(action: "delete", root: root)
                    asset.members = [entry] + (broker.groups(target.listingID)?[entry.path] ?? [])
                    asset.recordID = target.recordID
                    batch.append(asset)
                }
                var input = HostAssetInput(action: "deleteBatch", root: root); input.batch = batch
                return try await broker.run(self, on: sourceID) { service in
                    guard let outcomes = try await service.readerAsset(server: server, input: input).outcomes else {
                        throw HostError("Deletion result unavailable. Refresh to check which files remain.")
                    }
                    return outcomes
                }
            }
        }

        func upload(_ file: URL, sourceID: String, folder: String, replacing: Bool,
                    progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws(HostError) {
            try await HostError.across {
                let broker = try admitted()
                guard let server = broker.servers[sourceID], RemoteFileRules.validPath(folder), file.isFileURL, file.path.hasPrefix("/") else {
                    throw RemoteFileError.invalidUploadSource
                }
                guard broker.listed(id, sourceID, folder, directory: true) != nil else {
                    throw HostError("Refresh this remote folder before uploading.", reason: .staleUpload)
                }
                let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
                try await broker.run(self, on: sourceID) { service in
                    do {
                        try await service.uploadWithProgress(server: server, localFile: file, remoteDirectory: folder,
                                                             replaceExisting: replacing) { progress($0.completedBytes, $0.totalBytes) }
                    } catch RemoteFileError.uploadConflict {
                        // The reader asks before replacing by this reason, not by the words.
                        throw HostError(RemoteFileRules.uploadConflict, reason: .uploadConflict)
                    }
                    if let size { progress(size, size) }
                }
            }
        }

        /// The service stages beside the destination and moves the copy into place only when it is whole, so a
        /// cancelled or failed copy leaves nothing behind.
        func download(sourceID: String, path: String, directory: Bool, to destination: URL,
                      progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws(HostError) {
            try await HostError.across {
                let broker = try admitted()
                guard let server = broker.servers[sourceID], RemoteFileRules.validPath(path), destination.isFileURL,
                      destination.path.hasPrefix("/"), destination.path != "/" else {
                    throw HostError("Choose a remote file or folder to download.")
                }
                guard let entry = broker.listed(id, sourceID, path, directory: directory) else {
                    throw HostError(RemoteFileBroker.staleDownload, reason: .staleDownload)
                }
                let total: Int64? = directory ? nil : entry.size
                let remote = RemoteFileEntry(name: path == "/" ? "/" : (path as NSString).lastPathComponent, path: path,
                                             kind: directory ? .directory : .file, size: total, modificationText: entry.modified)
                try await broker.run(self, on: sourceID) { service in
                    try await service.download(server: server, entry: remote, to: destination) { progress($0, total) }
                    if let done = total ?? (try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) {
                        progress(done, total)
                    }
                }
            }
        }

        /// Add SSH Host, with the checks of RelayBar's own.
        func addHost(name: String, sshHost: String) throws(HostError) -> HostSource {
            try HostError.acrossNow {
                let broker = try admitted()
                return broker.source(try broker.catalog.add(name: name, sshHost: sshHost))
            }
        }

        func removeHost(sourceID: String) throws(HostError) {
            try HostError.acrossNow {
                let broker = try admitted()
                guard let server = broker.servers[sourceID], let saved = broker.catalog.savedServerID(for: server) else {
                    throw HostError("Choose a saved host.")
                }
                broker.catalog.removeSavedServer(id: saved)
            }
        }

        func recordOpen(sourceID: String, path: String) throws(HostError) {
            try HostError.acrossNow {
                let broker = try admitted()
                guard let server = broker.servers[sourceID], RemoteFileRules.validPath(path),
                      broker.listed(id, sourceID, path, directory: true) != nil else {
                    throw HostError("Open the remote folder before recording it.")
                }
                broker.catalog.recordSuccessfulOpen(server, path: path)
            }
        }

        func removeRecent(id: UUID) throws(HostError) { try HostError.acrossNow { try admitted().catalog.removeRecentLocation(id: id) } }

        func clearRecents() throws(HostError) { try HostError.acrossNow { try admitted().catalog.clearRecentLocations() } }

        func names(libraryID: UUID) async throws(HostError) -> HostNames {
            try await HostError.across {
                guard let names = try await review(libraryID, action: "names").names else { throw HostError("Invalid host index.") }
                return names
            }
        }

        func search(libraryID: UUID, query: String) async throws(HostError) -> HostSearchResult {
            try await HostError.across {
                guard !query.isEmpty, query.utf8.count <= 4096 else { throw HostError("Enter a shorter search.") }
                guard let result = try await review(libraryID, action: "search", { $0.query = query }).search else {
                    throw HostError("Invalid remote search results.")
                }
                return result
            }
        }

        func searchFiles(libraryID: UUID) async throws(HostError) -> HostSearchFiles {
            try await HostError.across {
                guard let files = try await review(libraryID, action: "searchFiles").files else {
                    throw HostError("Invalid remote search files.")
                }
                return files
            }
        }

        func searchRead(libraryID: UUID, reads: [HostSearchRead]) async throws(HostError) -> [HostSearchReadReply] {
            try await HostError.across {
                let reply = try await review(libraryID, action: "searchRead") { input in
                    guard (1...64).contains(reads.count),
                          reads.allSatisfy({ RemoteFileRules.validPath($0.path) && $0.path.isPath(inside: input.root)
                              && !ReaderReservedNames.isReserved(path: $0.path) && $0.size >= 0 && $0.modified >= 0 }) else {
                        throw HostError("Invalid search read.")
                    }
                    input.reads = reads
                }
                guard let replies = reply.reads, replies.count == reads.count else { throw HostError("Invalid remote search read.") }
                return replies
            }
        }

        func comments(libraryID: UUID, document: String, text: String?, expected: String?) async throws(HostError) -> HostComments {
            try await HostError.across {
                let reply = try await review(libraryID, action: text == nil ? "readComments" : "saveComments") { input in
                    guard RemoteFileRules.validPath(document), document.isPath(inside: input.root),
                          !ReaderReservedNames.isReserved(path: document),
                          PreviewFileTypes.commentDocuments.contains((document as NSString).pathExtension.lowercased()) else {
                        throw HostError("Choose a document inside the opened library.")
                    }
                    input.document = document
                    guard let text else { return }
                    guard text.utf8.count <= 1024 * 1024, let expected,
                          expected == "none" || (expected.utf8.count == 64 && expected.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }))
                    else { throw HostError("Invalid comments file or fingerprint.") }
                    input.commentText = text
                    input.fingerprint = expected
                }
                guard let comments = reply.comments else { throw HostError("Invalid remote comments response.") }
                return comments
            }
        }

        /// A helper action in a library this session opened.
        private func review(_ libraryID: UUID, action: String,
                            _ fill: (inout HostAssetInput) throws -> Void = { _ in }) async throws -> HostAssetResult {
            let broker = try admitted()
            guard let library = broker.libraries[libraryID], library.session == id, broker.servers[library.sourceID] != nil else {
                throw HostError("Reopen the remote library and try again.")
            }
            var input = HostAssetInput(action: action, root: library.root)
            try fill(&input)
            return try await broker.helper(self, library.sourceID, input)
        }
    }

    // MARK: Hosts without Python 3

    /// Delete on a host with no Python 3: each regular file of an item's group is checked with an SFTP stat against
    /// what `ls -la` printed, then removed with `sftp rm`; a file with no companions has only the delete's own check.
    /// A folder, or an item whose check fails, is reported on its own and left.
    private func sftpDelete(_ session: Session, _ sourceID: String, _ server: RemoteServer, _ root: String,
                            _ targets: [HostDeleteTarget]) async throws -> [HostDeleteOutcome] {
        struct Item { let path: String; var members: [RemoteFileEntry] = []; var refusal: String? }
        var items: [Item] = []
        for target in targets {
            guard let listing = listings[target.listingID], listing.session == session.id, listing.sourceID == sourceID, let sftp = listing.sftp,
                  let entry = listing.entry(target.path),
                  entry.path.isPath(inside: root) else {
                throw HostError(Self.staleDelete, reason: .staleDelete)
            }
            guard target.recordID == nil else { throw HostError("Invalid deletion selection.") }
            if entry.directory {
                items.append(Item(path: entry.path, refusal: "The folder was not deleted. Only listed regular files can be deleted."))
                continue
            }
            let members = ([entry] + (groups(target.listingID)?[entry.path] ?? [])).map { sftp[$0.path.pathKey] }
            if members.contains(where: { $0?.kind != .file }) {
                items.append(Item(path: entry.path, refusal: Self.staleDelete))
            } else { items.append(Item(path: entry.path, members: members.compactMap { $0 })) }
        }
        return try await run(session, on: sourceID) { service in
            var outcomes: [HostDeleteOutcome] = []
            for item in items {
                try Task.checkCancellation()
                if let refusal = item.refusal { outcomes.append(HostDeleteOutcome(path: item.path, error: refusal)); continue }
                var deleted: [String] = []
                do {
                    // The whole group is checked before any of it is removed. A file on its own is checked once,
                    // by the delete itself.
                    if item.members.count > 1 {
                        for member in item.members {
                            try await Self.sftpUnchanged(service, server, member, changed: RemoteFileError.deleteTargetChanged)
                        }
                    }
                    for member in item.members {
                        try await service.delete(server: server, entry: member)
                        deleted.append(member.path)
                    }
                    outcomes.append(HostDeleteOutcome(path: item.path))
                } catch RemoteFileError.connectionsInUse {
                    // The connection is held for the whole call once had, so this comes before anything is deleted:
                    // the call is refused as busy, as a host beyond the eighth was.
                    throw RemoteFileError.connectionsInUse
                } catch {
                    let already = deleted.isEmpty ? "" : "; already deleted: " + deleted.joined(separator: ", ")
                    outcomes.append(HostDeleteOutcome(path: item.path, error: error.localizedDescription + already))
                }
            }
            return outcomes
        }
    }

    /// A folder listed over SFTP alone, as the helper would list it: regular files and folders, with ISO times and
    /// within the same 10,000-entry limit. Each entry as `ls -la` printed it is kept for the checks that follow.
    nonisolated private static func sftpListing(_ service: any RemoteFileServing, _ server: RemoteServer,
                                                _ path: String) async throws -> ([HostEntry], [PathKey: RemoteFileEntry]) {
        let listed: [RemoteFileEntry]
        do { listed = try await service.list(server: server, path: path) }
        catch let error as RemoteFileError where error == .tooManyEntries {
            throw HostError("This folder exceeds 10,000 entries. Open a smaller folder.")
        }
        guard listed.count <= PreviewLimits.entries else { throw HostError("This folder exceeds 10,000 entries. Open a smaller folder.") }
        let kept = listed.filter { $0.kind != .symbolicLink }
        let dates = SFTPListingParser.ListingDates()
        return (kept.map { hostEntry($0, dates) }, Dictionary(kept.map { ($0.path.pathKey, $0) }, uniquingKeysWith: { first, _ in first }))
    }
    nonisolated private static func hostEntry(_ entry: RemoteFileEntry, _ dates: SFTPListingParser.ListingDates) -> HostEntry {
        // The listing's date is kept as a date, to the second its text gives.
        let date = dates.date(entry.modificationText).map { Date(timeIntervalSince1970: ($0.timeIntervalSince1970).rounded(.down)) }
        return HostEntry(name: entry.name, path: entry.path, directory: entry.isDirectory, size: entry.isDirectory ? 0 : entry.size ?? 0,
                         modified: date?.formatted(.iso8601) ?? "", date: date)
    }
    /// The SFTP stat that stands in for the helper's: the file is still a regular file of the size and time listed.
    nonisolated private static func sftpUnchanged(_ service: any RemoteFileServing, _ server: RemoteServer, _ listed: RemoteFileEntry,
                                                  changed: any Error = HostError("File changed. Refresh the folder and retry.")) async throws {
        guard let current = try await service.statFile(server: server, path: listed.path), current.kind == .file,
              current.size == listed.size, current.modificationText == listed.modificationText else { throw changed }
    }
    /// An original the reader asked for, alone in a new private folder: the local file is the requested file's own
    /// name, one path component, so a name from a host's reply can never place it elsewhere, and the caller removes
    /// exactly that folder. Only `maximumBytes` bounds it. `temporary` is where the folder is made.
    nonisolated static func original(_ service: any RemoteFileServing, server: RemoteServer, entry: RemoteFileEntry,
                                     maximumBytes: Int64, in temporary: URL = FileManager.default.temporaryDirectory,
                                     progress: @escaping @Sendable (Int64) -> Void) async throws -> URL {
        guard RemoteFileRules.validName(entry.name), entry.name.isSamePath((entry.path as NSString).lastPathComponent) else {
            throw RemoteFileError.invalidPath
        }
        if let size = entry.size, size > maximumBytes { throw RemoteFileError.previewTooLarge }
        let directory = temporary.appendingPathComponent("RelayBarPreview-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let destination = directory.appendingPathComponent(entry.name)
        do {
            try await service.download(server: server, entry: entry, to: destination, maximumBytes: maximumBytes, progress: progress)
            return destination
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }
    /// Document resources on a host with no Python 3: an SFTP stat of each. A missing file is left out, as the helper
    /// leaves it out; anything else that is not a regular file is an error, except a comments file.
    nonisolated private static func sftpStats(_ service: any RemoteFileServing, _ server: RemoteServer,
                                              _ paths: [String]) async throws -> [HostEntry] {
        let dates = SFTPListingParser.ListingDates()
        var entries: [HostEntry] = []
        for path in paths {
            try Task.checkCancellation()
            do {
                guard let entry = try await service.statFile(server: server, path: path), entry.kind == .file else {
                    throw HostError("Only regular files are supported.")
                }
                entries.append(hostEntry(entry, dates))
            } catch RemoteFileError.notFound {
                continue
            } catch {
                if ReaderReservedNames.isReserved(path: path) { continue }
                throw error
            }
        }
        return entries
    }
    nonisolated static func companionGroups(_ entries: [HostEntry]) -> [String: [HostEntry]] {
        let files = entries.filter { !$0.directory }
        let byPath = Dictionary(files.map { ($0.path.pathKey, $0) }, uniquingKeysWith: { first, _ in first })
        let media = files.filter { AssetCompanionNames.isMedia($0.path) }.map(\.path)
        return AssetCompanionNames.groups(media: media, files: files.map(\.path)).mapValues { $0.compactMap { byPath[$0.pathKey] } }
    }
}
