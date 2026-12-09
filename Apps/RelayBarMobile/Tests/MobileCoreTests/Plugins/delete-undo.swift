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

// Delete with Undo's own expectations: what the app does with its node failed, beyond the report every plugin's failed
// nodes are checked against (`FailedNodeTests`).

@Test(.timeLimit(.minutes(1))) @MainActor func deleteWithUndoOffersNoDeleteWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failingHost(deletePlugin, node: "actions.remove")
  defer { try? FileManager.default.removeItem(at: directory) }
  expectFailedReport(core, deletePlugin, node: "actions.remove", profile: profile, still: nil,
    notWorking: "Not working until fixed: Deletes files with Undo (Failed: \(failedNodeReason))")
  #expect(!core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries.contains { $0.id == "delete" },
          "a row's menu offers no Delete")
  await core.runtime.shutdown()
}
