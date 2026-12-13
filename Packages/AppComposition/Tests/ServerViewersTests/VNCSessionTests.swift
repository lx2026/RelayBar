import Composition
import CoreGraphics
import SwiftUI
import XCTest
@testable import ServerViewers

private actor Peer {
    var bytes: Data
    var sent: [Data] = []
    var frames: [Data] = []
    var clipboard: [Data] = []
    func copy(_ text: Data) { clipboard.append(text) }
    var layouts: [VNCLayout] = []
    func record(_ layout: VNCLayout) { layouts.append(layout) }
    let fragment: Int

    init(_ bytes: Data, fragment: Int) {
        self.bytes = bytes
        self.fragment = fragment
    }

    func read() -> Data? {
        guard !bytes.isEmpty else { return nil }
        let packet = bytes.prefix(fragment)
        bytes.removeFirst(packet.count)
        return packet
    }

    func write(_ bytes: Data) { sent.append(bytes) }
    func display(_ bytes: Data) { frames.append(bytes) }
}

final class VNCSessionTests: XCTestCase {
    private let banner = Data("RFB 003.008\n".utf8)
    private let desktop = Data([0, 2, 0, 1]) + Data(count: 20)
    private let update = Data([0, 0, 0, 1])
    private let raw = Data([0, 0, 0, 0, 0, 2, 0, 1, 0, 0, 0, 0])
    private var welcome: Data { banner + Data([1, 1, 0, 0, 0, 0]) + desktop }

    private func play(_ bytes: Data, fragment: Int = 1, password: String = "",
                      expecting error: VNCError = .ended) async throws -> Peer {
        let peer = Peer(bytes, fragment: fragment)
        let stream = ServerStream(read: { await peer.read() }, write: { await peer.write($0) })
        do {
            try await VNCSession.watch(stream, password: password,
                                       layout: { await peer.record($0) }, clipboard: { await peer.copy($0) }) { image in
                let pixels = try XCTUnwrap(image.dataProvider?.data)
                await peer.display(pixels as Data)
            }
            XCTFail("Expected end of stream")
        } catch let actual as VNCError {
            XCTAssertEqual(actual, error)
        }
        return peer
    }

    func testFragmentedDesktopIncrementalUpdateAndResize() async throws {
        let pixels = Data([1, 2, 3, 0, 4, 5, 6, 0])
        var input = welcome + update + raw + pixels
        input += Data([2, 3, 0, 0, 0, 0, 0, 0, 1, 65]) // bell and clipboard
        input += update + Data([0, 1, 0, 0, 0, 1, 0, 1, 0, 0, 0, 0, 9, 8, 7, 0])
        input += update + Data([0, 0, 0, 0, 0, 1, 0, 1, 255, 255, 255, 33])
        input += update + Data([0, 0, 0, 0, 0, 1, 0, 1, 0, 0, 0, 0, 8, 7, 6, 0])
        for chunk in [1, 1024] {
            let peer = try await play(input, fragment: chunk)
            let frames = await peer.frames
            let received = await peer.clipboard
            XCTAssertEqual(received, [Data([65])])
            XCTAssertEqual(frames, [pixels, Data([1, 2, 3, 0, 9, 8, 7, 0]), Data([8, 7, 6, 0])])
            let sent = await peer.sent
            XCTAssertEqual(Array(sent.prefix(3)), [banner, Data([1]), Data([1])])
            XCTAssertEqual(sent.dropFirst(4).map { Array($0.prefix(2)) },
                           [[3, 0], [3, 1], [3, 1], [3, 0], [3, 1]])
        }
    }

    func testExtendedSizeDiscoveryRefusalAndResizeWithoutBlankFrames() async throws {
        func layout(_ reason: UInt8, _ status: UInt8, _ width: UInt8) -> Data {
            let rect = Data([0, reason, 0, status, 0, width, 0, 1, 255, 255, 254, 204, 1, 0, 0, 0])
            let screen = Data([1, 2, 3, 4, 0, 0, 0, 0, 0, width, 0, 1, 9, 8, 7, 6])
            return update + rect + screen
        }
        let original = Data([1, 2, 3, 0, 4, 5, 6, 0])
        let patch = Data([0, 0, 0, 0, 0, 1, 0, 1, 0, 0, 0, 0, 9, 8, 7, 0])
        var input = welcome + layout(0, 0, 2) + update + raw + original
        input += layout(0, 0, 2) + layout(1, 1, 0) + update + patch
        input += layout(1, 0, 1) + update + patch
        let screen = VNCScreen(id: Data([1, 2, 3, 4]), flags: Data([9, 8, 7, 6]))
        for fragment in [1, 32_768] {
            let peer = try await play(input, fragment: fragment)
            let frames = await peer.frames
            let layouts = await peer.layouts
            let packets = await peer.sent
            XCTAssertEqual(layouts, [.changed(VNCSize(2, 1)!, screen, reason: 0),
                                     .changed(VNCSize(2, 1)!, screen, reason: 0),
                                     .refused(1), .changed(VNCSize(1, 1)!, screen, reason: 1)])
            XCTAssertEqual(frames, [original, Data([9, 8, 7, 0, 4, 5, 6, 0]), Data([9, 8, 7, 0])])
            XCTAssertEqual(packets[3].suffix(8), Data([255, 255, 254, 204, 255, 255, 255, 33]))
            XCTAssertEqual(packets.dropFirst(4).filter { $0.starts(with: [3, 0]) }.count, 1)
            XCTAssertEqual(packets.last, Data([3, 1, 0, 0, 0, 0, 0, 1, 0, 1]))
        }
        _ = try await play(welcome + layout(0, 0, 0), expecting: .size)
    }

