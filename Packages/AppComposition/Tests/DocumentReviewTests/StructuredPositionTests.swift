import MarkdownRendering
import XCTest
@testable import DocumentReview

/// A rendered table or notebook marks each cell, output and line with the file lines it came from, so a comment made
/// on the page records its line; and a file with a comment the rendered page cannot hold opens as its own text
/// (review of Task 116, finding C).
final class StructuredPositionTests: XCTestCase {
  private func mapper(_ text: String) -> CommentLineMapper {
    CommentLineMapper(text: text, kind: .markdown(positioned: MarkdownRenderer.normalizedLineEndings(text)))
  }

  /// The lines on the element holding `marker`, as the page script reports them: the nearest `data-sourcepos` before it.
  private func block(of marker: String, in html: String, occurrence: Int = 1) throws -> CommentLineRange {
    var ranges: [Range<String.Index>] = []
    var from = html.startIndex
    while let found = html.range(of: marker, range: from..<html.endIndex) { ranges.append(found); from = found.upperBound }
    let at = try XCTUnwrap(ranges.dropFirst(occurrence - 1).first)
    let open = try XCTUnwrap(html[..<at.lowerBound].range(of: "data-sourcepos=\"", options: .backwards))
    let value = html[open.upperBound...].prefix { $0 != "\"" }
    let ends = value.split(separator: "-").map { Int($0.split(separator: ":")[0])! }
    return CommentLineRange(start: ends[0], end: ends[1])
  }

