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

// Table Preview's own expectations: what the app does with its node failed, beyond the report every plugin's failed
// nodes are checked against (`FailedNodeTests`).

@Test(.timeLimit(.minutes(1))) @MainActor func tablePreviewListsAndReadsAsTextWithItsNodeFailed() async throws {
  let path = DemoHost.folder + "/rows.csv"
  let (core, profile, directory) = try await failingHost(
    PreviewPlugins.table, node: "preview.table", files: [path: Data("a,b\n1,2\n".utf8)])
  defer { try? FileManager.default.removeItem(at: directory) }
  expectFailedReport(core, PreviewPlugins.table, node: "preview.table", profile: profile, still: nil,
    notWorking: "Not working until fixed: Shows table files (Failed: \(failedNodeReason))")
  #expect(core.placeKinds(for: profile).facts(forName: path).id == "table", "listed as a table")
  let reader = try #require(core.runtime.service(Readers.self, realm: profile.realm))
  let doc = try await reader.open(path)
  #expect(doc.html == nil, "falls back to plain text without error, matching RelayBar")
  #expect(doc.source == "a,b\n1,2\n")
  await core.runtime.shutdown()
}
