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

/// What each app's screen effects do in a test process: refuse, record what was asked, and fail the run loudly, so a
/// test that forgot to give its own answers can never put a panel, an alert, a sheet, Finder or another app on the
/// screen. A seam's own test watches a refusal with `witness` in place of failing.
public enum ScreenEffectRefusals {
    /// Set by a seam's own test, for the calls it makes within `withValue`: each refusal is told to it, and the run
    /// does not stop.
    @TaskLocal public static var witness: (@Sendable (String) -> Void)?

    private static let lock = NSLock()
    nonisolated(unsafe) private static var asked: [String] = []

    /// Everything a test process asked for and was refused, in order.
    public static var refused: [String] { lock.withLock { asked } }

    /// True when `request` may go ahead: always outside a test process. In a test process it is refused: recorded,
    /// told to the witness if there is one, and otherwise the run stops, naming the request.
    public static func allows(_ request: String) -> Bool {
        guard TestProcess.isRunning else { return true }
        lock.withLock { asked.append(request) }
        if let witness {
            witness(request)
            return false
        }
        FileHandle.standardError.write(Data("Refused in a test process: \(request)\n".utf8))
        fatalError("A test reached \(request) through the live screen effects. Give the test its own answers.")
    }
}
