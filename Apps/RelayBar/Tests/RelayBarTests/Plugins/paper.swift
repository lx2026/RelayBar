import CompositionFixtures
import Composition
import CompositionUI
import HouseStyle
import PreviewSupport
import ReaderCore
import ReaderKit
import XCTest
@testable import RelayBar

/// Paper Appearance's own expectations, beyond what the Plugins window reports (`FailedNodeTests` checks the report
/// for every plugin). Q1 of the fourth review: the real plugin on, with its node failed. The palette is drawn from
/// where the tree places the plugin, before the tree is set, so the app stays on paper, as at 8e6d4d5 where the palette
/// followed the choice; the Plugins window reports the paper colours as still in effect.
@MainActor
final class PaperAppearancePluginTests: XCTestCase {
    func testPaperAppearanceWithItsNodeFailedStillDrawsPaper() async throws {
        let reason = "Failed for this check."
        let fixture = try HostFixture(
            showsWindows: false,
            plugins: RelayBarComposition.plugins.failing(PaperAppearance.plugin, node: "paper-appearance", reason: reason))
        addTeardownBlock { await fixture.close() }
        HousePalette.apply(.standard)
        await fixture.app.start()
        await fixture.app.runtime.settled()

        let report = fixture.app.makePluginComposer().report(of: PaperAppearance.plugin)
        XCTAssertEqual(report.failing.map(\.id), ["paper-appearance"])
        XCTAssertEqual(report.stillInEffect, "Still in effect: Paper colours")
        XCTAssertNil(report.notWorking)
        XCTAssertEqual(HousePalette.form, .paper, "the app is drawn on paper")
    }
}
