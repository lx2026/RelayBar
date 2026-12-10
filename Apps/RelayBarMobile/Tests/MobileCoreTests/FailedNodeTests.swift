import Composition
import CompositionFixtures
import CompositionUI
import Foundation
import Testing

@testable import MobileCore

/// Every plugin of the mobile list, each node it runs for a host or the app failed in turn: the Plugins screens say
/// what the plugin's declarations state (`FailedNodeCheck`). No list of plugins is kept here; a new plugin is checked
/// by being in the app's list. What the app does beyond the report is in the plugin's own test file, found by its id.
/// Every declaration with `needs` of every plugin in the list, built-in plugins included by id: its node failed, the
/// report says what the declarations state. Each node a plugin runs is failed too.
@Test(.timeLimit(.minutes(5))) @MainActor func eachNodeOfEveryPluginFailedIsReportedAsItsDeclarationsSay() async throws {
  let plugins = MobileComposition.plugins
  let (whole, _, wholeDirectory) = try await runningHost(plugins, enabling: plugins.descriptors, readerLoads: false)
  let ran = Dictionary(uniqueKeysWithValues: plugins.map { plugin in
    (plugin.id, plugin.descriptor.map { FailedNodeCheck.nodes(in: whole.composer.report(of: $0)) } ?? [])
  })
  await whole.runtime.shutdown()
  try? FileManager.default.removeItem(at: wholeDirectory)
  var checked = 0
  var needsChecked = 0
  for plugin in plugins {
    let needs = plugin.declarations.compactMap(\.needs)
    guard let descriptor = plugin.descriptor else {
      // A built-in plugin is placed without its declarations, so none of them may need a node.
      #expect(needs.isEmpty, "\(plugin.id) is built in")
      continue
    }
    for node in FailedNodeCheck.nodesToFail(ran: ran[plugin.id] ?? [], of: plugin) {
      let (core, _, directory) = try await runningHost(
        plugins.failing(descriptor, node: node, reason: failedNodeReason), enabling: plugins.descriptors, readerLoads: false)
      let report = core.composer.report(of: descriptor)
      #expect(FailedNodeCheck.differences(report, of: plugin, failedNode: node) == [], "\(descriptor.id) \(node)")
      await core.runtime.shutdown()
      try? FileManager.default.removeItem(at: directory)
      checked += 1
      needsChecked += plugin.declarations.filter { $0.needs == node }.count
    }
  }
  #expect(needsChecked == plugins.flatMap(\.declarations).filter { $0.needs != nil }.count, "every declaration with needs")
  #expect(checked > plugins.descriptors.count / 2, "most plugins run a node")
}

/// A plugin that states what the app does for a person without its node has its own test file, `Plugins/<id>.swift`,
/// which names that declaration and asserts something. A file for a plugin that is not in the list, or that asserts
/// nothing, fails too.
@Test func everyPluginThatStatesWhatHoldsWithoutItsNodeHasItsOwnTestFile() {
  let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Plugins")
  #expect(FailedNodeCheck.ownTestFileProblems(in: folder, plugins: MobileComposition.plugins) == [])
}
