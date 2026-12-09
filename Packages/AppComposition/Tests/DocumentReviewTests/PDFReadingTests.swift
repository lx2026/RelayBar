import AppKit
import CompositionFixtures
import PDFKit
import XCTest
@testable import DocumentReview
import MarkdownRendering

/// How long the main actor went between ticks while a test ran.
@MainActor private final class MainTicks {
  var ticking = true
  var ticks = 0
  var longest: Duration = .zero
}

/// Polls `condition` on the main actor until it holds or `seconds` pass.
@MainActor private func waitUntil(seconds: Double, failing message: String, _ condition: () -> Bool) async throws {
  let deadline = ContinuousClock.now + .seconds(seconds)
  while !condition() {
    guard ContinuousClock.now < deadline else { XCTFail(message); return }
    try await Task.sleep(for: .milliseconds(5))
  }
}

/// The shared reader of PDFs, with no window: pages, outline, find, a page's text, the first page and a lock (Task 118).
final class PDFReadingTests: XCTestCase {
  func testPagesTextAndOutline() throws {
    let reading = try PDFReading(data: PDFFixtures.make())
    XCTAssertEqual(reading.pageCount, 3)
    XCTAssertTrue(reading.text(page: 1).contains("Tides at the Harbour rose by a metre."))
    XCTAssertEqual(reading.text(page: 9), "")
    XCTAssertEqual(reading.outline.map(\.title), ["Harbour report", "Tides", "Weather"])
    XCTAssertEqual(reading.outline.map(\.level), [1, 2, 1])
    XCTAssertEqual(reading.outline.map(\.page), [0, 1, 2])
  }

  func testNoOutlineIsEmpty() throws {
    XCTAssertEqual(try PDFReading(data: PDFFixtures.pages(5)).outline, [])
    XCTAssertEqual(try PDFReading(data: PDFFixtures.pages(5)).pageCount, 5)
  }

  @MainActor func testFindCountsInReadingOrderAndSteps() async throws {
    let reading = try PDFReading(data: PDFFixtures.make())
    let found1 = try await reading.find("harbour")
    XCTAssertEqual(found1, FindTally(count: 5, position: 1))
    let pages = reading.matches.map { reading.document.index(for: $0.pages[0]) }
    XCTAssertEqual(pages, [0, 0, 0, 1, 2])
    XCTAssertEqual(reading.step(1), FindTally(count: 5, position: 2))
    XCTAssertEqual(reading.step(-1), FindTally(count: 5, position: 1))
    XCTAssertEqual(reading.step(-1), FindTally(count: 5, position: 5), "stepping back from the first wraps to the last")
    XCTAssertEqual(reading.step(1), FindTally(count: 5, position: 1), "and forward from the last to the first")
    XCTAssertEqual(reading.current?.string?.lowercased(), "harbour")
    let found2 = try await reading.find("HÁRBOUR")
    XCTAssertEqual(found2, FindTally(count: 5, position: 1), "case and accents are ignored, as in a page")
    let found3 = try await reading.find("lighthouse")
    XCTAssertEqual(found3, FindTally(count: 0, position: 0))
    XCTAssertNil(reading.current)
    XCTAssertEqual(reading.step(1), FindTally(count: 0, position: 0))
    let found4 = try await reading.find("")
    XCTAssertEqual(found4, FindTally(count: 0, position: 0))
  }

  @MainActor func testTheFindContractAnswersWithATally() async throws {
    let find = PDFFind(reading: try PDFReading(data: PDFFixtures.make()))
    var shown: [Int] = []
    find.show = { _, matches, _ in shown.append(matches.count) }
    var replies: [FindReply] = []
    find.find("tides", literal: false) { replies.append($0) }
    let deadline = ContinuousClock.now + .seconds(10)
    while replies.isEmpty, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
    find.step(1) { replies.append($0) }
    XCTAssertEqual(replies, [.tally(FindTally(count: 2, position: 1)), .tally(FindTally(count: 2, position: 2))])
    XCTAssertEqual(shown, [2, 2])
  }

