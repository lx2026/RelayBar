import DocumentReview
import WebKit
import XCTest
@testable import ReaderKit

/// WebKit's own find stands in only for the page: a viewer in the page's place that cannot count does not have the
/// page hidden behind it searched.
@MainActor final class DocumentFindRulesTests: XCTestCase {
  /// A viewer that cannot count, as a plugin's viewer might be.
  private final class Uncounting: FindableViewer {
    var asked = 0
    func find(_ query: String, literal: Bool, reply: @escaping @MainActor (FindReply) -> Void) { asked += 1; reply(.uncounted) }
    func step(_ delta: Int, reply: @escaping @MainActor (FindReply) -> Void) { asked += 1; reply(.uncounted) }
    func markLibrary(words: [String], line: Int, literal: Bool, scroll: Bool) async -> Int? { -1 }
    func clearLibraryMarks() {}
  }

  func testAnUncountedReplyFromAnotherViewerLeavesThePageUnsearched() async throws {
    // WebKit's find on this empty page answers "not found", which would set the count to 0.
    let find = DocumentFind(web: WKWebView())
    let viewer = Uncounting()
    find.open()
    find.show(viewer: viewer)
    find.setQuery("harbour")
    find.step(1)
    try await Task.sleep(for: .seconds(1))
    XCTAssertEqual(viewer.asked, 2)
    XCTAssertNil(find.count, "the page behind the viewer is not searched, and the count is left as it is")
    XCTAssertFalse(find.searching)
  }
}
