import Composition
import CompositionFixtures
import CompositionUI
import Foundation
import Testing

@testable import MobileCore

/// What a new plugin costs, kept where a reviewer can read it. The sample is written as a new plugin would be: one
/// value, its nodes placed at sites, and one entry added to `MobileComposition.plugins`. Nothing else is touched, and
/// the app runs it beside every plugin it already has, which do as they did.
private let newPlugin = Plugin(
  describedBy: PluginDescriptor(
    id: "test.new-mobile-plugin", title: "New Mobile Plugin", summary: "Runs one node at the app's root and in a host's realm.",
    symbol: "leaf", isOnByDefault: true, group: .previews, position: 99),
  nodes: [
    .at(MobileSites.AppFormats.self) { _ in FeatureNode("new-mobile-plugin") { NewPluginIdle() } },
    .at(MobileSites.Host.self) { _ in FeatureNode("new-mobile-plugin") { NewPluginIdle() } },
  ])

private struct NewPluginIdle: Feature { func run(_ context: FeatureContext) async throws {} }

@Test(.timeLimit(.minutes(1))) @MainActor
func theListWithANewPluginAddedBuildsAndRunsItAndChangesNothingElse() async throws {
  let list = MobileComposition.plugins + [newPlugin]
  /// Each node with its phase once a host shows, the host's realm written as `host`, and the Plugins screen's order.
  func shown(_ plugins: [Plugin]) async throws -> (nodes: [String: FeaturePhase], core: MobileComposition, profile: Profile) {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let demo = try DemoHost()
    let core = try MobileComposition(
      directory: dir, cache: dir.appending(path: "cache"), plugins: plugins, keys: DemoKeys()
    ) { _, _, _ in demo }
    let profile = try await demo.install(in: core)
    await core.runtime.settled()
    core.demand.show(profile.id, in: UUID())
    while core.runtime.service(Readers.self, realm: profile.realm) == nil { try await Task.sleep(for: .milliseconds(10)) }
    await core.runtime.settled()
    let nodes = core.runtime.graph.nodes.filter { !$0.isContainer }
    return (Dictionary(uniqueKeysWithValues: nodes.map {
      ($0.id.replacingOccurrences(of: profile.realm, with: "host"), $0.phase)
    }), core, profile)
  }
  // The launch check of every `needs` passes; a plugin that declares nothing needs no test file of its own.
  let added = try await shown(list)
  #expect(list.refusals(at: added.core.everySite()) == [:])
  let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Plugins")
  #expect(FailedNodeCheck.ownTestFileProblems(in: tests, plugins: list) == [])
  #expect(added.core.treeError == nil)

  // Its nodes run where it placed them.
  let ids = Set(added.core.runtime.graph.nodes.filter { $0.plugin == newPlugin.id }.map {
    $0.id.replacingOccurrences(of: added.profile.realm, with: "host")
  })
  #expect(ids.count == 2 && ids.allSatisfy { $0.hasSuffix("new-mobile-plugin") } && ids.contains { $0.hasPrefix("host/") }, "\(ids)")
  #expect(ids.allSatisfy { added.nodes[$0] == .active })

  // Every other node is the same, in the same state, and the Plugins screen lists the rows as before, in order.
  let alone = try await shown(MobileComposition.plugins)
  #expect(alone.nodes.count > 10)
  #expect(added.nodes.filter { !ids.contains($0.key) } == alone.nodes)
  #expect(added.core.composer.plugins.filter { $0.id != newPlugin.id }.map(\.id) == alone.core.composer.plugins.map(\.id))
  #expect(added.core.composer.plugins.contains { $0.id == newPlugin.id })
  let row = added.core.composer.row(try #require(newPlugin.descriptor), hostRealms: [added.profile.realm], realmTitle: { _ in "the host" })
  #expect(row.status?.kind != .failed)
  await added.core.runtime.shutdown()
  await alone.core.runtime.shutdown()
}
