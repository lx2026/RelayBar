import AppKit
import Composition
import Darwin
import Foundation
import os

/// One profile owns its launch generations, retries, controls and retiring children.
@MainActor
final class TunnelProfileRuntime {
    let id: UUID
    var didChange: (() -> Void)?
    private(set) var phase: TunnelPhase = .stopped { didSet { didChange?() } }
    private(set) var runtimePorts: [UUID: Int] = [:] { didSet { didChange?() } }
    private(set) var terminatingSSHProcessCount = 0 { didSet { didChange?() } }
    private(set) var maxRetryAttempts: Int
    private(set) var isClosed = false
    var isRequested: Bool { desiredTunnel != nil }
    var hasManagedResources: Bool {
        masterProcess != nil || retryTask != nil || startupTask != nil || !controlOperations.isEmpty
            || terminatingSSHProcessCount > 0 || work.count > 0 || reapers.count > 0
    }

    private let sshExecutableURL: URL
    private let retryDelayProvider: (Int) -> TimeInterval
    private let monotonicNow: () -> TimeInterval
    private let browserOpener: (URL) -> Void
    private var authorized: Bool { !isClosed }
    private let processEnvironment: [String: String]?
    private let controlOperationTimeout: TimeInterval
    private let processTerminationGracePeriod: TimeInterval
    private let childOutputWasTaken: ChildOutput.TakeHook?
    private let controlOutputLimit = 64 * 1_024
    private let masterErrorOutputLimit = 16 * 1_024
    /// A forwarded Unix socket's path, which ssh binds as given.
    private let localSocketPathLimit = 103
    private let work = EffectScope()
    // Reaping stays admitted until every cancelled child has actually exited.
    private let reapers = EffectScope()

    private var masterProcess: Process?
    private var connectedHostKey: String?
    var hostKey: String? {
        phase == .running && masterProcess?.isRunning == true ? connectedHostKey : nil
    }
    var screenSocket: URL? { hostKey == nil ? nil : controlSocketURL }
    private var terminatingSSHProcesses: Set<ObjectIdentifier> = []
    private var forceTerminationTasks: [ObjectIdentifier: Task<Void, Never>] = [:]
    private var errorPipe: Pipe?
    private var errorBuffer: ChildOutput?
    private var desiredTunnel: Tunnel?
    private var retryAttempt = 0
    private var runningSince: TimeInterval?
    private var retryTask: Task<Void, Never>?
    private var startupTask: Task<Void, Never>?
    private var pendingBrowserURL: URL?
    private var startupFailureMessage: String?
    private var controlDirectory: URL?
    private var controlSocketURL: URL?
    private var ownedLocalSockets: [OwnedSocket] = []
    private var controlOperations: [UUID: ControlOperation] = [:]
    private var launchGeneration: UUID?

    init(id: UUID, sshExecutableURL: URL, maxRetryAttempts: Int,
         retryDelayProvider: @escaping (Int) -> TimeInterval,
         monotonicNow: @escaping () -> TimeInterval,
         browserOpener: @escaping (URL) -> Void,
         processEnvironment: [String: String]?, controlOperationTimeout: TimeInterval,
         processTerminationGracePeriod: TimeInterval,
         childOutputWasTaken: ChildOutput.TakeHook? = nil) {
        self.id = id; self.sshExecutableURL = sshExecutableURL
        self.maxRetryAttempts = maxRetryAttempts; self.retryDelayProvider = retryDelayProvider
        self.monotonicNow = monotonicNow; self.browserOpener = browserOpener
        self.processEnvironment = processEnvironment
        self.controlOperationTimeout = controlOperationTimeout
        self.processTerminationGracePeriod = processTerminationGracePeriod
        self.childOutputWasTaken = childOutputWasTaken
    }

    func invalidate() {
        isClosed = true
        stop(id: id)
        work.invalidate()
    }

    func shutdown() async {
        invalidate()
        await work.dispose()
        // Startup cancellation may still be waiting for a stubborn ssh -O child.
        while terminatingSSHProcessCount > 0 || !controlOperations.isEmpty {
            do { try await Task.sleep(for: .milliseconds(10)) }
            catch { await Task.yield() }
        }
        await reapers.dispose()
    }

