import Composition
import Foundation
import ReaderCore
import Testing

@testable import MobileCore

/// A host plugin defined only here, to give a host's realm an action with the app's own id.
private let hostOnlyPlugin = PluginDescriptor(
  id: "test-host-open", title: "Test Host Open", summary: "Gives a host its own Open.", symbol: "doc",
  isOnByDefault: true, group: PluginHeading(title: "Pages", position: 100), position: 10)

/// Gives an action with the app's own Open id, without declaring that it replaces the app's.
private struct HostOpenFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws {
    try actions.add(
      FileActionContribution(id: BuiltInActions.open.id, placements: [.primary], title: { _ in "Open Here" }, act: { _ in }))
  }
}

/// A host plugin's action with the id of the app's own Open fails with its reason, in either order of loading; the
/// host keeps the app's Open.
@Test(.timeLimit(.minutes(1))) @MainActor func aHostPluginsOpenFailsAndTheHostKeepsTheAppsOpen() async throws {
  for hostFirst in [false, true] {
    let runtime = FeatureRuntime()
    let host = FeatureNode.realm("host-test", isolating: [ReaderKeys.FileActions.self, Pages.self, Sections.self, Locations.self]) {
      FeatureNode.plugin(hostOnlyPlugin, enabled: true) {
        FeatureNode("host-open") { HostOpenFeature() }
      }
    }
    let app = [SharedPlugins.open].place(.site(ReaderActionSite.self), enabled: { _ in true })
    try runtime.set(hostFirst ? [host] + app : app + [host])
    await runtime.settled()
    guard case .failed(let reason) = runtime.status("host-test/host-open")?.phase else {
      Issue.record("the host's Open loaded beside the app's: \(String(describing: runtime.status("host-test/host-open")))")
      await runtime.shutdown()
      continue
    }
    #expect(reason.contains(BuiltInActions.open.id) && reason.contains("enclosing"), "\(reason)")
    #expect(runtime.status("actions.open")?.isActive == true)
    let seen = runtime.contributions(ReaderKeys.FileActions.self, realm: "host-test").entries
    #expect(seen.filter { $0.id == BuiltInActions.open.id }.count == 1)
    await runtime.shutdown()
  }
}

/// The app's tree, every plugin on for a host, refuses no entry: no feature in a host's realm gives an id an enclosing
/// place gives without declaring that it replaces it.
@Test(.timeLimit(.minutes(1))) @MainActor func theAppsTreeWithEveryPluginOnRefusesNoEntry() async throws {
  let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: dir) }
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: dir, cache: dir.appending(path: "cache"), plugins: MobileComposition.plugins, keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  try core.profiles.update { prefs in
    for plugin in MobileComposition.plugins.descriptors {
      prefs.plugins.set(plugin, enabled: true)
      prefs.set(plugin, for: profile.id, enabled: true)
    }
  }
  core.demand.show(profile.id, in: UUID())
  while core.runtime.service(Readers.self, realm: profile.realm) == nil {
    try await Task.sleep(for: .milliseconds(10))
  }
  await core.runtime.settled()
  let refused = core.runtime.statuses.compactMap { status -> String? in
    guard case .failed(let reason) = status.phase, reason.contains("enclosing") else { return nil }
    return "\(status.id): \(reason)"
  }
  #expect(refused.isEmpty, "\(refused)")
  let failed = core.runtime.statuses.filter { if case .failed = $0.phase { true } else { false } }
  #expect(failed.isEmpty, "\(failed)")
  await core.runtime.shutdown()
}
