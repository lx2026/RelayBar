import XCTest

@MainActor
final class FolderInteractionTests: XCTestCase {
  /// Continue on the Start page opens the document in the reader, under iOS itself; its picture is kept with the run.
  func testContinueOpensTheDocumentInTheReader() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Uses the iPad Start page.")
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host"]
    app.launch()
    let open = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "Continue")).firstMatch
    XCTAssertTrue(open.waitForExistence(timeout: 20), app.debugDescription)
    open.tap()
    let page = app.webViews.firstMatch
    XCTAssertTrue(page.waitForExistence(timeout: 30), app.debugDescription)
    XCTAssertTrue(page.staticTexts.firstMatch.waitForExistence(timeout: 30), "the page has words: \(app.debugDescription)")
    // The page is held unseen until it is ready and then fades in, so its words are in it before they can be seen.
    var shot = app.screenshot()
    let shown = expectation(for: NSPredicate { _, _ in
      shot = app.screenshot()
      return Self.hasInk(shot.image)
    }, evaluatedWith: nil)
    wait(for: [shown], timeout: 30)
    let picture = XCTAttachment(screenshot: shot)
    picture.name = "reader"
    picture.lifetime = .keepAlways
    add(picture)
  }

  /// A PDF found by name opens in the reader and its first page is drawn by iOS's own PDF view.
  func testAPDFFoundByNameOpensInTheReader() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Uses the iPad Start page.")
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host"]
    app.launch()
    let field = app.textFields["Find an article, folder or website"]
    XCTAssertTrue(field.waitForExistence(timeout: 20), app.debugDescription)
    field.tap()
    field.typeText("brief")
    let hit = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "brief.pdf")).firstMatch
    XCTAssertTrue(hit.waitForExistence(timeout: 20), app.debugDescription)
    hit.tap()
    var shot = app.screenshot()
    let shown = expectation(for: NSPredicate { _, _ in
      shot = app.screenshot()
      return !field.exists && Self.hasInk(shot.image)
    }, evaluatedWith: nil)
    wait(for: [shown], timeout: 30)
    let picture = XCTAttachment(screenshot: shot)
    picture.name = "pdf"
    picture.lifetime = .keepAlways
    add(picture)
  }

  /// Whether dark marks, as of text, lie in the right half of the picture below the bars, where the page is.
  private static func hasInk(_ image: UIImage) -> Bool {
    guard let cg = image.cgImage, let data = cg.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return false }
    let step = cg.bitsPerPixel / 8
    for y in stride(from: cg.height / 8, to: cg.height / 2, by: 7) {
      for x in stride(from: cg.width / 2, to: cg.width * 9 / 10, by: 7) {
        let at = y * cg.bytesPerRow + x * step
        if Int(bytes[at]) + Int(bytes[at + 1]) + Int(bytes[at + 2]) < 240 { return true }
      }
    }
    return false
  }

  func testFindFolderAndRevealHiddenItemsForOneVisit() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Uses the iPad Start page.")
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host"]
    let device = XCUIDevice.shared
    let originalOrientation = device.orientation
    defer { device.orientation = originalOrientation }
    device.orientation = .portrait
    app.launch()

    func findFolder() {
      let field = app.textFields["Find an article, folder or website"]
      XCTAssertTrue(field.waitForExistence(timeout: 20), app.debugDescription)
      field.tap()
      field.typeText("samples")
      let hit = app.buttons.matching(NSPredicate(
        format: "label CONTAINS %@ AND label CONTAINS %@", "samples", "Return to open")).firstMatch
      XCTAssertTrue(hit.waitForExistence(timeout: 20), app.debugDescription)
      hit.tap()
    }

    findFolder()
    let show = app.buttons["Show 1 hidden item"]
    XCTAssertTrue(show.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertGreaterThanOrEqual(show.frame.height, 44)
    XCTAssertGreaterThanOrEqual(show.frame.width, 44)
    let hiddenFile = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ".catalog")).firstMatch
    XCTAssertFalse(hiddenFile.exists)
    show.tap()
    XCTAssertTrue(hiddenFile.waitForExistence(timeout: 10), app.debugDescription)

    device.orientation = .landscapeLeft
    XCTAssertGreaterThan(app.frame.width, app.frame.height)
    let start = app.buttons["Start"]
    // The window rotates before XCTest updates the sidebar button’s hit coordinates.
    let landscapeRow = expectation(for: NSPredicate { _, _ in
      let frame = start.frame
      return frame.width > 200 && frame.height >= 44 && frame.width > frame.height
    }, evaluatedWith: nil)
    wait(for: [landscapeRow], timeout: 10)
    start.tap()
    findFolder()
    XCTAssertTrue(show.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(hiddenFile.exists)
  }
}
