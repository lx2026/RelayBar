import Darwin
import Foundation
import os

/// A separate SSH session on the existing master carries uncompressed, mono,
/// signed 16-bit little-endian PCM. No listener, files or changes to RFB.
struct MicFormat: Equatable, Sendable {
    let rate: Int
    var frames: Int { rate / 50 } // 20 ms
    var bytes: Int { frames * MemoryLayout<Int16>.size }

    init?(_ rate: Int) {
        guard [44_100, 48_000].contains(rate) else { return nil }
        self.rate = rate
    }

    func greeting(user: String) -> String {
        "MIC1 \(rate) \(Data(user.utf8).base64EncodedString())"
    }

    static func parse(_ line: String, user: String) throws -> Self {
        switch line {
        case "NO_INPUT": throw MicFailure.device
        case "NO_CONSOLE": throw MicFailure.account
        case "IN_USE": throw MicFailure.busy
        default: break
        }
        let parts = line.split(separator: " ")
        guard parts.count == 3, parts[0] == "MIC1", let rate = Int(parts[1]),
              let format = MicFormat(rate) else { throw MicFailure.receiver }
        guard !user.isEmpty, line == format.greeting(user: user) else { throw MicFailure.account }
        return format
    }
}

enum MicFailure: Error, LocalizedError {
    case tunnel, receiver, device, account, busy, permission, recording, interrupted
    var errorDescription: String? {
        switch self {
        case .tunnel: "Use a running SSH tunnel to Screen Sharing on the SSH host itself."
        case .receiver: "Install this version of RelayBar in Applications on the remote Mac and allow SSH commands."
        case .device: "On the remote Mac, install BlackHole 2ch and set its format to 44.1 or 48 kHz in Audio MIDI Setup."
        case .account: "Use the same short username for SSH, Screen Sharing and the active desktop on the remote Mac."
        case .busy: "Another session is already sending audio to this Mac."
        case .permission: "Allow RelayBar in Privacy & Security → Microphone on this Mac."
        case .recording: "Check this Mac’s microphone in System Settings → Sound → Input."
        case .interrupted: "Microphone forwarding stopped. Check the SSH connection and remote audio device."
        }
    }
}

enum MicPacket: UInt8 { case mute, samples, ping }

/// One fixed-size ring between the SSH reader and the real-time output thread.
/// Overflow drops old voice data. Underflow and contention produce silence.
final class MicSamples: Sendable {
    private struct Buffer {
        var values: [Int16]
        var read = 0
        var count = 0
        var received: UInt64 = 0
        var rendered: UInt64 = 0
        var callbacks: UInt64 = 0
    }
    let format: MicFormat
    private let storage: OSAllocatedUnfairLock<Buffer>

    init(format: MicFormat) {
        self.format = format
        storage = OSAllocatedUnfairLock(initialState: Buffer(values: .init(repeating: 0, count: format.frames * 6)))
    }

    var progress: (received: UInt64, rendered: UInt64, callbacks: UInt64) {
        storage.withLock { ($0.received, $0.rendered, $0.callbacks) }
    }

    func clear() {
        storage.withLock { buffer in
            buffer.read = 0
            buffer.count = 0
            buffer.values.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
        }
    }

    func append(_ packet: Data) throws {
        guard packet.count == format.bytes else { throw MicFailure.interrupted }
        storage.withLock { buffer in
            let capacity = buffer.values.count
            let drop = max(0, buffer.count + format.frames - capacity)
            buffer.read = (buffer.read + drop) % capacity
            buffer.count -= drop
            packet.withUnsafeBytes { bytes in
                for index in 0..<format.frames {
                    let sample = bytes.loadUnaligned(fromByteOffset: index * 2, as: Int16.self)
                    buffer.values[(buffer.read + buffer.count + index) % capacity] = Int16(littleEndian: sample)
                }
            }
            buffer.count += format.frames
            buffer.received += UInt64(format.frames)
        }
    }

    /// Mirror the mono stream into both channels of the virtual input.
    func render(_ output: UnsafeMutableBufferPointer<Int16>, channels: Int = 1) {
        output.update(repeating: 0)
        _ = storage.withLockIfAvailableUnchecked { buffer in
            buffer.callbacks &+= 1
            let size = min(output.count / channels, buffer.count)
            for index in 0..<size {
                for channel in 0..<channels { output[index * channels + channel] = buffer.values[buffer.read] }
                buffer.read = (buffer.read + 1) % buffer.values.count
            }
            buffer.count -= size
            buffer.rendered &+= UInt64(size)
        }
    }
}

/// No child may retain the virtual input after SSH goes away. Every frame has
/// a deadline, including a partial header or body left behind by an interrupted writer.
struct MicReceiver {
    let input: Int32
    let output: Int32
    var timeout: Int32 = 6_000

    func send(_ text: String) throws {
        let message = Data((text + "\n").utf8)
        let sent = message.withUnsafeBytes { Darwin.write(output, $0.baseAddress, $0.count) }
        guard sent == message.count else { throw MicFailure.interrupted }
    }

    private func read(_ size: Int) throws -> Data {
        let end = ContinuousClock.now + .milliseconds(Int(timeout))
        var packet = Data(count: size)
        try packet.withUnsafeMutableBytes { raw in
            var offset = 0
            while offset < size {
                var fd = pollfd(fd: input, events: Int16(POLLIN), revents: 0)
                let left = ContinuousClock.now.duration(to: end).components
                let ms = left.seconds * 1_000 + left.attoseconds / 1_000_000_000_000_000
                guard ms > 0, poll(&fd, 1, Int32(ms)) == 1 else { throw MicFailure.interrupted }
                let count = Darwin.read(input, raw.baseAddress! + offset, size - offset)
                guard count > 0 else { throw MicFailure.interrupted }
                offset += count
            }
        }
        return packet
    }

    func receive(user: String, samples: MicSamples, stillValid: () -> Bool) throws {
        defer { samples.clear() }
        try send(samples.format.greeting(user: user))
        var last = samples.progress
        while true {
            guard let byte = try read(1).first, let packet = MicPacket(rawValue: byte) else {
                throw MicFailure.interrupted
            }
            switch packet {
            case .samples:
                try samples.append(read(samples.format.bytes))
            case .mute:
                samples.clear()
            case .ping:
                let next = samples.progress
                guard stillValid(), next.callbacks > last.callbacks else { throw MicFailure.interrupted }
                try send(next.rendered > last.rendered ? "AUDIO" : "IDLE")
                last = next
            }
        }
    }
}
