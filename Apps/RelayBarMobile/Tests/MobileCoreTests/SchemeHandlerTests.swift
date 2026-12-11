import Foundation
import Testing
import WebKit

@testable import MobileCore
@testable import MobileUI

private final class AssetTask: NSObject, WKURLSchemeTask {
  let request: URLRequest
  var response: URLResponse?
  var bytes = Data()
  var finished = false
  var error: Error?
  /// Yields once the task has finished or failed.
  let done: AsyncStream<Void>
  private let ended: AsyncStream<Void>.Continuation
  init(_ url: URL) {
    request = URLRequest(url: url)
    (done, ended) = AsyncStream.makeStream(of: Void.self)
  }
  func didReceive(_ response: URLResponse) { self.response = response }
  func didReceive(_ data: Data) { bytes.append(data) }
  func didFinish() {
    finished = true
    ended.yield()
  }
  func didFailWithError(_ error: any Error) {
    self.error = error
    ended.yield()
  }
}

/// Waits on the task, not on the clock, so a busy machine cannot end the wait before the read finishes.
@Test(.timeLimit(.minutes(1))) @MainActor func webKitAssetCallbacksAndStop() async throws {
  let demo = try DemoHost()
  let handler = DocumentSchemeHandler(
    path: DemoHost.report, html: "<article>Report</article>", files: demo)
  let url = try #require(
    URL(string: "samples/grid-0031.png", relativeTo: handler.scheme.mainURL)?.absoluteURL)
  let cancelled = AssetTask(url)
  handler.start(cancelled)
  handler.stop(cancelled)
  let task = AssetTask(url)
  handler.start(task)
  // Waits for the handler's own callback; the guard only catches a hang.
  let ended = await withTaskGroup(of: Bool.self) { group in
    group.addTask { [done = task.done] in await done.first { _ in true } != nil }
    group.addTask {
      try? await Task.sleep(for: .seconds(60))
      return false
    }
    let first = await group.next() ?? false
    group.cancelAll()
    return first
  }
  #expect(ended, "the asset request never ended")
  #expect(task.finished && task.response?.mimeType == "image/png")
  #expect(task.bytes == (try demo.read(DemoHost.image, limit: 2 << 20)))
  #expect(!cancelled.finished && cancelled.response == nil && cancelled.error == nil)
}
