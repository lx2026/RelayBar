import DocumentReview
import MarkdownRendering
import XCTest

/// The page both readers build for a text file, with RelayBar's and the mobile app's rules for notebooks and tables.
final class DocumentPageBuilderTests: XCTestCase {
    private let palette = ":root{--test:1}"

    private func build(_ text: String, _ kind: DocumentPageBuilder.Kind, asSource: Bool = false,
                       structured: DocumentPageBuilder.StructuredRule = .asText) throws -> DocumentPageBuilder.BuiltPage {
        try DocumentPageBuilder.build(Data(text.utf8), source: text, kind: kind,
                                      options: .init(referenceToken: "t", palette: palette, asSource: asSource,
                                                     sourcePositions: true, structured: structured))
    }

    func testTextJSONAndHTMLPagesKeepTheirMarkup() throws {
        let text = try build("a < b & c", .text)
        XCTAssertEqual(text.html, "<style>" + MarkdownRenderer.stylesheet + palette + "</style><article><pre>a &lt; b &amp; c</pre></article>")
        XCTAssertTrue(text.showsOwnText)
        XCTAssertEqual(try build("<p onclick='x()'>kept</p>", .html).html, "<p onclick='x()'>kept</p>")
        let json = try build(#"{"b":1,"a":[true]}"#, .json)
        XCTAssertTrue(json.formattedJSON)
        XCTAssertFalse(json.showsOwnText)
        XCTAssertEqual(json.html, DocumentPageBuilder.jsonPage(MarkdownRenderer.jsonDocument(try XCTUnwrap(MarkdownRenderer.prettyJSON(Data(#"{"b":1,"a":[true]}"#.utf8)))), palette: palette))
        let broken = try build("{not json", .json)
        XCTAssertTrue(broken.showsOwnText, "JSON that does not parse shows as its own text")
        XCTAssertTrue(try build("# A", .markdown, asSource: true).showsOwnText)
    }

    func testMarkdownCarriesItsOutlinePositionsAndCodeBlocks() throws {
        let page = try build("## One\n\n## Two\n\n## Three\n\n```\nlet x = 1\n```\n", .markdown)
        XCTAssertTrue(page.hasOutline)
        XCTAssertFalse(try build("Just text.", .markdown).hasOutline)
        XCTAssertEqual(page.codeBlocks, ["let x = 1"])
        XCTAssertNotNil(page.positionedSource)
        XCTAssertTrue(page.html.contains(palette))
        let summary = DocumentPageBuilder.summary(of: "# Title\n\nFirst words here.\n## More")
        XCTAssertEqual(summary.wordCount, 7, "Heading marks count as words, as they always have in the mobile history")
        XCTAssertEqual(summary.title, "Title")
        XCTAssertEqual(summary.excerpt, "First words here.")
    }

    func testANotebookOrTableFollowsEachAppsRule() throws {
        let csv = "a,b\n1,2\n"
        let drawn = try build(csv, .table(delimiter: ","), structured: .drawnOrText)
        XCTAssertTrue(drawn.structured && drawn.rendersStructured)
        XCTAssertTrue(drawn.html.hasSuffix("<style>\(palette)</style>"), "RelayBar lays its palette over the drawn page")
        XCTAssertEqual(drawn.positionedSource, csv)
        let mobile = try build(csv, .table(delimiter: ","), structured: .drawn)
        XCTAssertEqual(mobile.html, try StructuredPreview.table(Data(csv.utf8), delimiter: ","), "The mobile app's viewer adds its palette")
        let source = try build(csv, .table(delimiter: ","), asSource: true, structured: .drawnOrText)
        XCTAssertTrue(source.showsOwnText && source.rendersStructured && !source.structured)
        XCTAssertTrue(try build(csv, .table(delimiter: ","), structured: .asText).showsOwnText)
        let refused = try build("{not a notebook", .notebook, structured: .drawnOrText)
        XCTAssertTrue(refused.showsOwnText && !refused.rendersStructured, "RelayBar shows a refused notebook as text")
        XCTAssertThrowsError(try build("{not a notebook", .notebook, structured: .drawn), "The mobile app says it cannot be shown")
    }
}
