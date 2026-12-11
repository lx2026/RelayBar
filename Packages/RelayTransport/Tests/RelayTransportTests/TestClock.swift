import Foundation
import NIOCore
import RelayTransport
import Testing

/// All transport tests share one loopback port space (and several reclaim a specific port right after closing it), so
/// Swift Testing runs them one at a time instead of concurrently in the same process.
@Suite(.serialized) struct RelayTransportSuite {}

/// Time for the transport's deadlines that passes only when a test moves it on, so no deadline races the machine.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private let start = ContinuousClock.now
    private var offset = Duration.zero
    private var sleepers: [UUID: (until: Duration, wake: CheckedContinuation<Void, Error>)] = [:]
    private var timers: [UUID: (until: Duration, loop: any EventLoop, work: @Sendable () -> Void,
                                promise: EventLoopPromise<Void>)] = [:]

    var clock: TransportClock {
        var clock = TransportClock()
        clock.now = { [self] in start + lock.withLock { offset } }
        clock.sleep = { [self] deadline in try await sleep(until: start.duration(to: deadline)) }
        clock.schedule = { [self] loop, delay, work in schedule(on: loop, after: .nanoseconds(delay.nanoseconds), work) }
        return clock
    }

    /// Tasks waiting on the clock, and timers neither run nor cancelled.
    var sleeping: Int { lock.withLock { sleepers.count } }
    var pending: Int { lock.withLock { timers.count } }

    deinit { for timer in timers.values { timer.promise.fail(EventLoopError.cancelled) } }

    /// Moves time on, waking every sleeper and running every timer now due; returns how many timers ran.
    @discardableResult func advance(by duration: Duration) -> Int {
        let (woken, due) = lock.withLock {
            offset += duration
            let woken = sleepers.filter { $0.value.until <= offset }, due = timers.filter { $0.value.until <= offset }
            for id in woken.keys { sleepers[id] = nil }
            for id in due.keys { timers[id] = nil }
            return (woken.values.map(\.wake), Array(due.values))
        }
        woken.forEach { $0.resume() }
        for timer in due { timer.loop.execute { timer.work(); timer.promise.succeed() } }
        return due.count
    }

    /// Waits on real time, for at most ten seconds, until `condition` holds of the clock.
    func waitUntil(_ what: String, _ condition: (TestClock) -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(10)
        while !condition(self) {
            guard ContinuousClock.now < end else { Issue.record("Timed out waiting until \(what)"); return }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private func sleep(until: Duration) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (wake: CheckedContinuation<Void, Error>) in
                let due: Bool? = lock.withLock {
                    if Task.isCancelled { return nil }
                    if until <= offset { return true }
                    sleepers[id] = (until, wake)
                    return false
                }
                if due == nil { wake.resume(throwing: CancellationError()) } else if due == true { wake.resume() }
            }
        } onCancel: {
            lock.withLock { sleepers.removeValue(forKey: id) }?.wake.resume(throwing: CancellationError())
        }
    }

    private func schedule(on loop: any EventLoop, after delay: Duration,
                          _ work: @escaping @Sendable () -> Void) -> Scheduled<Void> {
        let id = UUID(), promise = loop.makePromise(of: Void.self)
        lock.withLock { timers[id] = (offset + delay, loop, work, promise) }
        return Scheduled(promise: promise) { [self] in
            lock.withLock { timers.removeValue(forKey: id) }?.promise.fail(EventLoopError.cancelled)
        }
    }
}
