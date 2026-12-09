import Composition
import Foundation
import XCTest

/// An entry that carries behaviour, as the reader's extension points will: a closure and a factory.
struct Tool {
    let title: String
    let perform: @MainActor () -> String
    let make: @MainActor () -> Counter
}

enum Tools: ContributionKey { typealias Entry = Tool }
enum Formats: ContributionKey {
    typealias Entry = String
    static var inherits: Bool { false }
}

struct ToolFeature: Feature {
    let entries: [String]
    var order = 0
    var loadGate: String?
    var cleanupGate: String?
    var fails = false
    /// Its entries hide an enclosing realm's of the same id (both are the app's own).
    var replacesOuter = false
    @Constant var log: Log
    @Contribute(Tools.self) var tools

    @MainActor func run(_ context: FeatureContext) async throws {
        for title in entries {
            try tools.add(Tool(title: title, perform: { "did \(title)" }, make: { Counter() }), id: title, order: order,
                          replacesOuter: replacesOuter)
        }
        let log = log, cleanupGate = cleanupGate, name = entries.joined(separator: ",")
        try context.effect("\(name) cleanup") {
            log.events.append("cleanup \(name)")
            if let cleanupGate { await log.wait(cleanupGate) }
        }
        if let loadGate { await log.wait(loadGate) }
        if fails { throw CompositionError("tool failed") }
    }
}

struct FormatFeature: Feature {
    let names: [String]
    @Contribute(Formats.self) var formats

    @MainActor func run(_ context: FeatureContext) async throws {
        for name in names { try formats.add(name, id: name) }
    }
}

/// Collects tools and records every change it is told of, synchronously.
@MainActor
final class Seen { var changes: [[String]] = []; var tools: Contributions<Tool>? }

struct ToolCollector: Feature {
    @Constant var seen: Seen
    @Collect(Tools.self) var tools

    @MainActor func run(_ context: FeatureContext) async throws {
        let seen = seen
        seen.tools = tools
        let observation = tools.observe { seen.changes.append($0.map(\.id)) }
        try context.effect("observation") { observation.cancel() }
    }
}

struct FormatCollector: Feature {
    @Constant var seen: Seen
    @Collect(Formats.self) var formats
    @MainActor func run(_ context: FeatureContext) async throws {
        let seen = seen, formats = formats
        let observation = formats.observe { seen.changes.append($0.map(\.id)) }
        try context.effect("observation") { observation.cancel() }
    }
}

@MainActor
final class ContributionTests: XCTestCase {
    func testManyContributorsOneCollectorInAStableOrder() async throws {
        let log = Log(), seen = Seen(), runtime = FeatureRuntime()
        // The second contributor loads first; the order still follows `order`, then the tree.
        try runtime.set {
            FeatureNode("collector") { ToolCollector(seen: seen) }
            FeatureNode("a") { ToolFeature(entries: ["a1", "a2"], loadGate: "a", log: log) }
            FeatureNode("b") { ToolFeature(entries: ["b1"], log: log) }
            FeatureNode("first") { ToolFeature(entries: ["early"], order: -1, log: log) }
        }
        try await until("b to load") { runtime.status("b")?.isActive == true }
        XCTAssertEqual(seen.tools?.all.map(\.id), ["early", "b1"])
        log.open("a")
        await runtime.settled()
        XCTAssertEqual(seen.tools?.all.map(\.id), ["early", "a1", "a2", "b1"])
        XCTAssertEqual(seen.tools?.all.map(\.contributor), ["first", "a", "a", "b"])
        // The entry carries behaviour.
        XCTAssertEqual(seen.tools?["a2"]?.perform(), "did a2")
        XCTAssertNotNil(seen.tools?["a2"]?.make())
        XCTAssertEqual(runtime.contributions(Tools.self).all.map(\.id), ["early", "a1", "a2", "b1"])
    }

