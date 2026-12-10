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

// HTML Scripts's own expectations: what the app does with its node failed, beyond the report every plugin's failed
// nodes are checked against (`FailedNodeTests`).

@Test(.timeLimit(.minutes(1))) @MainActor func htmlScriptsRunsNoScriptWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failingHost(scriptsPlugin, node: "reader.scripts")
  defer { try? FileManager.default.removeItem(at: directory) }
  expectFailedReport(core, scriptsPlugin, node: "reader.scripts", profile: profile, still: nil,
    notWorking: "Not working until fixed: Runs scripts in HTML files (Failed: \(failedNodeReason))")
  #expect(core.runtime.service(HTMLScripts.self, realm: profile.realm) == nil, "the reader runs no page's scripts")
  await core.runtime.shutdown()
}
