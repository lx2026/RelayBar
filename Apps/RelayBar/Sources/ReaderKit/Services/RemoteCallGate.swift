import Foundation
import RemoteHostContracts

/// The one gate the client's calls to RelayBar pass, in place of a slot gate per kind of work and a reply race of its
/// own. It does two things, each at the scope a person already experiences:
///
/// - **Lanes** bound how many of this reader's own reads (two) and listings (one) run at once, each served in order
///   of priority, lower first. A lane covers a whole read, its listing renewal and both of its checks included.
/// - **The deadline** bounds one call's wait for RelayBar's answer, never its time queued in a lane: a listing or a
///   home folder gives up after 75 seconds, anything else but a transfer after 180, as before.
///
/// RelayBar's broker separately refuses a fifth call at once across every reader, with its own message: that limit
/// is RelayBar's, over all sessions, and stays there.
actor RemoteCallGate {
  enum Lane { case reads, listings }
  static let timedOut = "Remote request timed out. Retry when the host is available."
  private var active: [Lane: Int] = [:]
  private var queues: [Lane: [(Int, CheckedContinuation<Void, Never>)]] = [:]
  private static func limit(_ lane: Lane) -> Int { lane == .reads ? 2 : 1 }

  /// Waits for room in `lane`.
  func enter(_ lane: Lane, priority: Int) async {
    if active[lane, default: 0] < Self.limit(lane) { active[lane, default: 0] += 1; return }
    await withCheckedContinuation { continuation in
      let index = queues[lane, default: []].firstIndex { $0.0 > priority } ?? queues[lane, default: []].count
      queues[lane, default: []].insert((priority, continuation), at: index)
    }
  }

  /// Makes room in `lane` for the next call waiting, however the last one ended.
  func leave(_ lane: Lane) {
    if queues[lane, default: []].isEmpty { active[lane, default: 0] -= 1 } else { queues[lane]!.removeFirst().1.resume() }
  }

  /// Fails when `body` has not finished within `timeout`. Cancelling the caller cancels `body` and still waits for it,
  /// so a withdrawal drains it; only the timeout ends the wait early, and the call given up on is handed to `retire`
  /// to be cancelled and drained with the client's other retired work. RelayBar's contracts throw only `HostError`,
  /// and so does this.
  nonisolated static func bounded<Value: Sendable>(_ timeout: Duration?, retire: @Sendable (Task<Void, Never>) async -> Void,
                                                   _ body: @escaping @Sendable () async throws(HostError) -> Value)
    async throws(HostError) -> Value {
    guard let timeout else { return try await body() }
    let race = Race<Value>()
    let exchange = Task {
      do throws(HostError) { race.finish(.success(try await body())) } catch { race.finish(.failure(error)) }
    }
    let timer = Task {
      try? await Task.sleep(for: timeout)
      guard !Task.isCancelled else { return }
      race.finish(.failure(HostError(timedOut)), timedOut: true)
    }
    let outcome = await withTaskCancellationHandler { await race.result() } onCancel: { exchange.cancel() }
    timer.cancel()
    if race.timedOut { await retire(exchange) }
    return try outcome.get()
  }

  /// The first of a reply and a timeout to arrive; the other is ignored.
  private final class Race<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var outcome: Result<Value, HostError>?
    private var lost = false
    private var waiter: CheckedContinuation<Result<Value, HostError>, Never>?
    var timedOut: Bool { lock.withLock { lost } }
    func finish(_ value: Result<Value, HostError>, timedOut: Bool = false) {
      let waiter: CheckedContinuation<Result<Value, HostError>, Never>? = lock.withLock {
        guard outcome == nil else { return nil }
        outcome = value; lost = timedOut
        defer { self.waiter = nil }
        return self.waiter
      }
      waiter?.resume(returning: value)
    }
    func result() async -> Result<Value, HostError> {
      await withCheckedContinuation { continuation in
        let ready: Result<Value, HostError>? = lock.withLock {
          if let outcome { return outcome }
          waiter = continuation
          return nil
        }
        if let ready { continuation.resume(returning: ready) }
      }
    }
  }
}
