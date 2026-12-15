import CommonCrypto
import CoreGraphics
import Foundation

enum VNCError: LocalizedError, Equatable {
    case ended, invalid, unsupported, password, rejected, size, stalled
    case macUserRequired, macUserUnavailable, macCredentials, macRejected, savedLoginUnavailable

    var errorDescription: String? {
        switch self {
        case .ended: "The server closed the connection."
        case .invalid: "The server sent an invalid VNC response. Check the port."
        case .unsupported: "This server needs a different VNC version or authentication method."
        case .macUserRequired: "This server uses Mac User. Sign in with an account allowed to share this Mac’s screen."
        case .macUserUnavailable: "This server doesn’t offer Mac User sign-in. Check the host and port."
        case .macCredentials: "Enter a Mac username and password, each up to 63 UTF-8 bytes."
        case .macRejected: "The Mac refused sign-in. Check the account, password and Screen Sharing access."
        case .savedLoginUnavailable: "Couldn’t verify the saved login. Check the SSH host and enter the password again."
        case .password: "Enter the server’s VNC password."
        case .rejected: "The server refused the VNC connection. Check its password and access settings."
        case .stalled: "The connection couldn’t keep up with input. Reconnect to resume."
        case .size: "The desktop is too large. Reduce the resolution on the server."
        }
    }
}

/// One reader per stream. SSH packet boundaries are unrelated to RFB messages.
final class VNCInput {
    private let stream: ServerStream
    private var buffer = Data()
    private var inflater: VNCInflater?

    init(_ stream: ServerStream) { self.stream = stream }

    func take(_ count: Int) async throws -> Data {
        try Task.checkCancellation()
        while buffer.count < count {
            guard let next = try await stream.read(), !next.isEmpty else { throw VNCError.ended }
            if buffer.isEmpty { buffer = next } else { buffer.append(next) }
        }
        defer { buffer.removeFirst(count) }
        return buffer.prefix(count)
    }

    /// Feed the framebuffer directly from network chunks, including partial rows.
    func readPixels(count: Int, compressed: Bool, consume: (UnsafeRawBufferPointer) throws -> Void) async throws {
        var remaining = count
        if compressed {
            remaining = try await number(4)
            guard remaining > 0, remaining <= count + count / 100 + 1024 else { throw VNCError.invalid }
            if inflater == nil { inflater = try VNCInflater() }
        }
        while remaining > 0 {
            try Task.checkCancellation()
            if buffer.isEmpty {
                guard let next = try await stream.read(), !next.isEmpty else { throw VNCError.ended }
                buffer = next
            }
            let chunk = buffer.prefix(min(remaining, 65_536))
            remaining -= chunk.count
            buffer.removeFirst(chunk.count)
            if compressed {
                try inflater?.decode(chunk, consume: consume)
            } else {
                try chunk.withUnsafeBytes(consume)
            }
        }
    }

    func number(_ count: Int) async throws -> Int {
        try await take(count).reduce(0) { ($0 << 8) | Int($1) }
    }

    func skipText(upTo limit: Int) async throws {
        let count = try await number(4)
        guard count <= limit else { throw VNCError.invalid }
        _ = try await take(count)
    }
}

/// RFB 3.3, 3.7 and 3.8 (RFC 6143). The client requests a shared desktop and
/// keeps one framebuffer request in flight. Pointer events share its ordered writer.
enum VNCSession {
    static func watch(_ stream: ServerStream, password: String, macUser: String? = nil,
                      authenticated: @Sendable (Bool) async -> Void = { _ in },
                      layout: @Sendable (VNCLayout) async -> Void = { _ in },
                      clipboard: @Sendable (Data) async -> Void = { _ in },
                      display: @Sendable (CGImage) async throws -> Void) async throws {
        let input = VNCInput(stream)
        let usedPassword = try await negotiate(input, stream, password, macUser: macUser)
        await authenticated(usedPassword)
        try await stream.write(Data([1])) // Shared ClientInit
        var frame = try await Framebuffer(width: input.number(2), height: input.number(2))
        _ = try await input.take(16) // Replace the server's pixel format.
        try await input.skipText(upTo: 65_536)
        try await stream.write(Data([
            0, 0, 0, 0, 32, 24, 0, 1, 0, 255, 0, 255, 0, 255, 16, 8, 0, 0, 0, 0,
            2, 0, 0, 5, 0, 0, 0, 1, 0, 0, 0, 6, // CopyRect, zlib
            0, 0, 0, 0, 255, 255, 254, 204, 255, 255, 255, 33 // Raw, ExtendedDesktopSize (-308), DesktopSize (-223)
        ]))
        var incremental = false
        while true {
            let start = ContinuousClock.now
            try await stream.write(Data([3, incremental ? 1 : 0, 0, 0, 0, 0,
                                         UInt8(frame.width >> 8), UInt8(truncatingIfNeeded: frame.width),
                                         UInt8(frame.height >> 8), UInt8(truncatingIfNeeded: frame.height)]))
            let result = try await update(input, frame: &frame, layout: layout, clipboard: clipboard)
            if result == .pixels { try await display(frame.image()) }
            // A non-incremental request itself elicits ExtendedDesktopSize. Never echo it in a loop.
            incremental = result != .legacyResize
            // Backpressure on a busy desktop. An idle desktop waits in the stream read.
            if incremental {
                try await Task.sleep(until: start + .milliseconds(16), clock: .continuous)
            }
        }
    }

