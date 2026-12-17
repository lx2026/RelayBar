import CompositionFixtures
import Darwin
import Foundation
import SwiftUI
import XCTest
@testable import RelayBar
@testable import ServerViewers

@MainActor
final class ScreenMicrophoneTests: XCTestCase {
    private final class Link: MicChannel {
        private let stream = AsyncStream<Data>.makeStream()
        var replies: AsyncStream<Data> { stream.stream }
        var sent = [Data]()
        var closes = 0
        var stalled = false

        func reply(_ line: String) { stream.continuation.yield(Data(line.utf8)) }
        func send(_ packet: Data) throws {
            if stalled { throw MicFailure.interrupted }
            sent.append(packet)
        }
        func close() { closes += 1; stream.continuation.finish() }
    }

    @MainActor private final class Fixture {
        let link = Link()
        var grants = 0
        var permits = true
        var started = 0
        var stopped = 0
        var feed: AsyncStream<Data>.Continuation?
        lazy var mic = ScreenMicSession(authorize: { [unowned self] in
            grants += 1
            return permits
        }, record: { [unowned self] _ in
            started += 1
            let (frames, feed) = AsyncStream<Data>.makeStream()
            self.feed = feed
            return MicInput(frames: frames) { [weak self] in
                self?.stopped += 1
                feed.finish()
            }
        })
        func open() { mic.start(user: "reader") { link } }
    }

    private func waitFor(_ predicate: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        let end = ContinuousClock.now + .seconds(3)
        while !predicate(), ContinuousClock.now < end { await Task.yield() }
        XCTAssertTrue(predicate(), file: file, line: line)
    }

    func testReceiverAndAccountAreCheckedBeforeLocalAccess() async throws {
        for (reply, error) in [
            ("NO_CONSOLE", MicFailure.account), ("IN_USE", .busy), ("NO_INPUT", .device),
            ("MIC1 48000 b3RoZXI=", .account), ("MIC1 96000 cmVhZGVy", .receiver),
            ("untrusted reply", .receiver), (String(repeating: "a", count: 257), .receiver)
        ] {
            let f = Fixture()
            f.open()
            f.link.reply(reply + "\n")
            await waitFor { f.mic.phase == .failed(error) }
            XCTAssertEqual(f.grants, 0)
            XCTAssertEqual(f.started, 0)
            XCTAssertTrue(f.link.sent.isEmpty)
            XCTAssertEqual(f.link.closes, 1)
        }
        let f = Fixture()
        f.open()
        f.mic.tick(now: .now + .seconds(11))
        XCTAssertEqual(f.mic.phase, .failed(.receiver))
        XCTAssertEqual(f.grants, 0)
    }

    func testLiveRequiresOutputAndMuteDisposesInputUntilExplicitUnmute() async throws {
        let format = try XCTUnwrap(MicFormat(48_000))
        let f = Fixture()
        f.open()
        f.link.reply("MIC")
        f.link.reply("1 48000 cmVhZGVy\n")
        await waitFor { f.mic.phase == .sending }
        XCTAssertEqual(f.started, 1)
        let bytes = Data(repeating: 42, count: format.bytes)
        let first = try XCTUnwrap(f.feed)
        first.yield(bytes)
        await waitFor { !f.link.sent.isEmpty }
        XCTAssertEqual(f.link.sent.first, Data([MicPacket.samples.rawValue]) + bytes)
        f.link.reply("IDLE\nAUDIO\n")
        await waitFor { f.mic.phase == .live }
        f.mic.toggleMute()
        XCTAssertEqual(f.mic.phase, .muted)
        XCTAssertEqual(f.stopped, 1)
        XCTAssertEqual(f.link.sent.last, Data([MicPacket.mute.rawValue]))
        first.yield(bytes)
        f.link.reply("AUDIO\n")
        await Task.yield()
        XCTAssertEqual(f.mic.phase, .muted)
        XCTAssertEqual(f.link.sent.filter { $0.count > 1 }.count, 1)
        f.mic.toggleMute()
        await waitFor { f.started == 2 }
        XCTAssertEqual(f.mic.phase, .sending)
        f.mic.stop()
        f.mic.stop()
        XCTAssertEqual(f.mic.phase, .off)
        XCTAssertEqual(f.stopped, 2)
        XCTAssertEqual(f.link.closes, 1)
    }