    func start(_ tunnel: Tunnel) {
        guard !isClosed, tunnel.id == id else { return }
        guard desiredTunnel == nil, masterProcess == nil else { return }
        guard tunnel.isSafeToRun else {
            phase = .failed(
                "This profile contains an invalid endpoint, conflicting listener, or blocked SSH option."
            )
            return
        }
        if let preflightError = preflightLocalSockets(for: tunnel) {
            phase = .failed(preflightError)
            return
        }

        cancelRetry(for: tunnel.id)
        desiredTunnel = tunnel
        retryAttempt = 0
        runtimePorts = [:]
        launchTunnel(id: tunnel.id)
    }

    func openInBrowser(_ tunnel: Tunnel) {
        guard !isClosed, tunnel.id == id else { return }
        guard let rule = tunnel.rules.first, tunnel.rules.count == 1 else {
            phase = .failed(
                "Only a profile with one local TCP forward can open as an HTTP URL."
            )
            return
        }
        openInBrowser(tunnel, ruleID: rule.id)
    }

    func openInBrowser(_ tunnel: Tunnel, ruleID: UUID) {
        guard !isClosed, tunnel.id == id else { return }
        guard
            tunnel.isSafeToRun,
            let browserURL = tunnel.rules.first(where: { $0.id == ruleID })?.localBrowserURL
        else {
            phase = .failed(
                "This forwarding rule does not provide a local HTTP endpoint."
            )
            return
        }

        pendingBrowserURL = browserURL
        if phase == .running, masterProcess?.isRunning == true {
            openPendingBrowserURL(for: tunnel.id)
        } else if desiredTunnel == nil {
            start(tunnel)
        }
    }

    func stop() { stop(id: id) }

    func setMaxRetryAttempts(_ limit: Int) {
        maxRetryAttempts = min(max(0, limit), TunnelStore.retryLimitRange.upperBound)

        if retryTask != nil {
            guard case .retrying(let attempt, _, let delay, let message) = phase else {
                return
            }
            if attempt > maxRetryAttempts {
                finishAutomaticRetries(for: id, message: message)
            } else {
                // Keep the existing deadline; changing the limit must not
                // shorten backoff or restart the current wait.
                phase = .retrying(
                    attempt: attempt, maxAttempts: maxRetryAttempts,
                    delay: delay, message: message
                )
            }
        }
    }

    /// Makes a scheduled retry now instead of at the end of its backoff, as the same attempt and under
    /// the same checks as the waiting task. Does nothing when no retry is scheduled.
    func retryNow() {
        guard retryTask != nil, case .retrying(let attempt, _, _, _) = phase else { return }
        guard authorized, desiredTunnel != nil else { return }
        cancelRetry(for: id)
        retryAttempt = attempt
        launchTunnel(id: id)
    }

    private func launchTunnel(id: UUID) {
        guard !isClosed, let tunnel = desiredTunnel, masterProcess == nil else { return }

        let generation = UUID()
        launchGeneration = generation
        connectedHostKey = nil
        runtimePorts = [:]
        startupFailureMessage = nil
        cleanupControlDirectory(for: id)
        cleanupOwnedLocalSockets(for: id)

        let controlLocations: (directory: URL, socket: URL)
        do {
            controlLocations = try makeControlLocations()
        } catch {
            scheduleRetry(for: id, message: error.localizedDescription)
            return
        }

        controlDirectory = controlLocations.directory
        controlSocketURL = controlLocations.socket
        let errorOutput = ChildOutput(limit: masterErrorOutputLimit, wasTaken: childOutputWasTaken)
        errorBuffer = errorOutput
        phase = .starting

        let process = Process()
        let errorPipe = Pipe()
        process.executableURL = sshExecutableURL
        process.arguments = masterArguments(
            tunnel: tunnel,
            controlSocket: controlLocations.socket
        )
        process.environment = mergedEnvironment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errorPipe

        let store = self
        let tunnelID = tunnel.id

        // Each launch has its own buffer, so a replaced master's late output cannot reach its successor's.
        errorPipe.fileHandleForReading.readabilityHandler = { handle in
            errorOutput.take(from: handle)
        }

        process.terminationHandler = { finishedProcess in
            let status = finishedProcess.terminationStatus
            DispatchQueue.main.async {
                store.recordSSHProcessTermination(finishedProcess)
                store.processDidExit(
                    id: tunnelID,
                    status: status,
                    process: finishedProcess
                )
            }
        }

        masterProcess = process
        self.errorPipe = errorPipe

        do {
            try process.run()
            errorOutput.childDidStart(process.processIdentifier)
            waitForControlSocket(
                id: id,
                generation: generation,
                process: process,
                socketURL: controlLocations.socket
            )
        } catch {
            cleanupRuntime(for: id, process: process)
            scheduleRetry(for: id, message: error.localizedDescription)
        }
    }

