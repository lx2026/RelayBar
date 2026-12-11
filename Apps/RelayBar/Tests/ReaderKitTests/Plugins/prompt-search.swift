import CompositionFixtures
import Composition
import CompositionUI
import Foundation
import PreviewSupport
import ReaderCore
import XCTest
@testable import ReaderKit

/// Prompt Search's own expectations: what the reader does with its node failed, beyond what the Plugins window
/// reports (`FailedNodeTests` checks the report for every plugin).
@MainActor
final class PromptSearchPluginTests: XCTestCase {
  /// With its node failed, search reads no image's prompt on this Mac or on a host: the reader's search has no
  /// prompt source, and the window says finding images by their prompts is not working.
  func testWithItsNodeFailedSearchReadsNoPrompt() async throws {
    let preferences = FileManager.default.temporaryDirectory.appendingPathComponent("report-\(UUID()).json")
    defer { try? FileManager.default.removeItem(at: preferences) }
    let reason = "Failed for this check."
    let reader = ReaderComposition(
      plugins: ReaderTestHost.plugins.failing(PreviewPlugins.promptSearch, node: "prompt-search", reason: reason),
      preferencesURL: preferences)
    reader.errorHandler = { _ in }
    try await reader.start()
    await reader.runtime.settled()

    let composer = PluginComposer(runtime: reader.runtime, isEnabled: { _ in true }, setEnabled: { _, _ in })
    let report = composer.report(of: PreviewPlugins.promptSearch)
    XCTAssertEqual(report.failing.map(\.id), ["prompt-search", "remote/prompt-search"])
    XCTAssertNil(report.stillInEffect)
    XCTAssertEqual(report.notWorking, "Not working until fixed: Finds images by their prompts (Failed: \(reason)), "
                   + "Reads the text of up to 2,000 images per host for search (16 MB in all) (Failed: \(reason))")
    for realm in [nil, "remote"] {
      XCTAssertFalse(reader.runtime.contributions(ReaderKeys.SearchTextSources.self, realm: realm).all.contains { $0.id == "prompt-search" })
    }
    await reader.stop()
  }
}
