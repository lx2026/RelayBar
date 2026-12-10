import Composition
import XCTest

private enum Renders: DeclarationKey {
    typealias Value = String
    static func describe(_ value: String) -> String { "Renders \(value)" }
}

private struct Idle: Feature { func run(_ context: FeatureContext) async throws {} }

private let renderer = PluginDescriptor(id: "renderer", title: "Renderer", summary: "Renders a kind.", symbol: "leaf",
                                        isOnByDefault: true, group: PluginHeading(title: "Test", position: 100), position: 10)

private enum NeedFormats: PluginSite { typealias Environment = Void }
private enum NeedPages: PluginSite { typealias Environment = Void }

/// Each node a declaration needs is one the plugin brings: a wrong name refuses that plugin by itself, with a reason its
/// author can read, rather than leaving the effect "not working" for ever, and never fails another plugin, the tree or
/// the change that planned it.
@MainActor
final class NeededNodeTests: XCTestCase {
    private func plugin(needs node: String, descriptor: PluginDescriptor = renderer) -> Plugin {
        Plugin(describedBy: descriptor, declares: [.declare(Renders.self, ".x files", needs: node)], nodes: [
            .at(NeedFormats.self) { _ in FeatureNode("preview.\(descriptor.id)") { Idle() } },
            .at(NeedPages.self) { _ in FeatureNode("page.\(descriptor.id)") { Idle() } },
        ])
    }

    private func tree(_ plugins: [Plugin], enabled: Bool = true) -> [FeatureNode] {
        [FeatureNode("root") { Idle() }]
            + plugins.place(.site(NeedFormats.self), enabled: { _ in enabled })
            + plugins.place(.site(NeedPages.self), enabled: { _ in enabled })
    }

    /// The plugin's own nodes, by id, with their phase's word and reason.
    private func nodes(of plugin: PluginDescriptor, in runtime: FeatureRuntime) -> [String: String] {
        Dictionary(uniqueKeysWithValues: runtime.graph.nodes.filter { $0.plugin == plugin.id }.map {
            ($0.id, Self.words($0.phase))
        })
    }

    private static func words(_ phase: FeaturePhase) -> String {
        switch phase {
        case .active: "Running"
        case .failed(let reason): "Failed · " + reason
        default: "\(phase)"
        }
    }

    func testANeedNamingANodeThePluginDoesNotBringRefusesThatPluginAlone() async throws {
        let runtime = FeatureRuntime()
        try runtime.set(tree([plugin(needs: "preview.renderer"), plugin(needs: "page.other", descriptor: other)]))
        await runtime.settled()
        XCTAssertEqual(nodes(of: renderer, in: runtime), ["preview.renderer": "Running", "page.renderer": "Running"])
        try runtime.set(tree([plugin(needs: "preview.typo"), plugin(needs: "page.other", descriptor: other)]))
        await runtime.settled()
        XCTAssertEqual(nodes(of: renderer, in: runtime), ["refused.renderer": "Failed · “Renders .x files” needs the "
            + "plugin's node “preview.typo”, which it does not bring at the app's root."])
        XCTAssertEqual(nodes(of: other, in: runtime), ["preview.other": "Running", "page.other": "Running"],
                       "another plugin goes on")
        XCTAssertEqual(runtime.status("root")?.phase, .active, "the tree goes on")
        XCTAssertEqual(runtime.diagnostics.filter { $0.contains("refused") }.count, 1)
        // Off, its fallback stands as for any plugin off; its name is still wrong, and on again it is refused again.
        try runtime.set(tree([plugin(needs: "preview.typo")], enabled: false))
        await runtime.settled()
        XCTAssertEqual(nodes(of: renderer, in: runtime), [:])
        await runtime.shutdown()
    }

    /// A node the plugin brings at another site of the same place counts; a node of the same name another plugin or
    /// the app brings does not.
    func testANeedMayNameTheNodeTheSamePluginBringsAtAnotherSite() async throws {
        let runtime = FeatureRuntime()
        try runtime.set(tree([plugin(needs: "page.renderer")]))
        await runtime.settled()
        XCTAssertEqual(Set(nodes(of: renderer, in: runtime).values), ["Running"])
        try runtime.set(tree([plugin(needs: "root")]))
        await runtime.settled()
        XCTAssertEqual(Array(nodes(of: renderer, in: runtime).keys), ["refused.renderer"])
        await runtime.shutdown()
    }

