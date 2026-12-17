import HouseStyle
import SwiftUI
import Testing

@testable import MobileUI

@Test func theReaderToolbarOnlyChangesAtLayoutThresholds() {
  let changes = (1...1200).filter { width in
    ReaderLayout(width: CGFloat(width - 1)) != ReaderLayout(width: CGFloat(width))
  }
  #expect(changes == [390, 420, 600, 740, 880, 1000])
  #expect(ReaderLayout(width: 599).compactTools)
  #expect(!ReaderLayout(width: 600).compactTools)
}

@Test func foldingProjectsTheActivePaneWithoutChangingTheSavedSplit() throws {
  let document = Route.document("/notes/day.md")
  let service = Route(kind: "service", path: "http://studio.invalid:6006")
  let folder = Route.folder("/notes")
  var selection = PadSelection()
  selection.compactPath = [folder, document]
  selection.select(service, beside: true)
  selection.resize(0.61)
  let expanded = selection
  let compact = selection.compactPath
  #expect(compact == [folder, document, service])
  selection.compactPath = compact
  #expect(selection == expanded)
  selection.selectedBeside = false
  #expect(selection.compactPath == [folder, document])
  #expect(selection.beside == service)
  selection.selectedBeside = true
  selection.compactPath.removeLast()
  #expect(selection.primary == document && selection.beside == nil)
  #expect(selection.fraction == 0.61)
  selection.back()
  #expect(selection.primary == folder)
  selection.next()
  #expect(selection.primary == document)
}

@Test func compactBackStopsAtStartAndPreservesForwardNavigation() {
  var selection = PadSelection()
  selection.compactBack()
  selection.compactPath = []
  #expect(selection.compactPath.isEmpty)
  selection.select(.folder("/older"), beside: false)
  selection.select(.init(kind: "start", path: ""), beside: false)
  selection.select(.folder("/work"), beside: false)
  selection.select(.document("/work/a.txt"), beside: false)
  #expect(selection.compactPath == [.folder("/work"), .document("/work/a.txt")])
  selection.compactPath = []
  #expect(selection.primary == nil)
  selection.next()
  #expect(selection.primary == .folder("/work"))
  selection.next()
  #expect(selection.primary == .document("/work/a.txt"))
  selection.compactPath.append(.document("/work/b.txt"))
  #expect(selection.primary == .document("/work/b.txt"))
  selection.back()
  #expect(selection.primary == .document("/work/a.txt"))
}

@Test func foldLocksPanesToTheirActualEdgesWithoutChangingPreferredFraction() {
  let size = CGSize(width: 862, height: 633)
  let book = WorkspaceSplit(size: size, division: CGRect(x: 412, y: 0, width: 22, height: 633), accessible: false)
  #expect(book.axis == .horizontal && book.followsFold && !book.adjustable && book.canSplit)
  #expect(book.primary(0.28) == 412)
  #expect(book.primary(0.72, offset: 100) == 412)
  #expect(book.available - book.primary(0.28) == 428)
  let table = WorkspaceSplit(size: size, division: CGRect(x: 0, y: 301, width: 862, height: 18), accessible: false)
  #expect(table.axis == .vertical && table.canSplit && !table.adjustable)
  #expect(table.primary(0.72) == 301)
  #expect(table.available - table.primary(0.72) == 314)
  let open = WorkspaceSplit(size: size, division: nil, accessible: false)
  #expect(open.axis == .horizontal && open.adjustable)
  #expect(open.primary(0.6) == 510)
}

@Test func temporarilyInsufficientSplitSpaceShowsTheFocusedPane() {
  let page = Route.document("/work/report.md")
  let site = Route(kind: "service", path: "http://studio.invalid:6006")
  var selection = PadSelection(primary: page)
  selection.select(site, beside: true)
  let narrow = WorkspaceSplit(size: CGSize(width: 610, height: 420), division: nil, accessible: false)
  let wide = WorkspaceSplit(size: CGSize(width: 860, height: 620), division: nil, accessible: false)
  #expect(narrow.panes(for: selection) == .secondary)
  #expect(wide.panes(for: selection) == .both)
  selection.selectedBeside = false
  #expect(narrow.panes(for: selection) == .primary)
  #expect(selection.primary == page && selection.beside == site)
  #expect(wide.panes(for: selection) == .both)
}

@Test func dividerPreservesUsableWidthsAndMovesFromItsVisiblePosition() {
  let compact = WorkspaceSplit(size: CGSize(width: 750, height: 620), division: nil, accessible: false)
  #expect(compact.primary(0.28) == 320)
  #expect(compact.primary(0.28, offset: 12) == 332)
  #expect(compact.available - compact.primary(0.72) == 320)
  let largeText = WorkspaceSplit(size: CGSize(width: 750, height: 620), division: nil, accessible: true)
  #expect(largeText.primary(0.28) == 360)
  let tall = WorkspaceSplit(size: CGSize(width: 600, height: 810), division: nil, accessible: false)
  #expect(tall.axis == .vertical && tall.canSplit)
  #expect(tall.primary(0.28) == 250)
  let tiny = WorkspaceSplit(size: .zero, division: nil, accessible: false)
  #expect(!tiny.canSplit && !tiny.adjustable && tiny.primary(0.5) == 0)
}