    private func masterArguments(tunnel: Tunnel, controlSocket: URL) -> [String] {
        var options = [
            "-o", "StreamLocalBindMask=\(tunnel.streamLocalSettings.bindMaskArgument)",
            // RelayBar removes only sockets whose inode it recorded after creation.
            "-o", "StreamLocalBindUnlink=no"
        ]
        // Ask only for OpenSSH's host verification diagnostic, never the full debug log.
        if tunnel.rules.contains(where: { $0.viewerEndpoint != nil }) {
            options += ["-o", "LogVerbose=sshconnect.c:verify_host_key():*"]
        }
        if tunnel.hasReverseSOCKS, let policy = tunnel.reverseSOCKSPolicy {
            options.append(contentsOf: ["-o", "PermitRemoteOpen=\(policy.sshValue)"])
        }
        return SSHMaster.arguments(controlSocket: controlSocket, options: options,
                                   additionalArguments: tunnel.additionalArguments, host: tunnel.sshHost)
    }

    private func waitForControlSocket(
        id: UUID,
        generation: UUID,
        process: Process,
        socketURL: URL
    ) {
        startupTask?.cancel()
        startupTask = try? work.task { @MainActor [weak self, weak process] in
            guard let self, let process else { return }
            for _ in 0..<240 {
                guard
                    !Task.isCancelled,
                    self.authorized,
                    self.desiredTunnel != nil,
                    self.masterProcess === process,
                    process.isRunning
                else {
                    return
                }

                if FileManager.default.fileExists(atPath: socketURL.path) {
                    await self.installRules(
                        id: id,
                        generation: generation,
                        process: process
                    )
                    return
                }

                do {
                    try await Task.sleep(for: .milliseconds(50))
                } catch {
                    return
                }
            }

            guard self.authorized, self.masterProcess === process, process.isRunning else { return }
            self.failStartup(
                id: id,
                process: process,
                message: "SSH connected but its private control socket did not become ready."
            )
        }
    }

    private func installRules(id: UUID, generation: UUID, process: Process) async {
        guard
            authorized,
            let tunnel = desiredTunnel,
            let socketURL = controlSocketURL,
            masterProcess === process
        else {
            return
        }

        var allocations: [UUID: Int] = [:]
        for rule in tunnel.rules {
            guard
                !Task.isCancelled,
                authorized,
                desiredTunnel != nil,
                masterProcess === process,
                process.isRunning
            else {
                return
            }

            if let socketError = preflightCreatedSocket(
                for: rule,
                tunnel: tunnel,
                tunnelID: id
            ) {
                failStartup(id: id, process: process, message: socketError)
                return
            }

            let result = await runControlForward(
                tunnelID: id,
                generation: generation,
                tunnel: tunnel,
                rule: rule,
                socketURL: socketURL
            )

            guard
                !Task.isCancelled,
                authorized,
                desiredTunnel != nil,
                masterProcess === process
            else {
                return
            }

            guard result.status == 0 else {
                failStartup(
                    id: id,
                    process: process,
                    message: result.actionableMessage
                )
                return
            }

            if rule.kind.listensRemotely, rule.listen.tcp?.port == 0 {
                guard let allocatedPort = parseAllocatedPort(result.output) else {
                    failStartup(
                        id: id,
                        process: process,
                        message: "OpenSSH did not report the allocated remote port for \(rule.kind.label)."
                    )
                    return
                }
                allocations[rule.id] = allocatedPort
            }

            recordOwnedSocketCreated(by: rule, tunnelID: id)
        }

        guard
            authorized,
            desiredTunnel != nil,
            masterProcess === process,
            process.isRunning
        else {
            return
        }

        startupTask = nil
        runtimePorts = allocations
        runningSince = monotonicNow()
        connectedHostKey = Self.hostFingerprint(in: errorBuffer?.text ?? "")
        phase = .running
        openPendingBrowserURL(for: id)
    }

