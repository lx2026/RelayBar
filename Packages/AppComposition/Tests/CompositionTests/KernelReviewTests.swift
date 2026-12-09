import Combine
@testable import Composition
import CompositionUI
import Foundation
import XCTest

private let early = PluginDescriptor(id: "early", title: "Early", summary: "E.", symbol: "e.circle", isOnByDefault: true,
                                     group: PluginHeading(title: "One", position: 100), position: 10)
private let late = PluginDescriptor(id: "late", title: "Late", summary: "L.", symbol: "l.circle", isOnByDefault: true,
                                    group: PluginHeading(title: "One", position: 100), position: 10)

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

/// A key whose entries claim names besides their ids, as preview formats claim extensions.
enum Claimed: ContributionKey {
    typealias Entry = Set<String>
    static func claims(of entry: Set<String>) -> Set<String> { entry }
}

struct ClaimingFeature: Feature {
    let id: String
    let names: Set<String>
    var gate: String?
    @Constant var log: Log
    @Contribute(Claimed.self) var claimed
    @MainActor func run(_ context: FeatureContext) async throws {
        if let gate { await log.wait(gate) }
        try claimed.add(names, id: id)
    }
}

/// Offers Saver only once its gate opens, or never.
struct LateSaver: Feature {
    let gate: String
    @Constant var log: Log
    @Offer(Saver.self) var saver
    @MainActor func run(_ context: FeatureContext) async throws {
        await log.wait(gate)
        saver.set(9)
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

    // MARK: B1, one rule for a second entry

    /// Two features that each wait before giving the same id: whichever gives first, the one earlier in the tree
    /// stands and the later one fails with the reason, naming the first. Its plugin shows the failure, not Running.
    func testOfTwoFeaturesThatSuspendBeforeAddingTheLaterInTheTreeFailsWhicheverAddsFirst() async throws {
        for laterAddsFirst in [true, false] {
            let log = Log(), runtime = FeatureRuntime()
            try runtime.set {
                FeatureNode.plugin(early, enabled: true) {
                    FeatureNode("a") { WaitingTool(entries: ["same"], gate: "a", log: log) }
                }
                FeatureNode.plugin(late, enabled: true) {
                    FeatureNode("b") { WaitingTool(entries: ["same"], gate: "b", log: log) }
                }
            }
            let gates = laterAddsFirst ? ["b", "a"] : ["a", "b"]
            log.open(gates[0])
            try await until("the first to land") { runtime.status(gates[0])?.phase != .loading }
            log.open(gates[1])
            await runtime.settled()
            XCTAssertEqual(runtime.status("a")?.phase, .active, "laterAddsFirst \(laterAddsFirst)")
            guard case .failed(let reason)? = runtime.status("b")?.phase else {
                XCTFail("The later feature was not refused (laterAddsFirst \(laterAddsFirst))"); continue
            }
            XCTAssertTrue(reason.contains("same") && reason.contains("already given by a")
                || reason.contains("also given by a"), reason)
            XCTAssertEqual(runtime.contributions(Tools.self).all.map(\.contributor), ["a"])

            let composer = PluginComposer(runtime: runtime, isEnabled: { _ in true },
                                          setEnabled: { _, _ in })
            XCTAssertNil(composer.trouble(of: early))
            XCTAssertEqual(composer.trouble(of: late)?.id, "b", "The refused plugin shows its failure")

            // Once the first one goes, the refused one is tried again and stands.
            try runtime.set {
                FeatureNode.plugin(late, enabled: true) {
                    FeatureNode("b") { WaitingTool(entries: ["same"], gate: "b", log: log) }
                }
            }
            await runtime.settled()
            XCTAssertEqual(runtime.status("b")?.phase, .active)
            XCTAssertEqual(runtime.contributions(Tools.self).all.map(\.contributor), ["b"])
            await runtime.shutdown()
        }
    }

    /// A claim is refused as an id is: an entry claiming a name another entry of the realm claims fails its feature.
    func testASharedClaimIsRefusedByTheSameRule() async throws {
        let log = Log(), runtime = FeatureRuntime()
        try runtime.set {
            FeatureNode("markdown") { ClaimingFeature(id: "markdown", names: ["md", "markdown"], gate: "m", log: log) }
            FeatureNode("text") { ClaimingFeature(id: "text", names: ["txt", "md"], log: log) }
            FeatureNode.realm("host", isolating: [Claimed.self]) {
                FeatureNode("text") { ClaimingFeature(id: "text", names: ["txt", "md"], log: log) }
            }
        }
        try await until("text to land") { runtime.status("text")?.phase == .active }
        log.open("m")
        await runtime.settled()
        guard case .failed(let reason)? = runtime.status("text")?.phase else { return XCTFail("Not refused") }
        XCTAssertTrue(reason.contains("md") && reason.contains("markdown"), reason)
        XCTAssertEqual(runtime.contributions(Claimed.self).all.map(\.id), ["markdown"])
        XCTAssertEqual(runtime.status("host/text")?.phase, .active, "another realm claims on its own")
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

    // MARK: C4, leases and observations end with their holder

    func testAnObservationLetGoOfIsCancelledAndALeaseLetGoOfIsReleased() async throws {
        let log = Log(), runtime = FeatureRuntime()
        try runtime.set { FeatureNode("tool") { ToolFeature(entries: ["t"], log: log) } }
        await runtime.settled()
        let tools = runtime.contributions(Tools.self)
        var calls = 0
        var observation: ContributionObservation? = tools.observe { _ in calls += 1 }
        XCTAssertEqual(calls, 1)
        XCTAssertNotNil(observation)
        observation = nil
        var lease: ContributionLease? = tools.lease("t")
        XCTAssertNotNil(lease)
        try runtime.set([])
        try await until("the entry to go") { tools.all.isEmpty }
        XCTAssertEqual(calls, 1, "a released observation is not told")
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(runtime.status("tool")?.phase, .unloading, "the held lease keeps it unloading")
        lease = nil
        await runtime.settled()
        XCTAssertNil(runtime.status("tool"))
        XCTAssertNil(lease)
    }

    // MARK: C6, an optional need never blocks for long

    func testAnOptionalNeedStopsWaitingAfterItsBoundAndTakesTheProviderWhenItComes() async throws {
        let log = Log(), runtime = FeatureRuntime(), wait = ManualWait()
        runtime.sleep = wait.sleep
        try runtime.set {
            FeatureNode("saver") { LateSaver(gate: "saver", log: log) }
            FeatureNode("user") { SaverUser(log: log) }
        }
        try await until("the user to wait for the provider") { wait.begun == 1 }
        XCTAssertEqual(log.events, [], "it waits while its bound has not passed, however long that takes")
        wait.end()
        try await until("the user to load without the stalled provider") { log.events == ["user saw nothing"] }
        XCTAssertEqual(runtime.status("user")?.phase, .active)
        log.open("saver")
        try await until("the user to reload with it") { log.events.last == "user saw 9" }
        await runtime.shutdown()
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
