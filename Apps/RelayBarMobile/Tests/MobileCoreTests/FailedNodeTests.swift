import Composition
import CompositionFixtures
import CompositionUI
import Foundation
import Testing

@testable import MobileCore

/// Every plugin of the mobile list, each node it runs for a host or the app failed in turn: the Plugins screens say
/// what the plugin's declarations state (`FailedNodeCheck`). No list of plugins is kept here; a new plugin is checked
/// by being in the app's list. What the app does beyond the report is in the plugin's own test file, found by its id.
@Test(.timeLimit(.minutes(5))) @MainActor func eachNodeOfEveryPluginFailedIsReportedAsItsDeclarationsSay() async throws {
  let plugins = MobileComposition.plugins
  let (whole, _, wholeDirectory) = try await runningHost(plugins, enabling: plugins.descriptors, readerLoads: false)
  let checks = plugins.compactMap { plugin in
    plugin.descriptor.map { (plugin, $0, FailedNodeCheck.nodes(in: whole.composer.report(of: $0))) }
  }
  await whole.runtime.shutdown()
  try? FileManager.default.removeItem(at: wholeDirectory)
  #expect(checks.count == plugins.descriptors.count)
  var checked = 0
  for (plugin, descriptor, nodes) in checks {
    for node in nodes {
      let (core, _, directory) = try await runningHost(
        plugins.failing(descriptor, node: node, reason: failedNodeReason), enabling: plugins.descriptors, readerLoads: false)
      let report = core.composer.report(of: descriptor)
      #expect(FailedNodeCheck.differences(report, of: plugin, failedNode: node) == [], "\(descriptor.id) \(node)")
      await core.runtime.shutdown()
      try? FileManager.default.removeItem(at: directory)
      checked += 1
    }
  }
  #expect(checked > checks.count / 2, "most plugins run a node")
}

/// Each plugin that declares something has its own test file, `Plugins/<id>.swift`, with what the app does while its
/// node is down. A file for a plugin that is not in the list, or that declares nothing, fails too.
@Test func everyPluginThatDeclaresSomethingHasItsOwnTestFile() {
  let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Plugins")
  let declaring = Set(MobileComposition.plugins.filter { !$0.declarations.isEmpty }.compactMap(\.descriptor?.id))
  #expect(FailedNodeCheck.ownTestFiles(in: folder) == declaring)
}
