import NIOCore

/// When the transport's deadlines pass. The default is real time; tests put in a clock that moves only when they say.
package struct TransportClock: Sendable {
    package var now: @Sendable () -> ContinuousClock.Instant = { .now }
    /// Returns once `deadline` has passed.
    package var sleep: @Sendable (ContinuousClock.Instant) async throws -> Void = {
        try await Task.sleep(until: $0, clock: .continuous)
    }
    /// Runs `work` on the loop once the delay has passed, unless cancelled first.
    package var schedule: @Sendable (any EventLoop, TimeAmount, @escaping @Sendable () -> Void) -> Scheduled<Void> = {
        $0.scheduleTask(in: $1, $2)
    }
    package init() {}
}