    func testAnEntryGivenWhileLoadingAppearsWhenItsFeatureIsActiveAndAFailedLoadLeavesNone() async throws {
        let log = Log(), runtime = FeatureRuntime()
        let tools = runtime.contributions(Tools.self)
        try runtime.set { FeatureNode("slow") { ToolFeature(entries: ["slow"], loadGate: "slow", log: log) } }
        try await until("the load to start") { runtime.status("slow")?.phase == .loading }
        XCTAssertTrue(tools.all.isEmpty)
        log.open("slow")
        try await until("the entry") { tools.all.map(\.id) == ["slow"] }
        try runtime.set { FeatureNode("broken") { ToolFeature(entries: ["broken"], fails: true, log: log) } }
        await runtime.settled()
        XCTAssertTrue(tools.all.isEmpty)
        if case .failed = runtime.status("broken")?.phase {} else { XCTFail("Not failed") }
    }

    func testWithdrawalRevokesEntriesAtOnceAndCleanupWaitsForTheDrain() async throws {
        let log = Log(), seen = Seen(), runtime = FeatureRuntime()
        try runtime.set {
            FeatureNode("collector") { ToolCollector(seen: seen) }
            FeatureNode("tool") { ToolFeature(entries: ["t"], log: log) }
        }
        await runtime.settled()
        let tools = try XCTUnwrap(seen.tools)
        let lease = try XCTUnwrap(tools.lease("t"))
        try runtime.set { FeatureNode("collector") { ToolCollector(seen: seen) } }
        try await until("the withdrawal") { log.events.contains("cleanup t") }
        // The collector was told before any cleanup ran, and the entry is gone.
        XCTAssertEqual(seen.changes.last, [])
        XCTAssertTrue(tools.all.isEmpty)
        XCTAssertNil(tools.lease("t"))
        // The contributor does not finish unloading while the lease is held.
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(runtime.status("tool")?.phase, .unloading)
        lease.release()
        await runtime.settled()
        XCTAssertNil(runtime.status("tool"))
        XCTAssertEqual(runtime.status("collector")?.phase, .active)
    }

    func testACollectorIsToldAsEntriesComeAndGo() async throws {
        let log = Log(), seen = Seen(), runtime = FeatureRuntime()
        try runtime.set { FeatureNode("collector") { ToolCollector(seen: seen) } }
        await runtime.settled()
        try runtime.set {
            FeatureNode("collector") { ToolCollector(seen: seen) }
            FeatureNode("tool") { ToolFeature(entries: ["t"], log: log) }
        }
        await runtime.settled()
        try runtime.set { FeatureNode("collector") { ToolCollector(seen: seen) } }
        await runtime.settled()
        XCTAssertEqual(seen.changes, [[], ["t"], []])
        // The collector never reloaded.
        XCTAssertEqual(runtime.status("collector")?.generation, 1)
    }

    func testARealmSeesItsOwnEntriesThenInheritedOnesAndANearerIDWins() async throws {
        let log = Log(), outer = Seen(), inner = Seen(), runtime = FeatureRuntime()
        try runtime.set {
            FeatureNode("root-tools") { ToolFeature(entries: ["open", "share"], log: log) }
            FeatureNode("collector") { ToolCollector(seen: outer) }
            FeatureNode.realm("host", isolating: [Tools.self]) {
                FeatureNode("host-tools") { ToolFeature(entries: ["delete", "open"], replacesOuter: true, log: log) }
                FeatureNode("collector") { ToolCollector(seen: inner) }
            }
        }
        await runtime.settled()
        XCTAssertEqual(outer.tools?.all.map(\.id), ["open", "share"])
        XCTAssertEqual(inner.tools?.all.map(\.id), ["delete", "open", "share"])
        XCTAssertEqual(inner.tools?.all.first { $0.id == "open" }?.contributor, "host/host-tools")
        XCTAssertEqual(runtime.contributions(Tools.self, realm: "host").all.count, 3)
    }