  /// Find on a long PDF runs off the main thread: the main actor keeps ticking while a one-letter query is answered,
  /// a query overtaken by the next keystroke never answers, the count stops at the find's limit, and leaving the file
  /// cancels the search.
  @MainActor func testFindOnALongPDFLeavesTheMainThreadFreeAndAnswersOnlyTheLatestQuery() async throws {
    let reading = try PDFReading(data: PDFFixtures.long(400))
    let find = PDFFind(reading: reading)
    var replies: [FindReply] = []
    let clock = MainTicks()
    let ticker = Task { @MainActor in
      var last = ContinuousClock.now
      while clock.ticking {
        try? await Task.sleep(for: .milliseconds(2))
        let now = ContinuousClock.now
        clock.longest = max(clock.longest, now - last)
        last = now
      }
    }
    try await Task.sleep(for: .milliseconds(20))
    find.find("t", literal: false) { replies.append($0) }
    find.find("e", literal: false) { replies.append($0) }
    let deadline = ContinuousClock.now + .seconds(60)
    while replies.isEmpty, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
    try await Task.sleep(for: .milliseconds(200))
    clock.ticking = false
    await ticker.value
    let longest = clock.longest
    print("PDF-FIND longest main-actor gap during a one-letter find on 400 pages: \(longest)")
    XCTAssertEqual(replies, [.tally(FindTally(count: FindTally.limit, position: 1))],
                   "only the latest query answers, and its count stops at the limit")
    XCTAssertEqual(reading.matches.count, FindTally.limit)
    XCTAssertEqual(reading.current?.string?.lowercased(), "e")
    XCTAssertLessThan(longest, .milliseconds(250), "the main actor was blocked for \(longest)")
    // Leaving the file cancels a search under way: it never answers.
    replies = []
    find.find("a", literal: false) { replies.append($0) }
    find.cancel()
    try await Task.sleep(for: .seconds(2))
    XCTAssertEqual(replies, [])
  }

  /// Marking a find's matches on the document on show never takes more than one page and `PDFReading.sliceMatches`
  /// matches in one turn of the main actor, whether the query occurs once per page (a running header), once in the
  /// whole document, or thousands of times; other main-actor work runs between every two slices. Counted, not timed.
  @MainActor func testMarkingMatchesTakesASmallBoundedSliceOfTheMainActorAtATime() async throws {
    let data = PDFFixtures.long(400)
    for (query, expected) in [("page", 400), ("page 400", 1), ("e", FindTally.limit)] {
      let reading = try PDFReading(data: data)
      var slices: [(pages: Int, matches: Int, ticks: Int)] = []
      let clock = MainTicks()
      reading.sliced = { slices.append(($0, $1, clock.ticks)) }
      // The ticker and the search are both children of this test, so a waiter that raises the test's priority raises
      // both alike; a ticker in a task of its own stays behind an escalated search and misses its turns.
      let tally = try await withThrowingTaskGroup(of: FindTally?.self) { group in
        group.addTask { @MainActor in
          while clock.ticking { clock.ticks += 1; await Task.yield() }
          return nil
        }
        group.addTask { @MainActor in
          defer { clock.ticking = false }
          return try await reading.find(query)
        }
        var tally: FindTally?
        for try await value in group where value != nil { tally = value }
        return try XCTUnwrap(tally)
      }
      XCTAssertEqual(tally.count, expected, query)
      XCTAssertEqual(slices.reduce(0) { $0 + $1.matches }, expected, query)
      XCTAssertLessThanOrEqual(slices.map(\.pages).max() ?? 0, 1, "\(query): one page's text read at a time")
      XCTAssertLessThanOrEqual(slices.map(\.matches).max() ?? 0, PDFReading.sliceMatches, query)
      for (before, after) in zip(slices, slices.dropFirst()) {
        XCTAssertGreaterThan(after.ticks, before.ticks, "\(query): other main-actor work ran between slices")
      }
    }
  }

