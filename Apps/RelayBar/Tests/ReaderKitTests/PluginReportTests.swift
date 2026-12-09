import Composition
import CompositionUI
import Foundation
import PreviewSupport
import ReaderCore
import XCTest
@testable import ReaderKit

/// A plugin written only in this test: it declares that the place offers comments and runs one node that fails.
private enum FailingCommentsPlugin {
  static let descriptor = PluginDescriptor(
    id: "test-failing-comments", title: "Failing Comments", summary: "Declares comments; its node fails.",
    symbol: "testtube.2", isOnByDefault: true, group: PluginHeading(title: "Test", position: 100), position: 10)
  static let reason = "The sample node could not start."
  struct Node: Feature {
    func run(_ context: FeatureContext) async throws { throw CompositionError(FailingCommentsPlugin.reason) }
  }
  static let node = FeatureNode.plugin(descriptor, enabled: true,
                                       declares: [.declare(ReaderDeclarations.Comments.self, true)]) {
    FeatureNode("test.failing-comments") { Node() }
  }
}

/// What the Plugins window says a plugin is doing comes from the same catalog and statuses the reader's behaviour
/// reads: a plugin whose node failed while its declaration still counts is reported with the failure, its reason and
/// Retry, and what is still in effect, and the reader still offers comments, as the report says.
@MainActor
final class PluginReportTests: XCTestCase {
  func testAPluginWhoseNodeFailedIsReportedWithWhatItStillDoes() async throws {
    let preferences = FileManager.default.temporaryDirectory.appendingPathComponent("report-\(UUID()).json")
    defer { try? FileManager.default.removeItem(at: preferences) }
    let reader = ReaderComposition(preferencesURL: preferences, additionalFeatures: [FailingCommentsPlugin.node])
    var reported: [String] = []
    reader.errorHandler = { reported.append($0.localizedDescription) }
    try await reader.start()
    try await reader.setPlugin(ReaderPlugins.comments, enabled: false)
    await reader.runtime.settled()

    let composer = PluginComposer(runtime: reader.runtime, isEnabled: { _ in true }, setEnabled: { _, _ in })
    let report = composer.report(of: FailingCommentsPlugin.descriptor)
    let failing = try XCTUnwrap(report.failing.first)
    XCTAssertEqual(failing.id, "test.failing-comments")
    XCTAssertEqual(failing.reason, FailingCommentsPlugin.reason)
    XCTAssertTrue(failing.canRetry)
    XCTAssertEqual(report.inEffect.map(\.text), ["Offers comments"])
    XCTAssertTrue(report.isFailingWhileInEffect)
    XCTAssertEqual(report.stillInEffect, "Still in effect: Offers comments")
    // The reader's behaviour matches: it offers comments, from the same declaration, while the node has failed.
    XCTAssertTrue(reader.offersComments)
    XCTAssertEqual(reader.declarations().plugins(declaring: ReaderDeclarations.Comments.self).map(\.id),
                   [FailingCommentsPlugin.descriptor.id])
    // Comments itself is off: nothing in effect, and the report says so.
    XCTAssertEqual(composer.report(of: ReaderPlugins.comments).inEffect, [])
    XCTAssertEqual(reported.filter { $0.contains(FailingCommentsPlugin.reason) }.count, 1, "the reader told it once")
    await reader.stop()
  }

  /// Q1 of the fourth review: the real Comments plugin with its node failed. Its declaration still places the
  /// commands, so the reader still offers Add Comment, as build 44 showed it whenever the plugin was on, and no comment
  /// store is given, so none can be added: the window reports the comments as not working until fixed.
  func testCommentsWithItsNodeFailedIsReportedNotWorkingAndGivesNoStore() async throws {
    let preferences = FileManager.default.temporaryDirectory.appendingPathComponent("report-\(UUID()).json")
    defer { try? FileManager.default.removeItem(at: preferences) }
    let reason = "Failed for this check."
    let reader = ReaderComposition(plugins: ReaderTestHost.plugins.failing(ReaderPlugins.comments, node: "comments", reason: reason),
                                   preferencesURL: preferences)
    reader.errorHandler = { _ in }
    try await reader.start()
    await reader.runtime.settled()

    let composer = PluginComposer(runtime: reader.runtime, isEnabled: { _ in true }, setEnabled: { _, _ in })
    let report = composer.report(of: ReaderPlugins.comments)
    XCTAssertEqual(report.failing.map(\.id), ["comments", "remote/comments"], "on this Mac and on a host")
    XCTAssertNil(report.stillInEffect)
    XCTAssertEqual(report.notWorking, "Not working until fixed: Offers comments (Failed: \(reason))")
    XCTAssertTrue(reader.offersComments, "the commands are still shown")
    XCTAssertTrue(reader.runtime.contributions(ReaderServices.CommentStores.self).entries.isEmpty, "no comment can be added")
    await reader.stop()
  }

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