    func testMultipleScreensStayViewableWithoutRequestingLayoutChanges() async throws {
        let head = Data([0, 0, 0, 0, 0, 2, 0, 1, 255, 255, 254, 204, 2, 0, 0, 0])
        let screens = Data([0,0,0,1, 0,0,0,0, 0,1,0,1, 0,0,0,0, 0,0,0,2, 0,1,0,0, 0,1,0,1, 0,0,0,0])
        var input = welcome + update + head + screens
        input += update + raw + Data(repeating: 7, count: 8)
        let peer = try await play(input)
        let layouts = await peer.layouts
        let frames = await peer.frames
        XCTAssertEqual(layouts, [.changed(VNCSize(2, 1)!, nil, reason: 0)])
        XCTAssertEqual(frames, [Data(repeating: 7, count: 8)])
    }

    func test4KFrameAndIncrementalCostWhileDisplayingPreviousImage() async throws {
        let chunk = Data(repeating: 0x67, count: 65_536)
        let input = VNCInput(ServerStream(read: { chunk }, write: { _ in }))
        var frame = try Framebuffer(width: 3840, height: 2160)
        let clock = ContinuousClock()
        let start = clock.now
        try await frame.draw(x: 0, y: 0, width: 3840, height: 2160, from: input)
        var displayed = try frame.image()
        let full = start.duration(to: clock.now)
        let patch = Data(repeating: 0xAC, count: 64 * 64 * 4)
        let patches = VNCInput(ServerStream(read: { patch }, write: { _ in }))
        var times = [Duration]()
        for i in 0..<24 {
            let before = clock.now
            try await frame.draw(x: i * 64, y: 2000, width: 64, height: 64, from: patches)
            let next = try frame.image()
            withExtendedLifetime(displayed) { times.append(before.duration(to: clock.now)) }
            displayed = next
        }
        times.sort()
        print("4K decode and image creation: full \(full), 64 × 64 median \(times[12]), p95 \(times[22])")
        let bytes = try XCTUnwrap(displayed.dataProvider?.data) as Data
        XCTAssertEqual(bytes.count, 3840 * 2160 * 4)
        XCTAssertEqual(bytes[2000 * 3840 * 4], 0xAC)
        XCTAssertEqual(bytes[(2000 * 3840 + 24 * 64) * 4], 0x67)
        XCTAssertEqual(bytes.last, 0x67)
    }

    func testFullHDFrameAndPatchAcrossStripBoundaries() async throws {
        let size = Data([7, 128, 4, 56]) // 1920 × 1080
        var input = banner + Data([1, 1, 0, 0, 0, 0]) + size + Data(count: 20)
        input += update + Data(count: 4) + size + Data(count: 4)
        input += Data(repeating: 5, count: 1920 * 1080 * 4)
        // Ten rows at x=1, ending one pixel short of the right edge.
        input += update + Data([0, 1, 0, 4, 7, 126, 0, 10, 0, 0, 0, 0])
        input += Data(repeating: 99, count: 1918 * 10 * 4)
        let peer = try await play(input, fragment: 32_767)
        let frames = await peer.frames
        XCTAssertEqual(frames.count, 2)
        let last = try XCTUnwrap(frames.last)
        for y in [3, 4, 11, 12, 13, 14] {
            let offset = y * 1920 * 4
            XCTAssertEqual(last[offset], 5)
            XCTAssertEqual(last[offset + 4], (4..<14).contains(y) ? 99 : 5)
            XCTAssertEqual(last[offset + 1919 * 4], 5)
        }
        XCTAssertEqual(frames.first?[4 * 1920 * 4 + 4], 5)
    }

    @MainActor
    func testLateDisconnectCannotClearAReplacementSession() async throws {
        let monitor = VNCMonitor()
        let connection = ServerConnection(host: "fixture") { _, _ in
            await MainActor.run {
                monitor.stop()
                monitor.start()
            }
            throw VNCError.ended
        }
        monitor.start()
        let first = try XCTUnwrap(monitor.attempt)
        await monitor.run(connection, port: 5900, password: "", id: first)
        XCTAssertNotNil(monitor.attempt)
        XCTAssertNotEqual(monitor.attempt, first)
        XCTAssertNil(monitor.issue)
        monitor.stop()
    }

