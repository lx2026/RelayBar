import Composition
import Foundation
import ReaderCore
import Testing

@testable import MobileCore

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
