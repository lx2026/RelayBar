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

    /// Every declaration with `needs` of every plugin in the list, built-in plugins included by id: its node failed,
    /// the report says what the declarations state. Each node a plugin runs is failed too.
    func testEachNodeOfEveryPluginFailedIsReportedAsItsDeclarationsSay() async throws {
        let plugins = RelayBarComposition.plugins
        let whole = try await running(plugins)
        let composer = whole.app.makePluginComposer()
        let ran = Dictionary(uniqueKeysWithValues: plugins.map { plugin in
            (plugin.id, plugin.descriptor.map { FailedNodeCheck.nodes(in: composer.report(of: $0)) } ?? [])
        })
        await whole.close()
        var checked = 0, needsChecked = 0
        for plugin in plugins {
            let needs = plugin.declarations.compactMap(\.needs)
            guard let descriptor = plugin.descriptor else {
                // A built-in plugin is placed without its declarations, so none of them may need a node.
                XCTAssertEqual(needs, [], "\(plugin.id) is built in")
                continue
            }
            for node in FailedNodeCheck.nodesToFail(ran: ran[plugin.id] ?? [], of: plugin) {
                let fixture = try await running(plugins.failing(descriptor, node: node))
                let report = fixture.app.makePluginComposer().report(of: descriptor)
                XCTAssertEqual(FailedNodeCheck.differences(report, of: plugin, failedNode: node), [], "\(descriptor.id) \(node)")
                await fixture.close()
                checked += 1
                needsChecked += plugin.declarations.filter { $0.needs == node }.count
            }
        }
        XCTAssertEqual(needsChecked, plugins.flatMap(\.declarations).filter { $0.needs != nil }.count,
                       "every declaration with needs is checked")
        XCTAssertGreaterThan(checked, plugins.descriptors.count / 2, "most plugins run a node")
    }

    /// A plugin that states what the app does for a person without its node has its own test file, named by its id,
    /// which names that declaration and asserts something: the reader's in `ReaderKitTests/Plugins`, RelayBar's own in
    /// `RelayBarTests/Plugins`. A file for a plugin that is not in the list, or that asserts nothing, fails too.
    func testEveryPluginThatStatesWhatHoldsWithoutItsNodeHasItsOwnTestFile() {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let reader = ReaderPlugins.mounted
        let own = RelayBarComposition.plugins.filter { plugin in !reader.contains { $0.id == plugin.id } }
        XCTAssertEqual(FailedNodeCheck.ownTestFileProblems(in: tests.appendingPathComponent("ReaderKitTests/Plugins"), plugins: reader), [])
        XCTAssertEqual(FailedNodeCheck.ownTestFileProblems(in: tests.appendingPathComponent("RelayBarTests/Plugins"), plugins: own), [])
    }
}
