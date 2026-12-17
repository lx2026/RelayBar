import CommonCrypto
import Composition
import CryptoKit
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

@MainActor private final class TestLogins: VNCLoginStore {
    var saved: [(SavedScreenLogin, String?)] = []
    var locked = false
    var reads = 0

    func savedLogins() throws -> [SavedScreenLogin] {
        if locked { throw VNCError.ended }
        return saved.map { $0.0 }
    }

    func login(at port: UInt16) -> any ScreenLoginStore { Port(owner: self, port: port) }

    func rememberPort(_ port: UInt16) throws {
        guard !saved.contains(where: { $0.0.port == port && !$0.0.account.macUser }) else { return }
        saved.insert((.init(port: port, account: ScreenAccount(username: nil), hasPassword: false), nil), at: 0)
    }

    @MainActor struct Port: ScreenLoginStore {
        let owner: TestLogins
        let port: UInt16

        func savedAccount(macUser: Bool) throws -> ScreenAccount? {
            try owner.savedLogins().first { $0.port == port && $0.account.macUser == macUser && $0.hasPassword }?.account
        }
        func password(for account: ScreenAccount) throws -> String {
            owner.reads += 1
            guard !owner.locked, let value = owner.saved.first(where: { $0.0.port == port && $0.0.account == account })?.1
            else { throw VNCError.rejected }
            return value
        }
        func save(_ password: String, for account: ScreenAccount) throws {
            try forget(macUser: account.macUser)
            owner.saved.insert((.init(port: port, account: account, hasPassword: true), password), at: 0)
        }
        func forget(macUser: Bool) throws {
            if owner.locked { throw VNCError.ended }
            owner.saved.removeAll { $0.0.port == port && $0.0.account.macUser == macUser }
        }
    }
}

@MainActor private final class ForwardLogins: ScreenLoginStore {
    var saved: [Bool: (ScreenAccount, String)] = [:]
    var writes = 0
    var reads = 0
    var changedHost = false
    func savedAccount(macUser: Bool) -> ScreenAccount? { saved[macUser]?.0 }
    func password(for account: ScreenAccount) throws -> String {
        reads += 1
        guard !changedHost, let login = saved[account.macUser], account == login.0 else { throw VNCError.rejected }
        return login.1
    }
    func save(_ password: String, for account: ScreenAccount) {
        saved[account.macUser] = (account, password)
        writes += 1
    }
    func forget(macUser: Bool) { saved[macUser] = nil }
}

final class VNCSessionTests: XCTestCase {
    private let banner = Data("RFB 003.008\n".utf8)
    private let desktop = Data([0, 2, 0, 1]) + Data(count: 20)
    private let update = Data([0, 0, 0, 1])
    private let raw = Data([0, 0, 0, 0, 0, 2, 0, 1, 0, 0, 0, 0])
    private var welcome: Data { banner + Data([1, 1, 0, 0, 0, 0]) + desktop }

