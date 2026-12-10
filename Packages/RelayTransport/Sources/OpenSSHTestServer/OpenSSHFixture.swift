#if os(macOS)
import CryptoKit
import Darwin
import Foundation
import NIOSSH
import RelayTransport

// A loopback OpenSSH server for tests: the transport package's tests and the mobile
// app's tests both start it. It is a test-support library and no app links it.

public enum FixtureError: Error { case setup(String) }

// Process.waitUntilExit waits on the current thread's run loop. Swift concurrency can
// resume a test on a different pool thread from the one that launched the process, and
// the exit then never wakes the waiter. A termination handler runs on a dispatch queue.
private struct Exit: @unchecked Sendable {
    let signal = DispatchSemaphore(value: 0)
    func watch(_ process: Process) { process.terminationHandler = { _ in signal.signal() } }
    func wait() { signal.wait() }
    func wait(seconds: Double) -> Bool { signal.wait(timeout: .now() + seconds) == .success }
}

private func run(_ executable: String, _ arguments: [String]) throws -> (Int32, String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    let output = Pipe()
    process.standardOutput = output
    process.standardError = output
    process.standardInput = FileHandle.nullDevice
    let exit = Exit()
    exit.watch(process)
    try process.run()
    let bytes = output.fileHandleForReading.readDataToEndOfFile()
    exit.wait()
    return (process.terminationStatus, String(decoding: bytes, as: UTF8.self))
}

public func loopbackPort() throws -> UInt16 {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { throw FixtureError.setup("socket") }
    defer { Darwin.close(fd) }
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    var length = socklen_t(address.sin_len)
    let result = withUnsafeMutablePointer(to: &address) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { pointer in
            guard bind(fd, pointer, length) == 0 else { return Int32(-1) }
            return getsockname(fd, pointer, &length)
        }
    }
    guard result == 0 else { throw FixtureError.setup("bind") }
    return UInt16(bigEndian: address.sin_port)
}

public final class OpenSSHFixture {
    public let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    public let port: UInt16
    public let edKey = Curve25519.Signing.PrivateKey()
    public let signingKey = P256.Signing.PrivateKey()
    public var ed: SigningKey { SigningKey(edKey) }
    public var p256: SigningKey { SigningKey(signingKey) }
    private var daemon: Process?
    private var daemonExit: Exit?

    /// `forwarding` lets clients open local port forwards to 127.0.0.1 and logs at
    /// DEBUG1; without it the server refuses every forward.
    public init(ciphers: String? = nil, forwarding: Bool = true) throws {
        port = try loopbackPort()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        do {
            let key = folder.appendingPathComponent("host").path
            let (status, message) = try run("/usr/bin/ssh-keygen", ["-q", "-N", "", "-t", "ed25519", "-f", key])
            guard status == 0 else { throw FixtureError.setup(message) }
            let authorized = [NIOSSHPrivateKey(ed25519Key: edKey), NIOSSHPrivateKey(p256Key: signingKey)]
                .map { String(openSSHPublicKey: $0.publicKey) }.joined(separator: "\n")
            try Data((authorized + "\n").utf8).write(to: folder.appendingPathComponent("authorized_keys"))
            let logging = forwarding ? "LogLevel DEBUG1\n" : ""
            let forwards = forwarding ? "PermitOpen 127.0.0.1:*\nAllowTcpForwarding local" : "AllowTcpForwarding no"
            var config = """
            Port \(port)
            ListenAddress 127.0.0.1
            PidFile "\(folder.path)/pid"
            HostKey "\(key)"
            AuthorizedKeysFile "\(folder.path)/authorized_keys"
            \(logging)UsePAM no
            StrictModes no
            PasswordAuthentication no
            KbdInteractiveAuthentication no
            PermitUserRC no
            ForceCommand internal-sftp
            \(forwards)
            AllowAgentForwarding no
            PermitTTY no
            Subsystem sftp internal-sftp
            """
            if let ciphers { config += "\nCiphers \(ciphers)\n" }
            try Data(config.utf8).write(to: folder.appendingPathComponent("config"))
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    public func start() async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/sshd")
        process.arguments = ["-D", "-E", folder.appendingPathComponent("log").path,
                             "-f", folder.appendingPathComponent("config").path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let pidFile = folder.appendingPathComponent("pid")
        try? FileManager.default.removeItem(at: pidFile)
        let exit = Exit()
        exit.watch(process)
        try process.run()
        daemon = process
        daemonExit = exit
        for _ in 0..<3_000 {  // 30 seconds, which only catches a hang
            guard process.isRunning else { throw FixtureError.setup("sshd exited with status \(process.terminationStatus)") }
            if FileManager.default.fileExists(atPath: pidFile.path) { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw FixtureError.setup("sshd startup timed out")
    }

    /// Stops the server and its sessions. Returns false when it would not exit even
    /// after SIGKILL.
    @discardableResult
    public func stop() -> Bool {
        guard let daemon, daemon.isRunning, let daemonExit else { return true }
        // OpenSSH keeps established sessions alive after its listening process exits.
        // Stop this fixture's own session descendants while their parent still exists.
        func terminateChildren(_ pid: Int32) {
            guard let (_, children) = try? run("/usr/bin/pgrep", ["-P", String(pid)]) else { return }
            for child in children.split(whereSeparator: \.isWhitespace).compactMap({ Int32($0) }) {
                terminateChildren(child)
                kill(child, SIGTERM)
            }
        }
        terminateChildren(daemon.processIdentifier)
        daemon.terminate()
        var exited = true
        if !daemonExit.wait(seconds: 3), kill(daemon.processIdentifier, 0) == 0, daemon.isRunning {
            kill(daemon.processIdentifier, SIGKILL)
            exited = daemonExit.wait(seconds: 2) || kill(daemon.processIdentifier, 0) != 0
        }
        self.daemon = nil
        self.daemonExit = nil
        return exited
    }

    /// Stops the server and removes its folder, naming each step that failed.
    public func tearDown() -> [String] {
        var problems: [String] = []
        if !stop() { problems.append("The test server did not exit.") }
        do { try FileManager.default.removeItem(at: folder) }
        catch { problems.append("Could not remove the sshd fixture") }
        return problems
    }

    public func configuration() -> SessionConfiguration {
        var config = SessionConfiguration(host: "127.0.0.1", port: port, username: NSUserName()) { _ in true }
        config.signer = ed
        return config
    }
}
#endif
