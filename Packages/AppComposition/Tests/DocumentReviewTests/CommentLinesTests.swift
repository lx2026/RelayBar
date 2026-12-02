import MarkdownRendering
import XCTest
@testable import DocumentReview

/// Lines of the file for a passage on the page, through everything the Obsidian pass rewrites.
final class CommentLinesTests: XCTestCase {
  private func mapper(_ text: String) -> CommentLineMapper {
    let page = MarkdownRenderer.page(text, options: .init(referenceToken: "t", images: .passthrough, sourcePositions: true))
    return CommentLineMapper(text: text, kind: .markdown(positioned: page.positionedSource!))
  }
  /// The block positions the renderer gives the paragraph holding `marker`, as the page script would report them.
  private func place(of marker: String, in text: String) throws -> PagePlace {
    let page = MarkdownRenderer.page(text, options: .init(referenceToken: "t", images: .passthrough, sourcePositions: true))
    let html = page.html
    let at = try XCTUnwrap(html.range(of: marker))
    let open = try XCTUnwrap(html[..<at.lowerBound].range(of: "data-sourcepos=\"", options: .backwards))
    let value = html[open.upperBound...].prefix { $0 != "\"" }
    let ends = value.split(separator: "-").map { Int($0.split(separator: ":")[0])! }
    let block = CommentLineRange(start: ends[0], end: ends[1])
    return PagePlace(startBlock: block, endBlock: block)
  }
  private func lineNumber(of marker: String, in text: String) -> Int {
    let lines = MarkdownRenderer.normalizedLineEndings(text).components(separatedBy: "\n")
    return lines.firstIndex { $0.contains(marker) }! + 1
  }

  private let document = """
  ---
  title: Quarterly report
  owner: Finance
  tags:
    - money
    - quarterly
  ---

  # Results

  Sales were flat in the first half.[^a] In the third quarter
  revenue grew 40% year over year, which nobody expected.

  $$
  \\sum_{i=1}^{n} x_i
  $$

  [^a]: Before the merger.
      Continued note.

  Closing paragraph with the marker ZEBRA.

  """

  func testFrontMatterAboveMovesNoLine() throws {
    let mapper = mapper(document)
    let place = try place(of: "revenue grew", in: document)
    XCTAssertEqual(mapper.lines(for: place, quote: "revenue grew 40% year over year"),
                   CommentLineRange(start: lineNumber(of: "revenue grew", in: document), end: lineNumber(of: "revenue grew", in: document)))
    // A sentence across the soft line break covers both lines.
    XCTAssertEqual(mapper.lines(for: place, quote: "In the third quarter revenue grew"),
                   CommentLineRange(start: lineNumber(of: "Sales were", in: document), end: lineNumber(of: "revenue grew", in: document)))
  }

  func testFootnotesAndDisplayMathsAbove() throws {
    let mapper = mapper(document)
    let place = try place(of: "ZEBRA", in: document)
    let line = lineNumber(of: "ZEBRA", in: document)
    XCTAssertEqual(mapper.lines(for: place, quote: "marker ZEBRA."), CommentLineRange(start: line, end: line))
  }

  func testCRLFCountsEachLineOnce() throws {
    let crlf = document.replacingOccurrences(of: "\n", with: "\r\n")
    let mapper = mapper(crlf)
    let line = lineNumber(of: "ZEBRA", in: document)
    XCTAssertEqual(mapper.lines(for: try place(of: "ZEBRA", in: crlf), quote: "ZEBRA"), CommentLineRange(start: line, end: line))
    let revenue = lineNumber(of: "revenue grew", in: document)
    XCTAssertEqual(mapper.lines(for: try place(of: "revenue grew", in: crlf), quote: "revenue grew 40%"),
                   CommentLineRange(start: revenue, end: revenue))
  }

  func testEmphasisAndLinksInsideAPassage() throws {
    let text = "Intro.\n\nA **bold** claim with [a link](https://example.com/x)\nand a second line.\n"
    let mapper = mapper(text)
    let place = try place(of: "<strong>", in: text)
    XCTAssertEqual(mapper.lines(for: place, quote: "bold claim with a link and a second line"), CommentLineRange(start: 3, end: 4))
  }

  func testPageLineHintsGoTheOtherWay() throws {
    let mapper = mapper(document)
    let place = try place(of: "ZEBRA", in: document)
    XCTAssertEqual(mapper.pageLine(forFileLine: lineNumber(of: "ZEBRA", in: document)), place.startBlock?.start)
  }

  func testTextAndSourceLinesAreExact() {
    let text = "first\nsecond\nthird\n"
    let mapper = CommentLineMapper(text: text, kind: .text)
    XCTAssertEqual(mapper.lines(for: PagePlace(textLines: CommentLineRange(start: 2, end: 3)), quote: "second third"), CommentLineRange(start: 2, end: 3))
    // An HTML parser drops a newline right after <pre>, so the page is one line short at the top.
    let leading = CommentLineMapper(text: "\nfirst\nsecond\n", kind: .text)
    XCTAssertEqual(leading.lines(for: PagePlace(textLines: CommentLineRange(start: 2, end: 2)), quote: "second"), CommentLineRange(start: 3, end: 3))
    XCTAssertEqual(leading.pageLine(forFileLine: 3), 2)
    let crlf = CommentLineMapper(text: "a\r\nb\r\nc", kind: .text)
    XCTAssertEqual(crlf.lines(for: PagePlace(textLines: CommentLineRange(start: 3, end: 3)), quote: "c"), CommentLineRange(start: 3, end: 3))
  }

  func testHTMLLinesOnlyForAPassageFoundOnce() {
    let html = "<html><body>\n<p>Alpha   beta\n  gamma.</p>\n<p>Delta.</p>\n<p>Delta.</p>\n</body></html>\n"
    let mapper = CommentLineMapper(text: html, kind: .html)
    XCTAssertEqual(mapper.lines(for: PagePlace(), quote: "beta gamma."), CommentLineRange(start: 2, end: 3))
    XCTAssertNil(mapper.lines(for: PagePlace(), quote: "Delta."), "twice in the file")
    XCTAssertNil(mapper.lines(for: PagePlace(), quote: "Epsilon"))
  }

  func testAlignmentOfRewrittenRuns() {
    let file = ["a", "---", "title: x", "---", "", "b", "c"].map { Substring($0) }
    let rendered = ["a", "> **Properties**", ">", "> title: x", "", "b", "c"].map { Substring($0) }
    let map = LineAlignment.map(file: file, rendered: rendered)
    XCTAssertEqual(map[0], 0...0)
    XCTAssertEqual(map[3], 2...2, "the property line is paired with its own line")
    XCTAssertEqual(map[5], 5...5)
    XCTAssertEqual(map[6], 6...6)
    // Lines the pass added after the end have no file line.
    let appended = LineAlignment.map(file: ["x"], rendered: ["x", "", "#### Footnotes"])
    XCTAssertEqual(appended[0], 0...0)
    XCTAssertNil(appended[2])
  }
}
