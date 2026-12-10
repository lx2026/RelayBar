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

/// Each node a declaration needs is one the plugin brings in the same place: a wrong name refuses the plugin when the
/// tree is planned, with a reason its author can read, rather than leaving the effect "not working" for ever.
@MainActor
final class NeededNodeTests: XCTestCase {
    private func plugin(needs node: String) -> Plugin {
        Plugin(describedBy: renderer, declares: [.declare(Renders.self, ".x files", needs: node)], nodes: [
            .at(NeedFormats.self) { _ in FeatureNode("preview.x") { Idle() } },
            .at(NeedPages.self) { _ in FeatureNode("page.x") { Idle() } },
        ])
    }

    private func tree(_ plugins: [Plugin], enabled: Bool = true) -> [FeatureNode] {
        [FeatureNode("root") { Idle() }]
            + plugins.place(.site(NeedFormats.self), enabled: { _ in enabled })
            + plugins.place(.site(NeedPages.self), enabled: { _ in enabled })
    }

    func testANeedNamingANodeThePluginDoesNotBringRefusesItWithAReason() async throws {
        let runtime = FeatureRuntime()
        try runtime.set(tree([plugin(needs: "preview.x")]))
        await runtime.settled()
        XCTAssertThrowsError(try runtime.set(tree([plugin(needs: "preview.typo")]))) { error in
            XCTAssertEqual(error.localizedDescription, "Plugin “Renderer” is refused: “Renders .x files” needs its node “preview.typo”, "
                + "which it does not bring at the app's root.")
        }
        XCTAssertNotNil(runtime.status("preview.x"), "the running tree stays in force")
        // Off, the plugin is refused all the same: the name is wrong whatever the choice.
        XCTAssertThrowsError(try runtime.set(tree([plugin(needs: "preview.typo")], enabled: false)))
        await runtime.shutdown()
    }

    /// A node the plugin brings at another site of the same place counts; a node of the same name another plugin or
    /// the app brings does not.
    func testANeedMayNameTheNodeTheSamePluginBringsAtAnotherSite() async throws {
        let runtime = FeatureRuntime()
        try runtime.set(tree([plugin(needs: "page.x")]))
        await runtime.settled()
        XCTAssertThrowsError(try runtime.set(tree([plugin(needs: "root")])))
        await runtime.shutdown()
    }

    /// A place where the plugin brings no node at all, as while what makes its node is closed, is not checked: the need
    /// is unmet there and the report says the effect is not working.
    func testAPlaceWhereThePluginBringsNoNodeIsNotRefused() async throws {
        let runtime = FeatureRuntime()
        let open = false
        let bare = Plugin(describedBy: renderer, declares: [.declare(Renders.self, ".x files", needs: "preview.x")], nodes: [
            .at(NeedFormats.self) { _ in if open { FeatureNode("preview.x") { Idle() } } },
        ])
        try runtime.set([FeatureNode("root") { Idle() }] + [bare].place(.site(NeedFormats.self), enabled: { _ in true }))
        await runtime.settled()
        XCTAssertEqual(runtime.placements.count, 1)
        await runtime.shutdown()
    }
}
