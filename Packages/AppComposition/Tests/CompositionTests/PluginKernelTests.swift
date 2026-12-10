import Combine
import Composition
import Foundation
import XCTest

private let alpha = PluginDescriptor(id: "alpha", title: "Alpha", summary: "A.", symbol: "a.circle", isOnByDefault: true,
                                     group: PluginHeading(title: "One", position: 100), position: 10)
private let beta = PluginDescriptor(id: "beta", title: "Beta", summary: "B.", symbol: "b.circle", isOnByDefault: true,
                                    group: PluginHeading(title: "One", position: 100), position: 10, requires: ["alpha"])

enum Saver: ServiceKey { typealias Value = Int }

/// Offers Saver while it runs.
struct SaverFeature: Feature {
    var value = 1
    var fails = false
    var loadGate: String?
    @Constant var log: Log
    @Offer(Saver.self) var saver
    @MainActor func run(_ context: FeatureContext) async throws {
        if let loadGate { await log.wait(loadGate) }
        if fails { throw CompositionError("no saver") }
        saver.set(value)
    }
}

/// Loads with or without Saver and records what it saw.
struct SaverUser: Feature {
    @Constant var log: Log
    @OptionalNeed(Saver.self) var saver
    @MainActor func run(_ context: FeatureContext) async throws {
        log.events.append("user saw \(saver.map(String.init) ?? "nothing")")
    }
}

@MainActor
final class PluginKernelTests: XCTestCase {
    // MARK: Plugins in the tree

    func testTheRuntimeStampsAPluginsNodesAndTheNodesBelowThem() async throws {
        let log = Log(), runtime = FeatureRuntime()
        try runtime.set {
            FeatureNode("core") { Probe(name: "core", log: log) }
            FeatureNode.plugin(alpha, enabled: true) {
                FeatureNode("alpha") { Probe(name: "alpha", log: log) } children: {
                    FeatureNode("child") { Probe(name: "child", log: log) }
                }
            } fallback: {
                FeatureNode("plain") { Probe(name: "plain", log: log) }
            }
        }
        await runtime.settled()
        let stamps = Dictionary(uniqueKeysWithValues: runtime.graph.nodes.map { ($0.id, $0.plugin ?? "-") })
        XCTAssertEqual(stamps, ["core": "-", "alpha": "alpha", "alpha/child": "alpha"])
        XCTAssertNil(runtime.status("plain"))
        XCTAssertEqual(runtime.graph.placements, [PluginPlacement(plugin: alpha, realm: nil, isEnabled: true, isActive: true)])
    }

    func testAPluginThatIsOffMountsItsFallbackAndKeepsItsPlace() async throws {
        let log = Log(), runtime = FeatureRuntime()
        try runtime.set {
            FeatureNode.realm("host") {
                FeatureNode.plugin(alpha, enabled: false) {
                    FeatureNode("alpha") { Probe(name: "alpha", log: log) }
                } fallback: {
                    FeatureNode("plain") { Probe(name: "plain", log: log) }
                }
            }
        }
        await runtime.settled()
        let plain = try XCTUnwrap(runtime.graph.nodes.first { $0.id == "host/plain" })
        XCTAssertNil(plain.plugin)
        XCTAssertEqual(plain.fallbackOf, "alpha")
        XCTAssertNil(runtime.status("host/alpha"))
        XCTAssertEqual(runtime.graph.placements, [PluginPlacement(plugin: alpha, realm: "host", isEnabled: false, isActive: false)])
    }

    func testAPluginThatRequiresAnotherMountsOnlyWhereThatOneIsOn() async throws {
        let log = Log(), runtime = FeatureRuntime()
        func tree(alphaOn: Bool) -> [FeatureNode] {
            [
                FeatureNode.plugin(alpha, enabled: alphaOn) { FeatureNode("alpha") { Probe(name: "alpha", log: log) } },
                FeatureNode.realm("host") {
                    FeatureNode.plugin(beta, enabled: true) { FeatureNode("beta") { Probe(name: "beta", log: log) } }
                }
            ]
        }
        try runtime.set(tree(alphaOn: true))
        await runtime.settled()
        XCTAssertEqual(runtime.status("host/beta")?.isActive, true)
        try runtime.set(tree(alphaOn: false))
        await runtime.settled()
        XCTAssertNil(runtime.status("host/beta"))
        XCTAssertEqual(runtime.graph.placements.last, PluginPlacement(plugin: beta, realm: "host", isEnabled: true, isActive: false))
        XCTAssertEqual(tree(alphaOn: false).pluginPlacements, runtime.graph.placements)
    }

