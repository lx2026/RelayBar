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

// Pinned Places's own expectations: what the app does with its node failed, beyond the report every plugin's failed
// nodes are checked against (`FailedNodeTests`).

@Test(.timeLimit(.minutes(1))) @MainActor func pinnedPlacesStillListsPlacesWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failingHost(favoritesPlugin, node: "saved-files")
  defer { try? FileManager.default.removeItem(at: directory) }
  try core.profiles.update { $0.togglePin(Place(path: "/srv/pinned", directory: true), host: profile.id) }
  expectFailedReport(core, favoritesPlugin, node: "saved-files", profile: profile,
    still: "Still in effect: Lists pinned places", notWorking: nil)
  #expect(failedHostWorkspace(core, profile).pinned.map(\.path).contains("/srv/pinned"))
  #expect(core.searchRoots(core.profiles.value)[profile.id]?.contains("/srv/pinned") == true)
  await core.runtime.shutdown()
}
