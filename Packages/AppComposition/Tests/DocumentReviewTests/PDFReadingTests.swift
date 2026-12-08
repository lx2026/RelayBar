import CompositionFixtures
import PDFKit
import XCTest
@testable import DocumentReview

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

  func testFindCountsInReadingOrderAndSteps() throws {
    let reading = try PDFReading(data: PDFFixtures.make())
    XCTAssertEqual(reading.find("harbour"), FindTally(count: 5, position: 1))
    let pages = reading.matches.map { reading.document.index(for: $0.pages[0]) }
    XCTAssertEqual(pages, [0, 0, 0, 1, 2])
    XCTAssertEqual(reading.step(1), FindTally(count: 5, position: 2))
    XCTAssertEqual(reading.step(-1), FindTally(count: 5, position: 1))
    XCTAssertEqual(reading.step(-1), FindTally(count: 5, position: 5), "stepping back from the first wraps to the last")
    XCTAssertEqual(reading.step(1), FindTally(count: 5, position: 1), "and forward from the last to the first")
    XCTAssertEqual(reading.current?.string?.lowercased(), "harbour")
    XCTAssertEqual(reading.find("HÁRBOUR"), FindTally(count: 5, position: 1), "case and accents are ignored, as in a page")
    XCTAssertEqual(reading.find("lighthouse"), FindTally(count: 0, position: 0))
    XCTAssertNil(reading.current)
    XCTAssertEqual(reading.step(1), FindTally(count: 0, position: 0))
    XCTAssertEqual(reading.find(""), FindTally(count: 0, position: 0))
  }

  @MainActor func testTheFindContractAnswersWithATally() throws {
    let find = PDFFind(reading: try PDFReading(data: PDFFixtures.make()))
    var shown: [Int] = []
    find.show = { _, matches, _ in shown.append(matches.count) }
    var replies: [FindReply] = []
    find.find("tides", literal: false) { replies.append($0) }
    find.step(1) { replies.append($0) }
    XCTAssertEqual(replies, [.tally(FindTally(count: 2, position: 1)), .tally(FindTally(count: 2, position: 2))])
    XCTAssertEqual(shown, [2, 2])
  }

  func testALockedPDFIsNamedAndADamagedOneIsNot() throws {
    let locked = PDFFixtures.make(password: "fixture-secret")
    XCTAssertTrue(PDFDocument(data: locked)?.isLocked == true, "the fixture is locked")
    XCTAssertThrowsError(try PDFReading(data: locked)) { XCTAssertEqual($0 as? PDFReadingFailure, .locked) }
    XCTAssertThrowsError(try PDFReading(data: Data("not a pdf".utf8))) { XCTAssertEqual($0 as? PDFReadingFailure, .damaged) }
    XCTAssertEqual(PDFReadingFailure.locked.localizedDescription, "This PDF is protected by a password.")
    XCTAssertNil(PDFReading.searchText(url: try write(locked), maximumCharacters: 100))
    XCTAssertNil(PDFReading.firstPage(url: try write(locked), maxPixels: 64))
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
    let url = try write(PDFFixtures.make())
    let text = try XCTUnwrap(PDFReading.searchText(url: url, maximumCharacters: 10_000))
    XCTAssertTrue(text.contains("Boats returned to the harbour each evening."))
    XCTAssertTrue(text.contains("End of report."))
    XCTAssertEqual(PDFReading.searchText(url: url, maximumCharacters: 12)?.count, 12)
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

  private func write(_ data: Data) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("reading-\(UUID().uuidString).pdf")
    try data.write(to: url)
    addTeardownBlock { try? FileManager.default.removeItem(at: url) }
    return url
  }
}
