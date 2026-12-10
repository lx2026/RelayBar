import CompositionFixtures
import PreviewSupport
import XCTest

/// A test bundle that cannot report a refusal, because it does not link the reporter, fails its run when one happens: this
/// bundle links none, and a child run of the test below ends with a failure naming the refusal.
final class UnreportedRefusalTests: XCTestCase {
    func testARefusalInABundleThatCannotReportFailsTheRun() throws {
        guard !ChildTestRun.isChild else { return }
        XCTAssertFalse(ScreenEffectRefusals.failsTheTest)
        let run = try ChildTestRun.run("CompositionTests.UnreportedRefusalTests/testARefusalInAChildRun")
        XCTAssertNotEqual(run.status, 0, run.output)
        XCTAssertTrue(run.output.contains("that no test was failed for: a sheet in a bundle that cannot report. The run fails."),
                      run.output)
        XCTAssertTrue(run.output.contains("testARefusalInAChildRun]' passed"), run.output)
    }

    /// Run only in the child run above: the refusal fails no test, so the run fails at its end.
    func testARefusalInAChildRun() throws {
        try XCTSkipUnless(ChildTestRun.isChild, "runs only in the child run of testARefusalInABundleThatCannotReportFailsTheRun")
        XCTAssertFalse(ScreenEffectRefusals.allows("a sheet in a bundle that cannot report"))
    }
}
