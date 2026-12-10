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

// Data Saver's own expectations: what the app does with its node failed, beyond the report every plugin's failed
// nodes are checked against (`FailedNodeTests`).

@Test(.timeLimit(.minutes(1))) @MainActor func dataSaverStillSavesDataWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failingHost(dataSaverPlugin, node: "thumbnail-budget")
  defer { try? FileManager.default.removeItem(at: directory) }
  expectFailedReport(core, dataSaverPlugin, node: "thumbnail-budget", profile: profile,
    still: "Still in effect: Saves data", notWorking: nil)
  #expect(core.catalog(for: profile).savesData)
  core.transferPolicy.costly = true
  #expect(failedHostWorkspace(core, profile).thumbnailLimit == 0, "no thumbnails on a costly network, from the declaration")
  await core.runtime.shutdown()
}
