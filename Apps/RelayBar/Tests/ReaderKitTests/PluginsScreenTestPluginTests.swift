import Combine
import Composition
@testable import CompositionUI
import Foundation
import ReaderCore
import XCTest
@testable import ReaderKit

/// The test-only plugin, mounted through the reader's plugins input as RelayBar mounts its list, is on the Plugins
/// screen with what it offers: listed under its group before the reader runs, its nodes stamped with it at this Mac's
/// root and in the remote realm once it runs, and its typing field among its offers. No screen code names it.
@MainActor
final class PluginsScreenTestPluginTests: XCTestCase {
  func testATestOnlyPluginIsOnTheScreenWithItsOffersWithNoChangeToAnyScreen() async throws {
    let preferences = FileManager.default.temporaryDirectory.appendingPathComponent("screen-\(UUID()).json")
    defer { try? FileManager.default.removeItem(at: preferences) }
    let plugins = BuiltInKinds.plugins + [SampleKindPlugin.screenPlugin]
    let runtime = FeatureRuntime()
    let reader = ReaderComposition(runtime: runtime, at: nil, plugins: plugins, preferencesURL: preferences,
                                   pluginChoices: Just(PluginChoices()).eraseToAnyPublisher(),
                                   remoteSession: FixedRemoteSession(PartialRemoteSession()))
    let composer = PluginComposer(
      runtime: runtime, placements: ReaderComposition.declaredPlacements(PluginChoices(), readerPlugins: plugins, at: nil),
      isEnabled: { $0.isOnByDefault }, setEnabled: { _, _ in })
    let plugin = SampleKindPlugin.switchable

    // Before the reader runs: listed from the reader's declared places, in its own group.
    XCTAssertTrue(composer.plugins.contains(plugin))
    XCTAssertEqual(composer.groups.first { $0.title == "Tests" }?.plugins, [plugin])
    XCTAssertTrue(composer.isOnMap(plugin))

    try await reader.start()
    await runtime.settled()
    let stamped = runtime.graph.nodes.filter { $0.plugin == plugin.id }.map(\.id)
    XCTAssertEqual(stamped, ["test-sample.field", "remote/test-sample.field"])
    XCTAssertEqual(composer.members(of: plugin).map(\.id), stamped)
    XCTAssertEqual(runtime.status("test-sample.field")?.phase, .active)
    let offers = composer.offers(of: composer.members(of: plugin))
    XCTAssertEqual(Set(offers.map(\.service)), ["TypingFields"], "its offers: the key it gives entries to")
    XCTAssertEqual(runtime.contributions(ReaderKeys.TypingFields.self).entries.map(\.id).filter { $0 == SampleKindPlugin.field },
                   [SampleKindPlugin.field])
    XCTAssertEqual(composer.row(plugin, hostRealms: nil, realmTitle: { $0 }).status?.text, "Running")
    composer.reveal(plugin)
    XCTAssertEqual(composer.selection, "test-sample.field", "Show on Map selects its feature")
    // The same placements, declared and running, so the screen lists it the same before and after the reader runs.
    XCTAssertEqual(runtime.placements.filter { $0.plugin == plugin }.map(\.realm), [nil, "remote"])
    XCTAssertEqual(composer.placements(of: plugin).map(\.realm), [nil, "remote", nil, "remote"])

    try SampleKindPlugin.assertNoProductionFileNamesIt(
      sources: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources"))
    try SampleKindPlugin.assertNoProductionFileNamesIt(
      sources: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Packages/AppComposition/Sources/CompositionUI"))
    await reader.stop()
  }
}
