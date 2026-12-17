import AudioToolbox
import Darwin
import Foundation

/// Audio Queue may deliver a partial input buffer, especially at startup.
/// This object is used only by the queue's serial callback.
private final class MicPacketizer: @unchecked Sendable {
    private var pending = Data()
    private let bytes: Int
    private let feed: AsyncStream<Data>.Continuation

    init(_ format: MicFormat, feed: AsyncStream<Data>.Continuation) {
        bytes = format.bytes
        self.feed = feed
    }

    func accept(_ buffer: AudioQueueBufferRef) {
        pending.append(buffer.pointee.mAudioData.assumingMemoryBound(to: UInt8.self),
                       count: Int(buffer.pointee.mAudioDataByteSize))
        if pending.count >= bytes {
            feed.yield(Data(pending.prefix(bytes)))
            pending.removeFirst(bytes)
        }
    }
}

private final class MicQueue {
    let handle: AudioQueueRef
    init(_ handle: AudioQueueRef) { self.handle = handle }
    deinit { AudioQueueDispose(handle, true) }
}

/// A bounded source. Dropping an old frame is preferable to replaying stale audio.
@MainActor
final class MicInput {
    let frames: AsyncStream<Data>
    private var dispose: (() -> Void)?

    init(frames: AsyncStream<Data>, dispose: @escaping () -> Void) {
        self.frames = frames
        self.dispose = dispose
    }

    static func record(_ format: MicFormat) throws -> MicInput {
        let (frames, feed) = AsyncStream<Data>.makeStream(bufferingPolicy: .bufferingNewest(4))
        let work = DispatchQueue(label: "com.lx2026.RelayBar.mic", qos: .userInitiated)
        let packetizer = MicPacketizer(format, feed: feed)
        var audio: AudioQueueRef?
        var pcm = format.pcm()
        let result = AudioQueueNewInputWithDispatchQueue(&audio, &pcm, 0, work) { queue, buffer, _, _, _ in
            packetizer.accept(buffer)
            if AudioQueueEnqueueBuffer(queue, buffer, 0, nil) != noErr { feed.finish() }
        }
        guard result == noErr, let audio else { throw MicFailure.recording }
        let input = MicInput(frames: frames) { [queue = MicQueue(audio)] in
            feed.finish()
            AudioQueueStop(queue.handle, true)
        }
        do {
            for _ in 0..<3 {
                var buffer: AudioQueueBufferRef?
                guard AudioQueueAllocateBuffer(audio, UInt32(format.bytes), &buffer) == noErr, let buffer,
                      AudioQueueEnqueueBuffer(audio, buffer, 0, nil) == noErr else { throw MicFailure.recording }
            }
            guard AudioQueueStart(audio, nil) == noErr else { throw MicFailure.recording }
        } catch {
            input.stop()
            throw error
        }
        return input
    }

    func stop() {
        dispose?()
        dispose = nil
    }
}

@MainActor
protocol MicChannel: AnyObject {
    var replies: AsyncStream<Data> { get }
    func send(_ packet: Data) throws
    func close()
}

/// Uses only the current forward's OpenSSH control socket. If it disappears, the
/// denying ProxyCommand makes a fresh connection impossible. No remote data,
/// credentials, user-entered strings or shell arguments are interpolated.
@MainActor
final class SSHMicChannel: MicChannel {
    static let command = """
        test "$(/usr/bin/plutil -extract RelayBarMicrophoneProtocol raw /Applications/RelayBar.app/Contents/Info.plist 2>/dev/null)" = 1 && \
        /usr/bin/codesign --verify -R='anchor apple generic and identifier "com.lx2026.RelayBar" and certificate leaf[subject.OU] = "39HYFR5Z65"' /Applications/RelayBar.app && \
        exec /Applications/RelayBar.app/Contents/MacOS/RelayBar --receive-screen-microphone
        """

    static func arguments(socket: URL) -> [String] {
        ["-F", "/dev/null", "-S", socket.path, "-T", "-o", "ControlMaster=no",
         "-o", "ProxyCommand=/usr/bin/false", "-o", "BatchMode=yes", "-o", "ClearAllForwardings=yes",
         "-o", "ForwardAgent=no", "-o", "ForwardX11=no", "--", "relaybar-screen.invalid", command]
    }

    let replies: AsyncStream<Data>
    private let feed: AsyncStream<Data>.Continuation
    private let process = Process()
    private let request = Pipe()
    private let response = Pipe()
    private var closed = false

    init(socket: URL) throws {
        (replies, feed) = AsyncStream<Data>.makeStream(bufferingPolicy: .bufferingOldest(8))
        let file = request.fileHandleForWriting.fileDescriptor
        guard fcntl(file, F_SETNOSIGPIPE, 1) == 0, fcntl(file, F_SETFL, O_NONBLOCK) == 0 else {
            throw MicFailure.tunnel
        }
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        process.arguments = Self.arguments(socket: socket)
        process.standardInput = request
        process.standardOutput = response
        process.standardError = FileHandle.nullDevice
        Self.listen(to: response.fileHandleForReading, feed: feed)
        do { try process.run() }
        catch {
            close()
            throw MicFailure.tunnel
        }
    }

    static func listen(to reply: FileHandle, feed: AsyncStream<Data>.Continuation) {
        reply.readabilityHandler = { handle in
            // One read per notification. The receiver waits for the first ping
            // after its short greeting and may keep the pipe open for hours.
            var bytes = [UInt8](repeating: 0, count: 512)
            let count = Darwin.read(handle.fileDescriptor, &bytes, bytes.count)
            if count < 0 && (errno == EINTR || errno == EAGAIN) { return }
            guard count > 0, case .enqueued = feed.yield(Data(bytes.prefix(count))) else {
                handle.readabilityHandler = nil
                feed.finish()
                return
            }
        }
    }

    func send(_ packet: Data) throws {
        guard !closed, process.isRunning else { throw MicFailure.interrupted }
        let file = request.fileHandleForWriting.fileDescriptor
        let count = packet.withUnsafeBytes { Darwin.write(file, $0.baseAddress, $0.count) }
        guard count == packet.count else { throw MicFailure.interrupted }
    }

    func close() {
        guard !closed else { return }
        closed = true
        feed.finish()
        try? request.fileHandleForWriting.close()
        response.fileHandleForReading.readabilityHandler = nil
        try? response.fileHandleForReading.close()
        // EOF lets the receiver shut down cleanly. Only the per-session client
        // can be terminated. Never issue a control command to the tunnel master.
        let child = process
        if child.isRunning {
            Task {
                try? await Task.sleep(for: .milliseconds(500))
                if child.isRunning { child.terminate() }
                try? await Task.sleep(for: .seconds(1))
                if child.isRunning { kill(child.processIdentifier, SIGKILL) }
            }
        }
    }
}