    func testAKeyThatDoesNotInheritSeesItsRealmAlone() async throws {
        let outer = Seen(), inner = Seen(), runtime = FeatureRuntime()
        try runtime.set {
            FeatureNode("formats") { FormatFeature(names: ["markdown", "table"]) }
            FeatureNode("previews") { FormatCollector(seen: outer) }
            FeatureNode.realm("host", isolating: [Formats.self]) {
                FeatureNode("formats") { FormatFeature(names: ["markdown"]) }
                FeatureNode("previews") { FormatCollector(seen: inner) }
            }
        }
        await runtime.settled()
        XCTAssertEqual(outer.changes.last, ["markdown", "table"])
        XCTAssertEqual(inner.changes.last, ["markdown"])
        let edges = runtime.graph.edges.filter { $0.kind == .contribution }
        XCTAssertEqual(Set(edges.map(\.id)), ["formats>previews:Formats", "host/formats>host/previews:Formats"])
    }

    func testAContributionIsAnEdgeFromContributorToCollectorAndItsDependentsNameTheCollector() async throws {
        let log = Log(), seen = Seen(), runtime = FeatureRuntime()
        let wire = Wire()
        try runtime.set {
            FeatureNode("provider") { Provider(log: log, wire: wire) }
            FeatureNode("tool") { ToolFeature(entries: ["t"], log: log) }
            FeatureNode("collector") { ToolCollector(seen: seen) }
        }
        await runtime.settled()
        let edge = try XCTUnwrap(runtime.graph.edges.first { $0.kind == .contribution })
        XCTAssertEqual(edge.provider, "tool")
        XCTAssertEqual(edge.consumer, "collector")
        XCTAssertEqual(edge.service, "Tools")
        XCTAssertTrue(edge.isSatisfied)
        let node = try XCTUnwrap(runtime.graph.nodes.first { $0.id == "tool" })
        XCTAssertEqual(node.contributes, ["Tools"])
        XCTAssertEqual(runtime.graph.nodes.first { $0.id == "collector" }?.collects, ["Tools"])
        XCTAssertEqual(runtime.consumers(of: "tool"), ["collector"])
        XCTAssertEqual(runtime.dependents(of: "tool"), [], "a collector is not unloaded or reloaded with a contributor")
        XCTAssertEqual(runtime.consumers(of: "collector"), [])
    }

    func testADuplicateEntryIsRefused() async throws {
        let log = Log(), runtime = FeatureRuntime()
        try runtime.set {
            FeatureNode("a") { ToolFeature(entries: ["same"], log: log) }
            FeatureNode("b") { ToolFeature(entries: ["same"], log: log) }
        }
        await runtime.settled()
        let failed = ["a", "b"].filter { if case .failed = runtime.status($0)?.phase { return true }; return false }
        XCTAssertEqual(failed.count, 1)
        XCTAssertEqual(runtime.contributions(Tools.self).all.map(\.id), ["same"])
    }

    func testRemovingOneEntryLeavesTheOthers() async throws {
        let runtime = FeatureRuntime(), holder = Holder()
        try runtime.set { FeatureNode("held") { HeldTools(holder: holder) } }
        await runtime.settled()
        XCTAssertEqual(runtime.contributions(Tools.self).all.map(\.id), ["x", "y"])
        holder.tools?.remove("x")
        XCTAssertEqual(runtime.contributions(Tools.self).all.map(\.id), ["y"])
    }
}

@MainActor final class Holder { var tools: Contributor<Tool>? }

struct HeldTools: Feature {
    @Constant var holder: Holder
    @Contribute(Tools.self) var tools
    @MainActor func run(_ context: FeatureContext) async throws {
        for id in ["x", "y"] { try tools.add(Tool(title: id, perform: { id }, make: { Counter() }), id: id) }
        holder.tools = tools
    }
}
