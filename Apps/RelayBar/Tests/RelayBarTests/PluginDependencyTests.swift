import Composition
import Foundation
import XCTest
@testable import RelayBar

/// No RelayBar plugin, the reader's included, needs what only another plugin gives: each runs on its own, so none
/// declares `requires`. Switching any one off leaves every other plugin's nodes as they were.
@MainActor
final class PluginDependencyTests: XCTestCase {
    func testNoPluginNeedsWhatOnlyAnotherPluginGives() async throws {
        let fixture = try HostFixture(showsWindows: false)
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        for plugin in RelayBarComposition.plugins.descriptors { try await fixture.app.setPlugin(plugin, enabled: true) }
        await fixture.app.startReaderClosed()
        await fixture.app.runtime.settled()
        func notRunning() -> [String: String] {
            Dictionary(uniqueKeysWithValues: fixture.app.runtime.graph.nodes
                .filter { !$0.isContainer && $0.plugin != nil && $0.phase != .active }
                .map { ($0.id, $0.plugin ?? "") })
        }
        // Nodes that wait for something no plugin gives, such as a host's session, are left out.
        let waiting = Set(notRunning().keys)
        let running = fixture.app.runtime.graph.nodes.filter { !$0.isContainer && $0.plugin != nil && $0.phase == .active }
        XCTAssertGreaterThanOrEqual(Set(running.compactMap(\.plugin)).count, 6, "most plugins run: \(running.map(\.id))")
        var needs: [String] = []
        for off in RelayBarComposition.plugins.descriptors {
            try await fixture.app.setPlugin(off, enabled: false)
            await fixture.app.runtime.settled()
            for (id, plugin) in notRunning() where plugin != off.id && !waiting.contains(id) {
                needs.append("\(plugin) (\(id)) needs \(off.id)")
            }
            try await fixture.app.setPlugin(off, enabled: true)
            await fixture.app.runtime.settled()
        }
        XCTAssertEqual(needs, [])
        XCTAssertTrue(RelayBarComposition.plugins.descriptors.allSatisfy { $0.requires.isEmpty })
    }
}
