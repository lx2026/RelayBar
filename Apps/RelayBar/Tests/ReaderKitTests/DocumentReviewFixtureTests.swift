import CompositionFixtures
import DocumentReview
import XCTest

final class DocumentReviewFixtureTests: XCTestCase {
  func testRoundTripPreservesTheAnchorAndUnknownFields() throws {
    var file = try CommentsFile(data: DocumentReviewFixture.json)
    let comment = try XCTUnwrap(file.comments.first)
    let mapper = CommentLineMapper(text: DocumentReviewFixture.source, kind: .text)
    XCTAssertEqual(mapper.uniqueLines(of: comment.quote.exact), CommentLineRange(start: 3, end: 3))
    try file.apply(.edit(id: comment.id, body: "Checked."))
    let saved = try CommentsFile(data: file.encoded())
    XCTAssertEqual(saved.comments.first?.body, "Checked.")
    XCTAssertEqual(saved.comments.first?.lines, comment.lines)
    XCTAssertEqual(saved.json["comments"]?.array?.first?["priority"]?.integer, 2)
  }

  /// A file written since comments record their passage's position is read, and the position survives an edit; a file
  /// without one is read as before.
  func testAPositionIsReadAndKeptAndAFileWithoutOneReadsAsBefore() throws {
    var file = try CommentsFile(data: DocumentReviewFixture.positioned)
    let comment = try XCTUnwrap(file.comments.first)
    XCTAssertEqual(comment.position, CommentPosition(start: 8, end: 20, matches: 1, match: 0))
    XCTAssertEqual(comment.quote, CommentQuote(exact: "Revenue grew", prefix: "Results ", suffix: " this quarter."))
    try file.apply(.edit(id: comment.id, body: "Checked."))
    XCTAssertEqual(try CommentsFile(data: file.encoded()).comments.first?.position, comment.position)
    XCTAssertNil(try CommentsFile(data: DocumentReviewFixture.json).comments.first?.position)
  }
}