    func testPlacementsAreReadFromATreeWithoutRunningIt() {
        let log = Log()
        let tree: [FeatureNode] = [
            FeatureNode("top") { Probe(name: "top", log: log) } children: {
                FeatureNode.realm("inner") {
                    FeatureNode.plugin(alpha, enabled: true) { FeatureNode("alpha") { Probe(name: "alpha", log: log) } }
                }
            }
        ]
        XCTAssertEqual(tree.pluginPlacements, [PluginPlacement(plugin: alpha, realm: "top/inner", isEnabled: true, isActive: true)])
        XCTAssertEqual(log.events, [])
    }

    // MARK: Optional needs

    func testAnOptionalNeedLoadsWithoutAProviderAndReloadsAsOneComesAndGoes() async throws {
        let log = Log(), runtime = FeatureRuntime()
        runtime.sleep = ManualWait().sleep
        try runtime.set { FeatureNode("user") { SaverUser(log: log) } }
        await runtime.settled()
        XCTAssertEqual(log.events, ["user saw nothing"])
        let edge = try XCTUnwrap(runtime.graph.edges.first)
        XCTAssertEqual(edge.kind, .optional)
        XCTAssertNil(edge.provider)
        XCTAssertTrue(edge.isSatisfied)

        try runtime.set {
            FeatureNode("saver") { SaverFeature(value: 7, log: log) }
            FeatureNode("user") { SaverUser(log: log) }
        }
        await runtime.settled()
        XCTAssertEqual(log.events, ["user saw nothing", "user saw 7"])
        XCTAssertEqual(runtime.graph.edges.first?.provider, "saver")
        XCTAssertEqual(runtime.dependents(of: "saver"), ["user"])

        try runtime.set { FeatureNode("user") { SaverUser(log: log) } }
        await runtime.settled()
        XCTAssertEqual(log.events, ["user saw nothing", "user saw 7", "user saw nothing"])
    }

    func testAnOptionalNeedWaitsForAProviderTheTreeNamesUnlessItFailed() async throws {
        let log = Log(), runtime = FeatureRuntime()
        // Its bound never passes here, so the outcome does not depend on how busy the machine is.
        runtime.sleep = ManualWait().sleep
        try runtime.set {
            FeatureNode("saver") { SaverFeature(value: 3, loadGate: "saver", log: log) }
            FeatureNode("user") { SaverUser(log: log) }
        }
        try await until("the user to wait") {
            if case .pending(let reason) = runtime.status("user")?.phase { return reason.contains("Saver") }
            return false
        }
        XCTAssertTrue(log.events.isEmpty)
        log.open("saver")
        await runtime.settled()
        XCTAssertEqual(log.events, ["user saw 3"])

        let failing = FeatureRuntime()
        try failing.set {
            FeatureNode("saver") { SaverFeature(fails: true, log: log) }
            FeatureNode("user") { SaverUser(log: log) }
        }
        await failing.settled()
        XCTAssertEqual(failing.status("user")?.isActive, true)
        XCTAssertEqual(log.events.last, "user saw nothing")
    }

    // MARK: Mounted subtrees

    func testAMountedSubtreeHangsUnderItsNodeAndEachSideSetsItsOwnTree() async throws {
        let log = Log(), runtime = FeatureRuntime()
        let mount = runtime.mount(at: "reader")
        try mount.set { FeatureNode("documents") { Probe(name: "documents", log: log) } }
        await runtime.settled()
        XCTAssertNil(runtime.status("reader/documents"), "Nothing hangs while the owner has no `reader` node")

        try runtime.set {
            FeatureNode("tunnels") { Probe(name: "tunnels", log: log) }
            FeatureNode("reader") { Probe(name: "reader", log: log) }
        }
        await runtime.settled()
        XCTAssertEqual(runtime.status("reader/documents")?.isActive, true)
        XCTAssertEqual(mount.id("documents"), "reader/documents")

        try mount.set {
            FeatureNode("documents") { Probe(name: "documents", log: log) }
            FeatureNode("comments") { Probe(name: "comments", log: log) }
        }
        await runtime.settled()
        XCTAssertEqual(runtime.status("tunnels")?.generation, 1)
        XCTAssertEqual(mount.statuses.map(\.id), ["reader/documents", "reader/comments"])

        let unfinished = await mount.unmount(within: .seconds(5))
        XCTAssertEqual(unfinished, [])
        XCTAssertNil(runtime.status("reader/documents"))
        XCTAssertEqual(runtime.status("reader")?.isActive, true)
    }

    func testAReplacedMountIsRefusedAndAnInvalidSubtreeChangesNothing() async throws {
        let log = Log(), runtime = FeatureRuntime()
        let first = runtime.mount(at: nil)
        try first.set { FeatureNode("a") { Probe(name: "a", log: log) } }
        XCTAssertThrowsError(try first.set {
            FeatureNode("a") { Probe(name: "a", log: log) }
            FeatureNode("a") { Probe(name: "a", log: log) }
        })
        let second = runtime.mount(at: nil)
        XCTAssertThrowsError(try first.set([]))
        try second.set([])
        await runtime.settled()
        XCTAssertTrue(runtime.statuses.isEmpty)
    }