    func testPermissionDenialAndCancelledPermissionCannotStartRecording() async throws {
        let f = Fixture()
        f.permits = false
        f.open()
        f.link.reply("MIC1 44100 cmVhZGVy\n")
        await waitFor { f.mic.phase == .failed(.permission) }
        XCTAssertEqual(f.started, 0)
        XCTAssertEqual(f.link.closes, 1)
        let link = Link()
        var resume: CheckedContinuation<Bool, Never>?
        var recordings = 0
        let mic = ScreenMicSession(authorize: { await withCheckedContinuation { resume = $0 } },
                                   record: { _ in recordings += 1; throw MicFailure.recording })
        mic.start(user: "reader") { link }
        link.reply("MIC1 48000 cmVhZGVy\n")
        await waitFor { resume != nil }
        mic.stop()
        resume?.resume(returning: true)
        await Task.yield()
        XCTAssertEqual(recordings, 0)
        XCTAssertEqual(mic.phase, .off)
        XCTAssertEqual(link.closes, 1)
    }

    func testStallEOFAndNoAudioAllStopCapture() async {
        for outcome in ["write", "eof", "timeout"] {
            let f = Fixture()
            f.open()
            f.link.reply("MIC1 48000 cmVhZGVy\n")
            await waitFor { f.mic.phase == .sending }
            switch outcome {
            case "write": f.link.stalled = true; f.mic.tick()
            case "eof": f.link.close()
            default: f.mic.tick(now: .now + .seconds(6))
            }
            await waitFor { f.mic.phase == .failed(.interrupted) }
            XCTAssertEqual(f.stopped, 1)
        }
    }

    func testNoSSHReconnectionAndNoOnwardMicrophone() throws {
        let url = URL(fileURLWithPath: "/tmp/test.sock")
        let args = SSHMicChannel.arguments(socket: url)
        XCTAssertTrue(args.contains("ProxyCommand=/usr/bin/false"))
        XCTAssertTrue(args.contains("BatchMode=yes"))
        XCTAssertTrue(args.contains("ClearAllForwardings=yes"))
        XCTAssertTrue(args.contains("/dev/null"))
        XCTAssertTrue(args.contains(url.path))
        XCTAssertTrue(SSHMicChannel.command.contains(MicReceiver.argument))
        XCTAssertTrue(SSHMicChannel.command.contains("codesign --verify"))
        for (target, expected) in [("127.0.0.1", true), ("localhost", true), ("[::1]", true),
                                   ("192.0.2.5", false), ("localhost.example", false)] {
            let tunnel = Tunnel(name: "Test", localPort: 15901, destinationHost: target,
                                destinationPort: 5900, sshHost: "reader@studio")
            XCTAssertEqual(tunnel.rules[0].targetsSSHHost, expected)
        }
    }

    func testPCMIsBoundedStereoAndClearedOnMute() throws {
        let format = try XCTUnwrap(MicFormat(44_100))
        let ring = MicSamples(format: format)
        XCTAssertThrowsError(try ring.append(Data([0])))
        for value in 1...8 {
            let pcm = Array(repeating: Int16(-value).littleEndian, count: format.frames)
            try ring.append(pcm.withUnsafeBytes { Data($0) })
        }
        var out = [Int16](repeating: 1, count: format.frames * 2)
        out.withUnsafeMutableBufferPointer { ring.render($0, channels: 2) }
        XCTAssertTrue(out.allSatisfy { $0 == -3 })
        XCTAssertEqual(ring.progress.rendered, UInt64(format.frames))
        ring.clear()
        out.withUnsafeMutableBufferPointer { ring.render($0, channels: 2) }
        XCTAssertTrue(out.allSatisfy { $0 == 0 })
    }

    func testShortGreetingIsReadableBeforeThePipeCloses() async throws {
        let pipe = Pipe()
        let (bytes, feed) = AsyncStream<Data>.makeStream()
        let greeting = Data("MIC1 48000 cmVhZGVy\n".utf8)
        let reader = pipe.fileHandleForReading
        SSHMicChannel.listen(to: reader, feed: feed)
        let received = expectation(description: "greeting on an open stream")
        let listener = Task {
            var reply = Data()
            for await part in bytes {
                reply.append(part)
                if reply.count >= greeting.count {
                    XCTAssertEqual(reply, greeting)
                    received.fulfill()
                    return
                }
            }
        }
        try pipe.fileHandleForWriting.write(contentsOf: greeting)
        await fulfillment(of: [received], timeout: 3)
        try pipe.fileHandleForWriting.close()
        reader.readabilityHandler = nil
        feed.finish()
        await listener.value
    }