    private func runControlForward(
        tunnelID: UUID,
        generation: UUID,
        tunnel: Tunnel,
        rule: ForwardingRule,
        socketURL: URL
    ) async -> ControlResult {
        let operationID = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard authorized, launchGeneration == generation else {
                    continuation.resume(
                        returning: ControlResult(
                            status: -1,
                            output: "",
                            error: "This SSH launch was replaced before the rule was installed."
                        )
                    )
                    return
                }
                guard !controlOperations.values.contains(
                    where: { $0.generation == generation }
                ) else {
                    continuation.resume(
                        returning: ControlResult(
                            status: -1,
                            output: "",
                            error: "Another SSH control operation is still running."
                        )
                    )
                    return
                }

                let process = Process()
                let outputPipe = Pipe()
                let errorPipe = Pipe()
                let output = ChildOutput(limit: controlOutputLimit, wasTaken: childOutputWasTaken)
                let error = ChildOutput(limit: controlOutputLimit, wasTaken: childOutputWasTaken)
                controlOperations[operationID] = ControlOperation(
                    tunnelID: tunnelID,
                    generation: generation,
                    process: process,
                    outputPipe: outputPipe,
                    errorPipe: errorPipe,
                    output: output,
                    error: error,
                    continuation: continuation
                )

                process.executableURL = sshExecutableURL
                process.arguments = [
                    "-F", "none",
                    "-S", socketURL.path,
                    "-O", "forward"
                ] + rule.sshArguments + [tunnel.sshHost]
                process.environment = mergedEnvironment
                process.standardInput = FileHandle.nullDevice
                process.standardOutput = outputPipe
                process.standardError = errorPipe

                outputPipe.fileHandleForReading.readabilityHandler = { output.take(from: $0) }
                errorPipe.fileHandleForReading.readabilityHandler = { error.take(from: $0) }

                process.terminationHandler = { finishedProcess in
                    let status = finishedProcess.terminationStatus
                    DispatchQueue.main.async {
                        self.finishControlOperation(
                            operationID: operationID,
                            process: finishedProcess,
                            status: status
                        )
                        self.recordSSHProcessTermination(finishedProcess)
                    }
                }

                do {
                    try process.run()
                    output.childDidStart(process.processIdentifier)
                    error.childDidStart(process.processIdentifier)
                    scheduleControlTimeout(operationID: operationID, process: process)
                } catch {
                    finishControlOperation(
                        operationID: operationID,
                        process: process,
                        status: -1,
                        launchError: error.localizedDescription
                    )
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard let process = self?.controlOperations[operationID]?.process else {
                    return
                }
                self?.stopManagedSSHProcess(process)
            }
        }
    }

    private func finishControlOperation(
        operationID: UUID,
        process: Process,
        status: Int32,
        launchError: String? = nil
    ) {
        guard let operation = controlOperations[operationID],
              operation.process === process
        else {
            return
        }

        // Detach the readability handlers, then collect what is left in each
        // pipe. A handler already holding a chunk it took off a pipe finishes
        // storing it before collection can begin.
        operation.clearPipeHandlers()
        controlOperations.removeValue(forKey: operationID)
        operation.timeoutTask?.cancel()

        // Only a launched process closes the write ends these reads wait on. If
        // the launch itself failed, no child ever held them, there is nothing to
        // drain, and reading to end of file would block the main queue forever.
        let output = operation.output.collect(
            remainingIn: launchError == nil ? operation.outputPipe.fileHandleForReading : nil)
        let error = operation.error.collect(
            remainingIn: launchError == nil ? operation.errorPipe.fileHandleForReading : nil)

        operation.continuation.resume(
            returning: ControlResult(
                status: status,
                output: output,
                error: launchError ?? error
            )
        )
    }

    private func scheduleControlTimeout(operationID: UUID, process: Process) {
        controlOperations[operationID]?.timeoutTask?.cancel()
        controlOperations[operationID]?.timeoutTask = try? work.task {
            @MainActor [weak self, weak process] in
            guard let self, let process else { return }
            do {
                try await Task.sleep(for: .seconds(controlOperationTimeout))
            } catch {
                return
            }
            guard
                controlOperations[operationID]?.process === process,
                process.isRunning
            else {
                return
            }
            appendControlOutput(
                Data("SSH control operation timed out.\n".utf8),
                operationID: operationID,
                isError: true
            )
            stopManagedSSHProcess(process)
        }
    }

    private func appendControlOutput(
        _ data: Data,
        operationID: UUID,
        isError: Bool
    ) {
        guard let operation = controlOperations[operationID] else { return }
        (isError ? operation.error : operation.output).append(data)
    }

    private func parseAllocatedPort(_ output: String) -> Int? {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            !trimmed.isEmpty,
            trimmed.allSatisfy(\.isNumber),
            let port = Int(trimmed),
            (1...65_535).contains(port)
        else {
            return nil
        }
        return port
    }

    private func failStartup(id: UUID, process: Process, message: String) {
        guard masterProcess === process else { return }
        startupFailureMessage = message
        startupTask?.cancel()
        startupTask = nil
        if process.isRunning {
            stopManagedSSHProcess(process)
        } else {
            processDidExit(id: id, status: process.terminationStatus, process: process)
        }
    }

    private func stop(id: UUID) {
        desiredTunnel = nil
        retryAttempt = 0
        pendingBrowserURL = nil
        runtimePorts = [:]
        startupFailureMessage = nil
        cancelRetry(for: id)
        startupTask?.cancel()
        startupTask = nil
        phase = .stopped

        launchGeneration = nil
        for operation in controlOperations.values where operation.tunnelID == id {
            stopManagedSSHProcess(operation.process)
        }

        if let process = masterProcess {
            stopManagedSSHProcess(process)
            cleanupRuntime(for: id, process: process)
        } else {
            cleanupOwnedLocalSockets(for: id)
            cleanupControlDirectory(for: id)
        }
    }

    private func stopManagedSSHProcess(_ process: Process) {
        guard process.isRunning else { return }
        let identifier = ObjectIdentifier(process)
        let processIdentifier = process.processIdentifier
        guard terminatingSSHProcesses.insert(identifier).inserted else { return }
        terminatingSSHProcessCount = terminatingSSHProcesses.count
        forceTerminationTasks[identifier] = try? reapers.task {
            @MainActor [weak self, weak process] in
            guard let self, let process else { return }
            do {
                try await Task.sleep(for: .seconds(processTerminationGracePeriod))
            } catch {
                return
            }
            guard
                terminatingSSHProcesses.contains(identifier),
                process.isRunning,
                process.processIdentifier == processIdentifier
            else {
                return
            }
            _ = Darwin.kill(processIdentifier, SIGKILL)
        }
        process.terminate()
    }

    private func recordSSHProcessTermination(_ process: Process) {
        let identifier = ObjectIdentifier(process)
        forceTerminationTasks.removeValue(forKey: identifier)?.cancel()
        guard terminatingSSHProcesses.remove(identifier) != nil else { return }
        terminatingSSHProcessCount = terminatingSSHProcesses.count
    }

    private func processDidExit(id: UUID, status: Int32, process: Process) {
        guard masterProcess === process else { return }
        let startupMessage = startupFailureMessage
        startupFailureMessage = nil
        // The master has exited, so everything it wrote is in the pipe or already stored. Its
        // handler is detached before the rest is collected; a child it left behind holding the
        // pipe cannot make this wait, because collection takes only what is already there.
        errorPipe?.fileHandleForReading.readabilityHandler = nil
        _ = errorBuffer?.collect(remainingIn: errorPipe?.fileHandleForReading, toEnd: false)
        let message = startupMessage ?? errorMessage(for: id)
        // A brief successful reconnect must not replenish the retry budget.
        if let started = runningSince, monotonicNow() - started >= 60 {
            retryAttempt = 0
        }
        cleanupRuntime(for: id, process: process)

        guard desiredTunnel != nil else {
            phase = .stopped
            return
        }

        if message.isEmpty {
            let fallback = status == 0
                ? "SSH connection closed."
                : "SSH exited with status \(status)."
            scheduleRetry(for: id, message: fallback)
        } else {
            scheduleRetry(for: id, message: message)
        }
    }

    private static let verificationPrefix = "debug1: sshconnect.c:verify_host_key():"

    /// Only accept an unambiguous SHA-256 fingerprint from this master's startup.
    /// An unknown OpenSSH format disables saved logins, never the tunnel.
    static func hostFingerprint(in output: String) -> String? {
        let lines = output.split(whereSeparator: \.isNewline).filter { $0.hasPrefix(verificationPrefix) }
        let keys = lines.compactMap { line -> String? in
            guard let marker = line.range(of: ": Server host key: ") ?? line.range(of: ": Server host certificate: ")
            else { return nil }
            let fields = line[marker.upperBound...].split(separator: " ")
            guard fields.count >= 2, fields[1].hasPrefix("SHA256:") else { return nil }
            let hash = fields[1].dropFirst(7).prefix { $0 != "," }
            guard Data(base64Encoded: String(hash) + "=")?.count == 32 else { return nil }
            return String(hash)
        }
        return keys.count == 1 ? keys.first : nil
    }

    private func errorMessage(for id: UUID) -> String {
        guard let output = errorBuffer?.text else { return "" }
        return output
            .split(whereSeparator: \Character.isNewline)
            .filter { !$0.hasPrefix(Self.verificationPrefix) }
            .suffix(2)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func scheduleRetry(for id: UUID, message: String) {
        runtimePorts = [:]
        guard !isClosed, desiredTunnel != nil else {
            phase = .stopped
            return
        }

        let attempt = retryAttempt + 1
        guard attempt <= maxRetryAttempts else {
            finishAutomaticRetries(for: id, message: message)
            return
        }

        cancelRetry(for: id)
        let delay = max(0, retryDelayProvider(attempt))
        phase = .retrying(
            attempt: attempt,
            maxAttempts: maxRetryAttempts,
            delay: delay,
            message: message
        )

        retryTask = try? work.task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }

            guard
                !Task.isCancelled,
                let self,
                self.authorized,
                self.desiredTunnel != nil
            else {
                return
            }

            self.retryTask = nil
            self.retryAttempt = attempt
            self.launchTunnel(id: id)
        }
    }

    private func finishAutomaticRetries(for id: UUID, message: String) {
        let attempts = retryAttempt
        let reason = maxRetryAttempts == 0
            ? "Automatic retries are disabled."
            : "Automatic retry stopped after \(attempts) \(attempts == 1 ? "attempt" : "attempts")."
        cancelRetry(for: id)
        desiredTunnel = nil
        retryAttempt = 0
        pendingBrowserURL = nil
        phase = .failed("\(message) \(reason)")
    }

    private func cancelRetry(for id: UUID) {
        retryTask?.cancel()
        retryTask = nil
    }

    private func openPendingBrowserURL(for id: UUID) {
        guard authorized, let url = pendingBrowserURL else { return }
        pendingBrowserURL = nil
        browserOpener(url)
    }

    private func cleanupRuntime(for id: UUID, process: Process? = nil) {
        if let process, masterProcess !== process {
            return
        }
        launchGeneration = nil
        startupTask?.cancel()
        startupTask = nil
        errorPipe?.fileHandleForReading.readabilityHandler = nil
        errorPipe = nil
        errorBuffer = nil
        masterProcess = nil
        runningSince = nil
        runtimePorts = [:]
        cleanupOwnedLocalSockets(for: id)
        cleanupControlDirectory(for: id)
    }

    /// A fresh private folder for the master's control socket, made as the remote-file session makes its own.
    private func makeControlLocations() throws -> (directory: URL, socket: URL) {
        do {
            return try SSHMaster.makeControlFolder(in: FileManager.default.temporaryDirectory)
        } catch SSHMaster.ControlFolderError.pathTooLong {
            throw TunnelStoreError.controlPathTooLong
        } catch SSHMaster.ControlFolderError.unavailable(let code, let path) {
            // Worded as FileManager words a folder it could not make, as the tunnel reported it before.
            let kind: CocoaError.Code = switch code {
            case EACCES, EPERM: .fileWriteNoPermission
            case ENOSPC: .fileWriteOutOfSpace
            case EROFS: .fileWriteVolumeReadOnly
            default: .fileWriteUnknown
            }
            throw CocoaError(kind, userInfo: [NSFilePathErrorKey: path,
                                              NSUnderlyingErrorKey: POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)])
        }
    }

    private func cleanupControlDirectory(for id: UUID) {
        controlSocketURL = nil
        guard let directory = controlDirectory else { return }
        controlDirectory = nil
        SSHMaster.removeControlFolder(directory)
    }

    private func preflightLocalSockets(for tunnel: Tunnel) -> String? {
        for path in tunnel.createdLocalSocketPaths {
            guard path.utf8.count <= localSocketPathLimit else {
                return "The local Unix socket path is too long for macOS: \(path)"
            }
            let parent = URL(fileURLWithPath: path).deletingLastPathComponent()
            var isDirectory: ObjCBool = false
            guard
                FileManager.default.fileExists(
                    atPath: parent.path,
                    isDirectory: &isDirectory
                ),
                isDirectory.boolValue,
                FileManager.default.isWritableFile(atPath: parent.path)
            else {
                return "The local Unix socket folder is missing or not writable: \(parent.path)"
            }
            if let identity = fileIdentity(at: path) {
                if
                    tunnel.streamLocalSettings.unlinkStaleSocket,
                    isOwnedSocket(path: path, identity: identity, tunnelID: tunnel.id)
                {
                    cleanupOwnedLocalSockets(for: tunnel.id, matching: path)
                    if fileIdentity(at: path) == nil {
                        continue
                    }
                }
                return "RelayBar will not replace an existing filesystem item at \(path)."
            }
        }
        return nil
    }

    private func preflightCreatedSocket(
        for rule: ForwardingRule,
        tunnel: Tunnel,
        tunnelID: UUID
    ) -> String? {
        guard let path = rule.createdLocalSocketPath else { return nil }
        guard let identity = fileIdentity(at: path) else { return nil }
        guard isOwnedSocket(path: path, identity: identity, tunnelID: tunnelID) else {
            return "RelayBar will not replace an existing filesystem item at \(path)."
        }
        guard tunnel.streamLocalSettings.unlinkStaleSocket else {
            return "A RelayBar-owned socket remains at \(path). Enable stale-socket cleanup to retry safely."
        }
        cleanupOwnedLocalSockets(for: tunnelID, matching: path)
        return fileIdentity(at: path) == nil
            ? nil
            : "The previous RelayBar-owned socket could not be removed: \(path)"
    }

    private func isOwnedSocket(
        path: String,
        identity: (device: UInt64, inode: UInt64, isSocket: Bool),
        tunnelID: UUID
    ) -> Bool {
        identity.isSocket && ownedLocalSockets.contains {
            $0.path == path
                && $0.device == identity.device
                && $0.inode == identity.inode
        } == true
    }

    private func recordOwnedSocketCreated(by rule: ForwardingRule, tunnelID: UUID) {
        guard
            let path = rule.createdLocalSocketPath,
            let identity = fileIdentity(at: path),
            identity.isSocket
        else {
            return
        }
        var sockets = ownedLocalSockets
        sockets.removeAll { $0.path == path }
        sockets.append(
            OwnedSocket(
                path: path,
                device: identity.device,
                inode: identity.inode
            )
        )
        ownedLocalSockets = sockets
    }

    private func cleanupOwnedLocalSockets(for id: UUID, matching path: String? = nil) {
        var sockets = ownedLocalSockets
        var retained: [OwnedSocket] = []
        for socket in sockets {
            if let path, socket.path != path {
                retained.append(socket)
                continue
            }
            guard
                let identity = fileIdentity(at: socket.path),
                identity.isSocket,
                identity.device == socket.device,
                identity.inode == socket.inode
            else {
                continue
            }
            do {
                try FileManager.default.removeItem(atPath: socket.path)
            } catch {
                retained.append(socket)
            }
        }
        sockets = retained
        ownedLocalSockets = sockets
    }

    private func fileIdentity(
        at path: String
    ) -> (device: UInt64, inode: UInt64, isSocket: Bool)? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        return (
            device: UInt64(info.st_dev),
            inode: UInt64(info.st_ino),
            isSocket: (info.st_mode & S_IFMT) == S_IFSOCK
        )
    }

    private var mergedEnvironment: [String: String] {
        guard let processEnvironment else { return ProcessInfo.processInfo.environment }
        return ProcessInfo.processInfo.environment.merging(processEnvironment) { _, override in
            override
        }
    }

}

