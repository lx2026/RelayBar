import Combine
import HouseStyle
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

    // MARK: One file replacing another

    // The waits below are a second long so that a sleep overrunning on a busy machine does not cross them.
    func testAQuickLoadKeepsTheOldContentAndNeverShowsTheSpinner() async throws {
        let swap = ContentSwap<String>(delay: 1)
        swap.show("a", ready: true)
        var phases: [ContentSwap<String>.Phase] = []
        let watch = swap.$phase.sink { phases.append($0) }
        defer { watch.cancel() }
        swap.show("b")
        XCTAssertEqual(swap.phase, .holding)
        XCTAssertEqual(swap.shown, "a", "the old content stays on show while the new one loads")
        XCTAssertTrue(swap.isHolding)
        try await Task.sleep(for: .milliseconds(100))
        swap.ready("b")
        XCTAssertEqual(swap.phase, .shown)
        XCTAssertEqual(swap.shown, "b")
        try await Task.sleep(for: .milliseconds(1100))
        XCTAssertFalse(phases.contains(.waiting), "a load quicker than the wait never shows the spinner")
        XCTAssertEqual(phases, [.shown, .holding, .shown])
    }

    func testASlowLoadShowsTheSpinnerAfterTheWait() async throws {
        let swap = ContentSwap<String>(delay: 1)
        swap.show("a", ready: true)
        swap.show("b")
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(swap.phase, .holding, "no spinner before the wait")
        try await Task.sleep(for: .milliseconds(1000))
        XCTAssertEqual(swap.phase, .waiting, "the spinner after the wait")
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
