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

// Localhost Compatibility's own expectations: what the app does with its node failed, beyond the report every plugin's failed
// nodes are checked against (`FailedNodeTests`).

@Test(.timeLimit(.minutes(1))) @MainActor func localhostGivesNoRouteWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failingHost(localhostPlugin, node: "exact-localhost")
  defer { try? FileManager.default.removeItem(at: directory) }
  expectFailedReport(core, localhostPlugin, node: "exact-localhost", profile: profile, still: nil,
    notWorking: "Not working until fixed: Opens websites as localhost (Failed: \(failedNodeReason))")
  #expect(!core.runtime.contributions(WebRoutes.self, realm: profile.realm).entries.contains(.localhost),
          "no website opens through the exact-localhost route")
  await core.runtime.shutdown()
}
