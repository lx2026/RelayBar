import Composition
@testable import CompositionUI
import XCTest

private enum Route: ServiceKey { typealias Value = Int }

private struct Router: Feature {
    @Need(Connection.self) var session
    @Offer(Route.self) var route
    @MainActor func run(_ context: FeatureContext) async throws { route.set(session.value) }
}

private struct SavingFiles: Feature {
    @Need(Saver.self) var saver
    @Offer(Route.self) var route
    @MainActor func run(_ context: FeatureContext) async throws { route.set(saver) }
}

private struct Page: Feature {
    @Need(Route.self) var route
    @MainActor func run(_ context: FeatureContext) async throws {}
}

/// Two independent copies of the same plugin, one with a connected session.
@MainActor
enum MobilePluginFixture {
    static let network = PluginDescriptor(id: "network", title: "The Host’s Network",
                                          summary: "Opens other machines the host can reach.",
                                          symbol: "network", isOnByDefault: false, group: .network, position: 20)
    static let catalog = [
        PluginDescriptor(id: "notebook", title: "Notebook Preview", summary: "Shows read-only notebooks.",
                         symbol: "book", isOnByDefault: true, group: .previews, position: 10),
        network,
        PluginDescriptor(id: "table", title: "Table Preview", summary: "Shows CSV and TSV files as tables.",
                         symbol: "tablecells", isOnByDefault: true, group: .previews, position: 20)
    ]
    /// Where an app's tree function declares the two preview plugins: placed app-wide, mounted in no realm here.
    static let declared = catalog.filter { $0.id != network.id }.map {
        PluginPlacement(plugin: $0, realm: nil, isEnabled: true, isActive: true)
    }

    static func runtime() async throws -> FeatureRuntime {
        let runtime = FeatureRuntime()
        let log = Log()
        try runtime.set(["studio", "laptop"].map { realm in
            FeatureNode.realm(realm, isolating: [Connection.self, Route.self]) {
                FeatureNode("session") { Provider(offersAtLoad: realm == "studio", log: log, wire: Wire()) }
                FeatureNode.plugin(network, enabled: true) { FeatureNode("routes") { Router() } }
                FeatureNode("page") { Page() }
            }
        })
        await runtime.settled()
        return runtime
    }
}

@MainActor
final class MobilePluginTests: XCTestCase {
    func testGroupsAndDetailsAcrossHosts() async throws {
        let runtime = try await MobilePluginFixture.runtime()
        var choices: [String: PluginHostChoice] = [:]
        let plugin = MobilePluginFixture.network
        let composer = PluginComposer(runtime: runtime, placements: MobilePluginFixture.declared,
                                      globalChoice: { _ in true }, setEnabled: { _, _ in },
                                      hostChoice: { _, realm in choices[realm] ?? .inherit },
                                      setHostChoice: { _, realm, choice in choices[realm] = choice })
        let groups = composer.groups
        XCTAssertEqual(groups.map(\.title), ["Previews", "Network"])
        XCTAssertEqual(groups.map { $0.plugins.map(\.id) }, [["notebook", "table"], ["network"]])
        let members = composer.members(of: plugin)
        XCTAssertEqual(members.map(\.id), ["studio/routes", "laptop/routes"])
        XCTAssertEqual(members.map(\.phase), [.active, .pending("Needs Connection from laptop/session")])
        XCTAssertEqual(composer.needs(of: members).map(\.provider), ["studio/session", "laptop/session"])
        XCTAssertEqual(composer.offers(of: members), [
            .init(provider: "studio/routes", service: "Route", consumers: 1),
            .init(provider: "laptop/routes", service: "Route", consumers: 1)
        ])
        XCTAssertEqual(composer.alsoUnloads(with: plugin), ["studio/page", "laptop/page"])
        await composer.setHostChoice(.on, for: plugin, in: "studio")
        XCTAssertEqual(composer.alsoUnloads(with: plugin), ["laptop/page"])
        let filtered = composer.graph.filtered(to: "laptop")
        XCTAssertEqual(filtered.nodes.map(\.id), ["laptop", "laptop/session", "laptop/routes", "laptop/page"])
        XCTAssertEqual(filtered.edges.count, 2)
        await runtime.shutdown()
    }

