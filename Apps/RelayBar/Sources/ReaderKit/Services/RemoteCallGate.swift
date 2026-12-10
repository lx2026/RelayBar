import Foundation
import RemoteHostContracts

/// The one gate the client's calls to RelayBar pass. Its one way through, `pass`, takes a call's lane and its deadline
/// together: the call waits, untimed, for room in its lane, and only then is its wait for RelayBar's answer timed, on
/// the gate's one clock. In place of a slot gate per kind of work, a reply race of the client's own and a timer per call.
///
/// - **Lanes** bound how many of this reader's own reads (two) and listings (one) run at once, each served in order
///   of priority, lower first. A read's lane covers the whole read, its listing renewal and both of its checks
///   included, so a read passes once for its lane and once more for each timed call it makes.
/// - **The deadline** bounds one call's wait for RelayBar's answer, never its time queued in a lane: a listing or a
///   home folder gives up after 75 seconds, anything else but a transfer after 180, as before.
///
/// RelayBar's broker separately refuses a fifth call at once across every reader, with its own message: that limit
/// is RelayBar's, over all sessions, and stays there.
actor RemoteCallGate {
  enum Lane: Sendable { case reads, listings }
  static let timedOut = "Remote request timed out. Retry when the host is available."
  private let clock: any Clock<Duration>
  private var active: [Lane: Int] = [:]
  private var queues: [Lane: [(priority: Int, turn: CheckedContinuation<Void, Never>)]] = [:]
  /// Who waits to hear that a lane's queue has grown to a length: the signal a test waits on before moving the clock.
  private var queueWatchers: [(lane: Lane, count: Int, wake: CheckedContinuation<Void, Never>)] = []
  private static func limit(_ lane: Lane) -> Int { lane == .reads ? 2 : 1 }

  /// `clock` times every deadline; a test passes one it moves by hand.
  init(clock: any Clock<Duration> = ContinuousClock()) { self.clock = clock }

  /// Runs `body` once `lane` has room, and makes room for the next call when it ends, however it ends. With a
  /// `deadline`, fails with its failure when `body` has not answered within its time, counted from when the call got
  /// its turn. Cancelling the caller cancels `body` and still waits for it, so a withdrawal drains it; only the
  /// deadline ends the wait early, and the call given up on is handed to `retire` to be cancelled and drained with the
  /// client's other retired work.
  func pass<Value: Sendable, Failure: Error>(
    _ lane: Lane? = nil, priority: Int = 0, deadline: (after: Duration, failure: Failure)? = nil,
    retire: @Sendable (Task<Void, Never>) async -> Void = { _ in },
    _ body: @escaping @Sendable () async throws(Failure) -> Value
  ) async throws(Failure) -> Value {
    if let lane { await turn(in: lane, priority: priority) }
    defer { if let lane { leave(lane) } }
    guard let deadline else { return try await body() }
    let race = Race<Value, Failure>(), clock = clock
    let exchange = Task {
      do throws(Failure) { race.finish(.success(try await body())) } catch { race.finish(.failure(error)) }
    }
    let timer = Task {
      do { try await clock.sleep(for: deadline.after) } catch { return }
      race.finish(.failure(deadline.failure), timedOut: true)
    }
    let outcome = await withTaskCancellationHandler { await race.result() } onCancel: { exchange.cancel() }
    timer.cancel()
    if race.timedOut { await retire(exchange) }
    return try outcome.get()
  }

  /// Waits for room in `lane`.
  private func turn(in lane: Lane, priority: Int) async {
    if active[lane, default: 0] < Self.limit(lane) { active[lane, default: 0] += 1; return }
    await withCheckedContinuation { continuation in
      let index = queues[lane, default: []].firstIndex { $0.priority > priority } ?? queues[lane, default: []].count
      queues[lane, default: []].insert((priority, continuation), at: index)
      let length = queues[lane, default: []].count
      let ready = queueWatchers.filter { $0.lane == lane && $0.count <= length }
      queueWatchers.removeAll { $0.lane == lane && $0.count <= length }
      ready.forEach { $0.wake.resume() }
    }
  }

  /// Returns once `count` calls wait, untimed, for room in `lane`.
  func waitUntilQueued(_ count: Int, in lane: Lane) async {
    guard queues[lane, default: []].count < count else { return }
    await withCheckedContinuation { queueWatchers.append((lane, count, $0)) }
  }

  /// Hands the room to the next call waiting, or frees it.
  private func leave(_ lane: Lane) {
    if queues[lane, default: []].isEmpty { active[lane, default: 0] -= 1 } else { queues[lane]!.removeFirst().turn.resume() }
  }

  /// The first of a reply and the deadline to arrive; the other is ignored.
  private final class Race<Value: Sendable, Failure: Error>: @unchecked Sendable {
    private let lock = NSLock()
    private var outcome: Result<Value, Failure>?
    private var lost = false
    private var waiter: CheckedContinuation<Result<Value, Failure>, Never>?
    var timedOut: Bool { lock.withLock { lost } }
    func finish(_ value: Result<Value, Failure>, timedOut: Bool = false) {
      let waiter: CheckedContinuation<Result<Value, Failure>, Never>? = lock.withLock {
        guard outcome == nil else { return nil }
        outcome = value; lost = timedOut
        defer { self.waiter = nil }
        return self.waiter
      }
      waiter?.resume(returning: value)
    }
    func result() async -> Result<Value, Failure> {
      await withCheckedContinuation { continuation in
        let ready: Result<Value, Failure>? = lock.withLock {
          if let outcome { return outcome }
          waiter = continuation
          return nil
        }
        if let ready { continuation.resume(returning: ready) }
      }
    }
  }
}