    func testFailuresAreReportedOnceInsideAndOutsideAMount() async throws {
        let log = Log(), runtime = FeatureRuntime()
        let mount = runtime.mount(at: "reader")
        var inside: [String] = [], outside: [String] = []
        let a = mount.reportFailures { id, reason in inside.append("\(id): \(reason)") }
        let b = runtime.reportFailures { id, reason in outside.append("\(id): \(reason)") }
        try runtime.set {
            FeatureNode("broken") { SaverFeature(fails: true, log: log) }
            FeatureNode("reader") { Probe(name: "reader", log: log) }
        }
        try mount.set { FeatureNode("bad") { ToolFeature(entries: [], fails: true, log: log) } }
        await runtime.settled()
        try runtime.set {
            FeatureNode("broken") { SaverFeature(fails: true, log: log) }
            FeatureNode("reader") { Probe(name: "reader", log: log) }
        }
        await runtime.settled()
        XCTAssertEqual(inside, ["reader/bad: tool failed"])
        XCTAssertEqual(outside, ["broken: no saver"])
        _ = (a, b)
    }

    // MARK: Plugin settings

    private enum Prompts: PluginSettingsKey {
        static let owner = "prompt-search"
        static let defaultValue: [String: String] = [:]
    }
    private enum Limit: PluginSettingsKey {
        static let owner = "preview.video"
        static let defaultValue: Int64 = .max
    }
    private struct Document: Codable, Equatable, PluginSettingsDocument { var pluginSettings = PluginSettings() }

    func testPluginSettingsStoreOnlyWhatDiffersAndForgetAHostAtOnce() throws {
        var settings = PluginSettings()
        settings[Limit.self] = .max
        XCTAssertTrue(settings.isEmpty)
        settings[Limit.self] = 9_223_372_036_854_775_806
        settings[Prompts.self, scope: "host-a"] = ["a.png": "a cat"]
        settings[Prompts.self, scope: "host-b"] = ["b.png": "a dog"]
        let data = try JSONEncoder().encode(settings)
        let read = try JSONDecoder().decode(PluginSettings.self, from: data)
        XCTAssertEqual(read, settings)
        XCTAssertEqual(read[Limit.self], 9_223_372_036_854_775_806)
        XCTAssertEqual(read[Prompts.self, scope: "host-a"], ["a.png": "a cat"])
        XCTAssertEqual(read.scopes(Prompts.self).count, 2)
        var forgotten = read
        forgotten.forget(scope: "host-a")
        XCTAssertEqual(forgotten[Prompts.self, scope: "host-a"], [:])
        XCTAssertEqual(forgotten[Prompts.self, scope: "host-b"], ["b.png": "a dog"])
    }

    func testAnOwnerNamedAtRunTimeKeepsItsOwnValue() throws {
        var settings = PluginSettings()
        settings.set(Int64(10), owner: "preview.image", default: Int64(20))
        settings.set(Int64(20), owner: "preview.text", default: Int64(20))
        XCTAssertEqual(settings.owners, ["preview.image"], "a default is not stored")
        XCTAssertEqual(settings.value(owner: "preview.image", default: Int64(20)), 10)
        XCTAssertEqual(settings.value(owner: "preview.text", default: Int64(20)), 20)
        settings.set(true, owner: "network", scope: "host", default: false)
        XCTAssertEqual(settings.value(owner: "network", scope: "host", default: false), true)
        settings.forget(owner: "network")
        XCTAssertEqual(settings.value(owner: "network", scope: "host", default: false), false)
    }

    func testAPreferenceStoreUpdatesOnePluginsSettings() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = PreferenceStore(url: url, initial: Document())
        try store.load()
        try store.update(Prompts.self, scope: "host") { $0["x.png"] = "words" }
        XCTAssertEqual(store.settings(Prompts.self, scope: "host"), ["x.png": "words"])
        let again = PreferenceStore(url: url, initial: Document())
        try again.load()
        XCTAssertEqual(again.settings(Prompts.self, scope: "host"), ["x.png": "words"])
    }

    func testAChoiceSavedUnderAFormerIDIsReadAsThePlugins() throws {
        let labels = PluginDescriptor(id: "service-labels", title: "W", summary: "W.", symbol: "tag", isOnByDefault: false,
                                      group: PluginHeading(title: "Network", position: 100), position: 10, formerIDs: ["services"])
        let saved = try JSONDecoder().decode(PluginChoices.self, from: Data(#"{"services": true}"#.utf8))
        let read = saved.renamingFormerIDs(of: [labels])
        XCTAssertTrue(read.isEnabled(labels))
        XCTAssertEqual(read.overrides, ["service-labels": true])
    }
}
