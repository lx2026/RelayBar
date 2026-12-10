import HouseStyle
import ReaderCore
import XCTest

/// A clock the test moves by hand: each wait is held until `pass()` lets the ones waiting go.
private final class HandClock: @unchecked Sendable {
  private let lock = NSLock()
  private var waiting: [(Duration, CheckedContinuation<Void, Error>)] = []

  var waits: [Duration] { lock.withLock { waiting.map(\.0) } }

  func wait(_ duration: Duration) async throws {
    try await withCheckedThrowingContinuation { continuation in
      lock.withLock { waiting.append((duration, continuation)) }
    }
  }

  /// Ends every wait under way, as if its time had passed.
  func pass() {
    let ended = lock.withLock { () -> [CheckedContinuation<Void, Error>] in
      defer { waiting = [] }
      return waiting.map(\.1)
    }
    for continuation in ended { continuation.resume() }
  }
}

/// "Page 3 of 12" over a PDF's pages, the same in both apps.
@MainActor
final class PageCapsuleTests: XCTestCase {
  private func settle() async {
    for _ in 0..<20 { await Task.yield() }
  }

  func testAScrollToPageThreeShowsItAndItGoesAfterTheLastChange() async {
    let clock = HandClock()
    let capsule = PageCapsule(wait: { try await clock.wait($0) })
    capsule.open(page: 0, count: 12)
    XCTAssertEqual(capsule.shown, "Page 1 of 12", "shown once as a PDF of several pages opens")
    XCTAssertEqual(capsule.value, "Page 1 of 12")
    await settle()
    clock.pass()
    await settle()
    XCTAssertNil(capsule.shown, "gone after the wait")

    capsule.turn(to: 2)
    XCTAssertEqual(capsule.shown, "Page 3 of 12")
    XCTAssertEqual(capsule.value, "Page 3 of 12", "what VoiceOver reads as the pages' value")
    await settle()
    XCTAssertEqual(clock.waits, [PageCapsule.linger])
    XCTAssertEqual(PageCapsule.linger, .milliseconds(1500))

    // A second change before the wait ends starts it again: the capsule stays until 1.5 s after the last change.
    capsule.turn(to: 3)
    await settle()
    clock.pass()
    await settle()
    XCTAssertNil(capsule.shown)
    XCTAssertEqual(capsule.value, "Page 4 of 12", "the value stays once the capsule has gone")
  }

  func testTheWaitOfAnEarlierChangeDoesNotHideALaterOne() async {
    let clock = HandClock()
    let capsule = PageCapsule(wait: { try await clock.wait($0) })
    capsule.open(page: 0, count: 12)
    await settle()
    capsule.turn(to: 1)
    await settle()
    // Only the latest change's wait may end it; the earlier one was cancelled.
    XCTAssertEqual(capsule.shown, "Page 2 of 12")
  }

  func testASinglePageNeverShowsIt() async {
    let capsule = PageCapsule(wait: { _ in try await Task.sleep(for: .seconds(600)) })
    capsule.open(page: 0, count: 1)
    XCTAssertNil(capsule.shown)
    XCTAssertEqual(capsule.value, "Page 1 of 1")
    capsule.turn(to: 0)
    XCTAssertNil(capsule.shown)
  }

  func testTheSameFileReadAgainDoesNotShowItAndClosingTakesItAway() async {
    let capsule = PageCapsule(wait: { _ in try await Task.sleep(for: .seconds(600)) })
    capsule.open(page: 4, count: 12, quietly: true)
    XCTAssertNil(capsule.shown, "a file read again after it changed is not opened anew")
    XCTAssertEqual(capsule.value, "Page 5 of 12")
    capsule.turn(to: 4)
    XCTAssertNil(capsule.shown, "no change of page, nothing shown")
    capsule.turn(to: 5)
    XCTAssertEqual(capsule.shown, "Page 6 of 12")
    capsule.close()
    XCTAssertNil(capsule.shown)
    XCTAssertNil(capsule.value)
    capsule.turn(to: 2)
    XCTAssertNil(capsule.shown, "nothing after the document has gone")
  }
}