  func testATableMarksEachCellWithItsLines() throws {
    let csv = "name,count\nalpha,1\n\"two\nlines\",2\n"
    let html = try StructuredPreview.table(Data(csv.utf8), delimiter: ",")
    XCTAssertTrue(html.contains("<th data-sourcepos=\"1:1-1:1\">name</th><th data-sourcepos=\"1:1-1:1\">count</th>"))
    XCTAssertTrue(html.contains("<td data-sourcepos=\"2:1-2:1\">alpha</td><td data-sourcepos=\"2:1-2:1\">1</td>"))
    XCTAssertTrue(html.contains("<td data-sourcepos=\"3:1-4:1\">two\nlines</td><td data-sourcepos=\"4:1-4:1\">2</td>"))
    // Without the marks the page is exactly what it was.
    let plain = html.replacingOccurrences(of: #" data-sourcepos="[0-9:-]+""#, with: "", options: .regularExpression)
    XCTAssertEqual(plain, "<style>" + MarkdownRenderer.stylesheet
      + "td,th{white-space:pre}th{position:sticky;top:0;background:var(--md-bg)}</style><article class='markdown'><div style='overflow:auto'><table>"
      + "<tr><th>name</th><th>count</th></tr><tr><td>alpha</td><td>1</td></tr><tr><td>two\nlines</td><td>2</td></tr>"
      + "</table></div></article>")
  }

  func testACommentOnARepeatedValueOrAcrossCellsRecordsItsLine() throws {
    let csv = "n,flag\n0,True\n0,True\n0,True\r\n\"a\nb\nc\",x\n"
    let html = try StructuredPreview.table(Data(csv.utf8), delimiter: ",")
    let mapper = mapper(csv)
    // The last 0 of the column, and the last True.
    let zero = try block(of: ">0<", in: html, occurrence: 3)
    XCTAssertEqual(mapper.lines(for: PagePlace(startBlock: zero, endBlock: zero), quote: "0"), CommentLineRange(start: 4, end: 4))
    let flag = try block(of: ">True<", in: html, occurrence: 2)
    XCTAssertEqual(mapper.lines(for: PagePlace(startBlock: flag, endBlock: flag), quote: "True"), CommentLineRange(start: 3, end: 3))
    // Across the two cells of a row: the page reads them with a space between.
    let first = try block(of: ">0<", in: html, occurrence: 2), second = try block(of: ">True<", in: html, occurrence: 2)
    XCTAssertEqual(mapper.lines(for: PagePlace(startBlock: first, endBlock: second), quote: "0 True"), CommentLineRange(start: 3, end: 3))
    // Inside a quoted field over three lines, the line that holds the passage.
    let field = try block(of: ">a\nb\nc<", in: html)
    XCTAssertEqual(field, CommentLineRange(start: 5, end: 7))
    XCTAssertEqual(mapper.lines(for: PagePlace(startBlock: field, endBlock: field), quote: "b"), CommentLineRange(start: 6, end: 6))
    // Before this change the page had no marks: the same "0" had no line.
    XCTAssertNil(CommentLineMapper(text: csv, kind: .html).lines(for: PagePlace(), quote: "0"))
  }

  static let notebook = """
    {"cells": [
      {"cell_type": "markdown", "metadata": {}, "source": [
        "# Zeros\\n",
        "\\n",
        "One paragraph."
      ]},
      {"cell_type": "code", "metadata": {}, "source": [
        "x = 0\\n",
        "y = 0"
      ], "outputs": [
        {"output_type": "stream", "name": "stdout", "text": [
          "\\n",
          "0\\n",
          "0\\n"
        ]}
      ]},
      {"cell_type": "raw", "metadata": {}, "source": "raw text"}
    ], "metadata": {"language_info": {"name": "python"}}, "nbformat": 4, "nbformat_minor": 5}
    """

  func testANotebookMarksEachLineOfCodeAndOutput() throws {
    let html = try StructuredPreview.notebook(Data(Self.notebook.utf8))
    let mapper = mapper(Self.notebook)
    // The heading of the Markdown cell, its paragraph, the code's lines and the output's lines.
    XCTAssertEqual(try block(of: ">Zeros<", in: html), CommentLineRange(start: 3, end: 3))
    XCTAssertEqual(try block(of: "One paragraph.", in: html), CommentLineRange(start: 5, end: 5))
    XCTAssertTrue(html.contains("<span data-sourcepos=\"13:1-13:1\">0</span>\n<span data-sourcepos=\"14:1-14:1\">0</span>"), html)
    XCTAssertTrue(html.contains("<article data-sourcepos=\"17:1-17:1\"><pre><span data-sourcepos=\"17:1-17:1\">raw text</span></pre></article>"))
    // The output's first line is empty: the newline right after <pre> stays first, for the HTML parser to drop as before.
    XCTAssertTrue(html.contains("<pre>\n<span data-sourcepos=\"13:1-13:1\">"), html)
    // The second 0 of the code, and the second 0 of the output.
    let light = try XCTUnwrap(html.components(separatedBy: "<pre class=\"light\"><code>").dropFirst().first)
    XCTAssertTrue(light.hasPrefix("<span data-sourcepos=\"8:1-8:1\">"), light)
    XCTAssertTrue(light.contains("</span>\n<span data-sourcepos=\"9:1-9:1\">"), light)
    let code = CommentLineRange(start: 9, end: 9)
    XCTAssertEqual(mapper.lines(for: PagePlace(startBlock: code, endBlock: code), quote: "0"), CommentLineRange(start: 9, end: 9))
    let outputPage = try XCTUnwrap(html.components(separatedBy: "<article data-sourcepos=\"11:1-15:1\"><pre>").dropFirst().first)
    let output = try block(of: ">0<", in: outputPage, occurrence: 2)
    XCTAssertEqual(mapper.lines(for: PagePlace(startBlock: output, endBlock: output), quote: "0"), CommentLineRange(start: 14, end: 14))
    // The text of every pre is what it was: the marks are spans around whole lines.
    for pre in ["light", "dark"] {
      let part = try XCTUnwrap(html.components(separatedBy: "<pre class=\"\(pre)\"><code>").dropFirst().first?.components(separatedBy: "</code>").first)
      let text = part.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
      XCTAssertEqual(text, "x = 0\ny = 0")
    }
  }

  func testANotebookWhoseShapeIsInDoubtCarriesNoMarks() throws {
    let repeated = #"{"cells": [{"cell_type": "raw", "source": "a"}], "cells": [{"cell_type": "raw", "source": "b"}]}"#
    if let html = try? StructuredPreview.notebook(Data(repeated.utf8)) { XCTAssertFalse(html.contains("data-sourcepos"), html) }
    let escaped = #"{"cells": [{"cell_type": "raw", "source": "a"}]}"#
    XCTAssertTrue(try StructuredPreview.notebook(Data(escaped.utf8)).contains("data-sourcepos=\"1:1-1:1\""), "an escaped key is read as JSON reads it")
  }

  // MARK: Opening as text

  private func comment(_ quote: String, prefix: String = "", suffix: String = "", view: CommentView = .source,
                       line: Int? = nil, status: CommentStatus = .open) -> ReaderComment {
    ReaderComment(status: status, body: "Note.", quote: CommentQuote(exact: quote, prefix: prefix, suffix: suffix),
                  lines: line.map { CommentLineRange(start: $0, end: $0) }, view: view)
  }

  func testATableOpensAsTextOnlyForAnOpenCommentTheRenderedPageCannotHold() {
    let csv = "name,count\nalpha,1\nbeta,2\n"
    let data = Data(csv.utf8)
    func opens(_ comments: [ReaderComment]) -> Bool {
      StructuredPreview.opensAsText(data, extension: "csv", text: csv, comments: comments)
    }
    let across = comment("alpha,1", prefix: "name,count ", suffix: " beta,2", line: 2)
    XCTAssertTrue(opens([across]), "made in text view across cells: only the file's text holds it")
    XCTAssertFalse(opens([comment("alpha,1", prefix: "name,count ", suffix: " beta,2", line: 2, status: .resolved)]))
    XCTAssertFalse(opens([comment("alpha", prefix: "name count ", suffix: " 1 beta", view: .rendered, line: 2)]),
                   "a comment the rendered page holds")
    XCTAssertFalse(opens([comment("alpha", prefix: "name,count ", suffix: ",1 beta", line: 2)]),
                   "made in text view on one cell: the rendered page finds its words")
    XCTAssertFalse(opens([comment("gamma,3", line: 4)]), "found in neither view")
    XCTAssertFalse(opens([]))
    XCTAssertFalse(StructuredPreview.opensAsText(Data("a,\"b\n".utf8), extension: "csv", text: "a,\"b\n", comments: [comment("a,")]),
                   "a table the page refuses reads as text anyway")
  }

  func testATableOfRepeatsFindsTheRenderedCellByItsLine() {
    let csv = "n\n0\n0\n0\n"
    // A comment on the last 0 made in text view: the rendered page has three, and the line chooses.
    let last = comment("0", prefix: "n 0 0 ", line: 4)
    XCTAssertFalse(StructuredPreview.opensAsText(Data(csv.utf8), extension: "csv", text: csv, comments: [last]))
  }

  func testANotebookOpensAsTextForACommentOnItsJSON() {
    let text = Self.notebook
    let data = Data(text.utf8)
    XCTAssertTrue(StructuredPreview.opensAsText(data, extension: "ipynb", text: text,
                                                comments: [comment(#""x = 0\n","#, line: 8)]))
    XCTAssertFalse(StructuredPreview.opensAsText(data, extension: "ipynb", text: text,
                                                 comments: [comment("One paragraph.", line: 5)]), "its words are on the rendered page")
    XCTAssertFalse(StructuredPreview.opensAsText(data, extension: "ipynb", text: text,
                                                 comments: [comment(#""x = 0\n","#, line: 8, status: .resolved)]))
  }
}
