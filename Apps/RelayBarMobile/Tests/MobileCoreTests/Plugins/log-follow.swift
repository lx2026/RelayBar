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

// Log Follow's own expectations: what the app does with its node failed, beyond the report every plugin's failed
// nodes are checked against (`FailedNodeTests`).

@Test(.timeLimit(.minutes(1))) @MainActor func logFollowGivesNoPageWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failingHost(logPlugin, node: "pages.follow")
  defer { try? FileManager.default.removeItem(at: directory) }
  expectFailedReport(core, logPlugin, node: "pages.follow", profile: profile, still: nil,
    notWorking: "Not working until fixed: Gives the log page (Failed: \(failedNodeReason))")
  #expect(!core.runtime.contributions(Pages.self, realm: profile.realm).entries.contains { $0.id == LogFeature.page })
  #expect(core.missingPlugin(page: LogFeature.page, path: "/srv/run.log", host: profile) == nil, "no notice")
  await core.runtime.shutdown()
}
