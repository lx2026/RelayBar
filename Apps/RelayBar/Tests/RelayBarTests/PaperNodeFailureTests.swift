import Composition
import CompositionUI
import HouseStyle
import PreviewSupport
import ReaderCore
import ReaderKit
import XCTest
@testable import RelayBar

/// Q1 of the fourth review: the real Paper Appearance plugin on, with its node failed. The palette is drawn from
/// where the tree places the plugin, before the tree is set, so the app stays on paper, as at 8e6d4d5 where the palette
/// followed the choice; the Plugins window reports the paper colours as still in effect.
@MainActor
final class PaperNodeFailureTests: XCTestCase {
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

    /// Each Mac plugin that declares something has a failed-node check: Paper Appearance here, Comments and More Image
    /// Formats in `PluginReportTests`, Notebook Preview and Table Preview in `NotebookAndTableTests`.
    func testEveryMacPluginThatDeclaresSomethingHasAFailedNodeCheck() {
        let declaring = Set(RelayBarComposition.plugins.filter { !$0.declarations.isEmpty }.compactMap(\.descriptor?.id))
        XCTAssertEqual(declaring, [PaperAppearance.plugin.id, ReaderPlugins.comments.id, PreviewPlugins.moreImages.id,
                                   PreviewPlugins.notebook.id, PreviewPlugins.table.id])
    }
}
