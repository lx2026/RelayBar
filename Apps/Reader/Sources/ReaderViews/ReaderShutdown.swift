import ReaderKit
import OSLog

/// The reader's part of quitting or closing: every task is cancelled at once, then its cleanup is awaited for at most
/// `deadline` after the cancellation. Whatever is still waiting then is logged and goes on by itself; the caller
/// carries on.
@MainActor
public final class ReaderShutdown {
  private final class Gate {
    var open = true
    var deadline: Task<Void, Never>?
  }

  private let store: LibraryStore
  private let deadline: Duration
  private var task: Task<Void, Never>?
  /// The step the shutdown is on, for the log line written at the deadline.
  public private(set) var waitingOn = "cancel work"
  private let log = Logger(subsystem: "com.lx2026.RelayBar", category: "quit")

  public init(store: LibraryStore, deadline: Duration = .seconds(10)) {
    self.store = store
    self.deadline = deadline
  }

  /// Starts the shutdown the first time; every call returns when it has finished or reached its deadline.
  public func run() async {
    if task == nil { task = start() }
    await task?.value
  }

  /// For a caller that cannot wait: `reply` runs once, when `run()` would return. A second request is ignored.
  public func request(reply: @escaping @MainActor () -> Void) {
    guard task == nil else { return }
    let task = start()
    self.task = task
    Task { @MainActor in
      await task.value
      reply()
    }
  }

  private func start() -> Task<Void, Never> {
    log.info("Reader shutdown requested")
    let store = store, limit = deadline
    return Task { @MainActor [self] in
      await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
        let gate = Gate()
        func finish() {
          guard gate.open else { return }
          gate.open = false
          gate.deadline?.cancel()
          continuation.resume()
        }
        Task { @MainActor in
          await store.shutdown(afterCancellation: {
            gate.deadline = Task { @MainActor in
              do { try await Task.sleep(for: limit) } catch { return }
              self.log.error("Reader shutdown deadline reached waiting for \(self.waitingOn, privacy: .public)")
              finish()
            }
          }, step: { self.waitingOn = $0 })
          finish()
        }
      }
    }
  }
}