    private func play(_ bytes: Data, fragment: Int = 1, password: String = "", macUser: String? = nil,
                      expecting error: VNCError = .ended) async throws -> Peer {
        let peer = Peer(bytes, fragment: fragment)
        let stream = ServerStream(read: { await peer.read() }, write: { await peer.write($0) })
        do {
            try await VNCSession.watch(stream, password: password, macUser: macUser,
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

    #if os(macOS)
    @MainActor
    func testForwardPasswordsFollowTheFirstFrameAndLoginMethod() async throws {
        let logins = ForwardLogins()
        let monitor = VNCMonitor()
        let mac = try macOffer()
        let accepted = mac + Data(count: 4) + desktop
        let rejected = mac + Data([0, 0, 0, 1])
        let frame = update + raw + Data(count: 8)
        let classic = banner + Data([1, 2]) + Data(count: 20) + desktop + frame
        func run(_ bytes: Data, _ password: String, username: String? = "reader",
                 remember: Bool = true, saved: Bool = false) async throws {
            let peer = Peer(bytes, fragment: 1024)
            let connection = ServerConnection(host: "fixture", fixedPort: 5901) { _, use in
                try await use(ServerStream(read: { await peer.read() }, write: { await peer.write($0) }))
            }
            monitor.start()
            let id = try XCTUnwrap(monitor.attempt)
            await monitor.run(connection, port: 5901, password: password, macUser: username, id: id,
                              remember: remember, screenStore: logins, useSaved: saved)
            if logins.changedHost {
                let sent = await peer.sent
                XCTAssertTrue(sent.isEmpty)
                XCTAssertEqual(monitor.issue, VNCError.savedLoginUnavailable.errorDescription)
            }
        }
        try await run(accepted, "incomplete")
        try await run(rejected, "refused")
        try await run(welcome + frame, "not used", username: nil)
        XCTAssertTrue(logins.saved.isEmpty)
        try await run(accepted + frame + frame, "first-password")
        XCTAssertEqual(logins.writes, 1)
        try await run(rejected, "wrong", remember: false)
        XCTAssertEqual(logins.saved[true]?.1, "first-password")
        try await run(classic, "classic", username: nil)
        try await run(accepted + frame, "", saved: true)
        XCTAssertEqual(logins.reads, 1)
        XCTAssertEqual(logins.writes, 2)
        logins.changedHost = true
        try await run(accepted + frame, "", saved: true)
        logins.changedHost = false
        try await run(accepted + frame, "replacement")
        XCTAssertEqual(logins.saved[true]?.1, "replacement")
        try await run(accepted + frame, "use-once", remember: false)
        XCTAssertEqual(logins.saved[true]?.1, "replacement")
        logins.forget(macUser: true)
        XCTAssertNil(logins.saved[true])
        XCTAssertEqual(logins.saved[false]?.1, "classic")
    }

    @MainActor
    func testForwardFormRecallsAccountWithoutFillingTheSecret() {
        let logins = ForwardLogins()
        logins.save("fixture", for: ScreenAccount(username: "reader"))
        var form = VNCLoginForm()
        form.selectMacUser(true, suggestedUser: "ssh-account")
        form.openScreen(logins)
        XCTAssertEqual(form.username, "reader")
        XCTAssertTrue(form.useSaved && form.valid)
        XCTAssertEqual(form.password, "")
        XCTAssertEqual(logins.reads, 0)
        form.username = "other"
        XCTAssertFalse(form.useSaved || form.valid)
        form.openScreen(logins)
        form.password = "another"
        XCTAssertFalse(form.useSaved)
        form.openScreen(logins, retrying: true)
        XCTAssertFalse(form.useSaved || form.valid)
        form.openScreen(logins)
        form.selectMacUser(false)
        form.openScreen(logins)
        XCTAssertNil(form.savedAccount)
        XCTAssertFalse(form.useSaved)
        form.selectMacUser(true)
        form.openScreen(logins)
        form.forgetScreen(logins)
        XCTAssertTrue(logins.saved.isEmpty)
        XCTAssertFalse(form.useSaved || form.remember || form.valid)
    }

    // Server chooses the synthetic private exponent 1, so the client public value is
    // also the shared secret. This lets the peer independently open the wire reply.
    private func macOffer(large: Bool = false) throws -> Data {
        let group2 = """
        ///////////JD9qiIWjCNMTGYouA3BzRKQJOCIpnzHQCC76mOxObIlFKCHmONATd75UZs806QxswKwpt8l8UN0/h
        NW1tUcJF5IW1dmJefsb0TELppjftawv/XLb0Brft7jhr+1qJn6WunyQRfEsf5kkoZlHs5lOB//////////8=
        """
        let group16 = """
        ///////////JD9qiIWjCNMTGYouA3BzRKQJOCIpnzHQCC76mOxObIlFKCHmONATd75UZs806QxswKwpt8l8UN0/h
        NW1tUcJF5IW1dmJefsb0TELppjftawv/XLb0Brft7jhr+1qJn6WunyQRfEsf5kkoZlHs5Fs9wgB8uKFjvwWY2kg2
        HFXTmmkWP6j9JM9fg2VdI9yjrZYcYvNWIIVSu57VKQdwlpZtZww1Tkq8mATxdGwIyhghfDKQXkYuNs474553LBgO
        hgObJ4Oi7Aeij7XFXfBvTFLJ3ivL9pVYFxg5lUl86pVq5RXSJhiY+gUQFXKOWoqqxC2tMxcNBFB6M6hVIavfHLpk
        7PuFBFjb7wqK6nFXXQYMfbOXD4Wm4eTHq/WujNsJM9cejJTgSiVhnc7j0iYa0u5r8S/6BtmKCGTYdgJzPshqZFIf
        KxgXeyAMu+EXV3phXWx3CYjAutlG4gjiT6B05asxQ9tb/OD9EI5LgtEgqSEIARpyPBKnh+bXiHGaEL26WyaZwycY
        avTiPBqUaDS2FQvaJYPpyirUTOjbu8LbBN6O+S6O/BQfvsqmKHxZR05rwF2ZspZPoJDDoiM7oYZRW+ftH2EpcM7i
        16+4G912IXBIHNAGkSfVsFqpk7TqmI2P3cGG/7fckKbAj030Nck0BjGZ//////////8=
        """
        let prime = try XCTUnwrap(Data(base64Encoded: large ? group16 : group2, options: .ignoreUnknownCharacters))
        let generator: UInt8 = large ? 5 : 2
        let header = Data("RFB 003.889\n".utf8) + Data([2, 2, 30, 0, generator])
        let width = Data([UInt8(prime.count >> 8), UInt8(truncatingIfNeeded: prime.count)])
        return header + width + prime + Data(count: prime.count - 1) + Data([generator])
    }

    func testMacUserExchangeAndFirstFrame() async throws {
        let name = "reader"
        let password = "longer-than-eight-🔑"
        for large in [false, true] {
            var bytes = try macOffer(large: large) + Data(count: 4) + desktop
            bytes += update + raw + Data(count: 8)
            let peer = try await play(bytes, fragment: large ? 4096 : 1, password: password, macUser: name)
            let sent = await peer.sent
            XCTAssertEqual(Array(sent.prefix(2)), [banner, Data([30])])
            let reply = try XCTUnwrap(sent.dropFirst(2).first)
            XCTAssertEqual(reply.count, large ? 640 : 256)
            let key = Array(Insecure.MD5.hash(data: reply.dropFirst(128)))
            var plain = [UInt8](repeating: 0, count: 128)
            var length = 0
            let status = reply.withUnsafeBytes { bytes in
                CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode),
                        key, key.count, nil, bytes.baseAddress, 128, &plain, 128, &length)
            }
            XCTAssertEqual(status, CCCryptorStatus(kCCSuccess))
            XCTAssertEqual(length, 128)
            XCTAssertEqual(Array(plain.prefix(name.utf8.count + 1)), Array(name.utf8) + [0])
            XCTAssertEqual(Array(plain.dropFirst(64).prefix(password.utf8.count + 1)), Array(password.utf8) + [0])
            let frames = await peer.frames
            XCTAssertEqual(frames.count, 1)
        }
    }

    func testMacUserRefusalsAndNoFallback() async throws {
        for offer in [banner + Data([2, 1, 2]), Data("RFB 003.003\n".utf8) + Data([0, 0, 0, 2])] {
            let peer = try await play(offer, password: "fixture", macUser: "reader", expecting: .macUserUnavailable)
            let sent = await peer.sent
            XCTAssertEqual(sent.count, 1)
        }
        _ = try await play(banner + Data([1, 30]), password: "classic", expecting: .macUserRequired)
        _ = try await play(banner + Data([2, 1, 30]), expecting: .macUserRequired)
        let offer = try macOffer()
        _ = try await play(offer + Data([0, 0, 0, 1]), password: "fixture", macUser: "user", expecting: .macRejected)
        let badGenerator = banner + Data([1, 30, 0, 1, 0, 128])
        let badWidth = banner + Data([1, 30, 0, 2, 2, 1])
        let badKey = Data(offer.dropLast()) + Data([1])
        let badPrime = banner + Data([1, 30, 0, 2, 0, 128]) + Data(count: 256)
        for invalid in [badGenerator, badWidth, badKey, badPrime] {
            let peer = try await play(invalid, password: "fixture", macUser: "user", expecting: .invalid)
            let sent = await peer.sent
            XCTAssertEqual(sent, [banner, Data([30])])
        }
        for invalid in ["", "a\0b", String(repeating: "é", count: 32)] {
            _ = try await play(offer, password: invalid, macUser: "reader", expecting: .macCredentials)
            _ = try await play(offer, password: "fixture", macUser: invalid, expecting: .macCredentials)
        }
    }

    @MainActor
    func testMacUserPromptAndRejectionDoNotRetryOrSave() async throws {
        let monitor = VNCMonitor()
        let logins = TestLogins()
        for username: String? in [nil, "reader"] {
            let bytes = try macOffer() + Data([0, 0, 0, 1])
            let peer = Peer(bytes, fragment: 47)
            let connection = ServerConnection(host: "fixture") { _, use in
                try await use(ServerStream(read: { await peer.read() }, write: { await peer.write($0) }))
            }
            monitor.start()
            let id = try XCTUnwrap(monitor.attempt)
            await monitor.run(connection, port: 5901, password: username == nil ? "" : "fixture",
                              macUser: username, id: id, store: logins, remember: true)
            XCTAssertNil(monitor.attempt)
            XCTAssertFalse(monitor.ready)
            XCTAssertTrue(logins.saved.isEmpty)
            XCTAssertEqual(monitor.requiresMacUser, username == nil)
            let expected = username == nil ? VNCError.macUserRequired : .macRejected
            XCTAssertEqual(monitor.issue, expected.errorDescription)
        }
    }

    func testMacUserCancellationBeforeResponse() async throws {
        let peer = Peer(try macOffer(), fragment: 1024)
        let stream = ServerStream(read: { await peer.read() }, write: { packet in
            await peer.write(packet)
            if packet == Data([30]) { withUnsafeCurrentTask { $0?.cancel() } }
        })
        let task = Task {
            try await VNCSession.watch(stream, password: "fixture", macUser: "reader") { _ in }
        }
        do { try await task.value; XCTFail("Expected cancellation") } catch is CancellationError {}
        let sent = await peer.sent
        XCTAssertEqual(sent, [banner, Data([30])])
    }

    @MainActor
    func testMacUserFormKeepsAccountSecretsSeparate() throws {
        let logins = TestLogins()
        let store = logins.login(at: 5900)
        try store.save("classic", for: ScreenAccount(username: nil))
        var form = VNCLoginForm()
        form.openMobile(logins, suggestedUser: "reader", restoring: nil, retrying: false, requiresMacUser: false)
        XCTAssertTrue(form.useSaved && !form.macUser)
        form.chooseMethod(true, suggestedUser: "reader")
        XCTAssertEqual(form.account, "reader")
        XCTAssertFalse(form.valid)
        XCTAssertTrue(form.remember)
        XCTAssertEqual(form.password, "")
        form.password = "mac"
        XCTAssertTrue(form.valid)
        form.chooseMethod(false, suggestedUser: "reader")
        XCTAssertEqual(form.password, "")
        XCTAssertNil(form.account)
        XCTAssertTrue(form.useSaved)
        XCTAssertEqual(logins.reads, 0)
    }

    @MainActor
    func testMobileMethodAndAccountAfterReturningFromFiles() throws {
        let logins = TestLogins()
        var form = VNCLoginForm()
        form.openMobile(logins, suggestedUser: "ssh", restoring: nil, retrying: false, requiresMacUser: false)
        XCTAssertTrue(form.macUser && form.remember && !form.valid)
        XCTAssertEqual(form.username, "ssh")
        form.selectPort("5901", suggestedUser: "ssh")
        form.username = "different"
        form.password = "temporary"
        form.remember = false
        let draft = form.draft
        try logins.login(at: 5901).save("saved", for: ScreenAccount(username: "owner"))
        var reopened = VNCLoginForm()
        reopened.openMobile(logins, suggestedUser: "ssh", restoring: draft, retrying: false, requiresMacUser: false)
        XCTAssertEqual(reopened.draft, draft)
        XCTAssertEqual(reopened.password, "")
        XCTAssertFalse(reopened.valid || reopened.useSaved)
        reopened.chooseMethod(false, suggestedUser: "ssh")
        reopened.password = "classic"
        reopened.openMobile(logins, suggestedUser: "ssh", restoring: nil, retrying: true, requiresMacUser: true)
        XCTAssertTrue(reopened.macUser && !reopened.valid && !reopened.useSaved)
        XCTAssertEqual(reopened.password, "")
        XCTAssertEqual(logins.reads, 0)
    }

    #endif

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
    func testSaveOnlyAnAcceptedLoginThatDisplaysADesktop() async throws {
        let logins = TestLogins()
        let monitor = VNCMonitor()
        let challenge = banner + Data([1, 2]) + Data(count: 16)
        let authenticated = challenge + Data(count: 4) + desktop
        let pixels = update + raw + Data(count: 8)
        func run(_ bytes: Data, remember: Bool = true) async throws {
            let peer = Peer(bytes, fragment: 1024)
            let connection = ServerConnection(host: "fixture") { _, use in
                try await use(ServerStream(read: { await peer.read() }, write: { await peer.write($0) }))
            }
            monitor.start()
            let attempt = try XCTUnwrap(monitor.attempt)
            await monitor.run(connection, port: 5904, password: "test", id: attempt,
                              store: logins, remember: remember)
        }
        try await run(challenge + Data([0, 0, 0, 1]))
        try await run(authenticated)
        XCTAssertTrue(logins.saved.isEmpty)
        try await run(authenticated + pixels + pixels)
        let store = logins.login(at: 5904)
        let classic = ScreenAccount(username: nil)
        XCTAssertEqual(try logins.savedLogins().map(\.port), [5904])
        XCTAssertEqual(try store.password(for: classic), "test")
        try await run(challenge + Data([0, 0, 0, 1]), remember: false)
        try await run(authenticated + pixels, remember: false)
        XCTAssertEqual(try store.password(for: classic), "test")
        try await run(welcome + pixels)
        XCTAssertEqual(try store.password(for: classic), "test")
        try store.forget(macUser: false)
        try await run(welcome + pixels)
        XCTAssertEqual(try logins.savedLogins().map(\.port), [5904])
        XCTAssertNil(try store.savedAccount(macUser: false))
        logins.locked = true
        try await run(authenticated + pixels)
        XCTAssertTrue(monitor.storageFailed)
    }

    @MainActor
    func testReopenSwitchRetryAndForget() throws {
        let logins = TestLogins()
        let classic = ScreenAccount(username: nil)
        try logins.login(at: 5901).save("first", for: classic)
        try logins.login(at: 5903).save("second", for: classic)
        var form = VNCLoginForm()
        func open(retrying: Bool) {
            form.openMobile(logins, suggestedUser: "reader", restoring: nil,
                            retrying: retrying, requiresMacUser: false)
        }
        open(retrying: false)
        XCTAssertEqual(form.portText, "5903")
        XCTAssertTrue(form.useSaved && !form.macUser)
        XCTAssertEqual(form.password, "")
        form.password = "replacement"
        XCTAssertFalse(form.useSaved)
        form.selectPort("590", suggestedUser: "reader")
        XCTAssertEqual(form.password, "")
        XCTAssertFalse(form.useSaved)
        form.selectPort("5901", suggestedUser: "reader")
        XCTAssertTrue(form.useSaved)
        open(retrying: true)
        XCTAssertFalse(form.useSaved)
        XCTAssertEqual(form.password, "")
        logins.locked = true
        open(retrying: false)
        XCTAssertNotNil(form.notice)
        XCTAssertFalse(form.useSaved)
        logins.locked = false
        open(retrying: false)
        form.selectPort("5903", suggestedUser: "reader")
        form.forgetMobile(logins)
        XCTAssertEqual(try logins.savedLogins().map(\.port), [5901])
        XCTAssertFalse(form.remember)
        XCTAssertEqual(logins.reads, 0)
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
