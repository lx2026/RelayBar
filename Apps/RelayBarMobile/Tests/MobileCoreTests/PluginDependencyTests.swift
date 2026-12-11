import Composition
import Foundation
import Testing

@testable import MobileCore

/// No mobile plugin needs what only another plugin gives: each loads on its own, so none declares `requires`. A
/// plugin that uses another's work when it is there reads that plugin's declaration and loads either way: File Search
/// indexes pinned folders where Pinned Places is placed, and waits for a search where Data Saver is.
@Test(.timeLimit(.minutes(1))) @MainActor func noMobilePluginNeedsWhatOnlyAnotherPluginGives() async throws {
  let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: dir) }
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: dir, cache: dir.appending(path: "cache"), plugins: MobileComposition.plugins, keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  try core.profiles.update { prefs in
    for plugin in MobileComposition.plugins.descriptors { prefs.set(plugin, for: profile.id, enabled: true) }
  }
  core.demand.show(profile.id, in: UUID())
  while core.runtime.service(Readers.self, realm: profile.realm) == nil { try await Task.sleep(for: .milliseconds(10)) }
  await core.runtime.settled()
  let running = Set(core.runtime.graph.nodes.filter { $0.phase == .active }.compactMap(\.plugin))
  #expect(running.count >= 12, "most plugins run: \(running.sorted())")
  // Each plugin switched off in turn: every other plugin's nodes still run.
  var needs: [String] = []
  for off in MobileComposition.plugins.descriptors {
    try core.profiles.update { $0.set(off, for: profile.id, enabled: false) }
    await core.runtime.settled()
    for node in core.runtime.graph.nodes where !node.isContainer {
      guard let plugin = node.plugin, plugin != off.id, node.phase != .active else { continue }
      needs.append("\(plugin) (\(node.id)) needs \(off.id): \(node.phase)")
    }
    try core.profiles.update { $0.set(off, for: profile.id, enabled: true) }
    await core.runtime.settled()
  }
  #expect(needs.isEmpty, "\(needs)")
  #expect(MobileComposition.plugins.descriptors.allSatisfy { $0.requires.isEmpty })
  await core.runtime.shutdown()
}