  /// Return while a search runs is not lost: when the search answers, a step forward goes to the first match and a
  /// step back to the last, as on a page, and the step's reply carries the count. The marks of the query before go as
  /// the search starts, as the bar's count does.
  @MainActor func testAStepAskedForWhileTheSearchRunsIsAppliedWhenItAnswers() async throws {
    let reading = try PDFReading(data: PDFFixtures.long(400))
    let find = PDFFind(reading: reading)
    var marks: [Int] = []
    find.show = { _, matches, _ in marks.append(matches.count) }
    // "Page 1", "Page 10" to "Page 19" and "Page 100" to "Page 199".
    for (round, (delta, position)) in [(1, 1), (-1, 111), (1, 1)].enumerated() {
      marks = []
      var found: [FindReply] = [], stepped: [FindReply] = []
      find.find("page 1", literal: false) { found.append($0) }
      XCTAssertEqual(marks, round == 0 ? [] : [0], "the marks before go as the search starts")
      find.step(delta) { stepped.append($0) }
      XCTAssertEqual(stepped, [], "the step waits for the search")
      try await waitUntil(seconds: 30, failing: "the step is answered") { !stepped.isEmpty }
      XCTAssertEqual(stepped, [.tally(FindTally(count: 111, position: position))])
      XCTAssertEqual(found, stepped)
      XCTAssertEqual(reading.position, position)
      XCTAssertEqual(marks, round == 0 ? [111] : [0, 111])
    }
  }

  /// The pages' text read for one query is kept for the next, also when the next keystroke cancelled the query that
  /// read it, and only up to its bound; a search past the bound still finds every match.
  @MainActor func testPageTextReadForOneQueryIsKeptForTheNext() async throws {
    let data = PDFFixtures.long(400)
    let reading = try PDFReading(data: data)
    let find = PDFFind(reading: reading)
    var replies: [FindReply] = []
    find.find("nowhere", literal: false) { replies.append($0) }
    try await waitUntil(seconds: 30, failing: "some pages are read") { reading.text.reads.value >= 20 }
    find.find("page 399", literal: false) { replies.append($0) }
    try await waitUntil(seconds: 30, failing: "the next query answers") { !replies.isEmpty }
    XCTAssertEqual(replies, [.tally(FindTally(count: 1, position: 1))])
    XCTAssertEqual(reading.text.reads.value, 400, "no page read twice across a cancelled query")
    find.find("tides", literal: false) { replies.append($0) }
    try await waitUntil(seconds: 30, failing: "a third query answers") { replies.count == 2 }
    XCTAssertEqual(reading.text.reads.value, 400, "each page read once")
    let bounded = PDFTextIndex(data: data, keeps: 10_000)
    let matches = try await bounded.matches("page 1", limit: FindTally.limit)
    XCTAssertEqual(matches.count, 111)
    let kept = await bounded.keptLength
    XCTAssertLessThanOrEqual(kept, 10_000)
    XCTAssertGreaterThan(kept, 0)
    let keptPages = await bounded.keptPages
    XCTAssertLessThan(keptPages, 400)
    let again = try await bounded.matches("page 2", limit: FindTally.limit)
    XCTAssertEqual(again.count, 111)
    XCTAssertEqual(bounded.reads.value, 800 - keptPages, "pages past the bound are read again, those within it are not")
  }

  /// A viewer can wait until PDFKit has drawn the page on show: in a view, in a hidden window, it is drawn; with no
  /// view it never is, and the wait ends at its bound.
  @MainActor func testAViewerKnowsWhenThePageOnShowIsDrawn() async throws {
    let reading = try PDFReading(data: PDFFixtures.make())
    let first = try XCTUnwrap(reading.document.page(at: 0))
    XCTAssertFalse(reading.isDrawn(first))
    let started = ContinuousClock.now
    let unseen = await reading.waitUntilDrawn(first, timeout: .milliseconds(150))
    XCTAssertFalse(unseen, "with no view the page is not drawn")
    XCTAssertGreaterThanOrEqual(ContinuousClock.now - started, .milliseconds(150))
    let view = PDFView(frame: NSRect(x: 0, y: 0, width: 700, height: 600))
    view.autoScales = true
    let window = QuietWindow(size: NSSize(width: 700, height: 600))
    window.contentView = view
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    view.document = reading.document
    let drawn = await reading.waitUntilDrawn(first, timeout: .seconds(5))
    XCTAssertTrue(drawn, "the first page is drawn in the view")

    // A page drawn and on screen ends the wait at once, as build 44's wait did. Off screen, a draw nobody sees does
    // not; the wait ends within one poll of the view being in a window again, so no path a person can see waits longer.
    var start = ContinuousClock.now
    let onScreen = await reading.waitUntilDrawn(first, timeout: .seconds(5)) { true }
    XCTAssertTrue(onScreen)
    XCTAssertLessThan(ContinuousClock.now - start, .milliseconds(50))
    var shown = false
    Task { @MainActor in try? await Task.sleep(for: .milliseconds(100)); shown = true }
    start = ContinuousClock.now
    let back = await reading.waitUntilDrawn(first, timeout: .seconds(5)) { shown }
    XCTAssertTrue(back)
    XCTAssertGreaterThanOrEqual(ContinuousClock.now - start, .milliseconds(100))
    XCTAssertLessThan(ContinuousClock.now - start, .milliseconds(1_000), "it ends as soon as the view is shown")
  }

