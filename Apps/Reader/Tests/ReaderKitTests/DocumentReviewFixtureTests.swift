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
}