    /// A place where the plugin brings no node at all, as while what makes its node is closed, is not refused while
    /// planning: the need is unmet there and the report says the effect is not working.
    func testAPlaceWhereThePluginBringsNoNodeIsNotRefusedWhilePlanning() async throws {
        let runtime = FeatureRuntime()
        let open = false
        let bare = Plugin(describedBy: renderer, declares: [.declare(Renders.self, ".x files", needs: "preview.x")], nodes: [
            .at(NeedFormats.self) { _ in if open { FeatureNode("preview.x") { Idle() } } },
        ])
        try runtime.set([FeatureNode("root") { Idle() }] + [bare].place(.site(NeedFormats.self), enabled: { _ in true }))
        await runtime.settled()
        XCTAssertEqual(runtime.placements.count, 1)
        XCTAssertEqual(nodes(of: renderer, in: runtime), [:])
        await runtime.shutdown()
    }

    /// The plugin's node behind a setting that is off: a wrong name is found at launch, against the nodes it brings with
    /// every setting on, and refuses it there; turning the setting on changes nothing else, and fails nothing.
    func testAWrongNeedBehindASettingThatIsOffIsFoundAtLaunchAndTurningTheSettingOnChangesNothingElse() async throws {
        let behind = { (needs: String) in
            Plugin(describedBy: renderer, declares: [.declare(Renders.self, ".x files", needs: needs)], nodes: [
                .at(SettingSite.self) { on in if on { FeatureNode("preview.x") { Idle() } } },
            ])
        }
        let siblings = plugin(needs: "page.other", descriptor: other)
        func tree(_ plugins: [Plugin], setting: Bool) -> [FeatureNode] {
            [FeatureNode("root") { Idle() }] + plugins.place(.site(SettingSite.self, setting), enabled: { _ in true })
                + plugins.place(.site(NeedPages.self), enabled: { _ in true })
        }
        let everySetting: [PluginSiteEnvironment] = [.site(SettingSite.self, true), .site(NeedFormats.self), .site(NeedPages.self)]
        XCTAssertEqual([behind("preview.x"), siblings].refusals(at: everySetting), [:], "a right name is not refused")
        let plugins = [behind("preview.typo"), siblings]
        let refusals = plugins.refusals(at: everySetting)
        XCTAssertEqual(refusals, ["renderer": "“Renders .x files” needs the plugin's node “preview.typo”, which it brings at "
            + "none of its sites."])
        // Without the check at launch the typo hides while the setting is off: the plan finds no node to check it by.
        let unchecked = FeatureRuntime()
        try unchecked.set(tree(plugins, setting: false))
        await unchecked.settled()
        XCTAssertEqual(nodes(of: renderer, in: unchecked), [:])
        await unchecked.shutdown()

        let runtime = FeatureRuntime()
        try runtime.refusePlugins(refusals)
        try runtime.set(tree(plugins, setting: false))
        await runtime.settled()
        let refused = ["refused.renderer": "Failed · " + (refusals["renderer"] ?? "")]
        XCTAssertEqual(nodes(of: renderer, in: runtime), refused, "refused at launch, with the setting off")
        let before = runtime.graph.nodes.filter { $0.plugin != renderer.id }.map { "\($0.id) \(Self.words($0.phase))" }

        XCTAssertNoThrow(try runtime.set(tree(plugins, setting: true)), "turning the setting on fails nothing")
        await runtime.settled()
        XCTAssertEqual(nodes(of: renderer, in: runtime), refused)
        XCTAssertEqual(runtime.graph.nodes.filter { $0.plugin != renderer.id }.map { "\($0.id) \(Self.words($0.phase))" }, before,
                       "and changes nothing else")
        await runtime.shutdown()
    }
}

private let other = PluginDescriptor(id: "other", title: "Other", summary: "Renders another kind.", symbol: "leaf",
                                     isOnByDefault: true, group: PluginHeading(title: "Test", position: 100), position: 20)

/// A site whose nodes are placed only while a setting is on.
private enum SettingSite: PluginSite { typealias Environment = Bool }
