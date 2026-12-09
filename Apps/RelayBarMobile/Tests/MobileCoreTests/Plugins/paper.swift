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

// Paper Appearance's own expectations: what the app does with its node failed, beyond the report every plugin's failed
// nodes are checked against (`FailedNodeTests`).

@Test(.timeLimit(.minutes(1))) @MainActor func paperAppearanceStillDrawsPaperWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failingHost(PaperAppearance.plugin, node: "paper-appearance")
  defer { try? FileManager.default.removeItem(at: directory) }
  expectFailedReport(core, PaperAppearance.plugin, node: "paper-appearance", profile: profile,
    still: "Still in effect: Paper colours", notWorking: nil)
  #expect(PaperAppearance.form(core.declarations(for: profile)) == .paper, "the host's documents are drawn on paper")
  await core.runtime.shutdown()
}

/// Q3 of the fourth review: a host's scenes and its documents draw in one form, read from what the host's realm
/// declares, right on the first paint before any node of the host loads, and following the host's own choice.
@Test(.timeLimit(.minutes(1))) @MainActor func aHostsPaperFormComesFromOneSourceFromTheFirstPaint() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"), plugins: MobileComposition.plugins,
    keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  #expect(core.runtime.status(profile.realm + "/paper-appearance") == nil, "nothing of the host has loaded")
  #expect(failedHostWorkspace(core, profile).place.form == .paper, "the host's scenes are on paper from the first paint")
  #expect(core.catalog(for: profile).form == .paper, "the host's documents read the same")
  try core.profiles.update { $0.set(PaperAppearance.plugin, for: profile.id, enabled: false) }
  #expect(failedHostWorkspace(core, profile).place.form == .standard, "off for the host")
  await core.runtime.shutdown()
}
