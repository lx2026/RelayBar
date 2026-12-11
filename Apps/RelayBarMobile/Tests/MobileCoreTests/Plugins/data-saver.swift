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
  // The network state comes through the path monitor's own input, as the system's monitor gives it.
  core.transferPolicy.receive(expensive: false, constrained: false, moved: false)
  #expect(failedHostWorkspace(core, profile).thumbnailLimit == DocumentCache.thumbnailSourceLimit)
  core.transferPolicy.receive(expensive: true, constrained: false, moved: true)
  #expect(failedHostWorkspace(core, profile).thumbnailLimit == 0, "no thumbnails on a costly network, from the declaration")
  core.transferPolicy.receive(expensive: false, constrained: true, moved: true)
  #expect(failedHostWorkspace(core, profile).thumbnailLimit == 0, "nor in Low Data Mode")
  await core.runtime.shutdown()
}
