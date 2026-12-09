@testable import MobileCore
import WebKit
import XCTest

@MainActor final class ReaderFindTests: XCTestCase {
  func testRenderedMatchesUseTheReaderCountAndWrap() async throws {
    let preview = try await HTMLPreview(path: "/notes/page.html",
      html: "<p>A CAFÉ <b>noir</b>. Another Cafe\u{301} noir.</p><p hidden>Café noir</p>",
      files: nil, scripts: false, internet: false)
    let find = ReaderFind()
    preview.find = find
    find.query = "cafe noir"
    try await preview.load()
    try await until { find.count == 2 && find.position == 1 }
    find.step(-1)
    try await until { find.position == 2 }
    find.step(1)
    try await until { find.position == 1 }
    let marks = try await preview.web.evaluateJavaScript("CSS.highlights.get('reader-find').size",
                                                         in: nil, contentWorld: .defaultClient)
    XCTAssertEqual(marks as? Int, 2)
    find.query = "another"
    try await until { find.count == 1 && find.position == 1 }
    find.close()
    let remaining = try await preview.web.evaluateJavaScript("CSS.highlights.has('reader-find')",
                                                             in: nil, contentWorld: .defaultClient)
    XCTAssertEqual(remaining as? Bool, false)
  }

  private func until(_ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(60)  // only catches a hang
    while !condition() {
      guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
      try await Task.sleep(for: .milliseconds(10))
    }
  }
}

extension ReaderFindTests {
  func testSameMarkdownAsReaderCountsTwoAndHighlightsABodyOnlyResult() async throws {
    // This first paragraph is the Markdown file in the Mac reader's rendered-find test.
    let sample = "A CAFÉ **noir**. Another Cafe\u{301} noir."
    func rendered(_ text: String) async throws -> ReadDocument {
      try await Format.markdown.render(path: "/notes/report.md",
        file: .init(stamp: .init(directory: false), data: Data(text.utf8), date: Date()))
    }
    let doc = try await rendered(sample)
    let preview = try await HTMLPreview(path: doc.path, html: XCTUnwrap(doc.html), files: nil, scripts: false, internet: false)
    let find = ReaderFind()
    preview.find = find
    find.query = "cafe noir"
    try await preview.load()
    try await until { find.count == 2 }

    let text = sample + "\n\n" + String(repeating: "A paragraph.\n\n", count: 100) + "**Needle** in the body."
    let report = try await rendered(text)
    let body = try await HTMLPreview(path: report.path, html: XCTUnwrap(report.html), files: nil, scripts: false, internet: false)
    body.web.frame = CGRect(x: 0, y: 0, width: 390, height: 650)
    let resultReader = ReaderFind()
    var marked = false
    body.onReady = { web in
      resultReader.attach(web, literal: false)
      marked = await resultReader.mark(words: ["needle"], line: 203, document: report, in: web, literal: false)
    }
    try await body.load()
    try await until { marked }
    let result = try await body.web.evaluateJavaScript("""
      const range = Array.from(CSS.highlights.get('reader-library-hit'))[0];
      range.toString() === 'Needle' && scrollY > 0
      """, in: nil, contentWorld: .defaultClient)
    XCTAssertEqual(result as? Bool, true)
  }

  func testOpeningABodyHitMarksTheWordAndScrollsToItsLine() async throws {
    let text = String(repeating: "Filler\n", count: 200) + "Marked word"
    let document = try await Format.text.render(path: "/notes/report.txt",
      file: .init(stamp: .init(directory: false), data: Data(text.utf8), date: Date()))
    let preview = try await HTMLPreview(path: document.path, html: plainTextPage(text, form: .paper),
                                        files: nil, scripts: false, internet: false)
    preview.web.frame = CGRect(x: 0, y: 0, width: 390, height: 650)
    let find = ReaderFind()
    var hit = false
    preview.onReady = { web in
      find.attach(web, literal: true)
      hit = await find.mark(words: ["marked"], line: 201, document: document, in: web, literal: true)
    }
    try await preview.load()
    try await until { hit }
    let found = try await preview.web.evaluateJavaScript(
      "CSS.highlights.get('reader-library-hit').size === 1 && scrollY > 0", in: nil, contentWorld: .defaultClient)
    XCTAssertEqual(found as? Bool, true)
    find.clearMarks()
    let cleared = try await preview.web.evaluateJavaScript("!CSS.highlights.has('reader-library-hit')",
                                                          in: nil, contentWorld: .defaultClient)
    XCTAssertEqual(cleared as? Bool, true)
  }
}
