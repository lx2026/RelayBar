import XCTest
@testable import MarkdownRendering

/// Block source positions are an opt-in for a reader that maps a passage back to its lines.
final class SourcePositionTests: XCTestCase {
    private let token = "0f0e0d0c-test"
    private let document = """
    ---
    title: Report
    tags: [a, b]
    ---

    # Heading

    First paragraph
    wraps here.[^1]

    ```swift
    let x = 1
    ```

    $$
    x^2
    $$

    [^1]: A note.

    """

    func testPositionsAreOffUnlessAskedFor() {
        let plain = MarkdownRenderer.page(document, options: .init(referenceToken: token))
        XCTAssertFalse(plain.html.contains("data-sourcepos"))
        XCTAssertNil(plain.positionedSource)
        let positioned = MarkdownRenderer.page(document, options: .init(referenceToken: token, sourcePositions: true))
        XCTAssertTrue(positioned.html.contains("data-sourcepos"))
        // Apart from the attributes, the page is the same page.
        let stripped = positioned.html.replacingOccurrences(of: #" data-sourcepos="[0-9:-]+""#, with: "", options: .regularExpression)
        XCTAssertEqual(stripped, plain.html)
    }

    func testPositionsCountTheLinesOfThePassOutput() throws {
        let page = MarkdownRenderer.page(document, options: .init(referenceToken: token, sourcePositions: true))
        let source = try XCTUnwrap(page.positionedSource)
        let lines = source.components(separatedBy: "\n")
        // The front matter became a properties callout, so the heading is no longer on line 6.
        XCTAssertTrue(source.hasPrefix("> **Properties**"))
        let heading = try XCTUnwrap(position(of: "<h1", in: page.html))
        XCTAssertEqual(lines[heading.start - 1], "# Heading")
        let paragraph = try XCTUnwrap(position(of: "<p data-sourcepos", in: page.html, after: "<h1"))
        XCTAssertTrue(lines[paragraph.start - 1].hasPrefix("First paragraph"))
        XCTAssertTrue(lines[paragraph.end - 1].hasPrefix("wraps here."))
        // The renderer writes code figures itself and still gives them a position.
        let figure = try XCTUnwrap(position(of: "<figure", in: page.html))
        XCTAssertEqual(lines[figure.start - 1], "```swift")
        XCTAssertEqual(lines[figure.end - 1], "```")
    }

    func testCRLFDocumentsAreReadLineByLine() throws {
        let crlf = document.replacingOccurrences(of: "\n", with: "\r\n")
        let page = MarkdownRenderer.page(crlf, options: .init(referenceToken: token, sourcePositions: true))
        let lf = MarkdownRenderer.page(document, options: .init(referenceToken: token, sourcePositions: true))
        // The compatibility pass now sees the front matter of a CRLF file, as it does with "\n".
        XCTAssertEqual(page.html, lf.html)
        XCTAssertEqual(page.positionedSource, lf.positionedSource)
        XCTAssertFalse(page.positionedSource?.contains("\r") ?? true)
        XCTAssertEqual(MarkdownRenderer.normalizedLineEndings("a\r\nb\rc\n"), "a\nb\nc\n")
        let unchanged = "no carriage return\n"
        XCTAssertEqual(MarkdownRenderer.normalizedLineEndings(unchanged), unchanged)
    }

    private func position(of tag: String, in html: String, after marker: String? = nil) -> (start: Int, end: Int)? {
        var search = html[...]
        if let marker, let found = html.range(of: marker) { search = html[found.upperBound...] }
        guard let open = search.range(of: tag) else { return nil }
        let rest = search[open.lowerBound...]
        guard let attribute = rest.range(of: "data-sourcepos=\"") else { return nil }
        let value = rest[attribute.upperBound...].prefix { $0 != "\"" }
        let parts = value.split(separator: "-").map { $0.split(separator: ":") }
        guard parts.count == 2, let start = Int(parts[0][0]), let end = Int(parts[1][0]) else { return nil }
        return (start, end)
    }
}