    func testLiveMicrophoneAndKeyboardCaptureFitTheNarrowScreenBar() async throws {
        _ = NSApplication.shared
        let f = Fixture()
        f.open()
        defer { f.mic.stop() }
        f.link.reply("MIC1 48000 cmVhZGVy\n")
        await waitFor { f.mic.phase == .sending }
        f.link.reply("AUDIO\n")
        await waitFor { f.mic.phase == .live }
        let pointer = VNCPointer()
        pointer.setSize(CGSize(width: 800, height: 600))
        pointer.setEnabled(true)
        try pointer.keyboard.capture.begin(focused: true) { {} }
        defer { pointer.keyboard.capture.release() }
        let mic = ScreenMicButton(host: "studio", user: "reader", localToHost: true,
                                  socket: { nil }, session: f.mic)
        let bar = VNCSessionBar(pointer: pointer, ready: true, viewport: .constant(VNCViewport()),
                                microphone: AnyView(mic), disconnect: {})
        let size = NSHostingView(rootView: bar.fixedSize()).fittingSize
        XCTAssertGreaterThan(size.width, 200)
        XCTAssertLessThanOrEqual(size.width, 420)
        XCTAssertLessThanOrEqual(size.height, 48)
        guard let directory = ProcessInfo.processInfo.environment["DCV_SNAPSHOT_DIR"] else { return }
        let window = QuietWindow(size: NSSize(width: 420, height: 48), styleMask: [.borderless])
        defer { window.orderOut(nil) }
        let view = NSHostingView(rootView: bar.frame(width: 420, height: 48)
            .background(Color(nsColor: .windowBackgroundColor)))
        window.contentView = view
        window.orderInOffscreen()
        for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            window.appearance = NSAppearance(named: appearance)
            window.layoutIfNeeded()
            view.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let path = URL(fileURLWithPath: directory).appendingPathComponent("screen-live-\(label).png")
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: path)
        }
    }

    func testReceiverAcknowledgesRenderedFramesAndClearsOnTruncatedPacket() async throws {
        let format = try XCTUnwrap(MicFormat(48_000))
        let ring = MicSamples(format: format)
        let commands = Pipe(), replies = Pipe()
        let reader = MicReceiver(input: commands.fileHandleForReading.fileDescriptor,
                                 output: replies.fileHandleForWriting.fileDescriptor, timeout: 1_500)
        let receiver = Task.detached { () -> MicFailure? in
            do { try reader.receive(user: "reader", samples: ring) { true } }
            catch { return error as? MicFailure }
            return nil
        }
        let pipe = commands.fileHandleForWriting
        let frame = Data([MicPacket.samples.rawValue]) + Data(repeating: 0x19, count: format.bytes)
        try pipe.write(contentsOf: frame.prefix(17))
        try pipe.write(contentsOf: frame.dropFirst(17))
        await waitFor { ring.progress.received == UInt64(format.frames) }
        var out = [Int16](repeating: 0, count: format.frames * 2)
        out.withUnsafeMutableBufferPointer { ring.render($0, channels: 2) }
        XCTAssertTrue(out.allSatisfy { $0 == 0x1919 })
        try pipe.write(contentsOf: Data([MicPacket.ping.rawValue]) + frame + frame.prefix(30))
        try pipe.close()
        let failure = await receiver.value
        XCTAssertEqual(failure, .interrupted)
        try replies.fileHandleForWriting.close()
        let receipt = try XCTUnwrap(replies.fileHandleForReading.readToEnd())
        XCTAssertEqual(String(decoding: receipt, as: UTF8.self), "MIC1 48000 cmVhZGVy\nAUDIO\n")
        XCTAssertEqual(ring.progress.received, UInt64(2 * format.frames))
        out.withUnsafeMutableBufferPointer { ring.render($0, channels: 2) }
        XCTAssertTrue(out.allSatisfy { $0 == 0 })
    }

    func testIncompleteAudioPacketTimesOutEvenWhileWriterRemainsOpen() throws {
        let format = try XCTUnwrap(MicFormat(44_100))
        let ring = MicSamples(format: format)
        let commands = Pipe(), replies = Pipe()
        let reader = MicReceiver(input: commands.fileHandleForReading.fileDescriptor,
                                 output: replies.fileHandleForWriting.fileDescriptor, timeout: 60)
        try commands.fileHandleForWriting.write(contentsOf: Data([MicPacket.samples.rawValue, 0]))
        XCTAssertThrowsError(try reader.receive(user: "reader", samples: ring) { true }) {
            XCTAssertEqual($0 as? MicFailure, .interrupted)
        }
        XCTAssertEqual(ring.progress.received, 0)
        try commands.fileHandleForWriting.close()
    }
}
