import Composition
import CompositionFixtures
import CompositionUI
import Foundation
import ReaderKit
import XCTest
@testable import RelayBar

/// Every `needs` of every plugin RelayBar mounts, the reader's included, is checked once at launch, against the nodes
/// each plugin brings at every site with every Settings > Previews row on; a faulty plugin is refused by itself.
@MainActor
final class PluginNeedsCheckTests: XCTestCase {
    /// A plugin whose node sits behind the PDF row, with a wrong name in what its declaration needs.
    private static let behindPDF = PluginDescriptor(
        id: "test.behind-pdf", title: "Behind PDF", summary: "Brings a node only while the PDF row is on.",
        symbol: "leaf", isOnByDefault: true, group: .previews, position: 999)
    /// The PDF row these use as their sample is there only while the PDF plugin is mounted.
    private static var mountsPDF: Bool { RelayBarComposition.plugins.contains { $0.id == "pdf" } }
    private static func plugin(needs: String) -> Plugin {
        Plugin(describedBy: behindPDF, declares: [.declare(PluginEffect.self, "Works beside PDF", needs: needs)], nodes: [
            .at(MacReaderSites.Formats.self) { site in
                if site.place == .localRoot, site.format("pdf") != nil { FeatureNode("behind-pdf") { Idle() } }
            },
        ])
    }

    /// The check is given every site RelayBar's plugins use, and refuses none of them.
    func testEveryPluginIsCheckedAtEverySiteAndNoneIsRefused() throws {
        let sites = try RelayBarComposition.everySetting(PluginTestEnvironment.make(), kinds: RelayBarComposition.plugins.catalog)
        // The Mac has no realm per host, so a shared plugin's nodes for one are never placed here.
        XCTAssertEqual(sitesNotGiven(RelayBarComposition.plugins, at: sites), ["paper at EachHost"])
        XCTAssertEqual(RelayBarComposition.plugins.refusals(at: sites), [:])
        guard Self.mountsPDF else { return }
        XCTAssertEqual((RelayBarComposition.plugins + [Self.plugin(needs: "behind-pdf")]).refusals(at: sites), [:])
    }

    func testAWrongNeedBehindTheOffPDFRowIsFoundAtLaunchAndTurningTheRowOnChangesNothingElse() async throws {
        try XCTSkipUnless(Self.mountsPDF, "the PDF plugin is not mounted")
        let fixture = try HostFixture(showsWindows: false, plugins: RelayBarComposition.plugins + [Self.plugin(needs: "behind-pfd")])
        addTeardownBlock { await fixture.close() }
        try await fixture.app.readerPreferences.setEnabled("pdf", false)
        await fixture.app.start()
        await fixture.app.startReaderClosed()
        await fixture.app.runtime.settled()
        let reason = "“Works beside PDF” needs the plugin's node “behind-pfd”, which it brings at none of its sites."
        func refused() -> [String: FeaturePhase] {
            Dictionary(uniqueKeysWithValues: fixture.app.runtime.graph.nodes.filter { $0.plugin == Self.behindPDF.id }
                .map { ($0.id, $0.phase) })
        }
        let both = ["reader/refused.test.behind-pdf": FeaturePhase.failed(reason),
                    "reader/remote/refused.test.behind-pdf": .failed(reason)]
        XCTAssertEqual(refused(), both, "refused at launch, with the PDF row off, in each place it is placed")
        XCTAssertNil(fixture.app.errorMessage)
        // The Plugins window's row says why.
        let row = fixture.app.makePluginComposer().row(Self.behindPDF, hostRealms: nil, realmTitle: { $0 })
        XCTAssertEqual(row.status?.kind, .failed)
        XCTAssertEqual(row.status?.text, "Failed · " + reason)
        func others() -> [String: FeaturePhase] {
            Dictionary(uniqueKeysWithValues: fixture.app.runtime.graph.nodes
                .filter { !$0.isContainer && $0.plugin != Self.behindPDF.id }.map { ($0.id, $0.phase) })
        }
        let before = others()
        XCTAssertFalse(before.isEmpty)

        try await fixture.app.readerPreferences.setEnabled("pdf", true)
        await fixture.app.runtime.settled()
        XCTAssertEqual(refused(), both)
        let after = others()
        XCTAssertEqual(Set(after.keys).subtracting(before.keys), ["reader/preview.pdf", "reader/remote/preview.pdf", "reader/search.pdf"],
                       "the row's own formats and search come")
        XCTAssertEqual(after.filter { before[$0.key] != nil }, before, "and nothing else changes")
        XCTAssertTrue(after.values.allSatisfy { $0 == .active })
        XCTAssertNil(fixture.app.errorMessage)
    }
}

private struct Idle: Feature { func run(_ context: FeatureContext) async throws {} }
