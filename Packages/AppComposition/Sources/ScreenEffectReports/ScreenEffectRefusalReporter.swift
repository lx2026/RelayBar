import Foundation
import Testing
import XCTest

/// Fails the running test when it reached a live screen effect, naming the effect, so the run goes on. Linked only into
/// test bundles; `ScreenEffectRefusals` finds it by its Objective-C name, so no app links a test framework.
@objc(ScreenEffectRefusalReporter)
public final class ScreenEffectRefusalReporter: NSObject {
    /// Set by the reporter's own test, for the calls it makes within `withValue`: the failure it would record is handed
    /// to it, so that test proves the path without adding a known issue to the run.
    @TaskLocal public static var intercept: (@Sendable (String) -> Void)?

    @objc public static func report(_ request: NSString) {
        let message = "A test reached \(request) through the live screen effects, which refused it. Give the test its own answers."
        if let intercept {
            intercept(message)
        } else if Test.current != nil {
            Issue.record(Comment(rawValue: message))
        } else {
            XCTFail(message)
        }
    }
}
