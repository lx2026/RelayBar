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

/// The shared source node down: File Search reads no companion, and Go to still finds `prompt:` from opened images.
@Test(.timeLimit(.minutes(1))) @MainActor func promptSearchFindsNoPromptWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failingHost(PreviewPlugins.promptSearch, node: "prompt-search")
  defer { try? FileManager.default.removeItem(at: directory) }
  expectFailedReport(core, PreviewPlugins.promptSearch, node: "prompt-search", profile: profile,
    still: "Still in effect: Finds opened images with prompt: in Go to",
    notWorking: "Not working until fixed: Finds images by their prompts (Failed: \(failedNodeReason)), Reads the text of up to 2,000 images per host for search (16 MB in all) (Failed: \(failedNodeReason))")
  #expect(!core.runtime.contributions(ReaderKeys.SearchTextSources.self, realm: profile.realm).all
    .contains { $0.id == PromptText.sourceID }, "File Search reads no companion")
  #expect(core.runtime.contributions(Locations.self, realm: profile.realm).entries.contains { $0.id == "prompt" },
          "Go to still finds prompt:")
  await core.runtime.shutdown()
}

/// Mobile's own node down: Go to finds no `prompt:`, and File Search still reads companions.
@Test(.timeLimit(.minutes(1))) @MainActor func promptSearchFindsNoOpenedPromptWithItsPlacesNodeFailed() async throws {
  let (core, profile, directory) = try await failingHost(PreviewPlugins.promptSearch, node: "prompt-search.places")
  defer { try? FileManager.default.removeItem(at: directory) }
  expectFailedReport(core, PreviewPlugins.promptSearch, node: "prompt-search.places", profile: profile,
    still: "Still in effect: Finds images by their prompts, Reads the text of up to 2,000 images per host for search (16 MB in all)",
    notWorking: "Not working until fixed: Finds opened images with prompt: in Go to (Failed: \(failedNodeReason))")
  #expect(!core.runtime.contributions(Locations.self, realm: profile.realm).entries.contains { $0.id == "prompt" },
          "Go to finds no prompt:")
  #expect(core.runtime.contributions(ReaderKeys.SearchTextSources.self, realm: profile.realm).all
    .contains { $0.id == PromptText.sourceID }, "File Search still reads companions")
  await core.runtime.shutdown()
}
