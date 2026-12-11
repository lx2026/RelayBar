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

// Notebook Preview's own expectations: what the app does with its node failed, beyond the report every plugin's failed
// nodes are checked against (`FailedNodeTests`).

@Test(.timeLimit(.minutes(1))) @MainActor func notebookPreviewListsAndReadsAsTextWithItsNodeFailed() async throws {
  let path = DemoHost.folder + "/cells.ipynb"
  let (core, profile, directory) = try await failingHost(
    PreviewPlugins.notebook, node: "preview.notebook", files: [path: Data(#"{"cells":[]}"#.utf8)])
  defer { try? FileManager.default.removeItem(at: directory) }
  expectFailedReport(core, PreviewPlugins.notebook, node: "preview.notebook", profile: profile, still: nil,
    notWorking: "Not working until fixed: Shows notebook files (Failed: \(failedNodeReason))")
  #expect(core.placeKinds(for: profile).facts(forName: path).id == "notebook", "listed as a notebook")
  let reader = try #require(core.runtime.service(Readers.self, realm: profile.realm))
  let doc = try await reader.open(path)
  #expect(doc.html == nil, "falls back to plain text without error, matching RelayBar")
  #expect(doc.source == #"{"cells":[]}"#)
  await core.runtime.shutdown()
}
