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

// Website Labels's own expectations: what the app does with its node failed, beyond the report every plugin's failed
// nodes are checked against (`FailedNodeTests`).

@Test(.timeLimit(.minutes(1))) @MainActor func websiteLabelsNamesNoWebsiteWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failingHost(labelsPlugin, node: "service-labels")
  defer { try? FileManager.default.removeItem(at: directory) }
  expectFailedReport(core, labelsPlugin, node: "service-labels", profile: profile, still: nil,
    notWorking: "Not working until fixed: Names websites (Failed: \(failedNodeReason))")
  #expect(!core.runtime.contributions(ServiceLabellers.self, realm: profile.realm).entries.contains { $0.id == "title" },
          "no website is named by its title")
  await core.runtime.shutdown()
}
