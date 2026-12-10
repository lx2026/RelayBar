import XCTest

/// Polls `condition` until it holds or `seconds` pass, and says whether it held. The limit only catches a hang: one
/// below 30 seconds is raised to 30, as a busy machine can take longer than a caller's guess.
func waitUntil(
    seconds: Double,
    every interval: Duration = .milliseconds(10),
    isolation: isolated (any Actor)? = #isolation,
    _ condition: () -> Bool
) async -> Bool {
    let deadline = ContinuousClock.now + .milliseconds(Int(max(seconds, 30) * 1_000))
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: interval)
    }
    return condition()
}

/// Polls `condition` until it holds or `seconds` (at least 30) pass, then asserts that it holds.
func assertEventually(
    seconds: Double,
    every interval: Duration = .milliseconds(10),
    _ message: @autoclosure () -> String = "",
    isolation: isolated (any Actor)? = #isolation,
    file: StaticString = #filePath,
    line: UInt = #line,
    _ condition: () -> Bool
) async throws {
    let deadline = ContinuousClock.now + .milliseconds(Int(max(seconds, 30) * 1_000))
    while !condition(), ContinuousClock.now < deadline {
        try await Task.sleep(for: interval)
    }
    XCTAssertTrue(condition(), message(), file: file, line: line)
}