@Test func singlePageControlsFollowTheRailAndAvoidTheKeyboard() {
  let size = CGSize(width: 884, height: 611)
  let fold = CGRect(x: 402, y: -60, width: 28, height: 710)
  let right = MobilePanes(size: size, division: fold)
  let left = MobilePanes(size: size, division: fold, preferLeft: true)
  #expect(right.controls == CGRect(x: 430, y: 0, width: 454, height: 611))
  #expect(left.controls == CGRect(x: 0, y: 0, width: 402, height: 611))
  #expect(right.opposite == left.controls && left.opposite == right.controls)
  let table = CGRect(x: -12, y: 277, width: 940, height: 29)
  for preferLeft in [false, true] {
    let lower = MobilePanes(size: size, division: table, preferLeft: preferLeft)
    #expect(lower.controls == CGRect(x: 0, y: 306, width: 884, height: 305))
    let typing = MobilePanes(size: CGSize(width: 884, height: 464), division: table, preferLeft: preferLeft)
    #expect(typing.controls == lower.opposite)
    #expect(typing.opposite == nil)
  }
}

@Test func aCollapsedPresentationCannotCreateNegativeOrInfiniteFrames() {
  for height: CGFloat in [-32, 0, .infinity, .nan] {
    let panes = MobilePanes(size: CGSize(width: 540, height: height), division: nil)
    #expect(panes.controls == CGRect(x: 0, y: 0, width: 540, height: 0))
    #expect(panes.opposite == nil)
  }
}

@Test func aSinglePageUsesAllOfAnAlreadySeparatedPane() {
  let pane = CGSize(width: 402, height: 611)
  for fold: CGRect? in [nil, .zero, CGRect(x: 402, y: 0, width: 28, height: 611),
                        CGRect(x: -28, y: 0, width: 28, height: 611)] {
    let layout = MobilePanes(size: pane, division: fold, preferLeft: true)
    #expect(layout.controls == CGRect(origin: .zero, size: pane))
    #expect(layout.opposite == nil)
  }
}

@Test func firstConnectionKeepsTheFieldAndActionTogetherAroundTheHinge() throws {
  let size = CGSize(width: 862, height: 633)
  let book = CGRect(x: 411, y: 0, width: 24, height: 633)
  let table = CGRect(x: 0, y: 295, width: 862, height: 25)
  for fold in [book, table] {
    let setup = ConnectionLayout(size: size, division: fold, first: true, accessible: false)
    let illustration = try #require(setup.art)
    #expect(illustration.intersection(fold).isEmpty)
    #expect(setup.form.intersection(fold).isEmpty)
    #expect(setup.form.width >= 320 && setup.form.height >= 300)
    #expect(book == fold ? setup.form.minX == 435 : setup.form.minY == 320)
    let saved = ConnectionLayout(size: size, division: fold, first: false, accessible: true)
    #expect(saved.form == setup.form && saved.art == nil)
  }
  let keyboard = ConnectionLayout(size: CGSize(width: 862, height: 396), division: table,
                                  first: true, accessible: true)
  #expect(keyboard.art == nil && keyboard.form.maxY == table.minY)
  let cover = CGSize(width: 382, height: 678)
  let outer = ConnectionLayout(size: cover, division: nil, first: true, accessible: false)
  #expect(outer.form.size == cover && outer.art == nil)
  let open = ConnectionLayout(size: size, division: nil, first: true, accessible: false)
  #expect(open.art?.width == 431 && open.form.width == 431)
}

@Test func keyboardSuggestionBarDoesNotRecenterTwoColumns() throws {
  let insets = try [1100, 780, 756].map { height in
    let layout = ConnectionLayout(size: CGSize(width: 834, height: height), division: nil,
                                  first: true, accessible: false)
    return try #require(layout.columnInset)
  }
  #expect(Set(insets).count == 1)
  let short = ConnectionLayout(size: CGSize(width: 834, height: 360), division: nil,
                               first: true, accessible: false)
  #expect(short.columnInset == 16)
}

@Test func drawerFitsTheLeadingPaneAndAvoidsTheFold() {
  let size = CGSize(width: 670, height: 860)
  let regular = WorkspaceSplit(size: size, division: nil, accessible: false)
  #expect(regular.drawerBounds(in: size, accessible: false) == CGSize(width: 328, height: 840))
  let book = WorkspaceSplit(size: size, division: CGRect(x: 311, y: 0, width: 32, height: 860), accessible: true)
  #expect(book.drawerBounds(in: size, accessible: true).width == 291)
  let table = WorkspaceSplit(size: size, division: CGRect(x: 0, y: 396, width: 670, height: 27), accessible: false)
  #expect(table.drawerBounds(in: size, accessible: false).height == 376)
  let small = CGSize(width: 310, height: 180)
  #expect(regular.drawerBounds(in: small, accessible: true) == CGSize(width: 290, height: 160))
}
