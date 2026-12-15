import Foundation

/// An isolated desktop for the app's demo host and interface checks. No network or saved login.
public extension ServerConnection {
    static let demoDesktop = ServerConnection(host: "viewer.invalid", fixedPort: 5900) { _, use in
        try await showDemo(password: false, use: use)
    }

    #if targetEnvironment(simulator)
    /// A local challenge for exercising credential recall on an isolated simulator profile.
    static let demoLogin = ServerConnection(host: "viewer.invalid") { _, use in
        try await showDemo(password: true, use: use)
    }
    #endif

    private static func showDemo(password: Bool, use: Session) async throws {
        let data = AsyncStream<Data>.makeStream(bufferingPolicy: .bufferingNewest(1))
        defer { data.continuation.finish() }
        let size = VNCSize(2048, 1152)!
        var hello = Data("RFB 003.008\n".utf8)
        hello.append(password ? Data([1, 2]) + Data(count: 16) : Data([1, 1]))
        hello.append(Data([0, 0, 0, 0] + size.bytes))
        hello.append(Data(count: 20))
        hello.append(demoFrame(size, requested: false))
        data.continuation.yield(hello)
        try await use(ServerStream(read: {
            for await packet in data.stream { return packet }
            return nil
        }, write: { packet in
            guard packet.count == 24, packet.first == 251 else { return }
            let header = [UInt8](packet.prefix(6))
            if let next = VNCSize(Int(header[2]) * 256 + Int(header[3]), Int(header[4]) * 256 + Int(header[5])) {
                data.continuation.yield(demoFrame(next, requested: true))
            }
        }))
    }

    private static func demoFrame(_ size: VNCSize, requested: Bool) -> Data {
        let update: [UInt8] = [0, 0, 0, 1]
        var data = Data(update + [0, requested ? 1 : 0, 0, 0] + size.bytes)
        data.append(contentsOf: [255, 255, 254, 204, 1, 0, 0, 0, 0, 0, 0, 7, 0, 0, 0, 0])
        data.append(contentsOf: size.bytes + [0, 0, 0, 0])
        data.append(contentsOf: update + [0, 0, 0, 0] + size.bytes + [0, 0, 0, 0])
        // Alternating blocks make scale, pan and edge clipping easy to check.
        let row = (0..<size.width).map { $0 / 128 % 2 == 0 ? UInt32(0x35546a) : UInt32(0x76a299) }
        let even = row.withUnsafeBytes { Data($0) }
        let odd = Array(row.reversed()).withUnsafeBytes { Data($0) }
        for y in 0..<size.height { data.append(y / 128 % 2 == 0 ? even : odd) }
        return data
    }
}
