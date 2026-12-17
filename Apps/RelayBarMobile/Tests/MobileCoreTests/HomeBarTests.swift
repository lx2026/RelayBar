import Foundation
import Testing
@testable import MobileUI

@Test func homeOnlyFollowsDeliberateVerticalDrags() {
  func commits(_ x: CGFloat, _ y: CGFloat, _ end: CGFloat, opening: Bool = true) -> Bool {
    HomeDrag.commits(CGSize(width: x, height: y), predicted: CGSize(width: x, height: end), opening: opening)
  }
  #expect(!commits(0, -10, -120))
  #expect(!commits(90, -80, -100))
  #expect(!commits(0, 100, 130))
  #expect(!commits(0, -36, -56))
  #expect(commits(0, -34, -134))
  #expect(commits(10, -90, -91))
  #expect(commits(0, 95, 120, opening: false))
  #expect(!commits(0, -102, -154, opening: false))
}

@Test func readingBarIgnoresRestoresAndSmallReversals() {
  var state = ReadingDirection()
  var collapsed = false
  func move(_ offset: CGFloat, dragging: Bool = true) -> Bool {
    collapsed = state.update(offset: offset, dragging: dragging, collapsed: collapsed)
    return collapsed
  }
  #expect(!move(650, dragging: false))
  #expect(!move(650))
  #expect(!move(677))
  #expect(move(692))
  #expect(move(688))
  #expect(move(696))
  #expect(move(683))
  #expect(!move(680))
  #expect(!move(0, dragging: false))
  #expect(!move(0))
  #expect(move(50))
  #expect(!move(0))
}
