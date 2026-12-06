import PreviewSupport
import BridgeProtocol
import AssetGrouping
import CryptoKit
import Foundation
import Composition

/// Remote-file authority for the reader. RelayBar keeps the hosts and the SSH work; the reader asks through one
/// session for each opening, and every request is checked here against the listings RelayBar made.
@MainActor
final class FrameBridgeBroker {
    private let work = EffectScope()
    private var retirement: Task<Void, Never>?
    private var stopped = false
    private var servers: [String: RemoteServer] = [:]
    private var services: [String: any RemoteFileServing] = [:]
    private var serviceEffects = EffectScope()
    private var serviceRetirement: Task<Void, Never>?
    private var serviceRetirementID = UUID()
    private struct OpenLibrary {
        let session: UUID?
        let sourceID: String
        let root: String
        let opened: Date
    }
    private var libraries: [UUID: OpenLibrary] = [:]
    private var listings: [UUID: Listing] = [:]
    private var jobs: [UUID: Job] = [:]
    /// Each open session and how to tell it that RelayBar has ended it.
    private var sessions: [UUID: @MainActor (BridgeError) -> Void] = [:]
    private let now: () -> Date
    private let catalog: RemoteServerCatalog
    private let tunnels: () -> [Tunnel]
    private let available: () -> Bool
    private let makeService: () -> any RemoteFileServing
    /// Where fetched originals wait for the reader to take them: a folder of this run inside RelayBar's own caches.
    let transferRoot: URL
    private let cacheRoot: URL
    private var expiryTimer: Timer?
    private struct Listing {
        let sourceID: String; let path: String; let entries: [BridgeEntry]; let date: Date
        /// For a listing made over SFTP alone, on a host with no Python 3: each entry as `ls -la` printed it, which
        /// is what the SFTP checks before a copy or a delete compare against.
        var sftp: [String: RemoteFileEntry]? = nil
    }
    /// Hosts each session found to have no Python 3, as "session|source". The helper is tried again only in a new
    /// session or when the reader asks to recheck (Refresh, Retry).
    private var limitedHosts: Set<String> = []
    private func limitKey(_ sourceID: String, _ session: UUID?) -> String { "\(session?.uuidString ?? "-")|\(sourceID)" }
    private struct Job {
        var task: Task<Void, Never>?
        var response: BridgeResponse
        let date: Date
        var directory: URL?
        /// The session that asked for this work. When the session ends, the job ends with it.
        let session: UUID?
        var waiters: [UUID: CheckedContinuation<Void, Never>] = [:]
    }
    /// Set while a request is being handled, so work it starts is owned by that request's session.
    private var requestingSession: UUID?

    init(catalog: RemoteServerCatalog = .appDefault(),
         tunnels: @escaping () -> [Tunnel] = { [] },
         available: @escaping () -> Bool = { true },
         transferRoot: URL,
         makeService: @escaping () -> any RemoteFileServing = {
             SFTPRemoteFileService(standardOutputLimit: 8 * 1_024 * 1_024)
         },
         now: @escaping () -> Date = Date.init) {
        self.catalog = catalog; self.tunnels = tunnels; self.makeService = makeService
        self.available = available; self.transferRoot = transferRoot
        cacheRoot = transferRoot.appendingPathComponent("Transfers-\(UUID().uuidString)")
        self.now = now
    }