  func testALockedPDFIsNamedAndADamagedOneIsNot() throws {
    let locked = PDFFixtures.make(password: "fixture-secret")
    XCTAssertTrue(PDFDocument(data: locked)?.isLocked == true, "the fixture is locked")
    XCTAssertThrowsError(try PDFReading(data: locked)) { XCTAssertEqual($0 as? PDFReadingFailure, .locked) }
    XCTAssertThrowsError(try PDFReading(data: Data("not a pdf".utf8))) { XCTAssertEqual($0 as? PDFReadingFailure, .damaged) }
    XCTAssertEqual(PDFReadingFailure.locked.localizedDescription, "This PDF is protected by a password.")
    XCTAssertNil(try PDFReading.searchText(data: locked, maximumCharacters: 100))
    XCTAssertNil(PDFReading.firstPage(url: try write(locked), maxPixels: 64))
  }

  /// A link on a page is found where it is drawn, from bytes, so a view can refuse its own long press there; plain text
  /// and the margins are not links.
  func testALinkIsFoundWhereItIsOnThePage() throws {
    let reading = try PDFReading(data: PDFFixtures.make(link: URL(string: "https://example.com/report")!))
    let page = try XCTUnwrap(reading.document.page(at: 0))
    XCTAssertTrue(PDFReading.isLink(at: CGPoint(x: 100, y: 610), on: page), "the link's rectangle")
    XCTAssertFalse(PDFReading.isLink(at: CGPoint(x: 100, y: 300), on: page), "text below it")
    XCTAssertFalse(PDFReading.isLink(at: CGPoint(x: 5, y: 5), on: page), "the margin")
    let plain = try XCTUnwrap(try PDFReading(data: PDFFixtures.make()).document.page(at: 0))
    XCTAssertFalse(PDFReading.isLink(at: CGPoint(x: 100, y: 610), on: plain))
    let actions = try XCTUnwrap(try PDFReading(data: PDFFixtures.actions()).document.page(at: 0))
    let links = actions.annotations.filter { $0.type == "Link" }
    XCTAssertFalse(links.isEmpty)
    for link in links { XCTAssertTrue(PDFReading.isLink(at: CGPoint(x: link.bounds.midX, y: link.bounds.midY), on: actions)) }
  }

  func testTheFirstPageAsAPicture() throws {
    let reading = try PDFReading(data: PDFFixtures.make())
    let image = try XCTUnwrap(reading.firstPage(maxPixels: 200))
    XCTAssertEqual(image.height, 200)
    XCTAssertEqual(image.width, 155)
    let fromFile = try XCTUnwrap(PDFReading.firstPage(url: try write(PDFFixtures.make()), maxPixels: 100))
    XCTAssertEqual(fromFile.height, 100)
  }

  func testSearchTextIsBounded() throws {
    let data = PDFFixtures.make()
    let text = try XCTUnwrap(try PDFReading.searchText(data: data, maximumCharacters: 10_000))
    XCTAssertTrue(text.contains("Boats returned to the harbour each evening."))
    XCTAssertTrue(text.contains("End of report."))
    XCTAssertEqual(try PDFReading.searchText(data: data, maximumCharacters: 12)?.count, 12)
  }

