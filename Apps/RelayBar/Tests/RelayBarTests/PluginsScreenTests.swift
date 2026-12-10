import ReaderCore
import Composition
@testable import CompositionUI
import HouseStyle
import PreviewSupport
import ReaderKit
import XCTest
@testable import RelayBar

/// The Plugins window draws from the runtime's report and from nothing else: its rows are the plugins the trees place,
/// the map marks as a plugin's exactly the nodes the runtime stamped with it, and what a switch names is those nodes,
/// their fallback's and what the runtime says depends on them.
@MainActor
final class PluginsScreenTests: XCTestCase {
    /// The window's rows at `8e6d4d5`, before the one screen: one list in the catalog's order, without groups.
    static let before = ["recovery", "service-labels", "paper", "more-images", "notebook-preview", "table-preview",
                         "prompt-search", "comments"].filter { commentsMounted || $0 != "comments" }
    /// The rows now, in the order each heading and plugin declares: mobile's groups in mobile's order, the plugins both
    /// apps have in mobile's order, Reconnect on Wake and Comments where they declare.
    static let rows = ["notebook-preview", "table-preview", "more-images", "prompt-search", "comments", "recovery",
                       "service-labels", "paper"].filter { commentsMounted || $0 != "comments" }
    static let groups = ["Previews", "Pages", "Network", "Appearance"]

    /// `ids` with only the plugins in `rows`, in their order: equal to `rows` when each shipped plugin is listed, once,
    /// in its place. A plugin added later goes where it declares without changing these checks.
    static func shipped(_ ids: [String]) -> [String] { ids.filter(rows.contains) }

    func testBeforeTheReaderRunsTheWindowListsEveryPluginFromTheTreesItDeclares() async throws {
        let fixture = try HostFixture(showsWindows: false)
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        XCTAssertNil(fixture.app.reader)
        let composer = fixture.app.makePluginComposer()
        XCTAssertEqual(Self.shipped(composer.plugins.map(\.id)), Self.rows)
        XCTAssertTrue(Set(composer.plugins.map(\.id)).isSuperset(of: Self.before))
        XCTAssertEqual(Self.shipped(composer.groups.flatMap(\.plugins).map(\.id)), Self.rows)
        XCTAssertEqual(composer.groups.map(\.title).filter(Self.groups.contains), Self.groups)
        // The plugins both apps have, defined once, stand in the same order in each: mobile checks the same.
        let shared = [PreviewPlugins.notebook, PreviewPlugins.table, PreviewPlugins.moreImages,
                      PreviewPlugins.promptSearch, PreviewPlugins.websiteLabels, PaperAppearance.plugin]
        XCTAssertEqual(composer.plugins.filter { shared.contains($0) }.map(\.id),
                       shared.sorted(by: PluginComposer.declaredOrder).map(\.id))
        XCTAssertEqual(shared.sorted(by: PluginComposer.declaredOrder).map(\.id),
                       ["notebook-preview", "table-preview", "more-images", "prompt-search", "service-labels", "paper"])
        XCTAssertNil(composer.row(PreviewPlugins.promptSearch, hostRealms: nil, realmTitle: { $0 }).status?.text,
                     "a reader plugin has no feature to report before the reader runs")
    }

    func testEveryNodeTheMapMarksAsAPluginsIsOneTheRuntimeStampedWithIt() async throws {
        let fixture = try HostFixture(showsWindows: false)
        addTeardownBlock { await fixture.close() }
        let app = fixture.app
        await app.start()
        for plugin in RelayBarComposition.plugins.descriptors { try await app.setPlugin(plugin, enabled: true) }
        await app.startReaderClosed()
        await app.runtime.settled()
        let composer = app.makePluginComposer()
        let graph = app.runtime.graph

        // The rows are the plugins the trees place, each once, and nothing else.
        var seen = Set<String>()
        let placed = (composer.declaredPlacements + app.runtime.placements).map(\.plugin).filter { seen.insert($0.id).inserted }
        XCTAssertEqual(Set(composer.plugins.map(\.id)), Set(placed.map(\.id)))
        XCTAssertEqual(composer.plugins.count, placed.count)
        XCTAssertEqual(Self.shipped(composer.plugins.map(\.id)), Self.rows)
        XCTAssertEqual(Self.shipped(composer.groups.flatMap(\.plugins).map(\.id)), Self.rows)

        // The map marks a node as a plugin's exactly when the runtime stamped it with that plugin.
        for node in graph.nodes {
            XCTAssertEqual(composer.plugin(owning: node)?.id, node.plugin, node.id)
        }
        for plugin in composer.plugins {
            let stamped = graph.nodes.filter { $0.plugin == plugin.id }.map(\.id)
            XCTAssertFalse(stamped.isEmpty, "\(plugin.id) has stamped nodes while on")
            XCTAssertEqual(composer.members(of: plugin).map(\.id), stamped, plugin.id)
            XCTAssertEqual(graph.nodes.filter { composer.owns(plugin, $0) }.map(\.id), stamped, plugin.id)
            // What its switch names: its stamped nodes, its fallback's, and what the runtime says depends on them.
            let roots = stamped + graph.nodes.filter { $0.fallbackOf == plugin.id }.map(\.id)
            let reach = Set(roots + roots.flatMap { app.runtime.dependents(of: $0) })
            let named = composer.changes(switching: plugin)
            XCTAssertTrue(Set(stamped).isSubset(of: named), plugin.id)
            for id in named {
                XCTAssertTrue(reach.contains(id), "\(plugin.id) names \(id), which the runtime does not tie to it")
                if let node = composer.node(id), let owner = composer.plugin(owning: node) {
                    XCTAssertEqual(owner.id, node.plugin, id)
                }
            }
            // Show on Map selects one of its stamped nodes.
            composer.reveal(plugin)
            XCTAssertTrue(stamped.contains(composer.selection ?? ""), plugin.id)
        }
    }

    /// The reader's places read without an opening are the places the running reader has, so the window lists the
    /// reader's plugins the same before and after it runs.
    func testTheReadersDeclaredPlacesAreThoseOfTheRunningReader() async throws {
        let fixture = try HostFixture(showsWindows: false)
        addTeardownBlock { await fixture.close() }
        let app = fixture.app
        await app.start()
        await app.startReaderClosed()
        await app.runtime.settled()
        let reader = Set(ReaderPlugins.mounted.descriptors.map(\.id))
        func shape(_ placements: [PluginPlacement]) -> [String] {
            placements.filter { reader.contains($0.plugin.id) }
                .map { "\($0.realm ?? "-")#\($0.plugin.id) on:\($0.isEnabled) \($0.declarations.count)" }
        }
        let declared = ReaderComposition.declaredPlacements(app.preferences.value.plugins,
                                                            plugins: RelayBarComposition.plugins,
                                                            at: RelayBarComposition.readerID)
        XCTAssertEqual(shape(declared), shape(app.runtime.placements))
        XCTAssertFalse(shape(declared).isEmpty)
    }
}
