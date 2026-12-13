import Foundation

/// Pixel limits apply to the initial desktop, later updates and outgoing requests alike.
struct VNCSize: Equatable, Hashable, Sendable, CustomStringConvertible {
    static let maxSide = 8192
    static let maxPixels = 10_485_760

    let width: Int
    let height: Int

    init?(_ width: Int, _ height: Int) {
        guard (1...Self.maxSide).contains(width), (1...Self.maxSide).contains(height),
              width * height <= Self.maxPixels else { return nil }
        self.width = width
        self.height = height
    }

    var description: String { "\(width) × \(height)" }
    var points: CGSize { CGSize(width: width, height: height) }
    var bytes: [UInt8] {
        [UInt8(width >> 8), UInt8(truncatingIfNeeded: width),
         UInt8(height >> 8), UInt8(truncatingIfNeeded: height)]
    }

    /// Scale both axes together on displays larger than the decoder budget.
    static func fitting(_ viewport: CGSize, scale: CGFloat) -> Self? {
        let w = viewport.width, h = viewport.height
        guard w >= 1, h >= 1, w.isFinite, h.isFinite, scale > 0 else { return nil }
        let ratio = min(scale, CGFloat(maxSide) / max(w, h), sqrt(CGFloat(maxPixels) / (w * h)))
        return Self(Int(w * ratio), Int(h * ratio))
    }
}

/// A single head filling the framebuffer can be resized without rearranging other displays.
struct VNCScreen: Equatable, Sendable {
    let id: Data
    let flags: Data

    func request(_ size: VNCSize) -> Data {
        // SetDesktopSize (251). Preserve the screen identity and all server-specific flags.
        var packet = Data([251, 0] + size.bytes + [1, 0])
        packet.append(id)
        packet.append(contentsOf: [0, 0, 0, 0] + size.bytes)
        packet.append(flags)
        return packet
    }
}

enum VNCLayout: Equatable, Sendable {
    case legacy
    case changed(VNCSize, VNCScreen?, reason: Int)
    case refused(Int)

    static func read(_ input: VNCInput, reason: Int, status: Int, width: Int, height: Int) async throws -> Self {
        let count = try await input.number(1)
        _ = try await input.take(3)
        // On failure even the dimensions are undefined. Still consume the entire screen list.
        let screens = try await input.take(count * 16)
        if reason == 1 && status != 0 { return .refused(status) }
        guard let size = VNCSize(width, height) else { throw VNCError.size }
        var screen: VNCScreen?
        if count == 1, screens.dropFirst(4).prefix(8).elementsEqual([0, 0, 0, 0] + size.bytes) {
            screen = VNCScreen(id: screens.prefix(4), flags: screens.suffix(4))
        }
        return .changed(size, screen, reason: reason)
    }
}