private struct OwnedSocket {
    let path: String
    let device: UInt64
    let inode: UInt64
}

/// One child pipe's bounded output. The pipe's readability handler takes a chunk
/// off the pipe and stores it under one lock, and collection after the child exits
/// takes the same lock. So a chunk read by the handler can never still be on its
/// way when the output is collected: it is stored first, or it is still in the pipe.
final class ChildOutput: @unchecked Sendable {
    /// Test seam: runs on the handler's thread after a chunk is taken off the pipe
    /// and before it is stored, with the child's process identifier (0 until known).
    typealias TakeHook = @Sendable (_ processIdentifier: @Sendable () -> Int32) -> Void

    private let lock = NSLock()
    private let limit: Int
    private let wasTaken: TakeHook?
    private let processIdentifier = OSAllocatedUnfairLock<Int32>(initialState: 0)
    private var data = Data()
    private var isCollected = false

    init(limit: Int, wasTaken: TakeHook? = nil) {
        self.limit = limit
        self.wasTaken = wasTaken
    }

    var text: String {
        lock.withLock { String(data: data, encoding: .utf8) ?? "" }
    }

    func childDidStart(_ identifier: Int32) {
        processIdentifier.withLock { $0 = identifier }
    }

    /// From the pipe's readability handler. Inert once the output is collected. It takes only what is already in
    /// the pipe: a read that waited here would hold the lock that collection on the main queue needs.
    func take(from handle: FileHandle) {
        lock.withLock {
            guard !isCollected else { return }
            let chunk = Self.readWithoutWaiting(handle.fileDescriptor)
            guard !chunk.isEmpty else { return }
            if let wasTaken {
                let identifier = processIdentifier
                wasTaken { identifier.withLock { $0 } }
            }
            store(chunk)
        }
    }

