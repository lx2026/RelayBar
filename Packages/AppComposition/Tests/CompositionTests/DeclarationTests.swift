import Composition
import Foundation
import XCTest

private enum AddedKinds: DeclarationKey { typealias Value = String }
private enum SavesData: DeclarationKey { typealias Value = Bool }

private let extraKinds = PluginDescriptor(id: "extra-kinds", title: "Extra Kinds", summary: "Adds kinds.",
                                          symbol: "photo", isOnByDefault: true, group: PluginHeading(title: "Previews", position: 100), position: 10)
private let saver = PluginDescriptor(id: "saver", title: "Saver", summary: "Saves data.", symbol: "leaf",
                                     isOnByDefault: true, group: PluginHeading(title: "Network", position: 100), position: 10)

/// Reads what its realm declares and records it.
private struct KindReader: Feature {
    @Constant var log: Log
    @Declared(AddedKinds.self) var kinds
    @MainActor func run(_ context: FeatureContext) async throws { log.events.append("kinds \(kinds.joined(separator: ","))") }
}

@MainActor
final class DeclarationTests: XCTestCase {
    // MARK: Declarations, known when the tree is planned

    /// A plugin's declarations answer for its place from the moment the tree is set, while its node has not loaded and
    /// even while it never does; each place answers for itself, and a place where the plugin is off names it as missing.
    func testWhatAPluginDeclaresIsKnownWhenTheTreeIsSetBeforeAnyNodeLoads() throws {
        let log = Log(), runtime = FeatureRuntime()
        try runtime.set {
            FeatureNode.plugin(extraKinds, enabled: true, declares: [.declare(AddedKinds.self, "webp")]) {
                FeatureNode("extra") { Probe(name: "extra", loadGate: "never", log: log) }
            }
            FeatureNode.realm("host", isolating: []) {
                FeatureNode.plugin(extraKinds, enabled: false, declares: [.declare(AddedKinds.self, "webp")]) {
                    FeatureNode("extra") { Probe(name: "extra", log: log) }
                }
                FeatureNode.plugin(saver, enabled: true, declares: [.declare(SavesData.self, true)]) {
                    FeatureNode("budget") { Probe(name: "budget", loadGate: "never", log: log) }
                }
            }
        }
        // Nothing has loaded: the runtime has not had a turn.
        XCTAssertNil(runtime.status("extra")?.isActive == true ? "" : nil)
        let root = runtime.declarations(in: nil), host = runtime.declarations(in: "host")
        XCTAssertEqual(root.values(AddedKinds.self), ["webp"])
        XCTAssertFalse(root.declares(SavesData.self), "a host's declaration is its own")
        XCTAssertEqual(host.values(AddedKinds.self), [], "off on this host")
        XCTAssertTrue(host.declares(SavesData.self))
        XCTAssertEqual(host.missing(AddedKinds.self, "webp")?.id, extraKinds.id, "named while it is off here")
        XCTAssertNil(root.missing(AddedKinds.self, "webp"), "nothing missing where it is on")
        XCTAssertNil(host.missing(AddedKinds.self, "tiff"), "no plugin here would declare it")
        // A tree not yet set answers the same, read from the tree.
        let tree: [FeatureNode] = [FeatureNode.plugin(saver, enabled: true, declares: [.declare(SavesData.self, true)]) {
            FeatureNode("budget") { Probe(name: "budget", log: log) }
        }]
        XCTAssertTrue(tree.declarations(in: nil).declares(SavesData.self))
        log.open("never")
    }

    /// A feature reads its realm's declarations as it loads, without waiting for the declaring plugin's node, and loads
    /// again only when a new tree changes them.
    func testAFeatureReadsItsPlacesDeclarationsWithoutWaitingAndReloadsOnlyWhenTheyChange() async throws {
        let log = Log(), runtime = FeatureRuntime()
        func tree(_ on: Bool) -> [FeatureNode] {
            [FeatureNode.plugin(extraKinds, enabled: on, declares: [.declare(AddedKinds.self, "webp")]) {
                FeatureNode("extra") { Probe(name: "extra", loadGate: "slow", log: log) }
            }, FeatureNode("reader") { KindReader(log: log) }]
        }
        try runtime.set(tree(true))
        try await until("the reader to load") { runtime.status("reader")?.isActive == true }
        XCTAssertEqual(log.events.filter { $0.hasPrefix("kinds") }, ["kinds webp"], "loaded while the plugin's node had not")
        XCTAssertEqual(runtime.status("extra")?.phase, .loading)
        log.open("slow")
        await runtime.settled()
        XCTAssertEqual(log.events.filter { $0.hasPrefix("kinds") }, ["kinds webp"], "the node landing reloads nothing")
        try runtime.set(tree(true))
        await runtime.settled()
        XCTAssertEqual(log.events.filter { $0.hasPrefix("kinds") }, ["kinds webp"])
        try runtime.set(tree(false))
        await runtime.settled()
        XCTAssertEqual(log.events.filter { $0.hasPrefix("kinds") }, ["kinds webp", "kinds "], "a person switched it")
        await runtime.shutdown()
    }
}
