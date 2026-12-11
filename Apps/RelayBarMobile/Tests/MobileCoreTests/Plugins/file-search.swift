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

// File Search's own expectations: what the app does with its node failed, beyond the report every plugin's failed
// nodes are checked against (`FailedNodeTests`).

/// File Search's node also gives the host's files (`Files`), and its fallback, plain browsing, is mounted only while
/// the plugin is off: with the node failed the host's folders do not load, as at 8e6d4d5.
@Test(.timeLimit(.minutes(1))) @MainActor func fileSearchDoesNotIndexWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failingHost(fileSearchPlugin, node: "search.files", readerLoads: false)
  defer { try? FileManager.default.removeItem(at: directory) }
  expectFailedReport(core, fileSearchPlugin, node: "search.files", profile: profile, still: nil,
    notWorking: "Not working until fixed: Indexes files (Failed: \(failedNodeReason)), Reads the text of up to 2,000 documents per host for search (32 MB in all) (Failed: \(failedNodeReason))")
  #expect(failedHostWorkspace(core, profile).fileSearch.value as NameIndex? == nil, "the location field finds no indexed file")
  #expect(core.runtime.service(Files.self, realm: profile.realm) == nil, "the host's folders do not load")
  await core.runtime.shutdown()
}
