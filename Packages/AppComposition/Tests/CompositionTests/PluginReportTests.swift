import Composition
import CompositionUI
import Foundation
import XCTest

private enum SavesData: DeclarationKey {
    typealias Value = Bool
    static func describe(_ value: Bool) -> String { "Saves data" }
}

private let saver = PluginDescriptor(id: "saver", title: "Saver", summary: "Saves data.", symbol: "leaf",
                                     isOnByDefault: true, group: PluginHeading(title: "Network", position: 100), position: 10)

/// A node that fails as it loads, with a reason.
private struct Failing: Feature {
    @MainActor func run(_ context: FeatureContext) async throws { throw CompositionError("The budget could not start.") }
}

/// Reads what its realm declares, as a place's behaviour does.
private struct Reader: Feature {
    @Declared(SavesData.self) var saving
    @MainActor func run(_ context: FeatureContext) async throws {}
}

/// A key with a plain name, as each app's keys declare one.
private enum PageToolsKey: ContributionKey {
    typealias Entry = String
    static let plainName = "tool on a page"
}

private struct Giving: Feature {
    let entry: String
    @Contribute(PageToolsKey.self) var tools
    @MainActor func run(_ context: FeatureContext) async throws { try tools.add(entry, id: entry) }
}

private let first = PluginDescriptor(id: "first-tools", title: "First Tools", summary: "", symbol: "leaf",
                                     isOnByDefault: true, group: PluginHeading(title: "Pages", position: 10), position: 10)
private let second = PluginDescriptor(id: "second-tools", title: "Second Tools", summary: "", symbol: "leaf",
                                      isOnByDefault: true, group: PluginHeading(title: "Pages", position: 10), position: 20)

@MainActor
final class PluginReportTests: XCTestCase {
    /// V1, V2: a refused entry is reported in one plain sentence naming the other plugin by its title and what both
    /// give in the key's plain words, never an id, a key name or a node path; the technical reason stays as the
    /// node's detail, without a double space; a refusal offers no Retry.
    func testARefusalIsWordedPlainlyWithItsTechnicalReasonAsDetail() async throws {
        let runtime = FeatureRuntime()
        try runtime.set {
            FeatureNode.plugin(first, enabled: true) { FeatureNode("a") { Giving(entry: "highlight") } }
            FeatureNode.plugin(second, enabled: true) { FeatureNode("b") { Giving(entry: "highlight") } }
        }
        await runtime.settled()
        let node = try XCTUnwrap(runtime.graph.nodes.first { $0.id == "b" })
        XCTAssertEqual(node.refusal, FeatureGraph.Refusal(by: "a", byPlugin: first.id, key: "PageToolsKey",
                                                          plainName: "tool on a page", entry: "highlight"))
        let composer = PluginComposer(runtime: runtime, isEnabled: { _ in true }, setEnabled: { _, _ in })
        let state = composer.state(of: node)
        XCTAssertEqual(state.state, .refused)
        XCTAssertEqual(state.word, "Refused")
        XCTAssertEqual(state.reason, "First Tools already gives the same tool on a page.")
        XCTAssertEqual(state.detail, "PageToolsKey entry highlight is already given by a.")
        XCTAssertFalse(state.canRetry)
        let row = composer.row(second, hostRealms: nil, realmTitle: { $0 })
        XCTAssertEqual(row.status?.kind, .refused)
        XCTAssertEqual(row.status?.text, "Refused · First Tools already gives the same tool on a page.")
        XCTAssertNil(row.status?.retry)
        XCTAssertEqual(PluginReport.refusal(try XCTUnwrap(node.refusal), by: nil, own: second.title),
                       "The app already gives the same tool on a page.")
        XCTAssertEqual(PluginReport.refusal(try XCTUnwrap(node.refusal), by: second.title, own: second.title),
                       "This plugin already gives the same tool on a page.")
        await runtime.shutdown()
    }

