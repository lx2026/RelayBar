import Foundation

/// A clock that moves only when a test moves it, so a deadline is pinned without waiting for real time.
final class ManualClock: Clock, @unchecked Sendable {
  struct Instant: InstantProtocol {
    let offset: Duration
    func advanced(by duration: Duration) -> Instant { Instant(offset: offset + duration) }
    func duration(to other: Instant) -> Duration { other.offset - offset }
    static func < (left: Instant, right: Instant) -> Bool { left.offset < right.offset }
  }
  private let lock = NSLock()
  private var current = Instant(offset: .zero)
  private var sleepers: [UUID: (until: Instant, wake: CheckedContinuation<Void, Error>)] = [:]
  private var watchers: [(count: Int, wake: CheckedContinuation<Void, Never>)] = []

  var now: Instant { lock.withLock { current } }
  var minimumResolution: Duration { .zero }

  func sleep(until deadline: Instant, tolerance: Duration?) async throws {
    let id = UUID()
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { (wake: CheckedContinuation<Void, Error>) in
        let step: Step = lock.withLock {
          if Task.isCancelled { return .cancelled }
          if deadline <= current { return .due }
          sleepers[id] = (deadline, wake)
          return .waiting(takeWatchers())
        }
        switch step {
        case .cancelled: wake.resume(throwing: CancellationError())
        case .due: wake.resume()
        case .waiting(let watchers): watchers.forEach { $0.resume() }
        }
      }
    } onCancel: {
      lock.withLock { sleepers.removeValue(forKey: id) }?.wake.resume(throwing: CancellationError())
    }
  }

  /// Moves the clock on by `duration`, waking every sleeper whose time has come.
  func advance(by duration: Duration) {
    let due: [CheckedContinuation<Void, Error>] = lock.withLock {
      current = current.advanced(by: duration)
      let due = sleepers.filter { $0.value.until <= current }
      for id in due.keys { sleepers.removeValue(forKey: id) }
      return due.values.map(\.wake)
    }
    due.forEach { $0.resume() }
  }

  /// How many are waiting on the clock now.
  var sleeping: Int { lock.withLock { sleepers.count } }

  /// Returns once at least `count` are waiting on the clock.
  func waitUntilSleeping(_ count: Int) async {
    await withCheckedContinuation { (wake: CheckedContinuation<Void, Never>) in
      let now: Bool = lock.withLock {
        if sleepers.count >= count { return true }
        watchers.append((count, wake)); return false
      }
      if now { wake.resume() }
    }
  }

  private enum Step { case cancelled, due, waiting([CheckedContinuation<Void, Never>]) }

  private func takeWatchers() -> [CheckedContinuation<Void, Never>] {
    let ready = watchers.filter { $0.count <= sleepers.count }
    watchers.removeAll { $0.count <= sleepers.count }
    return ready.map(\.wake)
  }
}
