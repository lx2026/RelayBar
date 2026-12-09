import CompositionFixtures
import Composition
import CompositionUI
import PreviewSupport
import ReaderCore
import XCTest
@testable import RelayBar

/// Website Labels' own expectations: what the app does with its node failed, beyond what the Plugins window reports
/// (`FailedNodeTests` checks the report for every plugin).
@MainActor
final class WebsiteLabelsPluginTests: XCTestCase {
    /// On, with its node failed: the menu gets no label board, so no website is named, and the window says naming
    /// websites is not working.
    func testWithItsNodeFailedNoWebsiteIsNamed() async throws {
        let reason = "Failed for this check."
        let fixture = try HostFixture(
            showsWindows: false,
            plugins: RelayBarComposition.plugins.failing(PreviewPlugins.websiteLabels, node: "service-labels", reason: reason))
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        try await fixture.app.setPlugin(PreviewPlugins.websiteLabels, enabled: true)
        await fixture.app.runtime.settled()

        let report = fixture.app.makePluginComposer().report(of: PreviewPlugins.websiteLabels)
        XCTAssertEqual(report.failing.map(\.id), ["service-labels"])
        XCTAssertNil(report.stillInEffect)
        XCTAssertEqual(report.notWorking, "Not working until fixed: Names websites (Failed: \(reason))")
        XCTAssertNil(fixture.app.serviceLabels, "the menu draws no website's label")
    }
}
