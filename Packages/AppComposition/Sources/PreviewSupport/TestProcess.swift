import Foundation

/// Whether this process is a test runner, as each app's screen effects ask before they put anything on the screen or
/// start another app. True under XCTest and Swift Testing, whichever helper runs them.
public enum TestProcess {
    public static let isRunning: Bool = {
        let environment = ProcessInfo.processInfo.environment
        if ["XCTestConfigurationFilePath", "XCTestBundlePath", "XCTestSessionIdentifier"].contains(where: { environment[$0] != nil }) {
            return true
        }
        let name = ProcessInfo.processInfo.processName
        if name == "xctest" || name.hasPrefix("swiftpm-testing-helper") { return true }
        return Bundle.allBundles.contains { $0.bundlePath.hasSuffix(".xctest") }
    }()
}

/// A window that keeps itself off every screen whatever it is asked, as the tests' windows do. Each app's screen effects
/// order such a window in, key it or take it to full screen in a test process, since it shows nothing; any other window
/// is refused there.
public protocol StaysOffScreen: AnyObject {}

/// What each app's screen effects do in a test process: refuse, record what was asked, and fail the one test that asked,
/// naming the effect, while the run goes on. A test that forgot to give its own answers can never put a panel, an alert,
/// a sheet, a menu, a popover, Finder, a window or another app on the screen. A seam's own test watches a refusal with
/// `witness` in place of failing.
///
/// A refusal is always recorded, and one no test was failed for fails the whole run: the first refusal of a process
/// sets a check at its exit, which ends the process with a failure, naming each such refusal, unless every refusal was
/// witnessed by a seam's own test or failed the test that reached it. That covers a refusal from a detached task, whose
/// test the reporter cannot name; one after its test ended; and a test bundle that cannot report at all, because it
/// does not link the reporter. A run never passes with a refusal nobody answered for.
public enum ScreenEffectRefusals {
    /// Set by a seam's own test, for the calls it makes within `withValue`: each refusal is told to it, and no test
    /// fails.
    @TaskLocal public static var witness: (@Sendable (String) -> Void)?

    /// The Objective-C name of the class, linked only into test bundles (`ScreenEffectReports`), that fails the running
    /// test: found by name, so no app links a test framework.
    public static let reporterName = "ScreenEffectRefusalReporter"

    private static let lock = NSLock()
    nonisolated(unsafe) private static var asked: [String] = []
    /// Refusals no test has been failed for yet, each once per time it was asked.
    nonisolated(unsafe) private static var unanswered: [String] = []
    nonisolated(unsafe) private static var checksAtExit = false

    /// Everything a test process asked for and was refused, in order.
    public static var refused: [String] { lock.withLock { asked } }

    /// The refusals no test has been failed for and no seam's test witnessed, in order: what fails the run at its end.
    public static var unreported: [String] { lock.withLock { unanswered } }

    /// Whether a refusal in this process fails the test that reached it: true in a test bundle that links the reporter.
    public static var failsTheTest: Bool { NSClassFromString(reporterName) != nil }

    /// True when `request` may go ahead: always outside a test process. In a test process it is refused: recorded, told
    /// to the witness if there is one, and otherwise reported as a failure of the running test, naming the request.
    public static func allows(_ request: String) -> Bool {
        guard TestProcess.isRunning else { return true }
        lock.withLock { asked.append(request) }
        if let witness {
            witness(request)
            return false
        }
        FileHandle.standardError.write(Data("Refused in a test process: \(request)\n".utf8))
        lock.withLock {
            unanswered.append(request)
            if !checksAtExit {
                checksAtExit = true
                atexit { ScreenEffectRefusals.failTheRunIfUnreported() }
            }
        }
        if let reporter = NSClassFromString(reporterName) {
            _ = (reporter as AnyObject).perform(NSSelectorFromString("report:"), with: request as NSString)
        }
        return false
    }

    /// Called by the reporter once the running test has been failed for `request`: the run no longer needs to fail for
    /// it at its end.
    public static func reported(_ request: String) {
        lock.withLock {
            if let index = unanswered.firstIndex(of: request) { unanswered.remove(at: index) }
        }
    }

    /// At the process's exit: ends it with a failure when a refusal was never answered for.
    static func failTheRunIfUnreported() {
        let left = unreported
        guard !left.isEmpty else { return }
        let message = "Screen effects refused in this test process that no test was failed for: "
            + left.joined(separator: "; ") + ". The run fails.\n"
        FileHandle.standardError.write(Data(message.utf8))
        _exit(1)
    }
}
