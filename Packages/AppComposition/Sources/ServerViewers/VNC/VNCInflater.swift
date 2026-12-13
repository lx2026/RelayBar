import CZlib
import Foundation

/// RFB encoding 6 keeps the zlib dictionary for the lifetime of the connection,
/// even when the desktop changes size. Never allocate a second full decoded rectangle.
final class VNCInflater {
    private let state = UnsafeMutablePointer<z_stream>.allocate(capacity: 1)
    private var output = [UInt8](repeating: 0, count: 65_536)

    init() throws {
        state.initialize(to: z_stream())
        guard inflateInit_(state, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
        else { throw VNCError.invalid }
    }

    deinit {
        inflateEnd(state)
        state.deinitialize(count: 1)
        state.deallocate()
    }

    func decode(_ chunk: Data, consume: (UnsafeRawBufferPointer) throws -> Void) throws {
        try chunk.withUnsafeBytes { input in
            state.pointee.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: Bytef.self).baseAddress)
            state.pointee.avail_in = uInt(input.count)
            defer { state.pointee.next_in = nil }
            try output.withUnsafeMutableBufferPointer { buffer in
                defer { state.pointee.next_out = nil }
                repeat {
                    state.pointee.next_out = buffer.baseAddress
                    state.pointee.avail_out = uInt(buffer.count)
                    let status = inflate(state, Z_SYNC_FLUSH)
                    if status == Z_BUF_ERROR, state.pointee.avail_in == 0 { break }
                    guard status == Z_OK else { throw VNCError.invalid }
                    let count = buffer.count - Int(state.pointee.avail_out)
                    if count > 0 { try consume(UnsafeRawBufferPointer(rebasing: UnsafeRawBufferPointer(buffer).prefix(count))) }
                } while state.pointee.avail_in > 0 || state.pointee.avail_out == 0
            }
        }
    }
}
