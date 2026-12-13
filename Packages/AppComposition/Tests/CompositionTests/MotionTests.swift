import Combine
import HouseStyle
import os
import SwiftUI
import XCTest

/// The shared motion definition (Task 119): one set of timings, one switch, and what Reduce Motion keeps.
@MainActor
final class MotionTests: XCTestCase {
    private var saved = Motion.Setting.system
    override func setUp() async throws { saved = Motion.setting }
    override func tearDown() async throws { Motion.setting = saved }

    func testTheTimingsAreTheOnesShown() {
        XCTAssertEqual(Motion.state, 0.12)
        XCTAssertEqual(Motion.content, 0.18)
        XCTAssertEqual(Motion.space, 0.24)
        XCTAssertEqual(Motion.spinnerDelay, 0.3)
    }

    func testArrivingEasesOutLeavingEasesInMovingEasesBothWays() {
        func points(_ direction: Motion.Direction) -> [Float] {
            let timing = Motion.timing(direction)
            return (0..<4).map { index in
                var point = [Float](repeating: 0, count: 2)
                timing.getControlPoint(at: index, values: &point)
                return point[0]
            }
        }
        // x of the four control points: ease-out starts fast (first handle at 0), ease-in ends fast (last handle at 1).
        XCTAssertEqual(points(.arrive), [0, 0, 0.58, 1])
        XCTAssertEqual(points(.leave), [0, 0.42, 1, 1])
        XCTAssertEqual(points(.move), [0, 0.3, 0.2, 1])
    }

    func testReduceMotionRemovesMovementAndKeepsFades() {
        Motion.setting = .reduced
        XCTAssertTrue(Motion.reducesMotion)
        XCTAssertNotNil(Motion.fade(Motion.content, .arrive), "a fade stays with Reduce Motion")
        XCTAssertNil(Motion.movement(Motion.space), "nothing slides with Reduce Motion")
        XCTAssertEqual(Motion.fadeDuration(Motion.content), 0.18)
        XCTAssertEqual(Motion.movementDuration(Motion.space), 0)
        XCTAssertEqual(Motion.pageScript, "window.readerMotion={smooth:false,fade:180};true", "the page fades its mark but scrolls at once")

        Motion.setting = .full
        XCTAssertFalse(Motion.reducesMotion)
        XCTAssertNotNil(Motion.movement(Motion.space))
        XCTAssertEqual(Motion.movementDuration(Motion.space), 0.24)
        XCTAssertEqual(Motion.pageScript, "window.readerMotion={smooth:true,fade:180};true")
    }

    func testTheSwitchTurnsEveryAnimationOff() {
        Motion.setting = .off
        XCTAssertTrue(Motion.isOff)
        XCTAssertNil(Motion.fade(Motion.content, .arrive))
        XCTAssertNil(Motion.movement(Motion.space))
        XCTAssertEqual(Motion.fadeDuration(Motion.content), 0)
        XCTAssertEqual(Motion.movementDuration(Motion.space), 0)
        XCTAssertEqual(Motion.pageScript, "window.readerMotion={smooth:false,fade:0};true")
    }

    func testAChangeOfSettingIsAnnounced() {
        Motion.setting = .full
        let told = expectation(forNotification: Motion.didChangeNotification, object: nil)
        Motion.setting = .reduced
        wait(for: [told], timeout: 1)
    }

    func testSwiftUIObservesLivePreferenceChanges() {
        Motion.setting = .full
        let invalidated = expectation(description: "Motion-dependent controls redraw")
        withObservationTracking {
            XCTAssertFalse(Motion.reducesMotion)
        } onChange: { invalidated.fulfill() }
        Motion.setting = .reduced
        wait(for: [invalidated], timeout: 1)
        XCTAssertNil(Motion.movement())
        XCTAssertNotNil(Motion.fade())
    }

    func testFastReplacementKeepsTheLastDrawnPage() {
        let swap = ContentSwap<String>()
        swap.show("a", ready: true)
        XCTAssertEqual(swap.predecessor(for: "b"), "a")
        swap.show("b")
        XCTAssertEqual(swap.predecessor(for: "c"), "a")
        swap.show("c")
        swap.ready("b")
        XCTAssertNil(swap.predecessor(for: "a"))
        XCTAssertEqual(swap.predecessor(for: "d"), "a")
        swap.ready("c")
        XCTAssertEqual(swap.predecessor(for: "d"), "c")
    }

    // MARK: One file replacing another

