import Foundation
import os

/// At most `slots` holders at once; the others wait in the order they came. A release hands its slot straight to the
/// first waiter. A holder that finds a free slot takes it without suspending, on the caller's own actor, so a main
/// actor or another actor using it keeps its order of work. RelayBar's Website Labels and media decoding and the mobile
/// app's thumbnails and web routes each bound their work with one.
public final class AsyncSemaphore: Sendable {
  private struct State {
    var free: Int
    var waiting: [CheckedContinuation<Void, Never>] = []
  }
  private let state: OSAllocatedUnfairLock<State>

  public init(slots: Int) { state = OSAllocatedUnfairLock(initialState: State(free: slots)) }

  /// Takes a slot, waiting for one when none is free.
  public func acquire(isolation: isolated (any Actor)? = #isolation) async {
    if state.withLock({ current in
      guard current.free > 0 else { return false }
      current.free -= 1
      return true
    }) { return }
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      // A release may have come between the look above and here.
      let ready = state.withLock { current -> Bool in
        if current.free > 0 { current.free -= 1; return true }
        current.waiting.append(continuation)
        return false
      }
      if ready { continuation.resume() }
    }
  }

  /// Gives the slot to the first waiter, or frees it.
  public func release() {
    let next = state.withLock { current -> CheckedContinuation<Void, Never>? in
      if current.waiting.isEmpty { current.free += 1; return nil }
      return current.waiting.removeFirst()
    }
    next?.resume()
  }

  /// Free slots now, for the tests.
  public var freeSlots: Int { state.withLock { $0.free } }
  /// Holders waiting now, for the tests.
  public var waiters: Int { state.withLock { $0.waiting.count } }
}
