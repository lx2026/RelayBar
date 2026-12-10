import Composition
import CompositionUI
import Foundation
import XCTest

/// A key whose refusals name the claims, as presses a person reads (⌘Q), and that a switchable plugin may not give an
/// entry marked "app only" to, though the app itself may.
private enum Presses: ContributionKey {
    typealias Entry = Set<String>
    static let plainName = "key press"
    static var refusalNamesClaims: Bool { true }
    static func claims(of entry: Set<String>) -> Set<String> { entry.subtracting(["app only"]) }
    static func refusalFromAPlugin(of entry: Set<String>) -> String? {
        entry.contains("app only") ? "only the app's own entries may be app only." : nil
    }
}

private struct Pressing: Feature {
    let id: String
    let presses: Set<String>
    @Contribute(Presses.self) var entries
    @MainActor func run(_ context: FeatureContext) async throws { try entries.add(presses, id: id) }
}

private let keyed = PluginDescriptor(id: "keyed", title: "Keyed Action", summary: "", symbol: "leaf", isOnByDefault: true,
                                     group: PluginHeading(title: "Tests", position: 100), position: 10)
private let later = PluginDescriptor(id: "later", title: "Later Action", summary: "", symbol: "leaf", isOnByDefault: true,
                                     group: PluginHeading(title: "Tests", position: 100), position: 20)

@MainActor
final class KeyRefusalTests: XCTestCase {
    /// A refusal over keys names them: the app's own as kept for itself, another plugin's by its title, in one sentence
    /// the same in every app; the technical reason stays the node's detail.
    func testARefusalOverKeysNamesTheKeysAndWhoHasThem() async throws {
        let runtime = FeatureRuntime()
        try runtime.set {
            FeatureNode("app") { Pressing(id: "quit", presses: ["⌘Q\u{1F}anywhere"]) }
            FeatureNode.plugin(keyed, enabled: true) { FeatureNode("a") { Pressing(id: "jump", presses: ["⌘J\u{1F}anywhere"]) } }
            FeatureNode.plugin(later, enabled: true) {
                FeatureNode("b") { Pressing(id: "takes-quit", presses: ["⌘Q\u{1F}anywhere", "⌘W\u{1F}anywhere"]) }
                FeatureNode("c") { Pressing(id: "takes-jump", presses: ["⌘J\u{1F}anywhere", "⌘K\u{1F}anywhere"]) }
            }
        }
        await runtime.settled()
        let composer = PluginComposer(runtime: runtime, isEnabled: { _ in true }, setEnabled: { _, _ in })
        let kept = composer.state(of: try XCTUnwrap(runtime.graph.nodes.first { $0.id == "b" }))
        XCTAssertEqual(kept.state, .refused)
        XCTAssertEqual(kept.reason, "The app keeps ⌘Q for itself.")
        XCTAssertEqual(kept.detail, "Presses entry takes-quit (claiming ⌘Q) is already given by app.")
        let had = composer.state(of: try XCTUnwrap(runtime.graph.nodes.first { $0.id == "c" }))
        XCTAssertEqual(had.reason, "Keyed Action already has ⌘J.")
        let both = FeatureGraph.Refusal(by: "a", byPlugin: keyed.id, key: "Presses", plainName: "key press", entry: "x",
                                        shared: ["⌘J", "⌘K", "⌘L"])
        XCTAssertEqual(PluginReport.refusal(both, by: keyed.title, own: later.title), "Keyed Action already has ⌘J, ⌘K and ⌘L.")
        XCTAssertEqual(PluginReport.refusal(both, by: keyed.title, own: keyed.title), "This plugin already has ⌘J, ⌘K and ⌘L.")
        await runtime.shutdown()
    }

    /// An entry a key refuses from a plugin fails that plugin's node with the key's reason, which its Plugins screen
    /// shows; the app itself gives the same entry.
    func testAnEntryOnlyTheAppMayGiveIsRefusedFromAPlugin() async throws {
        let runtime = FeatureRuntime()
        try runtime.set {
            FeatureNode("app") { Pressing(id: "menu", presses: ["app only", "⌘E\u{1F}menu"]) }
            FeatureNode.plugin(keyed, enabled: true) { FeatureNode("a") { Pressing(id: "own-menu", presses: ["app only", "⌘U\u{1F}menu"]) } }
        }
        await runtime.settled()
        XCTAssertEqual(runtime.status("app")?.phase, .active)
        guard case .failed(let reason)? = runtime.status("a")?.phase else { return XCTFail("not refused") }
        XCTAssertTrue(reason.hasSuffix("entry own-menu is refused: only the app's own entries may be app only."), reason)
        let composer = PluginComposer(runtime: runtime, isEnabled: { _ in true }, setEnabled: { _, _ in })
        XCTAssertEqual(composer.trouble(of: keyed)?.phase, .failed(reason))
        await runtime.shutdown()
    }
}
