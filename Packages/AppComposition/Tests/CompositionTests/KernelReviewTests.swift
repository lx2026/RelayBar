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

    func testAReplacedHandleReportsNothingOfTheNewMount() async throws {
        let log = Log(), runtime = FeatureRuntime()
        try runtime.set { FeatureNode("reader") { Probe(name: "reader", log: log) } }
        let old = runtime.mount(at: "reader")
        let new = runtime.mount(at: "reader")
        try new.set { FeatureNode("documents") { Probe(name: "documents", loadGate: "never", log: log) } }
        try await until("documents to load") { runtime.statuses.contains { $0.id == "reader/documents" } }
        XCTAssertEqual(old.statuses, [])
        let left = await old.unmount(within: .milliseconds(50))
        XCTAssertEqual(left, [])
        XCTAssertNotNil(runtime.status("reader/documents"), "the old handle took nothing out")
        XCTAssertEqual(new.statuses.map(\.id), ["reader/documents"])
        log.open("never")
        await runtime.shutdown()
    }

    // MARK: C4, observations end with their holder

    func testAnObservationLetGoOfIsCancelled() async throws {
        let log = Log(), runtime = FeatureRuntime()
        try runtime.set { FeatureNode("tool") { ToolFeature(entries: ["t"], log: log) } }
        await runtime.settled()
        let tools = runtime.contributions(Tools.self)
        var calls = 0
        var observation: ContributionObservation? = tools.observe { _ in calls += 1 }
        XCTAssertEqual(calls, 1)
        XCTAssertNotNil(observation)
        observation = nil
        try runtime.set([])
        try await until("the entry to go") { tools.all.isEmpty }
        XCTAssertEqual(calls, 1, "a released observation is not told")
        await runtime.settled()
    }

    // MARK: D2

    private enum Prompts: PluginSettingsKey {
        static let owner = "prompt-search"
        static let defaultValue: [String: String] = [:]
    }

    /// A plugin's value is decoded from its stored JSON once and kept: reading it again, from this copy or a copy that
    /// has not changed, decodes nothing; a change is read afresh.
    func testAPluginsSettingsAreDecodedOnceUntilTheyChange() throws {
        var settings = PluginSettings()
        settings[Prompts.self, scope: "host"] = ["a.png": "a cat"]
        XCTAssertEqual(settings.decodeCount, 0)
        for _ in 0..<50 { XCTAssertEqual(settings[Prompts.self, scope: "host"], ["a.png": "a cat"]) }
        XCTAssertEqual(settings.decodeCount, 1)
        _ = settings.scopes(Prompts.self)
        XCTAssertEqual(settings.decodeCount, 1, "the scopes share the value read by scope")
        let copy = settings
        XCTAssertEqual(copy[Prompts.self, scope: "host"], ["a.png": "a cat"])
        XCTAssertEqual(copy.decodeCount, 1)
        settings[Prompts.self, scope: "host"] = ["a.png": "a dog"]
        XCTAssertEqual(settings[Prompts.self, scope: "host"], ["a.png": "a dog"])
        XCTAssertEqual(copy[Prompts.self, scope: "host"], ["a.png": "a cat"], "a copy keeps its own value")
        XCTAssertEqual(settings, settings, "what is kept read does not change what is equal")
        let read = try JSONDecoder().decode(PluginSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(read, settings)
    }
}
