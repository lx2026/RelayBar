import Foundation
import PreviewSupport
import Testing
import XCTest

/// Fails the running test when it reached a live screen effect, naming the effect, so the run goes on. Linked only into
/// test bundles; `ScreenEffectRefusals` finds it by its Objective-C name, so no app links a test framework. Each failure
/// it sees land on a test is answered for (`ScreenEffectRefusals.reported`); any other refusal fails the run at its end.
@objc(ScreenEffectRefusalReporter)
public final class ScreenEffectRefusalReporter: NSObject {
    /// Set by the reporter's own test, for the calls it makes within `withValue`: the failure it would record is handed
    /// to it, so that test proves the path without adding a known issue to the run.
    @TaskLocal public static var intercept: (@Sendable (String) -> Void)?

    /// The words a failure names a refused request with.
    public static func message(for request: String) -> String {
        "A test reached \(request) through the live screen effects, which refused it. Give the test its own answers."
    }

    @objc public static func report(_ request: NSString) {
        let request = request as String
        let message = message(for: request)
        if let intercept {
            intercept(message)
            ScreenEffectRefusals.reported(request)
        } else if Test.current != nil {
            Issue.record(Comment(rawValue: message))
            ScreenEffectRefusals.reported(request)
        } else {
            // An XCTest case, if one is running, takes the failure; it counts once XCTest records it against that case.
            // In a detached task of a Swift Testing run, or once the test has ended, nothing takes it, and the run fails
            // at its end instead.
            FailureWatch.shared.expect(message, for: request)
            XCTFail(message)
        }
    }
}

/// Sees XCTest record a reporter's failure against a running test case.
private final class FailureWatch: NSObject, XCTestObservation, @unchecked Sendable {
    static let shared = FailureWatch()
    private let lock = NSLock()
    private var pending: [(message: String, request: String)] = []
    private var watching = false

    func expect(_ message: String, for request: String) {
        let start = lock.withLock { () -> Bool in
            pending.append((message, request))
            defer { watching = true }
            return !watching
        }
        guard start else { return }
        // Off the main thread it is added later, never waited for: a failure it misses still failed its test, and the run
        // then also fails at its end, naming the refusal.
        if Thread.isMainThread {
            XCTestObservationCenter.shared.addTestObserver(self)
        } else {
            DispatchQueue.main.async { XCTestObservationCenter.shared.addTestObserver(self) }
        }
    }

    func testCase(_ testCase: XCTestCase, didRecord issue: XCTIssue) {
        let description = issue.compactDescription
        let request = lock.withLock { () -> String? in
            guard let index = pending.firstIndex(where: { description.contains($0.message) }) else { return nil }
            return pending.remove(at: index).request
        }
        if let request { ScreenEffectRefusals.reported(request) }
    }
}
