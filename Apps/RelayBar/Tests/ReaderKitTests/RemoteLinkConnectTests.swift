import Composition
import RemoteHostContracts
import XCTest
@testable import ReaderKit

/// "Connecting…" always ends (the third review's T6). `connect` waits for the reader to start and for its features to
/// land; both end once every feature has landed, so a feature whose load never returns would hold them for ever. The
/// wait is bounded, and past its limit the views say RelayBar offered no session. The limit is waited out on a signal
/// the test gives, never on the clock.
@MainActor
final class RemoteLinkConnectTests: XCTestCase {
  /// Waits until the test opens it; stands in for the limit passing.
  private actor Limit {
    private var open = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private(set) var asked: [Duration] = []
    func wait(_ limit: Duration) async {
      asked.append(limit)
      if open { return }
      await withCheckedContinuation { waiting.append($0) }
    }
    func pass() { open = true; waiting.forEach { $0.resume() }; waiting = [] }
  }

  /// Suspends until cancelled, as a start or a feature's load that never returns would.
  private static func never() async {
    let stream = AsyncStream<Void> { _ in }
    for await _ in stream {}
  }

  private func assertEndsAsUnavailable(_ link: ReaderRemoteLink, file: StaticString = #filePath, line: UInt = #line) async throws {
    let limit = Limit()
    link.connectWait = { await limit.wait($0) }
    let connecting = Task { try await link.connect() }
    try await waitUntil(failing: "connect never asked for its limit") { await limit.asked == [.seconds(20)] }
    XCTAssertEqual(link.state, .connecting, file: file, line: line)
    XCTAssertEqual(link.message, "Connecting…", file: file, line: line)
    await limit.pass()
    do {
      try await connecting.value
      XCTFail("connect returned with no session", file: file, line: line)
    } catch {
      XCTAssertEqual((error as? HostError)?.message, ReaderRemoteLink.noSessionMessage, file: file, line: line)
    }
    XCTAssertEqual(link.state, .unavailable(ReaderRemoteLink.noSessionMessage), file: file, line: line)
  }

  /// The reader's start never returns.
  func testAStartThatNeverReturnsEndsInTheUnavailableMessage() async throws {
    let link = ReaderRemoteLink()
    link.ensureStarted = { await Self.never() }
    try await assertEndsAsUnavailable(link)
  }

  /// A feature's load never returns, so the runtime never settles.
  func testAFeatureThatNeverLandsEndsInTheUnavailableMessage() async throws {
    struct Stuck: Feature {
      @MainActor func run(_ context: FeatureContext) async throws { await RemoteLinkConnectTests.never() }
    }
    let runtime = FeatureRuntime(), link = ReaderRemoteLink()
    link.runtime = runtime
    try runtime.set { FeatureNode("stuck") { Stuck() } }
    try await assertEndsAsUnavailable(link)
    try runtime.set([])
  }

  /// A start that fails still ends at once with its own error, as before.
  func testAStartThatFailsEndsWithItsError() async throws {
    let link = ReaderRemoteLink()
    link.ensureStarted = { throw HostError("Fixture start failed.") }
    do { try await link.connect(); XCTFail("connect returned") }
    catch { XCTAssertEqual((error as? HostError)?.message, "Fixture start failed.") }
    XCTAssertEqual(link.state, .idle)
  }
}
