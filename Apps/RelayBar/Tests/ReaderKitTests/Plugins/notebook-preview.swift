import CompositionFixtures
import Composition
import CompositionUI
import Foundation
import PreviewSupport
import ReaderCore
import XCTest
@testable import ReaderKit

/// Notebook Preview's own expectations: what the reader does with its node failed, beyond what the Plugins window reports
/// (`FailedNodeTests` checks the report for every plugin).
@MainActor
final class NotebookPreviewPluginTests: XCTestCase {
  /// Q1 of the fourth review: Notebook Preview on, with the node that renders failed. A notebook still lists as its kind
  /// and is still tried rendered, as the declaration places it; with no node to render it the file reads as text with
  /// no error, as at 8e6d4d5. The Plugins window reports the rendering as not working until fixed and nothing as still
  /// in effect, through the same composer the window draws from, in the wording both apps share.
  func testWithItsNodeFailedItsFileReadsAsTextAndIsReportedNotWorking() async throws {
    let reason = "Failed for this check."
    let data = Data(##"{"cells":[{"cell_type":"markdown","source":"# Heading"}]}"##.utf8)
    let (store, _) = try await openLibraryFolder(
      ["Cells.ipynb": data], plugins: ReaderTestHost.plugins.failing(PreviewPlugins.notebook, node: "preview.notebook", reason: reason))
    let previews = store.previews
    await previews.runtime.settled()
    let composer = PluginComposer(runtime: previews.runtime, isEnabled: { _ in true }, setEnabled: { _, _ in })
    let report = composer.report(of: PreviewPlugins.notebook)
    XCTAssertTrue(report.failing.map(\.id).contains("preview.notebook"), "\(report.failing)")
    XCTAssertNil(report.stillInEffect)
    XCTAssertEqual(report.notWorking, "Not working until fixed: \(PreviewPlugins.notebookEffect) (Failed: \(reason))")
    let photo = try listedFile("Cells.ipynb", in: store)
    XCTAssertTrue(previews.mayRenderStructured(photo), "Cells.ipynb is still tried rendered")
    let shown = try await showSettled(photo, in: store)
    XCTAssertNil(shown.error)
    XCTAssertEqual(shown.text, String(decoding: data, as: UTF8.self), "Cells.ipynb reads as text")
    XCTAssertEqual(store.documentRenderer.displayedDocument?.rendersStructured, false)
  }
}
