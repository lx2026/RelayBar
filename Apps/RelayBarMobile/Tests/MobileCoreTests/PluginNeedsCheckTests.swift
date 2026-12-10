import Composition
import CompositionFixtures
import CompositionUI
import Foundation
import Testing

@testable import MobileCore

/// Every `needs` of every plugin the mobile app mounts is checked once at launch, against the nodes each plugin brings
/// at every site, a host's realm included; a faulty plugin is refused by itself.

/// A plugin whose node is placed only in a host's realm, with what its declaration needs.
private let hostOnly = PluginDescriptor(
  id: "test.host-only", title: "Host Only", summary: "Brings a node only in a host's realm.", symbol: "leaf",
  isOnByDefault: true, group: .previews, position: 999)

private func hostOnlyPlugin(needs: String) -> Plugin {
  Plugin(
    describedBy: hostOnly, declares: [.declare(PluginEffect.self, "Works for a host", needs: needs)],
    nodes: [.at(MobileSites.HostFormats.self) { _ in FeatureNode("host-only") { Idle() } }])
}

private struct Idle: Feature { func run(_ context: FeatureContext) async throws {} }

@Test @MainActor func everyMobilePluginIsCheckedAtEverySiteAndNoneIsRefused() throws {
  let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: dir) }
  let core = try MobileComposition(directory: dir, cache: dir.appending(path: "cache"), plugins: MobileComposition.plugins)
  let sites = core.everySite()
  #expect(sitesNotGiven(MobileComposition.plugins, at: sites) == [])
  #expect(MobileComposition.plugins.refusals(at: sites) == [:])
  #expect((MobileComposition.plugins + [hostOnlyPlugin(needs: "host-only")]).refusals(at: sites) == [:])
}

@Test(.timeLimit(.minutes(1))) @MainActor
func aWrongNeedOfANodeOnlyAHostsRealmHasIsFoundAtLaunchAndShowingTheHostChangesNothingElse() async throws {
  /// Each plugin's nodes with their phases once the host shows, the host's realm written as `host`.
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
    let nodes = core.runtime.graph.nodes.filter { !$0.isContainer && $0.plugin != hostOnly.id }
    return (Dictionary(uniqueKeysWithValues: nodes.map {
      ($0.id.replacingOccurrences(of: profile.realm, with: "host"), $0.phase)
    }), core, profile)
  }
  let reason = "“Works for a host” needs the plugin's node “host-0nly”, which it brings at none of its sites."
  let faulty = try await shown(MobileComposition.plugins + [hostOnlyPlugin(needs: "host-0nly")])
  let refused = faulty.core.runtime.graph.nodes.filter { $0.plugin == hostOnly.id }
  // The plugin is placed only in a host's realm, so that is where it fails: refused from the launch check, not from
  // planning the realm, which would have found the wrong name only now.
  #expect(refused.map(\.id) == [faulty.profile.realm + "/refused.test.host-only"])
  #expect(faulty.core.runtime.diagnostics.contains { $0.hasPrefix("Plugin test.host-only is refused") })
  #expect(refused.allSatisfy { $0.phase == .failed(reason) })
  #expect(faulty.core.treeError == nil, "showing the host fails nothing")
  let row = faulty.core.composer.row(hostOnly, hostRealms: [faulty.profile.realm], realmTitle: { _ in "the host" })
  #expect(row.status?.kind == .failed)
  #expect(row.status?.text.hasSuffix(" · " + reason) == true, "the Plugins screen says why: \(row.status?.text ?? "")")
  // Every other node is as it is without the faulty plugin.
  let alone = try await shown(MobileComposition.plugins)
  #expect(faulty.nodes == alone.nodes)
  await faulty.core.runtime.shutdown()
  await alone.core.runtime.shutdown()
}
