import CompositionFixtures
import Composition
import CompositionUI
import Foundation
import PreviewSupport
import ReaderCore
import XCTest
@testable import ReaderKit

/// More Image Formats' own expectations: what the reader does with its node failed, beyond what the Plugins window
/// reports (`FailedNodeTests` checks the report for every plugin).
@MainActor
final class MoreImageFormatsPluginTests: XCTestCase {
  /// Q1 of the fourth review: the real More Image Formats plugin with its node failed. Its addition holds from the
  /// declaration alone: WebP and the others still list and open as images, and the window says so.
  func testMoreImageFormatsWithItsNodeFailedStillAddsItsTypes() async throws {
    let preferences = FileManager.default.temporaryDirectory.appendingPathComponent("report-\(UUID()).json")
    defer { try? FileManager.default.removeItem(at: preferences) }
    let reason = "Failed for this check."
    let reader = ReaderComposition(
      plugins: ReaderTestHost.plugins.failing(PreviewPlugins.moreImages, node: "preview.more-images", reason: reason),
      preferencesURL: preferences)
    reader.errorHandler = { _ in }
    try await reader.start()
    await reader.runtime.settled()

    let composer = PluginComposer(runtime: reader.runtime, isEnabled: { _ in true }, setEnabled: { _, _ in })
    let report = composer.report(of: PreviewPlugins.moreImages)
    XCTAssertEqual(report.failing.map(\.id), ["preview.more-images", "remote/preview.more-images"])
    XCTAssertEqual(report.stillInEffect, "Still in effect: Adds file types .bmp, .gif, .heic, .heif, .tif, .tiff, .webp")
    XCTAssertNil(report.notWorking)
    XCTAssertEqual(reader.placeKinds().facts(forName: "photo.webp").id, "image", "a WebP file still lists as an image")
    await reader.stop()
  }
}