    /// The views ask the composer what a plugin owns, whether it is on the map, whether it is chosen per host and
    /// what a switch changes; none of them matches feature ids itself.
    func testTheComposerAnswersWhatAPluginOwns() async throws {
        let runtime = try await MobilePluginFixture.runtime()
        let network = MobilePluginFixture.network
        let notebook = MobilePluginFixture.catalog[0]
        let composer = PluginComposer(runtime: runtime, globalChoice: { _ in true }, setEnabled: { _, _ in },
                                      hostChoice: { _, _ in .inherit }, setHostChoice: { _, _, _ in })
        let routes = try XCTUnwrap(composer.node("studio/routes"))
        let page = try XCTUnwrap(composer.node("studio/page"))
        XCTAssertTrue(composer.owns(network, routes))
        XCTAssertFalse(composer.owns(network, page))
        XCTAssertFalse(composer.owns(notebook, routes))
        XCTAssertTrue(!composer.placements(of: network).isEmpty)
        XCTAssertFalse(!composer.placements(of: notebook).isEmpty, "a plugin the tree does not place has nothing on the map")
        XCTAssertTrue(composer.isChosenPerHost(network))
        XCTAssertFalse(composer.isChosenPerHost(notebook))
        XCTAssertEqual(composer.hostRealms(of: network).map(\.id), ["studio", "laptop"])
        XCTAssertEqual(composer.hostRealms(of: notebook).map(\.id), [])
        XCTAssertEqual(composer.changes(switching: network), ["studio/routes", "studio/page", "laptop/routes", "laptop/page"])
        XCTAssertEqual(composer.changes(switching: notebook), [])
        await runtime.shutdown()
    }

    /// A feature that needs a plugin's service reloads when it is switched, and is named with what depends
    /// on it, except in a host whose own choice wins; told for one of the plugin's features, only its realm's are named.
    func testAFeatureAPluginReloadsIsNamedWithWhatDependsOnIt() async throws {
        let runtime = FeatureRuntime(), log = Log()
        var choices: [String: PluginHostChoice] = [:]
        let saver = PluginDescriptor(id: "saver", title: "Saver", summary: "", symbol: "leaf", isOnByDefault: true,
                                     group: PluginHeading(title: "Network", position: 100), position: 10)
        try runtime.set(["studio", "laptop"].map { realm in
            FeatureNode.realm(realm, isolating: [Saver.self, Route.self]) {
                FeatureNode.plugin(saver, enabled: true) { FeatureNode("budget") { SaverFeature(log: log) } }
                FeatureNode("files") { SavingFiles() }
                FeatureNode("page") { Page() }
            }
        })
        await runtime.settled()
        let composer = PluginComposer(runtime: runtime, globalChoice: { _ in true }, setEnabled: { _, _ in },
                                      hostChoice: { _, realm in choices[realm] ?? .inherit },
                                      setHostChoice: { _, realm, choice in choices[realm] = choice })
        XCTAssertEqual(composer.alsoUnloads(with: saver), ["studio/files", "studio/page", "laptop/files", "laptop/page"])
        XCTAssertEqual(composer.alsoUnloads(withFeature: "studio/budget"), ["studio/files", "studio/page"])
        XCTAssertEqual(composer.alsoUnloads(withFeature: "laptop/page"), [], "not the plugin's")
        await composer.setHostChoice(.on, for: saver, in: "studio")
        XCTAssertEqual(composer.changes(switching: saver), ["laptop/budget", "laptop/files", "laptop/page"])
        await runtime.shutdown()
    }