    /// Makes this run's transfer folder and starts expiring stale listings and orphaned jobs.
    func start() throws {
        guard !stopped, expiryTimer == nil else { return }
        try FileManager.default.createDirectory(at: transferRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: false,
                                               attributes: [.posixPermissions: 0o700])
        expiryTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.expire() }
        }
    }

    /// One reader session. `ended` is told once if RelayBar ends it first.
    func openSession(ended: @escaping @MainActor (BridgeError) -> Void) -> UUID {
        let id = UUID()
        sessions[id] = ended
        return id
    }

    /// The reader closed its session: its libraries are forgotten and its work stops now.
    func endSession(_ session: UUID) {
        sessions[session] = nil
        libraries = libraries.filter { $0.value.session != session }
        limitedHosts = limitedHosts.filter { !$0.hasPrefix(session.uuidString + "|") }
        for (id, job) in jobs where job.session == session { release(id) }
    }

    /// Serves one request of a session. A status request for a job still in flight is answered when the job
    /// changes, or after a short interval with its progress, so the reader never polls on a timer.
    func respond(_ request: BridgeRequest, session: UUID) async -> BridgeResponse {
        if request.operation == "status", let id = request.jobID, jobs[id]?.session == session, jobs[id]?.task != nil {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                guard jobs[id] != nil else { continuation.resume(); return }
                let waiter = UUID()
                jobs[id]?.waiters[waiter] = continuation
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(500))
                    self?.jobs[id]?.waiters.removeValue(forKey: waiter)?.resume()
                }
            }
        }
        return handle(request, session: session)
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        expiryTimer?.invalidate(); expiryTimer = nil
        let pending = jobs.values.compactMap(\.task)
        for id in Array(jobs.keys) { release(id) }
        retireServices(waitingFor: pending)
        listings.removeAll(); servers.removeAll(); libraries.removeAll(); limitedHosts.removeAll()
        let ended = sessions.values; sessions.removeAll()
        for notify in ended { notify(BridgeError(Self.closing, sessionFailure: .unavailable)) }
        let root = cacheRoot
        retirement = Task {
            await work.dispose()
            await serviceRetirement?.value
            try? FileManager.default.removeItem(at: root)
        }
    }
    func shutdown() async { stop(); await retirement?.value }
    private static let closing = "RelayBar is closing."
    /// The most one original download may transfer.
    private static let originalLimit: Int64 = Int64(PreviewLimits.original)


    /// A host's id is a digest of how RelayBar reaches it, so it is the same in every session and every run.
    static func sourceID(_ server: RemoteServer) -> String {
        let identity = ([server.sshHost] + server.additionalArguments).map { "\($0.utf8.count):\($0)" }.joined()
        return SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    /// Names a host to the reader and remembers it, so requests may use it.
    func source(_ server: RemoteServer) -> BridgeSource {
        let id = Self.sourceID(server)
        servers[id] = server
        return BridgeSource(id: id, name: server.name)
    }
    private func catalogResponse() -> BridgeResponse {
        var result = BridgeResponse()
        let tunnels = tunnels()
        let servers = catalog.servers(from: tunnels)
        result.sources = servers.map(source)
        result.removableSources = servers.filter { catalog.savedServerID(for: $0) != nil }.map(Self.sourceID)
        result.locations = catalog.recentLocations(from: tunnels).map { location in
            BridgeLocation(id: location.id.uuidString, source: source(location.server), path: location.path)
        }
        return result
    }
    private func service(_ sourceID: String) throws -> any RemoteFileServing {
        if let service = services[sourceID] { return service }
        guard serviceRetirement == nil else { throw BridgeError("Remote viewer is busy. Retry shortly.") }
        if services.count >= 8 {
            guard work.count == 0 else { throw BridgeError("Remote viewer is busy. Retry shortly.") }
            retireServices()
            throw BridgeError("Remote viewer is busy. Retry shortly.")
        }
        let service = makeService()
        try serviceEffects.own { await service.shutdownAndWait() }
        services[sourceID] = service
        return service
    }
    private func retireServices(waitingFor pending: [Task<Void, Never>] = []) {
        let retired = serviceEffects, previous = serviceRetirement
        let token = UUID(); serviceRetirementID = token
        serviceEffects = EffectScope()
        for service in services.values { service.shutdown() }
        services.removeAll()
        serviceRetirement = Task { [weak self] in
            await previous?.value
            for task in pending { await task.value }
            await retired.dispose()
            if self?.serviceRetirementID == token { self?.serviceRetirement = nil }
        }
    }
    func handle(_ request: BridgeRequest, session: UUID? = nil) -> BridgeResponse {
        guard !stopped, available(), session.map({ sessions[$0] != nil }) ?? true else {
            return BridgeResponse(error: Self.closing, sessionFailure: .unavailable)
        }
        requestingSession = session
        defer { requestingSession = nil }
        expire()
        switch request.operation {
        case "catalog": return catalogResponse()
        case "status":
            guard let id = request.jobID, let job = jobs[id], job.session == session else { return BridgeResponse(error: "This request expired. Refresh the remote folder.") }
            return job.response
        case "cancel", "release":
            if let id = request.jobID, jobs[id]?.session == session { release(id) }; return BridgeResponse()
        case "preview", "archive", "delete", "restore", "collection":
            return assetOperation(request)
        case "deleteBatch": return deleteBatch(request)
        case "upload": return upload(request)
        case "download": return download(request)
        case "addHost", "removeHost", "recordOpen", "removeRecent", "clearRecents": return hosts(request)
        case "names", "search", "readComments", "saveComments":
            return review(request, session: session)
        case "documentStat":
            guard let sourceID = request.sourceID, let server = servers[sourceID], let root = request.root,
                  FrameBridgeEnvironment.validPath(root), let paths = request.paths, !paths.isEmpty, paths.count <= PreviewLimits.requests,
                  paths.allSatisfy({ FrameBridgeEnvironment.validPath($0) && $0.hasPrefix(root == "/" ? "/" : root + "/") }),
                  work.count < 4, jobs.count < 32 else {
                return BridgeResponse(error: "Invalid document resources or remote viewer is busy.")
            }
            do {
                let service = try service(sourceID)
                var input = BridgeAssetInput(action: "documentStat", root: root); input.paths = paths
                let key = limitKey(sourceID, session)
                let limited = limitedHosts.contains(key)
                return begin { [weak self] id in
                    do {
                        var result = BridgeAssetResult()
                        if limited { result.entries = try await Self.sftpStats(service, server, paths) }
                        else {
                            do { result = try await service.frameAsset(server: server, input: input) }
                            catch is FrameHelperMissing {
                                self?.limitedHosts.insert(key)
                                result.entries = try await Self.sftpStats(service, server, paths)
                            }
                        }
                        var response = BridgeResponse(); response.asset = result
                        self?.finish(id, response)
                    } catch { self?.finish(id, BridgeResponse(error: error.localizedDescription)) }
                }
            } catch { return BridgeResponse(error: error.localizedDescription) }
        case "list":
            guard let sourceID = request.sourceID, let server = servers[sourceID], let path = request.path,
                  FrameBridgeEnvironment.validPath(path) else { return BridgeResponse(error: "Choose a saved host and an absolute folder path.") }
            guard work.count < 4, jobs.count < 32 else { return BridgeResponse(error: "Remote viewer is busy. Retry shortly.") }
            let key = limitKey(sourceID, session)
            if request.recheck == true { limitedHosts.remove(key) }
            let limited = limitedHosts.contains(key)
            do {
                let service = try service(sourceID)
                return begin { [weak self] id in
                    do {
                        var entries: [BridgeEntry], sftp: [String: RemoteFileEntry]?
                        if limited { (entries, sftp) = try await Self.sftpListing(service, server, path) }
                        else {
                            do {
                                entries = try await service.frameAsset(server: server, input: BridgeAssetInput(action: "list", root: path)).entries ?? []
                                sftp = nil
                            } catch is FrameHelperMissing {
                                self?.limitedHosts.insert(key)
                                (entries, sftp) = try await Self.sftpListing(service, server, path)
                            }
                        }
                        try Task.checkCancellation()
                        guard entries.count <= PreviewLimits.entries else { throw BridgeError("This folder exceeds 10,000 entries. Open a smaller folder.") }
                        guard let self, self.jobs[id] != nil else { return }
                        let listingID = UUID()
                        if self.listings.count >= 32, let oldest = self.listings.min(by: { $0.value.date < $1.value.date })?.key {
                            self.listings.removeValue(forKey: oldest)
                        }
                        self.listings[listingID] = Listing(sourceID: sourceID, path: path, entries: entries, date: .now, sftp: sftp)
                        var response = BridgeResponse(); response.listingID = listingID
                        // Search and comments need the helper, so a host without one opens no library.
                        if sftp != nil { response.limited = true }
                        else if request.openLibrary == true, !path.split(separator: "/").contains(where: { $0.lowercased() == ".frame" }) {
                            response.libraryID = self.openLibrary(sourceID, path, session)
                        }
                        response.entries = entries
                        self.finish(id, response)
                    } catch {
                        var response = BridgeResponse(error: error.localizedDescription)
                        response.resolvedFolder = (error as? BridgeError)?.resolvedFolder
                        self?.finish(id, response)
                    }
                }
            } catch { return BridgeResponse(error: error.localizedDescription) }
        case "fetch":
            // The name becomes a local file name below, so it must be one path component.
            guard let listingID = request.listingID, let listing = listings[listingID], let name = request.name,
                  FrameBridgeEnvironment.validName(name),
                  let entry = listing.entries.first(where: { $0.name == name && !$0.directory && (request.path == nil || $0.path == request.path) }),
                  let server = servers[listing.sourceID] else { return BridgeResponse(error: "Refresh this remote folder before downloading.") }
            guard entry.size >= 0, entry.size <= Self.originalLimit else {
                return BridgeResponse(error: "This file exceeds 100 MiB. Use Export Exact Copy… instead.")
            }
            let size = entry.size
            let listed = listing.sftp?[entry.path]
            guard listing.sftp == nil || listed?.kind == .file else { return BridgeResponse(error: "Refresh this remote folder before downloading.") }
            guard work.count < 4, jobs.count < 32,
                  jobs.values.filter({ $0.directory != nil }).count < 8 else { return BridgeResponse(error: "Remote viewer cache is busy. Retry shortly.") }
            do {
                let service = try service(listing.sourceID)
                return begin(totalBytes: size) { [weak self] id in
                    var temporary: URL?
                    do {
                        // Refresh exact identity before transferring an explicitly requested original.
                        // On a host with no Python 3 the check is an SFTP stat against what `ls -la` printed.
                        var check = BridgeAssetInput(action: "stat", root: listing.path)
                        check.members = [entry]; check.pixels = 0
                        func unchanged() async throws {
                            if let listed { try await Self.sftpUnchanged(service, server, listed) }
                            else { _ = try await service.frameAsset(server: server, input: check) }
                        }
                        try await unchanged()
                        let remoteEntry = listed ?? RemoteFileEntry(name: entry.name, path: entry.path, kind: .file, size: entry.size, modificationText: entry.modified)
                        let file = try await service.prepareOriginal(server: server, entry: remoteEntry,
                                                                     maximumBytes: Self.originalLimit) { bytes in
                            Task { @MainActor in self?.jobs[id]?.response.completedBytes = bytes }
                        }
                        temporary = file.deletingLastPathComponent()
                        defer { if let temporary { try? FileManager.default.removeItem(at: temporary) } }
                        try Task.checkCancellation()
                        try await unchanged()
                        guard let self, self.jobs[id] != nil else { return }
                        let actual = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
                        guard actual.isRegularFile == true, actual.isSymbolicLink != true, Int64(actual.fileSize ?? -1) == size else {
                            throw BridgeError("The remote file changed during download. Refresh and retry.")
                        }
                        let directory = self.cacheRoot.appendingPathComponent(id.uuidString)
                        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
                        self.jobs[id]?.directory = directory
                        // Moved, not copied: the reader takes the file from here the same way.
                        try FileManager.default.moveItem(at: file, to: directory.appendingPathComponent(name))
                        var response = BridgeResponse(); response.completedBytes = size; response.totalBytes = size
                        response.cacheRelativePath = "\(self.cacheRoot.lastPathComponent)/\(id)/\(name)"
                        self.finish(id, response)
                    } catch {
                        if let temporary { try? FileManager.default.removeItem(at: temporary) }
                        self?.finish(id, BridgeResponse(error: error.localizedDescription))
                    }
                }
            } catch { return BridgeResponse(error: error.localizedDescription) }
        default: return BridgeResponse(error: "This bridge operation is not supported.")
        }
    }
    /// Whether RelayBar has listed `path` on that host, as a folder or as an entry of one, within the hour.
    private func listed(_ sourceID: String, _ path: String, directory: Bool) -> BridgeEntry? {
        for listing in listings.values where listing.sourceID == sourceID {
            if directory, listing.path == path {
                return BridgeEntry(name: (path as NSString).lastPathComponent, path: path, directory: true, size: 0, modified: "")
            }
            if let entry = listing.entries.first(where: { $0.path == path && $0.directory == directory }) { return entry }
        }
        return nil
    }

    /// Upload: one regular file on this Mac into a folder RelayBar has listed, through the window's own staged
    /// upload. Its bytes are the job's progress; releasing the job cancels it, and the service removes its staging.
    private func upload(_ request: BridgeRequest) -> BridgeResponse {
        guard let sourceID = request.sourceID, let server = servers[sourceID], let folder = request.path,
              FrameBridgeEnvironment.validPath(folder), let local = request.localPath, local.hasPrefix("/") else {
            return BridgeResponse(error: RemoteFileError.invalidUploadSource.localizedDescription)
        }
        guard listed(sourceID, folder, directory: true) != nil else {
            return BridgeResponse(error: "Refresh this remote folder before uploading.")
        }
        guard work.count < 4, jobs.count < 32 else { return BridgeResponse(error: "Remote viewer is busy. Retry shortly.") }
        let file = URL(fileURLWithPath: local)
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
        do {
            let service = try service(sourceID)
            return begin(totalBytes: size) { [weak self] id in
                do {
                    try await service.uploadWithProgress(server: server, localFile: file, remoteDirectory: folder,
                                                         replaceExisting: request.replace == true) { update in
                        Task { @MainActor in self?.progress(id, update.completedBytes, total: update.totalBytes) }
                    }
                    var response = BridgeResponse(); response.completedBytes = size; response.totalBytes = size
                    self?.finish(id, response)
                } catch { self?.finish(id, BridgeResponse(error: error.localizedDescription)) }
            }
        } catch { return BridgeResponse(error: error.localizedDescription) }
    }

    /// Download: a file or a folder RelayBar has listed, to a place on this Mac, with no size limit. The service
    /// stages beside the destination and moves the copy into place only when it is whole, so a cancelled or failed
    /// copy leaves nothing behind.
    private func download(_ request: BridgeRequest) -> BridgeResponse {
        let directory = request.directory == true
        guard let sourceID = request.sourceID, let server = servers[sourceID], let path = request.path,
              FrameBridgeEnvironment.validPath(path), let local = request.localPath, local.hasPrefix("/"), local != "/" else {
            return BridgeResponse(error: "Choose a remote file or folder to download.")
        }
        guard let entry = listed(sourceID, path, directory: directory) else {
            return BridgeResponse(error: "Refresh this remote folder before downloading.")
        }
        guard work.count < 4, jobs.count < 32 else { return BridgeResponse(error: "Remote viewer is busy. Retry shortly.") }
        let destination = URL(fileURLWithPath: local)
        let total: Int64? = directory ? nil : entry.size
        let remote = RemoteFileEntry(name: path == "/" ? "/" : (path as NSString).lastPathComponent, path: path,
                                     kind: directory ? .directory : .file, size: total, modificationText: entry.modified)
        do {
            let service = try service(sourceID)
            return begin(totalBytes: total) { [weak self] id in
                do {
                    try await service.download(server: server, entry: remote, to: destination) { bytes in
                        Task { @MainActor in self?.progress(id, bytes, total: total) }
                    }
                    var response = BridgeResponse(); response.totalBytes = total
                    response.completedBytes = total ?? (try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
                    self?.finish(id, response)
                } catch { self?.finish(id, BridgeResponse(error: error.localizedDescription)) }
            }
        } catch { return BridgeResponse(error: error.localizedDescription) }
    }

    private func progress(_ id: UUID, _ bytes: Int64, total: Int64?) {
        guard var job = jobs[id], job.task != nil else { return }
        job.response.completedBytes = max(bytes, job.response.completedBytes ?? 0)
        if let total { job.response.totalBytes = total }
        jobs[id] = job
    }

    /// The hosts RelayBar keeps: Add SSH Host with the window's checks, removal of a saved host, and the history
    /// of folders opened, which the start page reads back through the catalog and can remove one at a time or clear.
    private func hosts(_ request: BridgeRequest) -> BridgeResponse {
        switch request.operation {
        case "addHost":
            do {
                let server = try catalog.add(name: request.hostName ?? "", sshHost: request.sshHost ?? "")
                var response = BridgeResponse(); response.sources = [source(server)]
                return response
            } catch { return BridgeResponse(error: error.localizedDescription) }
        case "removeHost":
            guard let sourceID = request.sourceID, let server = servers[sourceID],
                  let saved = catalog.savedServerID(for: server) else { return BridgeResponse(error: "Choose a saved host.") }
            catalog.removeSavedServer(id: saved)
            return BridgeResponse()
        case "removeRecent":
            guard let id = request.recordID else { return BridgeResponse(error: "Invalid remote location catalog.") }
            catalog.removeRecentLocation(id: id)
            return BridgeResponse()
        case "clearRecents":
            catalog.clearRecentLocations()
            return BridgeResponse()
        default:
            guard let sourceID = request.sourceID, let server = servers[sourceID], let path = request.path,
                  FrameBridgeEnvironment.validPath(path), listed(sourceID, path, directory: true) != nil else {
                return BridgeResponse(error: "Open the remote folder before recording it.")
            }
            catalog.recordSuccessfulOpen(server, path: path)
            return BridgeResponse()
        }
    }

    private func openLibrary(_ sourceID: String, _ path: String, _ session: UUID?) -> UUID {
        if let prior = libraries.first(where: { $0.value.session == session && $0.value.sourceID == sourceID && $0.value.root == path }) {
            return prior.key
        }
        if libraries.count >= 32, let oldest = libraries.min(by: { $0.value.opened < $1.value.opened }) { libraries[oldest.key] = nil }
        let id = UUID()
        libraries[id] = OpenLibrary(session: session, sourceID: sourceID, root: path, opened: .now)
        return id
    }

    private func review(_ request: BridgeRequest, session: UUID?) -> BridgeResponse {
        guard let id = request.libraryID, let library = libraries[id], library.session == session,
              let server = servers[library.sourceID] else { return BridgeResponse(error: "Reopen the remote library and try again.") }
        guard work.count < 4, jobs.count < 32 else { return BridgeResponse(error: "Remote viewer is busy. Retry shortly.") }
        var input = BridgeAssetInput(action: request.operation, root: library.root)
        if request.operation == "search" {
            guard let query = request.query, !query.isEmpty, query.utf8.count <= 4096 else { return BridgeResponse(error: "Enter a shorter search.") }
            input.query = query
        } else if request.operation != "names" {
            let prefix = library.root == "/" ? "/" : library.root + "/"
            guard let path = request.path, FrameBridgeEnvironment.validPath(path), path.hasPrefix(prefix),
                  path.utf8.count > prefix.utf8.count,
                  !path.split(separator: "/").contains(where: { $0.lowercased() == ".frame" }),
                  PreviewFileTypes.commentDocuments.contains((path as NSString).pathExtension.lowercased()) else {
                return BridgeResponse(error: "Choose a document inside the opened library.")
            }
            input.document = path
            if request.operation == "saveComments" {
                guard let text = request.commentText, text.utf8.count <= 1024 * 1024, let expected = request.fingerprint,
                      expected == "none" || (expected.utf8.count == 64 && expected.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }))
                else { return BridgeResponse(error: "Invalid comments file or fingerprint.") }
                input.commentText = text
                input.fingerprint = expected
            }
        }
        let key = limitKey(library.sourceID, session)
        guard !limitedHosts.contains(key) else { return BridgeResponse(error: FrameRemoteHelper.missingPython) }
        do {
            let service = try service(library.sourceID)
            return begin { [weak self] id in
                do {
                    var reply = BridgeResponse()
                    reply.asset = try await service.frameAsset(server: server, input: input)
                    self?.finish(id, reply)
                } catch {
                    if error is FrameHelperMissing { self?.limitedHosts.insert(key) }
                    self?.finish(id, BridgeResponse(error: error.localizedDescription))
                }
            }
        } catch { return BridgeResponse(error: error.localizedDescription) }
    }

    private func assetOperation(_ request: BridgeRequest) -> BridgeResponse {
        let mutation = ["archive", "delete", "restore"].contains(request.operation)
        guard work.count < 4, jobs.count < 32 else {
            return BridgeResponse(error: "Remote viewer is busy. Retry shortly.")
        }
        let listing = request.listingID.flatMap { listings[$0] }
        guard let sourceID = listing?.sourceID ?? request.sourceID, let server = servers[sourceID],
              let root = request.root ?? listing?.path, FrameBridgeEnvironment.validPath(root) else {
            return BridgeResponse(error: "Refresh this remote folder before downloading.")
        }
        // Preview, archive, restore and the archived collection all need the helper.
        let key = limitKey(sourceID, requestingSession)
        guard listing?.sftp == nil, !limitedHosts.contains(key) else { return BridgeResponse(error: FrameRemoteHelper.missingPython) }
        var input = BridgeAssetInput(action: request.operation, root: root)
        input.recordID = request.recordID
        input.pixels = request.pixels; input.fingerprint = request.fingerprint
        if ["preview", "archive", "delete"].contains(request.operation) {
            guard let listing, let entry = listing.entries.first(where: {
                !$0.directory && $0.name == request.name && (request.path == nil || $0.path == request.path)
            }), AssetCompanionNames.isPrimary(entry.name),
            request.operation != "preview" || AssetCompanionNames.isMedia(entry.name) else {
                return BridgeResponse(error: "Refresh this remote folder before downloading.")
            }
            input.members = [entry] + Self.companions(for: entry, entries: listing.entries)
            if mutation {
                guard entry.path.hasPrefix(root == "/" ? "/" : root + "/") else { return BridgeResponse(error: "Asset is outside this folder.") }
            }
        }
        if request.operation == "restore" && request.recordID == nil { return BridgeResponse(error: "Choose an archived asset.") }
        do {
            let service = try service(sourceID)
            return begin { [weak self] id in
                do {
                    let result = try await service.frameAsset(server: server, input: input)
                    guard let self, self.jobs[id] != nil else { return }
                    var response = BridgeResponse(); response.asset = result
                    if request.operation == "collection", let records = result.records {
                        let listingID = UUID()
                        if self.listings.count >= 32, let oldest = self.listings.min(by: { $0.value.date < $1.value.date })?.key {
                            self.listings.removeValue(forKey: oldest)
                        }
                        self.listings[listingID] = Listing(sourceID: sourceID, path: root,
                            entries: records.flatMap(\.members), date: .now)
                        response.listingID = listingID
                    }
                    self.finish(id, response)
                } catch {
                    if error is FrameHelperMissing { self?.limitedHosts.insert(key) }
                    self?.finish(id, BridgeResponse(error: error.localizedDescription))
                }
            }
        } catch { return BridgeResponse(error: error.localizedDescription) }
    }
    private func deleteBatch(_ request: BridgeRequest) -> BridgeResponse {
        guard let sourceID = request.sourceID, let server = servers[sourceID],
              let root = request.root, FrameBridgeEnvironment.validPath(root),
              let targets = request.targets, !targets.isEmpty,
              targets.count <= FrameBridgeEnvironment.maximumBatchAssets,
              Set(targets.map(\.path)).count == targets.count else {
            return BridgeResponse(error: "Invalid deletion selection.")
        }
        guard work.count < 4, jobs.count < 32 else {
            return BridgeResponse(error: "Remote viewer is busy. Retry shortly.")
        }
        if limitedHosts.contains(limitKey(sourceID, requestingSession))
            || targets.contains(where: { listings[$0.listingID]?.sftp != nil }) {
            return sftpDeleteBatch(sourceID, server, root, targets)
        }
        var batch: [BridgeAssetInput] = []
        var groups: [UUID: [String: [BridgeEntry]]] = [:]
        for target in targets {
            guard let listing = listings[target.listingID], listing.sourceID == sourceID,
                  let entry = listing.entries.first(where: { $0.path == target.path && !$0.directory }),
                  AssetCompanionNames.isPrimary(entry.name),
                  entry.path.hasPrefix(root == "/" ? "/" : root + "/") else {
                return BridgeResponse(error: "Refresh this remote folder before deleting.")
            }
            var asset = BridgeAssetInput(action: "delete", root: root)
            if groups[target.listingID] == nil { groups[target.listingID] = Self.companionGroups(listing.entries) }
            asset.members = [entry] + (groups[target.listingID]?[entry.path] ?? [])
            asset.recordID = target.recordID
            batch.append(asset)
        }
        var input = BridgeAssetInput(action: "deleteBatch", root: root); input.batch = batch
        do {
            let service = try service(sourceID)
            return begin { [weak self] id in
                do {
                    let result = try await service.frameAsset(server: server, input: input)
                    var response = BridgeResponse(); response.asset = result
                    self?.finish(id, response)
                } catch { self?.finish(id, BridgeResponse(error: error.localizedDescription)) }
            }
        } catch { return BridgeResponse(error: error.localizedDescription) }
    }
    /// Delete on a host with no Python 3, as the window deletes: each regular file of an item's group is checked
    /// with an SFTP stat against what `ls -la` printed, then removed with `sftp rm`. A folder, or an item whose check
    /// fails, is reported on its own and left.
    private func sftpDeleteBatch(_ sourceID: String, _ server: RemoteServer, _ root: String,
                                 _ targets: [BridgeDeleteTarget]) -> BridgeResponse {
        struct Item { let path: String; var members: [RemoteFileEntry] = []; var refusal: String? }
        var items: [Item] = []
        var groups: [UUID: [String: [BridgeEntry]]] = [:]
        for target in targets {
            guard let listing = listings[target.listingID], listing.sourceID == sourceID, let sftp = listing.sftp,
                  let entry = listing.entries.first(where: { $0.path == target.path }),
                  entry.path.hasPrefix(root == "/" ? "/" : root + "/") else {
                return BridgeResponse(error: "Refresh this remote folder before deleting.")
            }
            guard target.recordID == nil else { return BridgeResponse(error: "Invalid deletion selection.") }
            if entry.directory {
                items.append(Item(path: entry.path, refusal: "The folder was not deleted. Only listed regular files can be deleted."))
                continue
            }
            if groups[target.listingID] == nil { groups[target.listingID] = Self.companionGroups(listing.entries) }
            let members = ([entry] + (groups[target.listingID]?[entry.path] ?? [])).map { sftp[$0.path] }
            if members.contains(where: { $0?.kind != .file }) {
                items.append(Item(path: entry.path, refusal: "Refresh this remote folder before deleting."))
            } else { items.append(Item(path: entry.path, members: members.compactMap { $0 })) }
        }
        do {
            let service = try service(sourceID)
            return begin { [weak self] id in
                var outcomes: [BridgeDeleteOutcome] = []
                for item in items {
                    guard !Task.isCancelled else { return }
                    if let refusal = item.refusal { outcomes.append(BridgeDeleteOutcome(path: item.path, error: refusal)); continue }
                    var deleted: [String] = []
                    do {
                        // The whole group is checked before any of it is removed.
                        for member in item.members {
                            try await Self.sftpUnchanged(service, server, member, changed: RemoteFileError.deleteTargetChanged)
                        }
                        for member in item.members {
                            try await service.delete(server: server, entry: member)
                            deleted.append(member.path)
                        }
                        outcomes.append(BridgeDeleteOutcome(path: item.path))
                    } catch {
                        let already = deleted.isEmpty ? "" : "; already deleted: " + deleted.joined(separator: ", ")
                        outcomes.append(BridgeDeleteOutcome(path: item.path, error: error.localizedDescription + already))
                    }
                }
                var response = BridgeResponse(); response.asset = BridgeAssetResult(); response.asset?.outcomes = outcomes
                self?.finish(id, response)
            }
        } catch { return BridgeResponse(error: error.localizedDescription) }
    }

    /// A folder listed over SFTP alone, as the helper would list it: regular files and folders, with ISO times and
    /// within the same 10,000-entry limit. Each entry as `ls -la` printed it is kept for the checks that follow.
    nonisolated private static func sftpListing(_ service: any RemoteFileServing, _ server: RemoteServer,
                                                _ path: String) async throws -> ([BridgeEntry], [String: RemoteFileEntry]) {
        let listed: [RemoteFileEntry]
        do { listed = try await service.list(server: server, path: path) }
        catch let error as RemoteFileError where error == .tooManyEntries {
            throw BridgeError("This folder exceeds 10,000 entries. Open a smaller folder.")
        }
        guard listed.count <= PreviewLimits.entries else { throw BridgeError("This folder exceeds 10,000 entries. Open a smaller folder.") }
        let kept = listed.filter { $0.kind != .symbolicLink }
        let dates = SFTPListingParser.ListingDates()
        return (kept.map { bridgeEntry($0, dates) }, Dictionary(kept.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first }))
    }
    nonisolated private static func bridgeEntry(_ entry: RemoteFileEntry, _ dates: SFTPListingParser.ListingDates) -> BridgeEntry {
        BridgeEntry(name: entry.name, path: entry.path, directory: entry.isDirectory, size: entry.isDirectory ? 0 : entry.size ?? 0,
                    modified: dates.date(entry.modificationText)?.formatted(.iso8601) ?? "")
    }
    /// The SFTP stat that stands in for the helper's: the file is still a regular file of the size and time listed.
    nonisolated private static func sftpUnchanged(_ service: any RemoteFileServing, _ server: RemoteServer, _ listed: RemoteFileEntry,
                                                  changed: any Error = BridgeError("File changed. Refresh the folder and retry.")) async throws {
        guard case .file(let current) = try await service.loadPath(server: server, path: listed.path), current.kind == .file,
              current.size == listed.size, current.modificationText == listed.modificationText else { throw changed }
    }
    /// Document resources on a host with no Python 3: an SFTP stat of each. A missing file is left out, as the helper
    /// leaves it out; anything else that is not a regular file is an error, except a comments file.
    nonisolated private static func sftpStats(_ service: any RemoteFileServing, _ server: RemoteServer,
                                              _ paths: [String]) async throws -> [BridgeEntry] {
        let dates = SFTPListingParser.ListingDates()
        var entries: [BridgeEntry] = []
        for path in paths {
            try Task.checkCancellation()
            do {
                guard case .file(let entry) = try await service.loadPath(server: server, path: path), entry.kind == .file else {
                    throw BridgeError("Only regular files are supported.")
                }
                entries.append(bridgeEntry(entry, dates))
            } catch let error as RemoteFileError where error == .commandFailed("The remote path wasn’t found.") {
                continue
            } catch {
                if path.contains("/.frame/comments/") { continue }
                throw error
            }
        }
        return entries
    }
    nonisolated static func companions(for entry: BridgeEntry, entries: [BridgeEntry]) -> [BridgeEntry] {
        companionGroups(entries)[entry.path] ?? []
    }
    nonisolated private static func companionGroups(_ entries: [BridgeEntry]) -> [String: [BridgeEntry]] {
        let files = entries.filter { !$0.directory }
        let byPath = Dictionary(files.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let media = files.filter { AssetCompanionNames.isMedia($0.path) }.map(\.path)
        return AssetCompanionNames.groups(media: media, files: files.map(\.path)).mapValues { $0.compactMap { byPath[$0] } }
    }
    private func begin(totalBytes: Int64? = nil, action: @escaping @MainActor (UUID) async -> Void) -> BridgeResponse {
        let id = UUID()
        var pending = BridgeResponse(); pending.status = "pending"; pending.jobID = id; pending.totalBytes = totalBytes
        jobs[id] = Job(task: nil, response: pending, date: .now, session: requestingSession)
        do { jobs[id]?.task = try work.task { await action(id) } }
        catch { jobs.removeValue(forKey: id); return BridgeResponse(error: "RelayBar is closing.") }
        return pending
    }
    private func finish(_ id: UUID, _ result: BridgeResponse) {
        guard jobs[id] != nil else { return }
        var result = result; result.jobID = id
        jobs[id]?.response = result; jobs[id]?.task = nil
        wake(id)
    }
    private func wake(_ id: UUID) {
        guard let waiters = jobs[id]?.waiters, !waiters.isEmpty else { return }
        jobs[id]?.waiters.removeAll()
        for waiter in waiters.values { waiter.resume() }
    }
    private func release(_ id: UUID) {
        wake(id)
        guard let job = jobs.removeValue(forKey: id) else { return }
        job.task?.cancel()
        if let directory = job.directory { try? FileManager.default.removeItem(at: directory) }
    }
    private func expire() {
        listings = listings.filter { $0.value.date.timeIntervalSinceNow > -3_600 }
        // A session's jobs end with the session. Only work with no session behind it can be orphaned.
        for id in jobs.keys.filter({ jobs[$0]!.session == nil && jobs[$0]!.date.timeIntervalSinceNow < -300 }) { release(id) }
    }
}
