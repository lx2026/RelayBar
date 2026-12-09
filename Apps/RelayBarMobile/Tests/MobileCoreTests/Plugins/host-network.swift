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

// The Host’s Network's own expectations: what the app does with its node failed, beyond the report every plugin's failed
// nodes are checked against (`FailedNodeTests`).

@Test(.timeLimit(.minutes(1))) @MainActor func theHostsNetworkOpensNoOtherMachineWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failingHost(networkPlugin, node: "routes.network")
  defer { try? FileManager.default.removeItem(at: directory) }
  expectFailedReport(core, networkPlugin, node: "routes.network", profile: profile, still: nil,
    notWorking: "Not working until fixed: Opens other machines (Failed: \(failedNodeReason))")
  #expect(core.runtime.service(NetworkAccess.self, realm: profile.realm) == nil)
  let elsewhere = ServiceAddress(port: 80, destination: "nas.invalid")
  #expect(core.missingPlugin(for: elsewhere, host: profile) == nil, "no notice")
  await core.runtime.shutdown()
}
