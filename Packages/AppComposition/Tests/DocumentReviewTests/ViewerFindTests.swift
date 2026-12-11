import WebKit
import XCTest
@testable import DocumentReview

/// The find contract both apps' find bars drive (Task 116): the script's replies read the same way for each, and a
/// page in WebKit answers a query and its steps.
@MainActor
final class ViewerFindTests: XCTestCase {
  func testRepliesAreReadOneWay() {
    XCTAssertEqual(WebPageFind.reading([3, 1]), .tally(FindTally(count: 3, position: 1)))
    XCTAssertEqual(WebPageFind.reading([0, 0]), .tally(FindTally(count: 0, position: 0)))
    XCTAssertEqual(WebPageFind.reading([5000, 5000]), .tally(FindTally(count: 5000, position: 5000)))
    XCTAssertEqual(WebPageFind.reading([-1, 0]), .uncounted, "a page the script cannot search")
    XCTAssertEqual(WebPageFind.reading([5001, 1]), FindReply.none)
    XCTAssertEqual(WebPageFind.reading([2, 3]), FindReply.none, "a position past the count")
    XCTAssertEqual(WebPageFind.reading(nil), FindReply.none)
    XCTAssertEqual(WebPageFind.reading("1,1"), FindReply.none)
  }

  func testAPageAnswersAQueryAndItsSteps() async throws {
    let configuration = WKWebViewConfiguration()
    for script in [DocumentPageText.script, DocumentFindScript.source] {
      configuration.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd,
                                                                     forMainFrameOnly: true, in: .defaultClient))
    }
    let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 400), configuration: configuration)
    web.loadHTMLString("<article><p>One needle.</p><p>Two needle, three Needle.</p></article>", baseURL: nil)
    for _ in 0..<3_000 {  // 30 seconds, which only catch a hang
      if (try? await web.evaluateJavaScript("document.readyState === 'complete' && !!window.readerFind", in: nil,
                                            contentWorld: .defaultClient)) as? Bool == true { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    let viewer: any FindableViewer = WebPageFind(web: web)
    func ask(_ call: (@escaping @MainActor (FindReply) -> Void) -> Void) async -> FindReply {
      await withCheckedContinuation { done in call { done.resume(returning: $0) } }
    }
    let found = await ask { viewer.find("needle", literal: false, reply: $0) }
    XCTAssertEqual(found, .tally(FindTally(count: 3, position: 1)))
    let next = await ask { viewer.step(1, reply: $0) }
    XCTAssertEqual(next, .tally(FindTally(count: 3, position: 2)))
    let wrapped = await ask { viewer.step(-1, reply: $0) }
    XCTAssertEqual(wrapped, .tally(FindTally(count: 3, position: 1)))
    let marked = await viewer.markLibrary(words: ["three"], line: 1, literal: false, scroll: false)
    XCTAssertEqual(marked, 1)
  }
}