    func append(_ chunk: Data) {
        lock.withLock { store(chunk) }
    }

    /// After the child has exited and the handler is detached: stores what is still in
    /// the pipe and returns the whole output. `toEnd` waits for end of file; otherwise
    /// only what is already in the pipe is read, so a process holding the pipe open
    /// cannot block the caller.
    func collect(remainingIn handle: FileHandle?, toEnd: Bool = true) -> String {
        lock.withLock {
            if !isCollected, let handle {
                if toEnd {
                    store(handle.readDataToEndOfFile())
                } else {
                    store(Self.readWithoutWaiting(handle.fileDescriptor))
                }
            }
            isCollected = true
            return String(data: data, encoding: .utf8) ?? ""
        }
    }

    private func store(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        data.append(chunk)
        if data.count > limit { data = data.suffix(limit) }
    }

    private static func readWithoutWaiting(_ descriptor: Int32) -> Data {
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while true {
            var request = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&request, 1, 0) > 0 else { break }
            let count = buffer.withUnsafeMutableBytes { read(descriptor, $0.baseAddress, $0.count) }
            guard count > 0 else { break }
            result.append(contentsOf: buffer[0..<count])
        }
        return result
    }
}

/// One `ssh -O forward` invocation. `generation` names the `launchTunnel` call
/// that owns it so state from a replaced launch stays inert.
private struct ControlOperation {
    let tunnelID: UUID
    let generation: UUID
    let process: Process
    let outputPipe: Pipe
    let errorPipe: Pipe
    let output: ChildOutput
    let error: ChildOutput
    let continuation: CheckedContinuation<ControlResult, Never>
    var timeoutTask: Task<Void, Never>?

    func clearPipeHandlers() {
        outputPipe.fileHandleForReading.readabilityHandler = nil
        errorPipe.fileHandleForReading.readabilityHandler = nil
    }
}

private struct ControlResult {
    let status: Int32
    let output: String
    let error: String

    var actionableMessage: String {
        let lines = error
            .split(whereSeparator: \Character.isNewline)
            .suffix(2)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !lines.isEmpty { return lines }
        return status == 0
            ? "The SSH forwarding request ended without a result."
            : "SSH could not install a forwarding rule (status \(status))."
    }
}

private enum TunnelStoreError: LocalizedError {
    case controlPathTooLong

    var errorDescription: String? {
        switch self {
        case .controlPathTooLong:
            "The private SSH control path is too long for macOS."
        }
    }
}