  func testLinksAreKeptForTheAppToAskAboutAndOtherActionsGo() throws {
    let data = PDFFixtures.make(link: URL(string: "https://example.com/report")!)
    let document = try XCTUnwrap(PDFDocument(data: data))
    let page = try XCTUnwrap(document.page(at: 0))
    let launch = PDFAnnotation(bounds: CGRect(x: 0, y: 0, width: 10, height: 10), forType: .link, withProperties: nil)
    launch.action = PDFActionNamed(name: .print)
    page.addAnnotation(launch)
    let remote = PDFAnnotation(bounds: CGRect(x: 20, y: 0, width: 10, height: 10), forType: .link, withProperties: nil)
    remote.action = PDFActionRemoteGoTo(pageIndex: 0, at: .zero, fileURL: URL(fileURLWithPath: "/tmp/other.pdf"))
    page.addAnnotation(remote)
    let reset = PDFAnnotation(bounds: CGRect(x: 40, y: 0, width: 10, height: 10), forType: .link, withProperties: nil)
    reset.action = PDFActionResetForm()
    page.addAnnotation(reset)
    let next = PDFAnnotation(bounds: CGRect(x: 60, y: 0, width: 10, height: 10), forType: .link, withProperties: nil)
    next.action = PDFActionNamed(name: .nextPage)
    page.addAnnotation(next)
    PDFReading.neutralize(document)
    let actions = page.annotations.map(\.action)
    XCTAssertEqual((actions[0] as? PDFActionURL)?.url?.absoluteString, "https://example.com/report")
    XCTAssertNil(actions[1], "printing is not an action a PDF may take")
    XCTAssertEqual((actions[2] as? PDFActionURL)?.url?.path, "/tmp/other.pdf", "a link to another file becomes a link the app asks about")
    XCTAssertNil(actions[3])
    XCTAssertEqual((actions[4] as? PDFActionNamed)?.name, .nextPage)
  }

  /// A PDF assembled by hand with a URI, a GoToR to another file, a Launch, a JavaScript and a SubmitForm link and a
  /// JavaScript OpenAction, parsed from its real bytes. What PDFKit exposes, as observed on this Mac: the URI as a URL
  /// action; the GoToR as a remote go-to whose file URL is nil, the file being relative (opened from bytes or from a
  /// URL alike); the Launch as a URL action with no URL; JavaScript and SubmitForm as plain actions of those types;
  /// and the OpenAction not at all, as PDFKit has no API for a document's open action and runs none.
  func testEveryActionAHostilePDFCarriesIsExposedAsObservedAndNoneIsLeftToRun() throws {
    let data = PDFFixtures.actions()
    let raw = try XCTUnwrap(PDFDocument(data: data))
    let rawActions = try XCTUnwrap(raw.page(at: 0)).annotations.map(\.action)
    XCTAssertEqual(rawActions.map { $0?.type }, PDFFixtures.actionKinds, "each action is parsed, in order")
    XCTAssertEqual((rawActions[0] as? PDFActionURL)?.url?.absoluteString, "https://example.com/uri")
    XCTAssertTrue(rawActions[1] is PDFActionRemoteGoTo)
    XCTAssertNil(rawActions[1]?.value(forKey: "URL"), "observed: a relative GoToR has no file URL")
    XCTAssertTrue(rawActions[2] is PDFActionURL, "observed: a Launch comes as a URL action")
    XCTAssertNil((rawActions[2] as? PDFActionURL)?.url, "observed: with no URL")
    XCTAssertEqual(rawActions[3].map { String(describing: type(of: $0)) }, "PDFAction", "observed: JavaScript is a plain action")
    XCTAssertEqual(rawActions[4].map { String(describing: type(of: $0)) }, "PDFAction", "observed: SubmitForm is a plain action")
    XCTAssertEqual(raw.documentAttributes?.count ?? 0, 0, "observed: nothing of the OpenAction is exposed")

    let file = try write(data)
    let fromURL = try XCTUnwrap(PDFDocument(url: file))
    let resolved = try XCTUnwrap(fromURL.page(at: 0)).annotations[1].action?.value(forKey: "URL") as? URL
    XCTAssertEqual(resolved?.lastPathComponent, "other.pdf", "observed: opened from a URL, the GoToR is resolved beside it")
    XCTAssertEqual(resolved?.isFileURL, true)

    for (way, reading) in [("bytes", try PDFReading(data: data)), ("URL", try PDFReading(url: file))] {
      let actions = try XCTUnwrap(reading.document.page(at: 0)).annotations.map(\.action)
      XCTAssertEqual(actions.count, 5)
      XCTAssertEqual((actions[0] as? PDFActionURL)?.url?.absoluteString, "https://example.com/uri",
                     "from \(way), the web link stays, for the app to take as a link in a host's page")
      let other = (actions[1] as? PDFActionURL)?.url
      if way == "bytes" {
        XCTAssertNil(actions[1], "from bytes, a GoToR with no file is taken away")
      } else {
        XCTAssertEqual(other?.isFileURL, true, "from a URL, the GoToR becomes a plain link to the file")
        XCTAssertFalse(ReaderLinkNotice.externalSchemes.contains(other?.scheme ?? ""), "which the link rule refuses")
      }
      for (kind, action) in zip(PDFFixtures.actionKinds, actions).dropFirst(2) {
        XCTAssertNil(action, "from \(way), \(kind) is taken away")
      }
      // Nothing left can run: only a link to an address, which the app takes by its rule.
      for action in actions.compactMap({ $0 }) {
        XCTAssertTrue(action is PDFActionURL && action.type == "URI", "from \(way), \(action.type) is left")
      }
    }
  }

