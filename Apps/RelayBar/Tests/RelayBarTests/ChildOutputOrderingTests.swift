import Darwin
import Foundation
import XCTest
@testable import RelayBar

/// A child's last output is read off its pipe on the handler's thread, while its exit is reported
/// separately. Each test holds every chunk the handler takes until the child has exited and been
/// reaped, so its exit reaches the runtime first, and checks that the chunk still counts.
@MainActor
final class ChildOutputOrderingTests: XCTestCase {
    func testForwardFailureKeepsSSHReasonWhenItsOutputIsStoredAfterTheExit() async throws {
        let fixture = try makeFakeSSHFixture(
            overrides: ["RELAYBAR_FAKE_SSH_FAIL_SPEC": "localhost:8080:web:80"]
        )
        defer { fixture.cleanup() }
        let store = makeFakeStore(
            fixture: fixture, maxRetryAttempts: 0, childOutputWasTaken: Self.holdUntilChildIsReaped
        )
        let profile = Tunnel(
            name: "Failure", sshHost: "server",
            rules: [.localTCP(bindAddress: "localhost", port: 8080, destinationHost: "web", destinationPort: 80)]
        )
        store.add(profile)
        defer { store.stopAll() }

        store.start(profile)

        let failed = await waitUntil(seconds: 8) {
            if case .failed = store.phase(for: profile) { return true }
            return false
        }
        XCTAssertTrue(failed, "\(store.phase(for: profile))")
        guard case .failed(let message) = store.phase(for: profile) else {
            return XCTFail("Expected a failed profile.")
        }
        XCTAssertTrue(message.contains("fake forwarding failure for localhost:8080:web:80"), message)
    }

    func testAutomaticPortIsKeptWhenItsOutputIsStoredAfterTheExit() async throws {
        let fixture = try makeFakeSSHFixture()
        defer { fixture.cleanup() }
        let store = makeFakeStore(fixture: fixture, childOutputWasTaken: Self.holdUntilChildIsReaped)
        let rule = ForwardingRule(
            kind: .remote,
            listen: .tcp(bindAddress: "localhost", port: 0),
            destination: .tcp(host: "localhost", port: 3_000)
        )
        let profile = Tunnel(name: "Automatic", sshHost: "server", rules: [rule])
        store.add(profile)
        defer { store.stopAll() }

        store.start(profile)

        let running = await waitUntil(seconds: 8) { store.phase(for: profile) == .running }
        XCTAssertTrue(running, "\(store.phase(for: profile))")
        XCTAssertEqual(store.runtimePorts(for: profile)[rule.id], 47_000)
        let log = try String(contentsOf: fixture.logURL, encoding: .utf8)
        XCTAssertEqual(masterInvocationCount(log), 1, "The first launch must not fail and retry.")
    }

    func testMasterFailureKeepsSSHReasonWhenItsOutputIsStoredAfterTheExit() async throws {
        let fixture = try makeFakeSSHFixture(overrides: ["RELAYBAR_FAKE_SSH_FAIL_MASTER": "1"])
        defer { fixture.cleanup() }
        let store = makeFakeStore(
            fixture: fixture, maxRetryAttempts: 0, childOutputWasTaken: Self.holdUntilChildIsReaped
        )
        let profile = Tunnel(
            name: "Unreachable", sshHost: "server",
            rules: [.localTCP(bindAddress: "localhost", port: 8081, destinationHost: "web", destinationPort: 80)]
        )
        store.add(profile)
        defer { store.stopAll() }

        store.start(profile)

        let failed = await waitUntil(seconds: 8) {
            if case .failed = store.phase(for: profile) { return true }
            return false
        }
        XCTAssertTrue(failed, "\(store.phase(for: profile))")
        guard case .failed(let message) = store.phase(for: profile) else {
            return XCTFail("Expected a failed profile.")
        }
        XCTAssertTrue(message.contains("fake connection failure"), message)
    }

    /// Holds the handler's chunk until the child that wrote it has exited and been reaped, which is
    /// when its exit is reported, then leaves a bound of 200 ms for that report to reach the main
    /// queue. Each wait is a bound on a polled condition, so a broken runtime fails rather than hangs.
    nonisolated private static let holdUntilChildIsReaped: ChildOutput.TakeHook = { processIdentifier in
        let deadline = Date().addingTimeInterval(4)
        var identifier = processIdentifier()
        while identifier == 0, Date() < deadline {
            usleep(1_000)
            identifier = processIdentifier()
        }
        while identifier > 0, Date() < deadline, kill(identifier, 0) == 0 || errno != ESRCH {
            usleep(1_000)
        }
        usleep(200_000)
    }
}
