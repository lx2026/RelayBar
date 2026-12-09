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

// Prompt Search's own expectations: what the app does with its node failed, beyond the report every plugin's failed
// nodes are checked against (`FailedNodeTests`).

@Test(.timeLimit(.minutes(1))) @MainActor func promptSearchFindsNoPromptWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failingHost(PreviewPlugins.promptSearch, node: "prompt-search")
  defer { try? FileManager.default.removeItem(at: directory) }
  expectFailedReport(core, PreviewPlugins.promptSearch, node: "prompt-search", profile: profile, still: nil,
    notWorking: "Not working until fixed: Finds images by their prompts (Failed: \(failedNodeReason))")
  #expect(!core.runtime.contributions(Locations.self, realm: profile.realm).entries.contains { $0.id == "prompt" },
          "Go to finds no prompt:")
  await core.runtime.shutdown()
}
