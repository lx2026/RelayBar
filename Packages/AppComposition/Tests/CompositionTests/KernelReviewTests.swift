import Combine
@testable import Composition
import CompositionUI
import Foundation
import XCTest

/// Waits at a gate before it gives its entries, as a feature that reads a file or a service first does.
struct WaitingTool: Feature {
    let entries: [String]
    var order = 0
    let gate: String
    @Constant var log: Log
    @Contribute(Tools.self) var tools

    @MainActor func run(_ context: FeatureContext) async throws {
        await log.wait(gate)
        for title in entries {
            try tools.add(Tool(title: title, perform: { title }, make: { Counter() }), id: title, order: order)
        }
    }
}

@MainActor
final class KernelReviewTests: XCTestCase {
    // MARK: A1, order is declared

    /// A list follows each entry's declared order and then its id: not where its feature sits in the tree, and not
    /// which feature loaded first.
    func testAListFollowsDeclaredOrderNotTreePositionOrLoadTime() async throws {
        let log = Log(), runtime = FeatureRuntime()
        try runtime.set {
            FeatureNode("first-in-tree") { WaitingTool(entries: ["zeta"], order: 1, gate: "z", log: log) }
            FeatureNode("second-in-tree") { WaitingTool(entries: ["alpha"], order: 1, gate: "a", log: log) }
            FeatureNode("third-in-tree") { WaitingTool(entries: ["beta", "gamma"], order: 1, gate: "b", log: log) }
            FeatureNode("fourth-in-tree") { WaitingTool(entries: ["omega"], order: 0, gate: "o", log: log) }
        }
        log.open("o")
        // Load in the reverse of tree order.
        for (gate, node) in [("b", "third-in-tree"), ("a", "second-in-tree"), ("z", "first-in-tree")] {
            log.open(gate)
            try await until("\(node) to land") { runtime.status(node)?.isActive == true }
        }
        await runtime.settled()
        XCTAssertEqual(runtime.contributions(Tools.self).all.map(\.id), ["omega", "alpha", "beta", "gamma", "zeta"])

        // Loaded in tree order instead, the list is the same.
        let other = FeatureRuntime()
        let log2 = Log()
        for gate in ["z", "a", "b", "o"] { log2.open(gate) }
        try other.set {
            FeatureNode("first-in-tree") { WaitingTool(entries: ["zeta"], order: 1, gate: "z", log: log2) }
            FeatureNode("second-in-tree") { WaitingTool(entries: ["alpha"], order: 1, gate: "a", log: log2) }
            FeatureNode("third-in-tree") { WaitingTool(entries: ["beta", "gamma"], order: 1, gate: "b", log: log2) }
            FeatureNode("fourth-in-tree") { WaitingTool(entries: ["omega"], order: 0, gate: "o", log: log2) }
        }
        await other.settled()
        XCTAssertEqual(other.contributions(Tools.self).all.map(\.id), ["omega", "alpha", "beta", "gamma", "zeta"])
    }

    // MARK: C1 to C3, mounts

    func testShutdownTakesOutASubtreeMountedAtTheRoot() async throws {
        let log = Log(), runtime = FeatureRuntime()
        let mount = runtime.mount(at: nil)
        try mount.set { FeatureNode("documents") { Probe(name: "documents", log: log) } }
        try runtime.set { FeatureNode("tunnels") { Probe(name: "tunnels", log: log) } }
        await runtime.settled()
        XCTAssertEqual(runtime.status("documents")?.phase, .active)
        let left = await runtime.shutdown()
        XCTAssertEqual(left, [])
        XCTAssertTrue(runtime.statuses.isEmpty, "\(runtime.statuses)")
        XCTAssertTrue(log.events.contains("unloaded documents"))
        // The handle stays and may set its subtree again.
        try mount.set { FeatureNode("documents") { Probe(name: "documents", log: log) } }
        await runtime.settled()
        XCTAssertEqual(runtime.status("documents")?.phase, .active)
    }

    func testAMountsStatusesAreItsOwnNotTheOwnersNodesAtItsPlace() async throws {
        let log = Log(), runtime = FeatureRuntime()
        let mount = runtime.mount(at: "reader")
        try runtime.set {
            FeatureNode("reader") { Probe(name: "reader", log: log) } children: {
                FeatureNode("host") { Probe(name: "host", loadGate: "never", log: log) }
            }
        }
        try mount.set { FeatureNode("documents") { Probe(name: "documents", log: log) } }
        try await until("documents") { runtime.status("reader/documents")?.isActive == true }
        XCTAssertEqual(mount.statuses.map(\.id), ["reader/documents"])
        let left = await mount.unmount(within: .seconds(2))
        XCTAssertEqual(left, [], "the owner's reader/host is not the mount's to report")
        XCTAssertEqual(runtime.status("reader/host")?.phase, .loading)
        log.open("never")
        await runtime.shutdown()
    }

    // MARK: C4, observations end with their holder

    // MARK: D2

    private enum Prompts: PluginSettingsKey {
        static let owner = "prompt-search"
        static let defaultValue: [String: String] = [:]
    }
}