  private func write(_ data: Data) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("reading-\(UUID().uuidString).pdf")
    try data.write(to: url)
    addTeardownBlock { try? FileManager.default.removeItem(at: url) }
    return url
  }
}

/// The fit both apps use for a PDF view; the mobile app keeps PDFKit's own paper around the pages.
@MainActor final class PDFFitTests: XCTestCase {
  func testAFitWithPDFKitsMarginsFillsTheWidthAndForgetsTheZoomBefore() throws {
    let view = PDFView(frame: NSRect(x: 0, y: 0, width: 390, height: 700))
    view.displayMode = .singlePageContinuous
    view.document = PDFDocument(data: PDFFixtures.make())
    let fit = PDFFit(margins: nil)
    XCTAssertTrue(fit.reset(view, width: 390))
    let insets = view.pageBreakMargins
    let fitted = try XCTUnwrap(fit.fitted)
    XCTAssertEqual(fitted * (612 + insets.left + insets.right), 390, accuracy: 0.01, "the page and its paper fill the width")
    XCTAssertEqual(view.scaleFactor, fitted, accuracy: 0.0001)
    XCTAssertFalse(view.autoScales)
    XCTAssertEqual(view.minScaleFactor, fitted / 4, accuracy: 0.0001)
    XCTAssertEqual(view.maxScaleFactor, 8, accuracy: 0.0001)

    XCTAssertTrue(fit.refit(view, width: 820))
    XCTAssertEqual(view.scaleFactor, 820 / (612 + insets.left + insets.right), accuracy: 0.001, "a wider view fits again")
    view.scaleFactor *= 1.5
    XCTAssertTrue(fit.isZoomed(view))
    let zoomed = view.scaleFactor
    fit.refit(view, width: 390)
    XCTAssertEqual(view.scaleFactor, zoomed, accuracy: 0.0001, "a pinched PDF keeps its zoom when the width changes")
    XCTAssertEqual(PDFPlace(view, fit: fit)?.scale ?? 0, zoomed, accuracy: 0.0001, "and keeps it when read again")

    view.document = PDFDocument(data: PDFFixtures.make())
    fit.reset(view, width: 390)
    XCTAssertEqual(view.scaleFactor, fitted, accuracy: 0.0001, "the next PDF opens fitted")
    XCTAssertNil(PDFPlace(view, fit: fit)?.scale, "a fitted PDF read again is fitted again")
  }

  func testNothingIsFittedWithoutADocumentOrAWidth() {
    let view = PDFView(frame: .zero)
    let fit = PDFFit(margins: .reader)
    XCTAssertFalse(fit.reset(view, width: 600), "no document")
    view.document = PDFDocument(data: PDFFixtures.make())
    XCTAssertFalse(fit.reset(view, width: 0), "no width yet")
    XCTAssertNil(fit.fitted)
  }
}
