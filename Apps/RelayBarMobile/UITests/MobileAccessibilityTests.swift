import XCTest

/// Each route is local. Accessibility Inspector can examine the screens without a saved host.
@MainActor final class MobileAccessibilityTests: XCTestCase {
  private func audit(_ name: String, in app: XCUIApplication, whenReady ready: XCUIElement) throws {
    guard ready.wait(for: \.isHittable, toEqual: true, timeout: 20) else {
      XCTFail("Couldn't reach " + name)
      return
    }
    try XCTContext.runActivity(named: name) { _ in
      let picture = XCTAttachment(screenshot: app.screenshot())
      picture.name = "audit-" + name.lowercased().replacingOccurrences(of: " ", with: "-")
      picture.lifetime = .keepAlways
      add(picture)
      // Audit the interaction tree. Separate appearance and text-size tests check the rendered layout.
      try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription, .trait])
    }
  }

  func testWelcomeAndGuide() throws {
    let app = XCUIApplication()
    app.launchArguments = ["--demo-empty"]
    app.launch()
    let examples = app.buttons["Connection examples"]
    try audit("Welcome", in: app, whenReady: examples)
    examples.tap()
    let setup = app.buttons["Set up a Mac"]
    try audit("Connection examples", in: app, whenReady: setup)
    setup.tap()
    let example = app.staticTexts["Example address, alex at studio dot local"]
    try audit("Mac setup", in: app, whenReady: example)
    let help = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Having trouble?'")).firstMatch
    if !help.isHittable { example.swipeUp() }
    XCTAssertTrue(help.wait(for: \.isHittable, toEqual: true, timeout: 8))
  }

  func testReadingCardAtAccessibilitySizes() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host"]
    app.launch()
    let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Evaluation summary'")).firstMatch
    XCTAssertTrue(card.waitForExistence(timeout: 20))
    let standard = card.frame.height
    app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    app.launch()
    XCTAssertTrue(card.waitForExistence(timeout: 20))
    let image = XCTAttachment(screenshot: app.screenshot())
    image.name = "accessible-home"
    image.lifetime = .keepAlways
    add(image)
    XCTAssertTrue(card.label.contains("At Results"), card.label)
    XCTAssertTrue(card.label.contains("report.md"), card.label)
    if UIDevice.current.userInterfaceIdiom == .pad {
      let search = app.textFields["Find an article, folder or website"]
      XCTAssertTrue(search.exists)
      let screen = app.buttons["Open Screen"]
      XCTAssertTrue(screen.isHittable)
      XCTAssertGreaterThanOrEqual(screen.frame.height, 44 - 0.001)
      XCTAssertLessThanOrEqual(screen.frame.maxY + 8, search.frame.minY)
      XCTAssertLessThanOrEqual(app.staticTexts["start.title"].frame.maxY, search.frame.minY)
      XCTAssertLessThanOrEqual(search.frame.maxY, card.frame.minY)
    } else {
      let search = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Search,'")).firstMatch
      XCTAssertTrue(search.isHittable)
      XCTAssertTrue(search.label.contains("Open a path, port or host"))
      let target = search.frame
      if target.minX >= card.frame.maxX || target.maxX <= card.frame.minX {
        // On the Duo rail, XCTest can report the glyph instead of its tap target.
        let screen = app.buttons["Open Screen"].frame
        XCTAssertEqual(target.midX, screen.midX, accuracy: 2)
        XCTAssertGreaterThanOrEqual(abs(target.midY - screen.midY), 44 - 0.001)
      } else {
        XCTAssertLessThanOrEqual(target.maxY, card.frame.minY)
        XCTAssertGreaterThanOrEqual(target.height, 44 - 0.001)
      }
    }
    let host = app.buttons["Switch host"]
    XCTAssertTrue(host.isHittable)
    XCTAssertGreaterThanOrEqual(host.frame.height, 44)
    XCTAssertTrue((host.value as? String)?.contains("Connected") == true)
    XCTAssertGreaterThan(card.frame.height, standard)
    XCTAssertGreaterThanOrEqual(card.frame.minX, app.frame.minX)
    XCTAssertLessThanOrEqual(card.frame.maxX, app.frame.maxX)
    XCTAssertFalse(card.frame.intersects(app.buttons["Open Screen"].frame))
  }

  func testSearchKeysOnIPad() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host"]
    app.launch()
    let field = app.textFields["Find an article, folder or website"]
    XCTAssertTrue(field.waitForExistence(timeout: 20))
    for key in ["k", "o"] {
      app.typeKey(key, modifierFlags: .command)
      XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
      app.typeText("report")
      XCTAssertEqual(field.value as? String, "report")
      app.buttons["Cancel"].tap()
      XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 8))
    }
  }

  func testScreenSetup() throws {
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host", "--demo-vnc-logins"]
    app.launch()
    let screen = app.buttons["Open Screen"]
    try audit("Home", in: app, whenReady: screen)
    screen.tap()
    try audit("Screen Sharing", in: app, whenReady: app.secureTextFields["Mac password"])
    let title = app.navigationBars.buttons.matching(NSPredicate(format: "label CONTAINS 'Screen Sharing'")).firstMatch
    title.tap()
    app.buttons["Amazon DCV"].tap()
    try audit("Amazon DCV", in: app, whenReady: app.textFields["DCV address"])
  }
}
