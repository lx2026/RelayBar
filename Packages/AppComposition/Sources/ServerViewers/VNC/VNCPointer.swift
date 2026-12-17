import Foundation
import SwiftUI

/// A single ordered writer for update requests, pointer and keyboard input. An idle server can hold
/// a frame request indefinitely, so input must never wait for a framebuffer read.
@MainActor
final class VNCPointer: ObservableObject {
    @Published private(set) var enabled = false
    private(set) var size = CGSize.zero
    private(set) var usedPassword = false
    private func authenticated(_ usedPassword: Bool) { self.usedPassword = usedPassword }
    private(set) lazy var resolution = VNCResolution { [weak self] packet in
        self?.setEnabled(false)
        self?.enqueue(packet)
    }
    private(set) lazy var keyboard = VNCKeyboard { [weak self] data in
        self?.enqueue(data, text: true)
    }
    let trackpad = VNCTrackpad()
    private var button: UInt8 = 0
    private var last: CGPoint?
    private var wheel: CGFloat = 0

    // Buffer the bytes, not an unbounded stream of tasks. Only a wake-up can be dropped.
    private let wake = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    private var bytes = Data()
    private var pendingTextBytes = 0
    private var endsInMotion = false
    private var closed = false
    private var overflow = false

    func setSize(_ size: CGSize) {
        guard self.size != size else { return }
        setEnabled(false)
        self.size = size
        if let pixels = VNCSize(Int(size.width), Int(size.height)) { resolution.receivedFrame(pixels) }
    }

    private func receive(_ change: VNCLayout) {
        switch change {
        case .legacy: setSize(.zero)
        case .changed(let pixels, _, _) where pixels.points != size: setSize(.zero)
        default: break
        }
        resolution.receive(change)
    }

    func setEnabled(_ value: Bool) {
        guard !closed, value != enabled else { return }
        cancel()
        last = nil
        enabled = value && size.width > 0 && size.height > 0
        trackpad.hide()
        keyboard.activate(enabled)
    }

    func cancel() {
        if button != 0, let last { send(0, last) }
        button = 0
        wheel = 0
    }

    /// Coordinates are relative to the actual fitted image, with its origin at the top left.
    /// Ignore presses in the margins and clamp a captured drag until its release.
    private func pixel(_ point: CGPoint, in bounds: CGSize) -> CGPoint? {
        guard enabled, !closed, bounds.width > 0, bounds.height > 0, point.x.isFinite, point.y.isFinite,
              button != 0 || CGRect(origin: .zero, size: bounds).contains(point) else { return nil }
        return CGPoint(x: min(size.width - 1, max(0, floor(point.x * size.width / bounds.width))),
                       y: min(size.height - 1, max(0, floor(point.y * size.height / bounds.height))))
    }

    func press(_ point: CGPoint, in bounds: CGSize, secondary: Bool = false) {
        guard button == 0, let pixel = pixel(point, in: bounds) else { return }
        button = secondary ? 4 : 1
        send(button, pixel)
    }

    func move(_ point: CGPoint, in bounds: CGSize) {
        guard let pixel = pixel(point, in: bounds), pixel != last else { return }
        send(button, pixel, motion: true)
    }

    func release(_ point: CGPoint, in bounds: CGSize) {
        guard button != 0, let last else { return }
        send(0, pixel(point, in: bounds) ?? last)
        button = 0
    }

    func scroll(_ delta: CGFloat, at point: CGPoint, in bounds: CGSize) {
        guard let pixel = pixel(point, in: bounds), delta.isFinite, button == 0 else { return }
        wheel = min(8, max(-8, wheel + delta))
        while abs(wheel) >= 1 {
            send(wheel > 0 ? 8 : 16, pixel)
            send(0, pixel)
            wheel += wheel > 0 ? -1 : 1
        }
    }

    private func send(_ mask: UInt8, _ pixel: CGPoint, motion: Bool = false) {
        guard !closed else { return }
        last = pixel
        let event = Self.event(mask, pixel)
        if motion && endsInMotion {
            bytes.replaceSubrange((bytes.endIndex - 6)..., with: event)
            return
        }
        enqueue(event)
        endsInMotion = motion
    }

    private static func event(_ mask: UInt8, _ pixel: CGPoint) -> Data {
        let x = Int(pixel.x), y = Int(pixel.y)
        return Data([5, mask, UInt8(x >> 8), UInt8(truncatingIfNeeded: x),
                     UInt8(y >> 8), UInt8(truncatingIfNeeded: y)])
    }

    private func enqueue(_ packet: Data, text: Bool = false) {
        guard !closed else { return }
        // Under prolonged backpressure abandon the session rather than replay stale clicks.
        // A bulk paste has its own budget. A growing backlog of clicks or single
        // keystrokes still trips the original 4 KiB limit.
        if text && packet.count > 64 { pendingTextBytes += packet.count }
        guard bytes.count + packet.count - pendingTextBytes <= 4096,
              pendingTextBytes <= VNCKeyboard.maxPaste + 64 else {
            // A press may have already reached the server. Leave just a release.
            bytes = last.map { Self.event(0, $0) } ?? Data()
            closed = true
            enabled = false
            keyboard.activate(false)
            overflow = true
            wake.continuation.finish()
            return
        }
        endsInMotion = false
        let needsWake = bytes.isEmpty
        bytes.append(packet)
        if needsWake { wake.continuation.yield() }
    }

    func drain() -> Data {
        defer { bytes = Data(); endsInMotion = false; pendingTextBytes = 0 }
        return bytes
    }

    func finish() {
        resolution.finish()
        setEnabled(false)
        closed = true
        wake.continuation.finish()
    }

    func run(_ stream: ServerStream, password: String, macUser: String? = nil,
             display: @escaping @Sendable (CGImage) async throws -> Void) async throws {
        keyboard.macShortcuts = macUser != nil
        let signals = wake.stream
        let queued = ServerStream(read: stream.read, write: { packet in
            try Task.checkCancellation()
            await self.enqueue(packet)
        })
        defer { finish() }
        try await withThrowingTaskGroup(of: Void.self) { tasks in
            tasks.addTask {
                for await _ in signals {
                    try Task.checkCancellation()
                    let packet = await self.drain()
                    if !packet.isEmpty { try await stream.write(packet) }
                }
            }
            tasks.addTask {
                try await VNCSession.watch(queued, password: password, macUser: macUser, authenticated: { usedPassword in
                    await self.authenticated(usedPassword)
                }, layout: { change in
                    await self.receive(change)
                }, clipboard: { bytes in
                    await self.keyboard.receive(bytes)
                }, display: display)
            }
            defer { tasks.cancelAll() }
            try await tasks.next()
            if overflow { throw VNCError.stalled }
        }
    }
}