    /// V4: off app-wide and on for one host whose realm holds nothing of it: the row says "On for … only" and no Off.
    func testOffAppWideButOnForAHostShowsNoOff() async throws {
        let runtime = FeatureRuntime()
        try runtime.set { FeatureNode.plugin(saver, enabled: false) { FeatureNode("budget") { Reader() } } }
        await runtime.settled()
        var hosts: [String: PluginHostChoice] = ["studio": .on]
        let composer = PluginComposer(runtime: runtime, globalChoice: { _ in false }, setEnabled: { _, _ in },
                                      hostChoice: { _, realm in hosts[realm] ?? .inherit },
                                      setHostChoice: { _, realm, choice in hosts[realm] = choice })
        let row = composer.row(saver, hostRealms: ["studio"], realmTitle: { $0 })
        XCTAssertEqual(row.exceptions, "On for studio only")
        XCTAssertNil(row.status, "no Off beside the host's own choice")
        hosts = [:]
        XCTAssertEqual(composer.row(saver, hostRealms: ["studio"], realmTitle: { $0 }).status?.text, "Off")
        await runtime.shutdown()
    }

    /// A plugin whose node failed while its declaration still counts is reported as exactly that: the failure with its
    /// reason and Retry, and what is still in effect, per place. The place's catalog, which behaviour reads, gives the
    /// same answer; switched off, nothing is in effect and the catalog agrees.
    func testAFailedNodeIsReportedBesideWhatItsPluginStillHasInEffect() async throws {
        let runtime = FeatureRuntime()
        func tree(_ on: Bool) -> [FeatureNode] {
            [FeatureNode.realm("host", isolating: []) {
                FeatureNode.plugin(saver, enabled: on, declares: [.declare(SavesData.self, true)]) {
                    FeatureNode("budget") { Failing() }
                }
                FeatureNode("files") { Reader() }
            }]
        }
        try runtime.set(tree(true))
        await runtime.settled()
        let composer = PluginComposer(runtime: runtime, isEnabled: { _ in true }, setEnabled: { _, _ in })

        let report = composer.report(of: saver)
        XCTAssertEqual(report.places.map(\.realm), ["host"])
        let place = try XCTUnwrap(report.places.first)
        XCTAssertTrue(place.isMounted)
        XCTAssertEqual(place.inEffect, [.init(key: "SavesData", text: "Saves data")])
        XCTAssertEqual(place.nodes.map(\.id), ["host/budget"])
        XCTAssertEqual(place.failing.first?.state, .failed)
        XCTAssertEqual(place.failing.first?.reason, "The budget could not start.")
        XCTAssertTrue(place.failing.first?.canRetry == true)
        XCTAssertTrue(report.isFailingWhileInEffect)
        XCTAssertEqual(report.stillInEffect, "Still in effect: Saves data")
        // What behaviour reads says the same: the place saves data, and Saver is the plugin in effect for it.
        XCTAssertTrue(runtime.declarations(in: "host").declares(SavesData.self))
        XCTAssertEqual(runtime.declarations(in: "host").plugins(declaring: SavesData.self).map(\.id), [saver.id])
        XCTAssertEqual(report.inEffect.map(\.key), runtime.declarations(in: "host").inEffect(of: saver).map(\.name))

        try runtime.set(tree(false))
        await runtime.settled()
        let off = composer.report(of: saver)
        XCTAssertEqual(off.places.first?.isMounted, false)
        XCTAssertEqual(off.inEffect, [])
        XCTAssertFalse(off.isFailingWhileInEffect)
        XCTAssertNil(off.stillInEffect)
        XCTAssertFalse(runtime.declarations(in: "host").declares(SavesData.self))
        await runtime.shutdown()
    }

    /// A running plugin is not reported as failing, and its declarations are in effect.
    func testARunningPluginIsReportedInEffectWithoutAFailure() async throws {
        let runtime = FeatureRuntime()
        try runtime.set {
            FeatureNode.plugin(saver, enabled: true, declares: [.declare(SavesData.self, true)]) {
                FeatureNode("files") { Reader() }
            }
        }
        await runtime.settled()
        let composer = PluginComposer(runtime: runtime, isEnabled: { _ in true }, setEnabled: { _, _ in })
        let report = composer.report(of: saver)
        XCTAssertEqual(report.places.first?.realm, nil)
        XCTAssertEqual(report.places.first?.nodes.map(\.state), [.running])
        XCTAssertEqual(report.inEffect.map(\.text), ["Saves data"])
        XCTAssertFalse(report.isFailingWhileInEffect)
        await runtime.shutdown()
    }
}
