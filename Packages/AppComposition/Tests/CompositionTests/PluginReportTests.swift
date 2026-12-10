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

@MainActor
final class PluginReportTests: XCTestCase {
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
