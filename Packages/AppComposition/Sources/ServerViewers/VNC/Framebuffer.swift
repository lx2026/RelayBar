import CoreGraphics
import Foundation

/// Matches the 32-bit little-endian BGRX pixel format requested from the server.
/// Keep unchanged regions between incremental updates. Publish once per complete update.
struct Framebuffer {
    let width: Int
    let height: Int
    private var pixels: Data

    init(width: Int, height: Int) throws {
        guard VNCSize(width, height) != nil else { throw VNCError.size }
        self.width = width
        self.height = height
        pixels = Data(count: width * height * 4)
    }

    private func contains(x: Int, y: Int, width w: Int, height h: Int) -> Bool {
        x >= 0 && y >= 0 && w > 0 && h > 0 && x + w <= width && y + h <= height
    }

    mutating func draw(x: Int, y: Int, width w: Int, height h: Int,
                       from input: VNCInput, compressed: Bool = false) async throws {
        guard contains(x: x, y: y, width: w, height: h) else { throw VNCError.invalid }
        let pitch = width * 4
        let rowBytes = w * 4
        let total = rowBytes * h
        let start = y * pitch + x * 4
        var written = 0
        try await input.readPixels(count: total, compressed: compressed) { source in
            guard source.count <= total - written else { throw VNCError.invalid }
            pixels.withUnsafeMutableBytes { target in
                let base = target.baseAddress! + start
                if pitch == rowBytes {
                    (base + written).copyMemory(from: source.baseAddress!, byteCount: source.count)
                    written += source.count
                    return
                }
                var offset = 0
                while offset < source.count {
                    let (row, column) = written.quotientAndRemainder(dividingBy: rowBytes)
                    let length = min(rowBytes - column, source.count - offset)
                    (base + row * pitch + column).copyMemory(from: source.baseAddress! + offset, byteCount: length)
                    written += length
                    offset += length
                }
            }
        }
        guard written == total else { throw VNCError.invalid }
    }

    /// CopyRect can overlap in either direction, for example when scrolling a window.
    mutating func copy(x: Int, y: Int, width w: Int, height h: Int, fromX: Int, fromY: Int) throws {
        guard contains(x: x, y: y, width: w, height: h),
              contains(x: fromX, y: fromY, width: w, height: h) else { throw VNCError.invalid }
        let pitch = width * 4
        pixels.withUnsafeMutableBytes { buffer in
            let destination = buffer.baseAddress! + y * pitch + x * 4
            let source = buffer.baseAddress! + fromY * pitch + fromX * 4
            if w == width {
                memmove(destination, source, h * pitch)
            } else {
                for index in 0..<h {
                    let offset = (y > fromY ? h - index - 1 : index) * pitch
                    memmove(destination + offset, source + offset, w * 4)
                }
            }
        }
    }

    func image() throws -> CGImage {
        let flags = CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue))
        guard let provider = CGDataProvider(data: pixels as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: flags, provider: provider, decode: nil,
                                  shouldInterpolate: true, intent: .defaultIntent) else { throw VNCError.size }
        return image
    }
}