    func testTwoRealmFramesContainTheirFeaturesWithoutOverlap() async throws {
        let runtime = try await MobilePluginFixture.runtime()
        let layout = FeatureMapLayout(runtime.graph)
        let studio = try XCTUnwrap(layout.containers["studio"])
        let laptop = try XCTUnwrap(layout.containers["laptop"])
        XCTAssertFalse(studio.intersects(laptop))
        for node in runtime.graph.nodes where !node.isContainer {
            let realm = try XCTUnwrap(node.container.flatMap { layout.containers[$0] })
            XCTAssertTrue(realm.contains(try XCTUnwrap(layout.nodes[node.id])))
        }
        await runtime.shutdown()
    }

    func testHostGlobalAndDefaultSources() async {
        let plugin = MobilePluginFixture.network
        var global: Bool?
        var hosts: [String: PluginHostChoice] = [:]
        let composer = PluginComposer(runtime: FeatureRuntime(), globalChoice: { _ in global }, setEnabled: { _, on in global = on },
                                      hostChoice: { _, realm in hosts[realm] ?? .inherit },
                                      setHostChoice: { _, realm, choice in hosts[realm] = choice == .inherit ? nil : choice })
        func state(_ on: Bool, _ source: PluginEffectiveState.Source) {
            XCTAssertEqual(composer.effectiveState(for: plugin, in: "studio"), .init(isEnabled: on, source: source))
        }
        state(false, .pluginDefault)
        global = false
        state(false, .global)
        await composer.setHostChoice(.on, for: plugin, in: "studio")
        state(true, .host)
        XCTAssertEqual(composer.effectiveState(for: plugin, in: "laptop").source, .global)
        global = true
        await composer.setHostChoice(.off, for: plugin, in: "studio")
        state(false, .host)
        await composer.setHostChoice(.inherit, for: plugin, in: "studio")
        state(true, .global)
        global = nil
        state(false, .pluginDefault)
    }

    func testHostWritesStayInTapOrderAndFailedHostEditReverts() async throws {
        let plugin = MobilePluginFixture.network
        let log = Log()
        var stored = PluginHostChoice.inherit
        let composer = PluginComposer(runtime: FeatureRuntime(), globalChoice: { _ in nil },
                                      setEnabled: { _, _ in }, hostChoice: { _, _ in stored },
                                      setHostChoice: { _, _, choice in
                                          log.events.append(choice.rawValue)
                                          await log.wait("store")
                                          if choice == .off { throw CocoaError(.fileWriteUnknown) }
                                          stored = choice
                                      })
        let first = Task { await composer.setHostChoice(.on, for: plugin, in: "studio") }
        try await until("first host write") { log.events == ["on"] }
        let second = Task { await composer.setHostChoice(.off, for: plugin, in: "studio") }
        try await until("optimistic second choice") { composer.hostChoice(for: plugin, in: "studio") == .off }
        XCTAssertEqual(log.events, ["on"])
        XCTAssertEqual(composer.effectiveState(for: plugin, in: "studio").source, .pluginDefault)
        log.open("store")
        await first.value
        await second.value
        XCTAssertEqual(log.events, ["on", "off"])
        XCTAssertEqual(composer.hostChoice(for: plugin, in: "studio"), .on)
        XCTAssertNotNil(composer.errorMessage)
    }

    func testFailedSwitchRevertsAfterGraphRefresh() async throws {
        let runtime = FeatureRuntime()
        let plugin = MobilePluginFixture.network
        let log = Log()
        let composer = PluginComposer(runtime: runtime,
                                      placements: [PluginPlacement(plugin: plugin, realm: nil, isEnabled: false, isActive: false)],
                                      isEnabled: { _ in false },
                                      setEnabled: { _, _ in
                                          await log.wait("write")
                                          throw CocoaError(.fileWriteUnknown)
                                      })
        composer.setEnabled(plugin, true)
        XCTAssertTrue(composer.isEnabled(plugin))
        XCTAssertFalse(composer.effectiveState(for: plugin, in: nil).isEnabled)
        try runtime.set { FeatureNode("session") { Probe(name: "session", log: log) } }
        await runtime.settled()
        XCTAssertTrue(composer.isEnabled(plugin))
        log.open("write")
        try await until("storage failure") { composer.errorMessage != nil }
        XCTAssertFalse(composer.isEnabled(plugin))
        await runtime.shutdown()
    }
}
