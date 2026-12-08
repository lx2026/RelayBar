import DocumentReview
import XCTest
@testable import ReaderKit
@testable import ReaderViews

/// Where the Comment button and the editor go beside a passage, and how tall the editor's field is.
final class CommentPlacementTests: XCTestCase {
  private let button = CGSize(width: 104, height: 26)
  private let card = CGSize(width: CommentEditor.width, height: 150)

  /// A two-line passage: its first line, its last line, and the column's right edge.
  private func passage(edge: CGFloat, top: CGFloat = 300, width: CGFloat? = nil) -> CommentPageReport.Geometry {
    CommentPageReport.Geometry(rect: CGRect(x: 200, y: top, width: 400, height: 48), first: CGRect(x: 380, y: top, width: 220, height: 24),
                               last: CGRect(x: 200, y: top + 24, width: 180, height: 24), edge: edge, width: width)
  }

  private func clear(_ spot: CommentPlacement.Spot, _ size: CGSize, of geometry: CommentPageReport.Geometry,
                     file: StaticString = #filePath, line: UInt = #line) {
    let box = CGRect(origin: spot.origin, size: size)
    let lineAbove = geometry.first.offsetBy(dx: 0, dy: -geometry.first.height)
    XCTAssertFalse(box.intersects(geometry.rect), "covers the passage", file: file, line: line)
    XCTAssertFalse(box.intersects(geometry.first.union(lineAbove)), "covers the line above", file: file, line: line)
  }

  func testInAWideWindowBothSitInTheMarginBesideTheFirstLine() {
    let geometry = passage(edge: 680), view = CGSize(width: 1_200, height: 800)
    let spot = CommentPlacement.spot(for: button, beside: geometry, in: view, alignment: .centredOnFirstLine)
    XCTAssertTrue(spot.inMargin)
    XCTAssertEqual(spot.origin.x, 680 + CommentPlacement.gap)
    XCTAssertEqual(spot.origin.y + button.height / 2, geometry.first.midY)
    clear(spot, button, of: geometry)
    let editor = CommentPlacement.spot(for: card, beside: geometry, in: view, alignment: .topOfFirstLine)
    XCTAssertTrue(editor.inMargin)
    XCTAssertEqual(editor.origin.x, spot.origin.x)
    XCTAssertLessThanOrEqual(abs(editor.origin.y - geometry.first.minY), 6)
    clear(editor, card, of: geometry)
  }

  func testAPassageWiderThanTheColumnPushesTheMarginOut() {
    var geometry = passage(edge: 560)
    geometry.rect.size.width = 500
    let spot = CommentPlacement.spot(for: button, beside: geometry, in: CGSize(width: 1_200, height: 800), alignment: .centredOnFirstLine)
    XCTAssertEqual(spot.origin.x, geometry.rect.maxX + CommentPlacement.gap)
    clear(spot, button, of: geometry)
  }

  func testWithoutAMarginTheyGoBelowThePassage() {
    let geometry = passage(edge: 640), view = CGSize(width: 680, height: 800)
    for (size, alignment) in [(button, CommentPlacement.Alignment.centredOnFirstLine), (card, .topOfFirstLine)] {
      let spot = CommentPlacement.spot(for: size, beside: geometry, in: view, alignment: alignment)
      XCTAssertFalse(spot.inMargin)
      XCTAssertEqual(spot.origin.y, geometry.last.maxY + 6)
      XCTAssertLessThanOrEqual(spot.origin.x + size.width, view.width - CommentPlacement.gap)
      clear(spot, size, of: geometry)
    }
  }

  func testWithNoRoomBelowTheyGoAboveTheLineBefore() {
    let geometry = passage(edge: 640, top: 700), view = CGSize(width: 680, height: 760)
    let spot = CommentPlacement.spot(for: card, beside: geometry, in: view, alignment: .topOfFirstLine)
    XCTAssertFalse(spot.inMargin)
    XCTAssertEqual(spot.origin.y + card.height, geometry.first.minY - geometry.first.height - 6)
    clear(spot, card, of: geometry)
  }

  /// The page's width without its scroll bar bounds the margin, not the view's.
  func testTheScrollBarIsNotMargin() {
    let geometry = passage(edge: 680, width: 680 + CommentEditor.width + 20)
    let spot = CommentPlacement.spot(for: card, beside: geometry, in: CGSize(width: 1_200, height: 800), alignment: .topOfFirstLine)
    XCTAssertFalse(spot.inMargin)
  }

  func testTheFieldGrowsFromTwoLinesToEight() {
    let line = CommentEditorBox.lineHeight, insets = CommentEditorBox.insets
    XCTAssertEqual(CommentEditorBox.height(for: 0, lines: 2...8), 2 * line + insets)
    XCTAssertEqual(CommentEditorBox.height(for: 5 * line + insets, lines: 2...8), 5 * line + insets)
    XCTAssertEqual(CommentEditorBox.height(for: 30 * line, lines: 2...8), 8 * line + insets)
  }
}