    #if os(macOS)
    private static let supportsMacUser = true
    #else
    private static let supportsMacUser = false
    #endif

    private static func negotiate(_ input: VNCInput, _ stream: ServerStream, _ password: String,
                                  macUser: String?) async throws -> Bool {
        let greeting = String(decoding: try await input.take(12), as: UTF8.self)
        let version = supportsMacUser && greeting == "RFB 003.889\n" ? "RFB 003.008\n" : greeting
        guard ["RFB 003.003\n", "RFB 003.007\n", "RFB 003.008\n"].contains(version)
        else { throw VNCError.unsupported }
        try await stream.write(Data(version.utf8))
        let authentication: Int
        if version == "RFB 003.003\n" {
            authentication = try await input.number(4)
        } else {
            let count = try await input.number(1)
            guard count > 0 else { throw VNCError.rejected }
            let offered = try await input.take(count)
            if macUser != nil {
                guard offered.contains(30) else { throw VNCError.macUserUnavailable }
                authentication = 30
            } else if supportsMacUser && offered.contains(30), password.isEmpty || !offered.contains(2) {
                throw VNCError.macUserRequired
            } else if offered.contains(2), !password.isEmpty || !offered.contains(1) { authentication = 2 }
            else if offered.contains(1) { authentication = 1 }
            else { throw VNCError.unsupported }
            try await stream.write(Data([UInt8(authentication)]))
        }
        // In 3.3 the server picks the method. A Mac password must never enter classic VNC.
        if authentication == 0 { throw VNCError.rejected }
        if macUser != nil && authentication != 30 { throw VNCError.macUserUnavailable }
        switch authentication {
        #if os(macOS)
        case 30:
            guard let macUser else { throw VNCError.macUserRequired }
            let reply = try await MacScreenSharing.reply(input, username: macUser, password: password)
            try Task.checkCancellation()
            try await stream.write(reply)
        #endif
        case 1: break
        case 2:
            let challenge = try await input.take(16)
            try Task.checkCancellation()
            try await stream.write(response(to: challenge, password: password))
        default: throw VNCError.unsupported
        }
        if authentication != 1 || version == "RFB 003.008\n" {
            guard try await input.number(4) == 0 else {
                throw authentication == 30 ? VNCError.macRejected : VNCError.rejected
            }
        }
        return authentication != 1
    }

    /// Classic VNC uses a bit-reversed eight-byte DES key for its two challenge blocks.
    static func response(to challenge: Data, password: String) throws -> Data {
        // RFC 6143 §7.2.2 uses the first eight bytes, including for longer passwords.
        let bytes = password.utf8.prefix(8)
        guard !bytes.isEmpty, challenge.count == 16 else { throw VNCError.password }
        var key = [UInt8](repeating: 0, count: 8)
        for (index, byte) in bytes.enumerated() {
            for bit in 0..<8 { key[index] |= ((byte >> bit) & 1) << (7 - bit) }
        }
        var output = [UInt8](repeating: 0, count: 16)
        var written = 0
        let result = CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmDES), CCOptions(kCCOptionECBMode),
                             key, key.count, nil, Array(challenge), challenge.count, &output, 16, &written)
        guard result == kCCSuccess, written == 16 else { throw VNCError.invalid }
        return Data(output)
    }

    private enum Update { case pixels, metadata, legacyResize }

    private static func update(_ input: VNCInput, frame: inout Framebuffer,
                               layout: @Sendable (VNCLayout) async -> Void,
                               clipboard: @Sendable (Data) async -> Void) async throws -> Update {
        while true {
            switch try await input.number(1) {
            case 0:
                _ = try await input.take(1)
                let count = try await input.number(2)
                var result = Update.metadata
                for index in 0..<count {
                    let x = try await input.number(2)
                    let y = try await input.number(2)
                    let width = try await input.number(2)
                    let height = try await input.number(2)
                    let encoding = try await input.number(4)
                    switch encoding {
                    case 0xffff_ff21:
                        guard index == count - 1 else { throw VNCError.invalid }
                        frame = try Framebuffer(width: width, height: height)
                        await layout(.legacy)
                        return .legacyResize
                    case 0xffff_fecc:
                        let change = try await VNCLayout.read(input, reason: x, status: y, width: width, height: height)
                        if case .changed(let size, _, _) = change,
                           size.width != frame.width || size.height != frame.height {
                            frame = try Framebuffer(width: size.width, height: size.height)
                            result = .metadata
                        }
                        await layout(change)
                    case 0, 6:
                        result = .pixels
                        try await frame.draw(x: x, y: y, width: width, height: height,
                                             from: input, compressed: encoding == 6)
                    case 1:
                        result = .pixels
                        try await frame.copy(x: x, y: y, width: width, height: height,
                                             fromX: input.number(2), fromY: input.number(2))
                    default: throw VNCError.unsupported
                    }
                }
                return result
            case 2: continue // Bell
            case 3:
                _ = try await input.take(3)
                let count = try await input.number(4)
                guard count <= 1 << 20 else { throw VNCError.invalid }
                await clipboard(try await input.take(count))
            default: throw VNCError.invalid
            }
        }
    }
}
