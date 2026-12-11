import Darwin
import Foundation

/// Owns the foreground OpenSSH multiplexing masters for the reader's requests: one per connection identity, at most
/// `capacity` of them. A host beyond that evicts the least recently used master that no operation holds; when every
/// master is held or still starting, the new host is refused as busy (`RemoteFileError.connectionsInUse`) and nothing
/// is started. SFTP operations remain independent children; this object only removes their repeated connection and
/// authentication setup.
final class RemoteFileSSHSession: @unchecked Sendable {
    private final class FileManagerBox: @unchecked Sendable {
        let value: FileManager

        init(_ value: FileManager) {
            self.value = value
        }
    }

    private final class ErrorBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private let limit: Int
        private var data = Data()

        init(limit: Int) {
            self.limit = limit
        }

        func append(_ newData: Data) {
            guard !newData.isEmpty else { return }
            lock.lock()
            data.append(newData)
            if data.count > limit {
                data = data.suffix(limit)
            }
            lock.unlock()
        }

        var text: String {
            lock.lock()
            defer { lock.unlock() }
            return String(data: data, encoding: .utf8) ?? ""
        }
    }

    private final class Master: @unchecked Sendable {
        let id = UUID()
        let identity: RemoteServer.ConnectionIdentity
        let process: Process
        let directory: URL
        let socket: URL
        let errorPipe: Pipe
        let errorBuffer: ErrorBuffer
        let children: DispatchGroup
        var isReady = false
        /// Operations holding this master's socket; a held master is never evicted.
        var holds = 0
        /// When it was last handed out, for least-recently-used eviction.
        var lastUse: UInt64 = 0

        private let cleanupLock = NSLock()
        private var didCleanUp = false

        init(
            identity: RemoteServer.ConnectionIdentity,
            process: Process,
            directory: URL,
            socket: URL,
            errorPipe: Pipe,
            errorBuffer: ErrorBuffer,
            children: DispatchGroup
        ) {
            self.identity = identity
            self.process = process
            self.directory = directory
            self.socket = socket
            self.errorPipe = errorPipe
            self.errorBuffer = errorBuffer
            self.children = children
            children.enter()
        }

        func stop(
            forceAfter delay: TimeInterval,
            signalProcess: @escaping @Sendable (pid_t, Int32) -> Int32
        ) {
            guard process.isRunning else { return }
            let processIdentifier = process.processIdentifier
            process.terminate()
            DispatchQueue.global(qos: .utility).asyncAfter(
                deadline: .now() + delay
            ) { [weak process] in
                guard
                    let process,
                    process.isRunning,
                    process.processIdentifier == processIdentifier
                else {
                    return
                }
                _ = signalProcess(processIdentifier, SIGKILL)
            }
        }

        func cleanupAfterExit(fileManager: FileManager) -> String {
            cleanupLock.lock()
            guard !didCleanUp else {
                cleanupLock.unlock()
                return errorBuffer.text
            }
            didCleanUp = true
            cleanupLock.unlock()

            process.terminationHandler = nil
            errorPipe.fileHandleForReading.readabilityHandler = nil
            errorBuffer.append(errorPipe.fileHandleForReading.readDataToEndOfFile())
            try? errorPipe.fileHandleForReading.close()
            try? errorPipe.fileHandleForWriting.close()
            SSHMaster.removeControlFolder(directory, fileManager: fileManager)
            children.leave()
            return errorBuffer.text
        }

        func cleanupAfterLaunchFailure(fileManager: FileManager) {
            cleanupLock.lock()
            guard !didCleanUp else {
                cleanupLock.unlock()
                return
            }
            didCleanUp = true
            cleanupLock.unlock()

            process.terminationHandler = nil
            errorPipe.fileHandleForReading.readabilityHandler = nil
            try? errorPipe.fileHandleForReading.close()
            try? errorPipe.fileHandleForWriting.close()
            SSHMaster.removeControlFolder(directory, fileManager: fileManager)
            children.leave()
        }
    }

    private final class WaiterRequest: @unchecked Sendable {
        let id = UUID()
        private let lock = NSLock()
        private var cancelled = false

        func cancel() {
            lock.lock()
            cancelled = true
            lock.unlock()
        }

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }
    }

    private struct Waiter {
        let request: WaiterRequest
        let identity: RemoteServer.ConnectionIdentity
        /// Whether the master is held for the caller from the moment it is handed out.
        let holding: Bool
        let continuation: CheckedContinuation<URL, Error>
    }

    private let queue = DispatchQueue(label: "RelayBar.RemoteFileSSHSession")
    private let fileManager: FileManager
    private let executableURL: URL
    private let temporaryDirectory: URL
    private let processEnvironment: [String: String]?
    private let startupPollCount: Int
    private let startupPollInterval: TimeInterval
    private let forceStopDelay: TimeInterval
    private let signalProcess: @Sendable (pid_t, Int32) -> Int32
    private let errorOutputLimit: Int

    private var masters: [RemoteServer.ConnectionIdentity: Master] = [:]
    private let capacity: Int
    private var useClock: UInt64 = 0
    private let children = DispatchGroup()
    private var waiters: [Waiter] = []

    init(
        executableURL: URL = URL(fileURLWithPath: "/usr/bin/ssh"),
        fileManager: FileManager = .default,
        temporaryDirectory: URL? = nil,
        processEnvironment: [String: String]? = nil,
        startupPollCount: Int = 2_400,
        startupPollInterval: TimeInterval = 0.05,
        forceStopDelay: TimeInterval = 2,
        errorOutputLimit: Int = 16 * 1_024,
        capacity: Int = 8,
        signalProcess: @escaping @Sendable (pid_t, Int32) -> Int32 = {
            Darwin.kill($0, $1)
        }
    ) {
        self.capacity = max(1, capacity)
        self.executableURL = executableURL
        self.fileManager = fileManager
        self.temporaryDirectory = temporaryDirectory ?? fileManager.temporaryDirectory
        self.processEnvironment = processEnvironment
        self.startupPollCount = startupPollCount
        self.startupPollInterval = startupPollInterval
        self.forceStopDelay = forceStopDelay
        self.errorOutputLimit = errorOutputLimit
        self.signalProcess = signalProcess
    }

    deinit {
        for master in masters.values {
            master.stop(forceAfter: forceStopDelay, signalProcess: signalProcess)
        }
    }

    /// The masters one operation has been handed, held until it ends.
    private final class Holds: @unchecked Sendable {
        private let lock = NSLock()
        private var taken: [(RemoteServer.ConnectionIdentity, URL)] = []
        func add(_ identity: RemoteServer.ConnectionIdentity, _ socket: URL) {
            lock.lock(); taken.append((identity, socket)); lock.unlock()
        }
        func drain() -> [(RemoteServer.ConnectionIdentity, URL)] {
            lock.lock(); defer { taken.removeAll(); lock.unlock() }
            return taken
        }
    }
    @TaskLocal private static var holds: Holds?

    /// Runs `body` as one operation: every master it is handed is held until it returns, so that no other host evicts
    /// it between the operation's steps. Nothing connects until the operation asks.
    @MainActor func holding<Value>(_ body: @MainActor () async throws -> Value) async throws -> Value {
        let holds = Holds()
        defer {
            let taken = holds.drain()
            queue.async { [self] in for (identity, socket) in taken { release(identity, socket: socket) } }
        }
        return try await Self.$holds.withValue(holds) { try await body() }
    }

    /// The host's master socket, held for the operation that asks, if one is running.
    func controlSocket(for server: RemoteServer) async throws -> URL {
        guard let holds = Self.holds else { return try await controlSocket(for: server, holding: false) }
        let socket = try await controlSocket(for: server, holding: true)
        holds.add(server.connectionIdentity, socket)
        return socket
    }

    private func controlSocket(for server: RemoteServer, holding: Bool) async throws -> URL {
        let request = WaiterRequest()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            let socket = try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<URL, Error>) in
                queue.async { [self] in
                    enqueue(
                        server: server,
                        request: request,
                        holding: holding,
                        continuation: continuation
                    )
                }
            }
            do { try Task.checkCancellation() } catch {
                if holding { queue.async { [self] in release(server.connectionIdentity, socket: socket) } }
                throw error
            }
            return socket
        } onCancel: { [self, request] in
            request.cancel()
            queue.async { [self, request] in
                cancelWaiter(request)
            }
        }
    }

    /// Signals synchronously so closing the window cannot leave a master
    /// accepting new channels. Reaping and directory cleanup finish from the
    /// process termination callback without blocking the main actor.
    func shutdown() {
        queue.sync { [self] in
            for identity in Array(masters.keys) { retire(identity, error: CancellationError()) }
            resumeAllWaiters(throwing: CancellationError())
        }
    }

    func shutdownAndWait() async {
        shutdown()
        await withCheckedContinuation { continuation in
            children.notify(queue: .global(qos: .utility)) { continuation.resume() }
        }
    }

    static func masterArguments(
        for server: RemoteServer,
        controlSocket: URL
    ) throws -> [String] {
        guard
            SSHArgumentPolicy.isValidHostTarget(server.sshHost),
            SSHArgumentPolicy.areAdditionalArgumentsSafe(server.additionalArguments)
        else {
            throw RemoteFileError.invalidConnection
        }

        // No agent and no X11 forwarding: the master carries only SFTP and helper sessions.
        return SSHMaster.arguments(controlSocket: controlSocket, flags: ["-a", "-x"],
                                   additionalArguments: server.additionalArguments, host: server.sshHost)
    }

    private func enqueue(
        server: RemoteServer,
        request: WaiterRequest,
        holding: Bool,
        continuation: CheckedContinuation<URL, Error>
    ) {
        if request.isCancelled {
            continuation.resume(throwing: CancellationError())
            return
        }
        let identity = server.connectionIdentity
        let waiter = Waiter(request: request, identity: identity, holding: holding, continuation: continuation)
        if let master = masters[identity] {
            if
                master.isReady,
                master.process.isRunning,
                fileManager.fileExists(atPath: master.socket.path)
            {
                touch(master)
                if holding { master.holds += 1 }
                continuation.resume(returning: master.socket)
                return
            }
            if master.isReady {
                // A ready master whose process or socket disappeared is stale.
                // The user action that discovered that state owns the restart;
                // termination itself never creates a reconnect loop.
                masters[identity] = nil
                master.stop(
                    forceAfter: forceStopDelay,
                    signalProcess: signalProcess
                )
                waiters.append(waiter)
                startMaster(for: server)
                return
            }
            waiters.append(waiter)
            return
        }

        makeRoom()
        guard masters.count < capacity else {
            continuation.resume(throwing: RemoteFileError.connectionsInUse)
            return
        }
        waiters.append(waiter)
        startMaster(for: server)
    }

    /// Stops the least recently used masters that are ready and held by nothing until there is room for one more. A
    /// master still starting or in use is kept, so there may be no room.
    private func makeRoom() {
        let limit = capacity - 1
        while masters.count > limit, let idle = masters.values
            .filter({ master in master.isReady && master.holds == 0 && !waiters.contains { $0.identity == master.identity } })
            .min(by: { $0.lastUse < $1.lastUse }) {
            masters[idle.identity] = nil
            idle.stop(forceAfter: forceStopDelay, signalProcess: signalProcess)
        }
    }

    private func touch(_ master: Master) {
        useClock += 1
        master.lastUse = useClock
    }

    private func release(_ identity: RemoteServer.ConnectionIdentity, socket: URL) {
        guard let master = masters[identity], master.socket == socket, master.holds > 0 else { return }
        master.holds -= 1
    }

    private func cancelWaiter(_ request: WaiterRequest) {
        guard let index = waiters.firstIndex(where: {
            $0.request.id == request.id
        }) else {
            return
        }
        let waiter = waiters.remove(at: index)
        waiter.continuation.resume(throwing: CancellationError())
    }

    private func startMaster(for server: RemoteServer) {
        do {
            let locations = try makeControlLocations()
            let arguments = try Self.masterArguments(
                for: server,
                controlSocket: locations.socket
            )
            let process = Process()
            let errorPipe = Pipe()
            let errorBuffer = ErrorBuffer(limit: errorOutputLimit)
            process.executableURL = executableURL
            process.arguments = arguments
            process.environment = mergedEnvironment
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = errorPipe
            errorPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if !data.isEmpty {
                    errorBuffer.append(data)
                }
            }

            let identity = server.connectionIdentity
            let master = Master(
                identity: identity,
                process: process,
                directory: locations.directory,
                socket: locations.socket,
                errorPipe: errorPipe,
                errorBuffer: errorBuffer,
                children: children
            )
            let cleanupFileManager = FileManagerBox(fileManager)
            process.terminationHandler = {
                [weak self, master, cleanupFileManager] process in
                guard let self else {
                    _ = master.cleanupAfterExit(
                        fileManager: cleanupFileManager.value
                    )
                    return
                }
                self.queue.async {
                    [weak self, master, cleanupFileManager] in
                    guard let self else {
                        _ = master.cleanupAfterExit(
                            fileManager: cleanupFileManager.value
                        )
                        return
                    }
                    self.masterDidExit(
                        master,
                        status: process.terminationStatus
                    )
                }
            }
            masters[identity] = master
            touch(master)

            do {
                try process.run()
            } catch {
                masters[identity] = nil
                master.cleanupAfterLaunchFailure(fileManager: fileManager)
                resumeWaiters(for: identity, throwing: error)
                return
            }
            pollForReadiness(master: master, attempt: 0)
        } catch {
            resumeWaiters(for: server.connectionIdentity, throwing: error)
        }
    }

    private func pollForReadiness(master: Master, attempt: Int) {
        guard masters[master.identity] === master else { return }
        if
            master.process.isRunning,
            fileManager.fileExists(atPath: master.socket.path)
        {
            master.isReady = true
            resumeWaiters(for: master.identity, returning: master.socket)
            return
        }
        if !master.process.isRunning {
            masterDidExit(master, status: master.process.terminationStatus)
            return
        }
        guard attempt < startupPollCount else {
            masters[master.identity] = nil
            resumeWaiters(for: master.identity, throwing: RemoteFileError.connectionSessionUnavailable)
            master.stop(forceAfter: forceStopDelay, signalProcess: signalProcess)
            return
        }
        queue.asyncAfter(deadline: .now() + startupPollInterval) { [self, master] in
            pollForReadiness(master: master, attempt: attempt + 1)
        }
    }

    private func masterDidExit(_ master: Master, status: Int32) {
        let errorOutput = master.cleanupAfterExit(fileManager: fileManager)
        guard masters[master.identity] === master else { return }
        masters[master.identity] = nil
        guard !master.isReady || waiters.contains(where: { $0.identity == master.identity }) else { return }
        let failure = SFTPRemoteFileService.failure(from: errorOutput)
        resumeWaiters(
            for: master.identity,
            throwing: RemoteFileError.commandFailed(
                status == 0 && failure == .unexplained
                    ? "The SSH connection closed before it was ready."
                    : failure.message
            )
        )
    }

    private func retire(_ identity: RemoteServer.ConnectionIdentity, error: Error) {
        resumeWaiters(for: identity, throwing: error)
        guard let master = masters.removeValue(forKey: identity) else { return }
        master.stop(forceAfter: forceStopDelay, signalProcess: signalProcess)
    }

    private func resumeWaiters(for identity: RemoteServer.ConnectionIdentity, returning socket: URL) {
        let pending = waiters.filter { $0.identity == identity }
        waiters.removeAll { $0.identity == identity }
        if let master = masters[identity], !pending.isEmpty {
            touch(master)
            master.holds += pending.filter(\.holding).count
        }
        for waiter in pending {
            waiter.continuation.resume(returning: socket)
        }
    }

    private func resumeWaiters(for identity: RemoteServer.ConnectionIdentity, throwing error: Error) {
        let pending = waiters.filter { $0.identity == identity }
        waiters.removeAll { $0.identity == identity }
        for waiter in pending {
            waiter.continuation.resume(throwing: error)
        }
    }

    private func resumeAllWaiters(throwing error: Error) {
        let pending = waiters
        waiters.removeAll()
        for waiter in pending {
            waiter.continuation.resume(throwing: error)
        }
    }

    private func makeControlLocations() throws -> (directory: URL, socket: URL) {
        do { return try SSHMaster.makeControlFolder(in: temporaryDirectory, fileManager: fileManager) }
        catch { throw RemoteFileError.connectionSessionUnavailable }
    }

    private var mergedEnvironment: [String: String] {
        guard let processEnvironment else {
            return ProcessInfo.processInfo.environment
        }
        return ProcessInfo.processInfo.environment.merging(processEnvironment) {
            _, override in override
        }
    }
}
