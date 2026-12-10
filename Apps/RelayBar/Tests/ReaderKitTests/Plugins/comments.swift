import CompositionFixtures
import Composition
import CompositionUI
import Foundation
import PreviewSupport
import ReaderCore
import XCTest
@testable import ReaderKit

/// Comments' own expectations: what the reader does with its node failed, beyond what the Plugins window reports
/// (`FailedNodeTests` checks the report for every plugin).
@MainActor
final class CommentsPluginTests: XCTestCase {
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
}

extension ReaderComposition {
  /// The Comments plugin's tool on the reader's pages.
  var comments: DocumentComments { pageTools.first(DocumentComments.self)! }
}
