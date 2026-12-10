import CompositionFixtures
import Composition
import CompositionUI
import XCTest
@testable import RelayBar

/// Reconnect on Wake's own expectations: what the app does with its node failed, beyond what the Plugins window
/// reports (`FailedNodeTests` checks the report for every plugin).
@MainActor
final class ReconnectOnWakePluginTests: XCTestCase {
    /// On, with its node failed: nothing listens for the Mac waking or the network returning, so no waiting tunnel
    /// retries early, and the window says the retry on wake is not working.
    func testWithItsNodeFailedNothingListensForWake() async throws {
        let reason = "Failed for this check."
        let suite = "ReconnectOnWake.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let events = ManualRecoveryEvents()
        let app = RelayBarComposition(
            defaults: defaults, showsWindows: false,
            makeCatalog: { RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent")) },
            makeTunnels: { TunnelStore(defaults: defaults, persistsRetryLimit: false) },
            makeFileService: { IdleFileService() },
            makeUpdates: { _ in UnavailableUpdateService() }, loginService: LoginItemServiceSpy(status: .notRegistered),
            recoveryEvents: events, recoveryDebounce: { try await Task.sleep(for: .milliseconds(50)) },
            plugins: RelayBarComposition.plugins.failing(RelayPlugins.recovery, node: "recovery", reason: reason))
        addTeardownBlock { await app.stop() }
        await app.start()
        await app.runtime.settled()

        let report = app.makePluginComposer().report(of: RelayPlugins.recovery)
        XCTAssertEqual(report.failing.map(\.id), ["recovery"])
        XCTAssertNil(report.stillInEffect)
        XCTAssertEqual(report.notWorking, "Not working until fixed: Retries waiting tunnels on wake (Failed: \(reason))")
        XCTAssertEqual(events.started, 0, "nothing listens for the Mac waking")
    }
}
