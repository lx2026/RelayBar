import Composition
import ReaderKit
import XCTest
@testable import RelayBar

/// RelayBar's list of plugins is the reader's one list, mounted whole and in its order, with RelayBar's own plugins
/// around it: the reader's tests mount that same list (`ReaderTestHost.plugins`), so the two cannot drift.
final class PluginListTests: XCTestCase {
    func testRelayBarsListIsTheReadersListPlusRelayBarsOwn() {
        let app = RelayBarComposition.plugins.map(\.id)
        let reader = ReaderPlugins.mounted.map(\.id)
        XCTAssertFalse(reader.isEmpty)
        let start = try? XCTUnwrap(app.firstIndex(of: reader[0]))
        XCTAssertEqual(start.map { Array(app[$0..<min(app.count, $0 + reader.count)]) }, reader,
                       "the reader's list is mounted whole, in its order")
        let own = app.filter { !reader.contains($0) }
        XCTAssertEqual(app.count, reader.count + own.count, "no plugin is listed twice")
        XCTAssertTrue(own.allSatisfy { id in !ReaderPlugins.mounted.contains { $0.id == id } })
    }
}
