@testable import ReaderViews

extension ReaderShutdown {
  /// For a caller that cannot wait: `reply` runs once, when `run()` would return. A second request is ignored.
  /// The app awaits `run()`; the tests that stand in for a termination reply use this.
  func request(reply: @escaping @MainActor () -> Void) {
    guard task == nil else { return }
    let task = start()
    self.task = task
    Task { @MainActor in
      await task.value
      reply()
    }
  }
}
