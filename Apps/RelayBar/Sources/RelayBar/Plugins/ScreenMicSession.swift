import AVFoundation
import Combine
import Foundation

/// A single opt-in microphone stream belongs to the visible desktop attempt.
/// Readiness, account matching and local consent all precede the first recording.
@MainActor
final class ScreenMicSession: ObservableObject {
    enum Phase: Equatable {
        case off, checking, authorizing, sending, live, muted, failed(MicFailure)
        var isOpen: Bool {
            switch self {
            case .off, .failed: false
            default: true
            }
        }
        var title: String {
            switch self {
            case .off: "Microphone off"
            case .checking: "Checking remote microphone…"
            case .authorizing: "Waiting for microphone access…"
            case .sending: "Sending microphone…"
            case .live: "Microphone live"
            case .muted: "Microphone muted"
            case .failed: "Microphone stopped"
            }
        }
    }

    @Published private(set) var phase = Phase.off
    private var generation = UUID()
    private var replyTask: Task<Void, Never>?
    private var heartbeat: Task<Void, Never>?
    private var permission: Task<Void, Never>?
    private var pump: Task<Void, Never>?
    private var channel: (any MicChannel)?
    private var input: MicInput?
    private var format: MicFormat?
    private var lastReply = ContinuousClock.now
    private var lastAudio = ContinuousClock.now
    private let authorize: @MainActor () async -> Bool
    private let record: @MainActor (MicFormat) throws -> MicInput

    init(authorize: @escaping @MainActor () async -> Bool = {
        await AVCaptureDevice.requestAccess(for: .audio)
    }, record: @escaping @MainActor (MicFormat) throws -> MicInput = { try MicInput.record($0) }) {
        self.authorize = authorize
        self.record = record
    }

    deinit {
        // The view normally calls stop(). Cancel the suspended readers too if
        // the owner is discarded during a presentation or a permission prompt.
        pump?.cancel()
        permission?.cancel()
        heartbeat?.cancel()
        replyTask?.cancel()
    }

    func start(user: String, open: () throws -> any MicChannel) {
        guard !phase.isOpen else { return }
        let transport: any MicChannel
        do { transport = try open() }
        catch { stop(.tunnel); return }
        channel = transport
        let id = generation
        lastReply = .now
        phase = .checking
        replyTask = Task { [weak self, replies = transport.replies] in
            var pending = Data()
            for await bytes in replies {
                guard let self, generation == id else { return }
                pending.append(bytes)
                while let newline = pending.firstIndex(of: 10) {
                    guard pending.distance(from: pending.startIndex, to: newline) <= 256,
                          let reply = String(data: pending[..<newline], encoding: .ascii) else {
                        stop(.receiver)
                        return
                    }
                    pending.removeSubrange(...newline)
                    receive(reply, user: user)
                    guard generation == id else { return }
                }
                if pending.count > 256 { stop(.receiver); return }
            }
            guard let self, generation == id else { return }
            stop(phase == .checking ? .receiver : .interrupted)
        }
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self, generation == id else { return }
                tick()
            }
        }
    }

    private func receive(_ line: String, user: String) {
        lastReply = .now
        if phase == .checking {
            do { format = try MicFormat.parse(line, user: user) }
            catch { stop(error as? MicFailure ?? .receiver); return }
            beginRecording()
        } else if line == "AUDIO" {
            guard phase == .sending || phase == .live else { return }
            lastAudio = .now
            if phase != .live { phase = .live }
        } else if line != "IDLE" { stop(.interrupted) }
    }

    func tick(now: ContinuousClock.Instant = .now) {
        guard let channel else { return }
        if phase == .checking {
            if now - lastReply > .seconds(10) { stop(.receiver) }
            return
        }
        if now - lastReply > .seconds(4) || ((phase == .sending || phase == .live) && now - lastAudio > .seconds(4)) {
            stop(.interrupted)
            return
        }
        do { try channel.send(Data([MicPacket.ping.rawValue])) }
        catch { stop(.interrupted) }
    }

    private func beginRecording() {
        guard let format, let channel else { return }
        phase = .authorizing
        let id = generation
        permission = Task { [weak self, authorize] in
            let allowed = await authorize()
            guard let self, generation == id, !Task.isCancelled else { return }
            guard allowed else { stop(.permission); return }
            let source: MicInput
            do { source = try record(format) }
            catch { stop(.recording); return }
            input = source
            lastAudio = .now
            phase = .sending
            pump = Task { [weak self, weak source, frames = source.frames] in
                do {
                    for await data in frames {
                        guard !Task.isCancelled, let source, self?.input === source else { return }
                        guard data.count == format.bytes else { throw MicFailure.recording }
                        try channel.send(Data([MicPacket.samples.rawValue]) + data)
                    }
                } catch {
                    if let source, self?.input === source { self?.stop(.interrupted) }
                    return
                }
                if let source, self?.input === source { self?.stop(.recording) }
            }
        }
    }

    private func releaseInput() {
        permission?.cancel()
        permission = nil
        pump?.cancel()
        pump = nil
        input?.stop()
        input = nil
    }

    func toggleMute() {
        guard let channel else { return }
        if phase == .muted { beginRecording(); return }
        guard phase == .sending || phase == .live else { return }
        releaseInput()
        phase = .muted
        do { try channel.send(Data([MicPacket.mute.rawValue])) }
        catch { stop(.interrupted) }
    }

    func stop(_ error: MicFailure? = nil) {
        generation = UUID()
        releaseInput()
        replyTask?.cancel()
        replyTask = nil
        heartbeat?.cancel()
        heartbeat = nil
        channel?.close()
        channel = nil
        format = nil
        phase = error.map(Phase.failed) ?? .off
    }
}
