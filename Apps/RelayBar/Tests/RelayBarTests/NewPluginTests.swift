import Composition
import CompositionFixtures
import CompositionUI
import Foundation
import ReaderKit
import XCTest
@testable import RelayBar

/// What a new plugin costs, kept where a reviewer can read it. Each sample below is written as a new plugin would be:
/// one value, its nodes placed at a site, and one entry added to the app's one list. Nothing else is touched, and the
/// app runs it beside every plugin it already has, which do as they did. RelayBar's own plugins and the reader's share
/// `RelayBarComposition.plugins`; a sample of each kind is added.
@MainActor
final class NewPluginTests: XCTestCase {
    /// A RelayBar plugin: one node at the app's root.
    static let relayBarSample = Plugin(describedBy: PluginDescriptor(
        id: "test.new-relaybar-plugin", title: "New RelayBar Plugin", summary: "Runs one node at the app's root.",
        symbol: "leaf", isOnByDefault: true, group: .network, position: 99), nodes: [
        .at(RelayBarSites.Root.self) { _ in FeatureNode("new-relaybar-plugin") { Idle() } },
    ])
    /// A reader plugin: one node in each place the reader reads from.
    static let readerSample = Plugin(describedBy: PluginDescriptor(
        id: "test.new-reader-plugin", title: "New Reader Plugin", summary: "Runs one node in each reader place.",
        symbol: "leaf", isOnByDefault: true, group: .previews, position: 99), nodes: [
        .at(MacReaderSites.Formats.self) { _ in FeatureNode("new-reader-plugin") { Idle() } },
    ])
    static let samples = [relayBarSample, readerSample]

    private func started(_ plugins: [Plugin]) async throws -> RelayBarComposition {
        let fixture = try HostFixture(showsWindows: false, plugins: plugins)
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        await fixture.app.startReaderClosed()
        await fixture.app.runtime.settled()
        XCTAssertNil(fixture.app.errorMessage)
        return fixture.app
    }

    func testTheListWithNewPluginsAddedBuildsAndRunsThemAndChangesNothingElse() async throws {
        let list = RelayBarComposition.plugins + Self.samples
        // The launch check of every `needs` passes; a plugin that declares nothing needs no test file of its own.
        let sites = try RelayBarComposition.everySetting(PluginNameScanTests.environment(), kinds: list.catalog)
        XCTAssertEqual(list.refusals(at: sites), [:])
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        XCTAssertEqual(FailedNodeCheck.ownTestFileProblems(in: tests.appendingPathComponent("RelayBarTests/Plugins"),
                                                           plugins: list.filter { plugin in !ReaderPlugins.mounted.contains { $0.id == plugin.id } }), [])

        let before = try await started(RelayBarComposition.plugins)
        let after = try await started(list)
        func nodes(_ app: RelayBarComposition, _ keep: (FeatureGraph.Node) -> Bool) -> [String: FeaturePhase] {
            Dictionary(uniqueKeysWithValues: app.runtime.graph.nodes.filter { !$0.isContainer && keep($0) }.map { ($0.id, $0.phase) })
        }
        let sampleIDs = Set(Self.samples.map(\.id))
        // Each sample's nodes run where it placed them.
        XCTAssertEqual(nodes(after) { $0.plugin == Self.relayBarSample.id }, ["new-relaybar-plugin": .active])
        XCTAssertEqual(nodes(after) { $0.plugin == Self.readerSample.id },
                       ["reader/new-reader-plugin": .active, "reader/remote/new-reader-plugin": .active])
        // Every other node is the same, in the same state.
        XCTAssertGreaterThan(nodes(before) { _ in true }.count, 10)
        XCTAssertEqual(nodes(after) { !sampleIDs.contains($0.plugin ?? "") }, nodes(before) { _ in true })

        // The Plugins window lists each sample in its group, and every other row as before, in the same order.
        let composer = after.makePluginComposer()
        XCTAssertEqual(composer.plugins.filter { !sampleIDs.contains($0.id) }.map(\.id),
                       before.makePluginComposer().plugins.map(\.id))
        for sample in Self.samples {
            XCTAssertTrue(composer.plugins.contains { $0.id == sample.id }, sample.id)
            XCTAssertNotEqual(composer.row(try XCTUnwrap(sample.descriptor), hostRealms: nil, realmTitle: { $0 }).status?.kind, .failed)
        }
    }
}

private struct Idle: Feature { func run(_ context: FeatureContext) async throws {} }
