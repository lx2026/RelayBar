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

// Pinned Websites's own expectations: what the app does with its node failed, beyond the report every plugin's failed
// nodes are checked against (`FailedNodeTests`).

@Test(.timeLimit(.minutes(1))) @MainActor func pinnedWebsitesKeepsNoneWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failingHost(pinsPlugin, node: "services.pins")
  defer { try? FileManager.default.removeItem(at: directory) }
  try core.profiles.update { $0.pinnedServices = [profile.id: [ServiceAddress(port: 8080)]] }
  expectFailedReport(core, pinsPlugin, node: "services.pins", profile: profile, still: nil,
    notWorking: "Not working until fixed: Keeps pinned websites (Failed: \(failedNodeReason))")
  #expect(failedHostWorkspace(core, profile).pins.isEmpty, "Home shows no pinned website")
  await core.runtime.shutdown()
}
