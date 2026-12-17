import Foundation

/// An isolated desktop for the app's demo host and interface checks. No network or saved login.
public extension ServerConnection {
    static let demoDesktop = ServerConnection(host: "Sample desktop", fixedPort: 5900, isSampleDesktop: true) { _, use in
        try await showDemo(use: use)
    }

    #if targetEnvironment(simulator)
    /// The simulator exercises the real negotiation and first frame. The isolated
    /// fixture has no SSH socket. Port 5911 refuses sign-in and 5912 waits for cancellation.
    static let demoLogin = ServerConnection(host: "Studio Mac", suggestedUsername: "reader") { port, use in
        try await showDemo(loginPort: port, use: use)
    }

    private static func demoMacChallenge() -> Data {
        let group = """
        ///////////JD9qiIWjCNMTGYouA3BzRKQJOCIpnzHQCC76mOxObIlFKCHmONATd75UZs806QxswKwpt8l8UN0/h
        NW1tUcJF5IW1dmJefsb0TELppjftawv/XLb0Brft7jhr+1qJn6WunyQRfEsf5kkoZlHs5lOB//////////8=
        """
        let prime = Data(base64Encoded: group, options: .ignoreUnknownCharacters)!
        return Data([0, 2, 0, 128]) + prime + Data(count: 127) + Data([2])
    }
    #endif

    private static func showDemo(loginPort: UInt16? = nil, use: Session) async throws {
        let data = AsyncStream<Data>.makeStream(bufferingPolicy: .bufferingNewest(1))
        defer { data.continuation.finish() }
        let size = VNCSize(2048, 1152)!
        let desktop = Data([0, 0, 0, 0] + size.bytes) + Data(count: 20) + demoFrame(size, requested: false)
        if loginPort != nil {
            data.continuation.yield(Data("RFB 003.889\n".utf8) + Data([2, 2, 30]))
        } else {
            data.continuation.yield(Data("RFB 003.008\n".utf8) + Data([1, 1]) + desktop)
        }
        try await use(ServerStream(read: {
            for await packet in data.stream { return packet }
            return nil
        }, write: { packet in
            #if targetEnvironment(simulator)
            if let loginPort, packet == Data([2]) || packet == Data([30]) {
                guard loginPort != 5912 else { return }
                let challenge = packet == Data([30]) ? demoMacChallenge() : Data(count: 16)
                data.continuation.yield(challenge + (loginPort == 5911 ? Data([0, 0, 0, 1]) : desktop))
                return
            }
            #endif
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
