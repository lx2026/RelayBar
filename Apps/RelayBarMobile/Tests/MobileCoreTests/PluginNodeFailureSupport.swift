import CompositionFixtures
import Composition
import CompositionUI
import Foundation
import HouseStyle
import PreviewSupport
import ReaderCore
import Testing

@testable import MobileCore
@testable import MobileUI

/// What the mobile plugins' own test files (`Plugins/<id>.swift`) share: a host with one plugin's node forced to fail,
/// and the report the screens draw for it. Each real plugin that declares something, on for a host, with the node its
/// file names failed: what the Plugins screens report (what is still in effect, what is not working until fixed) is
/// compared with what the code a screen calls does: an effect the plugin's file says holds from the declaration alone
/// still acts, and one it says needs the failed node does not. The behaviour is the one a person saw at 8e6d4d5 with the
/// node failed, read through the same declarations and services; only the report's wording follows the plugin's file.
let failedNodeReason = "Failed for this check."

@MainActor func failingHost(
  _ plugin: PluginDescriptor, node: String, files: [String: Data] = [:], readerLoads: Bool = true
) async throws -> (MobileComposition, Profile, URL) {
  try await runningHost(MobileComposition.plugins.failing(plugin, node: node, reason: failedNodeReason), enabling: [plugin],
                        files: files, readerLoads: readerLoads)
}

/// A demo host shown with `plugins`, those in `enabling` switched on for it; waits for its reader when `readerLoads`.
@MainActor func runningHost(
  _ plugins: [Plugin], enabling: [PluginDescriptor], files: [String: Data] = [:], readerLoads: Bool = true
) async throws -> (MobileComposition, Profile, URL) {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  let demo = try DemoHost(extra: files)
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"), plugins: plugins, keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  try core.profiles.update { value in for plugin in enabling { value.plugins.set(plugin, enabled: true) } }
  core.demand.show(profile.id, in: UUID())
  if readerLoads {
    let readers = core.runtime.port(Readers.self, realm: profile.realm)
    for await ready in readers.$value.map({ @Sendable in $0 != nil }).values where ready { break }
  }
  await core.runtime.settled()
  return (core, profile, directory)
}

@MainActor func failedHostWorkspace(_ core: MobileComposition, _ profile: Profile) -> HostWorkspace {
  HostWorkspace(
    core: core, profile: profile, profiles: core.profiles, initialRoute: nil, choose: { _ in }, resume: { _, _ in },
    add: { _ in }, settings: {}, hosts: {}, questions: ActionQuestions())
}

/// The report for the host's place: the node failed there, and the two lines the screens draw under the failure.
@MainActor func expectFailedReport(
  _ core: MobileComposition, _ plugin: PluginDescriptor, node: String, profile: Profile,
  still: String?, notWorking: String?, sourceLocation: SourceLocation = #_sourceLocation
) {
  let report = core.composer.report(of: plugin)
  #expect(report.failing.map(\.id).contains(profile.realm + "/" + node), "\(report.failing)", sourceLocation: sourceLocation)
  #expect(report.stillInEffect == still, sourceLocation: sourceLocation)
  #expect(report.notWorking == notWorking, sourceLocation: sourceLocation)
  // The row the list draws carries the same two lines.
  let row = core.composer.rows(hostRealms: nil, realmTitle: { $0 }).flatMap(\.rows).first { $0.plugin.id == plugin.id }
  #expect(row?.status?.stillInEffect == still, sourceLocation: sourceLocation)
  #expect(row?.status?.notWorking == notWorking, sourceLocation: sourceLocation)
}