    func testZlibDictionaryAndCopyRectAcrossUpdates() async throws {
        // Two Z_SYNC_FLUSH boundaries from a single zlib stream. The patch refers back
        // to the second pixel in the first rectangle, including across a raw copy.
        let full = Data([0, 0, 0, 0, 0, 2, 0, 1, 0, 0, 0, 6, 0, 0, 0, 16])
        let copy = Data([0, 1, 0, 0, 0, 1, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0])
        let patch = Data([0, 0, 0, 0, 0, 1, 0, 1, 0, 0, 0, 6, 0, 0, 0, 8])
        var input = welcome + update + full
        input += Data([120, 156, 98, 100, 98, 102, 96, 97, 101, 99, 0, 0, 0, 0, 255, 255])
        input += update + copy + update + patch + Data([2, 97, 0, 0, 0, 0, 255, 255])
        for chunk in [1, 1024] {
            let peer = try await play(input, fragment: chunk)
            let frames = await peer.frames
            XCTAssertEqual(frames, [Data([1, 2, 3, 0, 4, 5, 6, 0]), Data([1, 2, 3, 0, 1, 2, 3, 0]),
                                    Data([4, 5, 6, 0, 1, 2, 3, 0])])
        }
        _ = try await play(welcome + update + copy.dropLast(2) + Data([0, 1]), expecting: .invalid)
        _ = try await play(welcome + update + full.dropLast(4) + Data([255, 255, 255, 255]), expecting: .invalid)
        _ = try await play(welcome + update + full + Data(count: 16), expecting: .invalid)
        var overrun = input.prefix(welcome.count + update.count + full.count + 16)
        overrun[welcome.count + update.count + 5] = 1
        _ = try await play(overrun, expecting: .invalid)
    }

    func testOverlappingScrollBothDirections() async throws {
        let size = Data([0, 3, 0, 3])
        var input = banner + Data([1, 1, 0, 0, 0, 0]) + size + Data(count: 20)
        input += update + Data(count: 4) + size + Data(count: 4)
        input += Data((1...9).flatMap { [UInt8($0), 0, 0, 0] })
        input += update + Data([0, 1, 0, 1, 0, 2, 0, 2, 0, 0, 0, 1, 0, 0, 0, 0])
        input += update + Data([0, 0, 0, 0, 0, 3, 0, 2, 0, 0, 0, 1, 0, 0, 0, 1])
        let peer = try await play(input)
        let frames = await peer.frames.map { bytes in stride(from: 0, to: 36, by: 4).map { bytes[$0] } }
        XCTAssertEqual(frames, [[1,2,3, 4,5,6, 7,8,9], [1,2,3, 4,1,2, 7,4,5], [4,1,2, 7,4,5, 7,4,5]])
    }

    func testClassicAuthenticationAndRefusal() async throws {
        let challenge = Data(0..<16)
        let response = try VNCSession.response(to: challenge, password: "password")
        XCTAssertEqual(response, Data([0xb8,0x66,0x92,0x41,0x25,0xc8,0xee,0xbb,0x9d,0xeb,0xc1,0xdb,0x61,0xc5,0x38,0xe2]))
        let auth = banner + Data([1, 2]) + challenge
        let peer = try await play(auth + Data(count: 4) + desktop, password: "password")
        let sent = await peer.sent
        XCTAssertEqual(Array(sent.prefix(4)), [banner, Data([2]), response, Data([1])])
        _ = try await play(auth, expecting: .password)
        _ = try await play(auth + Data([0, 0, 0, 1]), password: "a", expecting: .rejected)
        _ = try await play(banner + Data([1, 19]), expecting: .unsupported)
    }

    func testLongClassicPasswordUsesEightBytes() throws {
        let challenge = Data(0..<16)
        XCTAssertEqual(try VNCSession.response(to: challenge, password: "password and more"),
                       try VNCSession.response(to: challenge, password: "password"))
    }

    func testOlderServersSkipSecurityResultForNone() async throws {
        for (version, types) in [("003", Data([0, 0, 0, 1])), ("007", Data([1, 1]))] {
            let input = Data("RFB 003.\(version)\n".utf8) + types + desktop
            let peer = try await play(input)
            let sent = await peer.sent
            XCTAssertEqual(sent.last, Data([3, 0, 0, 0, 0, 0, 0, 2, 0, 1]))
        }
    }

    func testRejectsBadDimensionsAndTruncatedUpdates() async throws {
        _ = try await play(banner + Data([1, 1, 0, 0, 0, 0, 255, 255, 255, 255]), expecting: .size)
        _ = try await play(welcome + update + Data([0, 1]) + raw.dropFirst(2), expecting: .invalid)
        _ = try await play(welcome + Data([3, 0, 0, 0, 255, 255, 255, 255]), expecting: .invalid)
        let peer = try await play(welcome + update + raw + Data([1, 2]))
        let frames = await peer.frames
        XCTAssertTrue(frames.isEmpty)
    }
}