    // The spinner's wait is a `TestWait`, which ends only when the test says so: no real time decides these tests.
    func testAQuickLoadKeepsTheOldContentAndNeverShowsTheSpinner() async throws {
        let wait = TestWait()
        let swap = ContentSwap<String>(delay: 0.3) { try await wait.sleep($0) }
        swap.show("a", ready: true)
        var phases: [ContentSwap<String>.Phase] = []
        let watch = swap.$phase.sink { phases.append($0) }
        defer { watch.cancel() }
        swap.show("b")
        XCTAssertEqual(swap.phase, .holding)
        XCTAssertEqual(swap.shown, "a", "the old content stays on show while the new one loads")
        XCTAssertTrue(swap.isHolding)
        try await until("the wait to begin") { wait.started == 1 }
        swap.ready("b")
        XCTAssertEqual(swap.phase, .shown)
        XCTAssertEqual(swap.shown, "b")
        wait.end()
        try await until("the wait to end") { wait.finished == 1 }
        await Task.yield()
        XCTAssertFalse(phases.contains(.waiting), "a load quicker than the wait never shows the spinner")
        XCTAssertEqual(phases, [.shown, .holding, .shown])
    }

    func testASlowLoadShowsTheSpinnerAfterTheWait() async throws {
        let wait = TestWait()
        let swap = ContentSwap<String>(delay: 0.3) { try await wait.sleep($0) }
        swap.show("a", ready: true)
        swap.show("b")
        try await until("the wait to begin") { wait.started == 1 }
        XCTAssertEqual(swap.phase, .holding, "no spinner before the wait")
        XCTAssertEqual(wait.asked, [0.3])
        wait.end()
        try await until("the spinner after the wait") { swap.phase == .waiting }
        swap.ready("b")
        XCTAssertEqual(swap.phase, .shown)
        XCTAssertEqual(swap.shown, "b")
    }

    func testOnlyTheWantedContentEndsTheWait() async throws {
        let swap = ContentSwap<String>(delay: 0.3)
        swap.show("a", ready: true)
        swap.show("b")
        swap.show("c")
        swap.ready("b")
        XCTAssertEqual(swap.phase, .holding, "a file passed over does not end the wait for the one chosen")
        XCTAssertEqual(swap.shown, "a")
        swap.ready("c")
        XCTAssertEqual(swap.shown, "c")
    }

    func testAFailureStopsKeepingTheOldContent() {
        let swap = ContentSwap<String>(delay: 0.3)
        swap.show("a", ready: true)
        swap.show("b")
        swap.abandon()
        XCTAssertEqual(swap.phase, .waiting)
        XCTAssertNil(swap.shown)
        XCTAssertFalse(swap.isHolding)
    }

    func testContentAlreadyLoadedIsShownAtOnce() {
        let swap = ContentSwap<String>(delay: 0.3)
        swap.show("a", ready: true)
        swap.show("b", ready: true)
        XCTAssertEqual(swap.phase, .shown)
        XCTAssertEqual(swap.shown, "b")
    }
}

/// A wait that lasts until the test ends it, or until the task waiting is cancelled.
private final class TestWait: Sendable {
    private struct State { var asked: [TimeInterval] = []; var finished = 0; var ended = false }
    private let state = OSAllocatedUnfairLock(initialState: State())
    var asked: [TimeInterval] { state.withLock { $0.asked } }
    var started: Int { state.withLock { $0.asked.count } }
    var finished: Int { state.withLock { $0.finished } }
    func end() { state.withLock { $0.ended = true } }
    func sleep(_ seconds: TimeInterval) async throws {
        state.withLock { $0.asked.append(seconds) }
        defer { state.withLock { $0.finished += 1 } }
        while !state.withLock({ $0.ended }) { try await Task.sleep(for: .milliseconds(1)) }
    }
}

/// A page held under the page before is hidden; one that must draw meanwhile, as a PDF on iPad, is held too faint to
/// see in any 8-bit channel yet above zero, so it is rendered and drawn by the time it shows. The page before and a
/// page no longer held are as they were.
final class HeldSwapOpacityTests: XCTestCase {
  func testAPageThatMustDrawIsHeldTooFaintToSee() {
    typealias Swap = HeldSwap<Int, EmptyView>
    XCTAssertEqual(Swap.layerOpacity(isNew: true, holding: true, waiting: false, drawsWhileHeld: false), 0)
    XCTAssertEqual(Swap.layerOpacity(isNew: true, holding: true, waiting: false, drawsWhileHeld: true), Swap.heldOpacity)
    XCTAssertGreaterThan(Swap.heldOpacity, 0)
    XCTAssertLessThan(Swap.heldOpacity * 255, 0.5, "under half a level of an 8-bit channel")
    for draws in [false, true] {
      XCTAssertEqual(Swap.layerOpacity(isNew: true, holding: false, waiting: false, drawsWhileHeld: draws), 1)
      XCTAssertEqual(Swap.layerOpacity(isNew: true, holding: false, waiting: true, drawsWhileHeld: draws), 1)
      XCTAssertEqual(Swap.layerOpacity(isNew: false, holding: true, waiting: false, drawsWhileHeld: draws), 1)
      XCTAssertEqual(Swap.layerOpacity(isNew: false, holding: false, waiting: true, drawsWhileHeld: draws), 0)
    }
  }
}
