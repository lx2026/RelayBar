import Composition
import CompositionFixtures
import CompositionUI
import Foundation
import ReaderKit
import XCTest
@testable import RelayBar

/// Every plugin of RelayBar's list, each node it runs failed in turn: the Plugins window says what the plugin's
/// declarations state (`FailedNodeCheck`). No list of plugins is kept here; a new plugin is checked by being in the
/// app's list. What the app does beyond the report is in the plugin's own test file, found by its id.
@MainActor
final class FailedNodeTests: XCTestCase {
    /// The app with `plugins`, every switchable plugin on and the reader running with its window closed.
    private func running(_ plugins: [Plugin]) async throws -> HostFixture {
        let fixture = try HostFixture(showsWindows: false, plugins: plugins)
        await fixture.app.start()
        for plugin in plugins.descriptors { try await fixture.app.setPlugin(plugin, enabled: true) }
        await fixture.app.startReaderClosed()
        await fixture.app.runtime.settled()
        return fixture
    }

    func testEachNodeOfEveryPluginFailedIsReportedAsItsDeclarationsSay() async throws {
        let whole = try await running(RelayBarComposition.plugins)
        let composer = whole.app.makePluginComposer()
        let checks = RelayBarComposition.plugins.compactMap { plugin in
            plugin.descriptor.map { (plugin, $0, FailedNodeCheck.nodes(in: composer.report(of: $0))) }
        }
        await whole.close()
        XCTAssertEqual(checks.count, RelayBarComposition.plugins.descriptors.count)
        var checked = 0
        for (plugin, descriptor, nodes) in checks {
            for node in nodes {
                let fixture = try await running(RelayBarComposition.plugins.failing(descriptor, node: node))
                let report = fixture.app.makePluginComposer().report(of: descriptor)
                XCTAssertEqual(FailedNodeCheck.differences(report, of: plugin, failedNode: node), [], "\(descriptor.id) \(node)")
                await fixture.close()
                checked += 1
            }
        }
        XCTAssertGreaterThan(checked, checks.count / 2, "most plugins run a node")
    }

    /// Each plugin that declares something has its own test file, named by its id, with what the app does while its
    /// node is down: the reader's in `ReaderKitTests/Plugins`, RelayBar's own in `RelayBarTests/Plugins`. A file for a
    /// plugin that is not in the list, or that declares nothing, fails too.
    func testEveryPluginThatDeclaresSomethingHasItsOwnTestFile() {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        func declaring(_ plugins: [Plugin]) -> Set<String> {
            Set(plugins.filter { !$0.declarations.isEmpty }.compactMap(\.descriptor?.id))
        }
        let reader = ReaderPlugins.mounted
        let own = RelayBarComposition.plugins.filter { plugin in !reader.contains { $0.id == plugin.id } }
        XCTAssertEqual(FailedNodeCheck.ownTestFiles(in: tests.appendingPathComponent("ReaderKitTests/Plugins")), declaring(reader))
        XCTAssertEqual(FailedNodeCheck.ownTestFiles(in: tests.appendingPathComponent("RelayBarTests/Plugins")), declaring(own))
    }
}
