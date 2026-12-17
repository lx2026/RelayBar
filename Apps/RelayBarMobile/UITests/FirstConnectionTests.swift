import XCTest

@MainActor
final class FirstConnectionTests: XCTestCase {
  private func capture(_ name: String, in app: XCUIApplication) {
    let image = XCTAttachment(screenshot: app.screenshot())
    image.name = name
    image.lifetime = .keepAlways
    add(image)
  }

  private func revealTrust(_ button: XCUIElement, in app: XCUIApplication) {
    XCTAssertTrue(button.waitForExistence(timeout: 12), app.debugDescription)
    // In a short pane the host key and sign-in choices come before the decision.
    if !button.isHittable { app.swipeUp() }
    XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 6), app.debugDescription)
  }

  func testOpenFolderFromFirstAddress() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-empty"]
    app.launch()
    let field = app.textFields["SSH host"]
    XCTAssertTrue(field.wait(for: \.isHittable, toEqual: true, timeout: 20))
    field.tap()
    _ = app.keyboards.firstMatch.waitForExistence(timeout: 4)
    field.typeText("reader@studio:/runs/poster-study/samples" + XCUIKeyboardKey.return.rawValue)
    let trust = app.buttons["Trust and connect"]
    revealTrust(trust, in: app)
    capture("trust", in: app)
    trust.tap()
    let item = app.buttons.matching(NSPredicate(format: "label CONTAINS 'grid-0032.png'")).firstMatch
    XCTAssertTrue(item.waitForExistence(timeout: 12), app.debugDescription)
    capture("address-opened-folder", in: app)
    let menu = app.buttons["Folder menu"]
    XCTAssertTrue(menu.wait(for: \.isHittable, toEqual: true, timeout: 8), app.debugDescription)
    let home = app.buttons["workspace.homeBar"]
    guard home.exists else { return } // The wide iPad bar exposes Sort directly.
    XCTAssertFalse(menu.frame.intersects(home.frame))
    menu.tap()
    let sortName = app.buttons["Name"]
    XCTAssertTrue(sortName.wait(for: \.isHittable, toEqual: true, timeout: 5), app.debugDescription)
    XCTAssertTrue(app.buttons["Filter by name"].exists)
    capture("folder-actions", in: app)
    sortName.tap()
    XCTAssertTrue(sortName.waitForNonExistence(timeout: 5))
    let first = app.buttons.matching(NSPredicate(format: "label CONTAINS 'grid-0030.png'")).firstMatch
    let last = app.buttons.matching(NSPredicate(format: "label CONTAINS 'grid-0032.png'")).firstMatch
    let ordered = expectation(for: NSPredicate { _, _ in first.frame.minY < last.frame.minY }, evaluatedWith: first)
    wait(for: [ordered], timeout: 6)
    menu.tap()
    // The rail menu can expose its items while it is still moving into place.
    let filterAction = app.buttons["Filter by name"]
    XCTAssertTrue(sortName.wait(for: \.isSelected, toEqual: true, timeout: 5), app.debugDescription)
    XCTAssertTrue(filterAction.wait(for: \.isHittable, toEqual: true, timeout: 5), app.debugDescription)
    filterAction.tap()
    XCTAssertTrue(filterAction.waitForNonExistence(timeout: 5), app.debugDescription)
    let filter = app.textFields["Filter folder"]
    let ready = filter.wait(for: \.isHittable, toEqual: true, timeout: 5)
    capture("folder-filter", in: app)
    XCTAssertTrue(ready, app.debugDescription)
    filter.tap()
    filter.typeText("0032")
    XCTAssertTrue(first.waitForNonExistence(timeout: 5))
    XCTAssertTrue(last.exists)
    app.buttons["Clear folder filter"].tap()
    XCTAssertTrue(first.waitForExistence(timeout: 5))
  }

  #if targetEnvironment(simulator)
  func testLargeTextPasswordReturnOpensRequestedFolder() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-empty", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
    app.launch()
    let field = app.textFields["SSH host"]
    XCTAssertTrue(field.wait(for: \.isHittable, toEqual: true, timeout: 20), app.debugDescription)
    field.tap()
    _ = app.keyboards.firstMatch.waitForExistence(timeout: 4)
    field.typeText("reader@studio:/runs/poster-study/samples" + XCUIKeyboardKey.return.rawValue)

    let method = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Password'")).firstMatch
    XCTAssertTrue(method.waitForExistence(timeout: 12), app.debugDescription)
    if !method.isHittable { app.swipeUp() }
    XCTAssertTrue(method.wait(for: \.isHittable, toEqual: true, timeout: 6), app.debugDescription)
    method.tap()
    let trust = app.buttons["Trust and connect"]
    revealTrust(trust, in: app)
    capture("large-trust", in: app)
    trust.tap()

    let password = app.secureTextFields["Password"]
    XCTAssertTrue(password.wait(for: \.isHittable, toEqual: true, timeout: 12), app.debugDescription)
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertEqual(app.switches["Keep on this device"].value as? String, "0")
    capture("large-password", in: app)
    password.typeText("example" + XCUIKeyboardKey.return.rawValue)
    app.declinePasswordOffer()
    let file = app.buttons.matching(NSPredicate(format: "label CONTAINS 'grid-0032.png'")).firstMatch
    XCTAssertTrue(file.waitForExistence(timeout: 15), app.debugDescription)
  }
  #endif

  func testFirstConnection() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-empty"]
    app.launch()
    let field = app.textFields["SSH host"]
    XCTAssertTrue(field.wait(for: \.isHittable, toEqual: true, timeout: 18), app.debugDescription)
    let settings = app.buttons["Settings"]
    let help = app.buttons["Connection examples"]
    let next = app.buttons["Continue"]
    // On an unfolded Duo the app frame can still refer to the inactive cover.
    let window = app.windows.firstMatch.frame
    capture("first-open", in: app)
    for element in [app.buttons["Open Screen"], settings, field, next, help] {
      XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 5), element.debugDescription)
      XCTAssertTrue(window.contains(element.frame), "Window \(window)\n" + element.debugDescription)
      // The system computes some frame sizes by subtracting two fractional origins.
      XCTAssertGreaterThanOrEqual(min(element.frame.height, element.frame.width), 44 - 0.001, element.debugDescription)
    }
    XCTAssertGreaterThanOrEqual(settings.frame.minY - window.minY, 12)
    help.tap()
    XCTAssertTrue(app.staticTexts["Tailscale"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["ssh -p 2222 alex@studio"].exists)
    XCTAssertTrue(app.staticTexts["alex at one nine two dot one six eight dot one dot two zero"].exists)
    capture("examples", in: app)
    let setup = app.buttons["Set up a Mac"]
    XCTAssertTrue(setup.wait(for: \.isHittable, toEqual: true, timeout: 5))
    setup.tap()
    let guide = app.navigationBars["Set up a Mac"]
    XCTAssertTrue(guide.waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Example address, alex at studio dot local"].exists)
    capture("mac-setup", in: app)
    app.leaveMacSetup()
    let exit = app.buttons["Close examples"]
    XCTAssertTrue(exit.wait(for: \.isHittable, toEqual: true, timeout: 5))
    exit.tap()
    XCTAssertTrue(settings.wait(for: \.isHittable, toEqual: true, timeout: 5))
    settings.tap()
    let done = app.buttons["Close Settings"]
    XCTAssertTrue(done.wait(for: \.isHittable, toEqual: true, timeout: 5))
    capture("settings", in: app)
    done.tap()
    XCTAssertTrue(field.wait(for: \.isHittable, toEqual: true, timeout: 5))
    field.tap()
    // On a cold launch the software keyboard can arrive after XCTest starts typing.
    _ = app.keyboards.firstMatch.waitForExistence(timeout: 4)
    let buttonY = next.frame.midY
    field.typeText("one two")
    XCTAssertEqual(next.frame.midY, buttonY, accuracy: 2)
    XCTAssertTrue(next.isHittable)
    capture("typing", in: app)
    next.tap()
    let invalid = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Enter a host'")).firstMatch
    XCTAssertTrue(invalid.waitForExistence(timeout: 5), app.debugDescription)
    app.buttons["Clear address"].tap()
    XCTAssertTrue(invalid.waitForNonExistence(timeout: 4))
    field.tap()
    _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
    field.typeText("studio")
    next.tap()
    let username = app.textFields["Username"]
    XCTAssertTrue(username.wait(for: \.isHittable, toEqual: true, timeout: 5), app.debugDescription)
    let check = app.buttons["Check host key"]
    XCTAssertFalse(check.isEnabled)
    // Account entry requests focus on presentation. Tapping the focused field again
    // while iPadOS is changing keyboards can open the text-edit menu.
    let keyboard = app.keyboards.firstMatch
    if !keyboard.waitForExistence(timeout: 3) { username.tap() }
    username.typeText("alex")
    XCTAssertTrue(check.wait(for: \.isHittable, toEqual: true, timeout: 6), app.debugDescription)
    XCTAssertTrue(check.isEnabled)
    XCTAssertGreaterThanOrEqual(check.frame.height, 44)
    XCTAssertGreaterThan(check.frame.minY, username.frame.maxY)
    if keyboard.exists && keyboard.frame.minY > username.frame.maxY {
      XCTAssertLessThanOrEqual(check.frame.maxY, keyboard.frame.minY + 1)
    }
    capture("username", in: app)
    app.buttons["Cancel"].tap()
    XCTAssertTrue(field.wait(for: \.isHittable, toEqual: true, timeout: 5))
    XCTAssertEqual(field.value as? String, "studio")
  }

  func testRefusedAccountCanBeCorrected() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-empty"]
    app.launch()
    let field = app.textFields["SSH host"]
    XCTAssertTrue(field.wait(for: \.isHittable, toEqual: true, timeout: 18))
    field.tap()
    _ = app.keyboards.firstMatch.waitForExistence(timeout: 4)
    field.typeText("typo@studio:2222")
    app.buttons["Continue"].tap()
    let trust = app.buttons["Trust and connect"]
    revealTrust(trust, in: app)
    trust.tap()
    let retry = app.buttons["Try again"]
    let edit = app.buttons["Edit username"]
    XCTAssertTrue(retry.wait(for: \.isHittable, toEqual: true, timeout: 8), app.debugDescription)
    XCTAssertTrue(edit.isHittable)
    XCTAssertTrue(app.staticTexts["studio:2222"].exists)
    capture("refused", in: app)
    retry.tap()
    XCTAssertTrue(retry.wait(for: \.isHittable, toEqual: true, timeout: 6))
    app.buttons["Cancel"].tap()
    XCTAssertTrue(app.buttons["Continue"].wait(for: \.isHittable, toEqual: true, timeout: 5))
    XCTAssertEqual(field.value as? String, "typo@studio:2222")
    app.buttons["Continue"].tap()
    revealTrust(trust, in: app)
    trust.tap()
    XCTAssertTrue(retry.wait(for: \.isHittable, toEqual: true, timeout: 6))
    edit.tap()
    let name = app.textFields["Username"]
    XCTAssertTrue(name.wait(for: \.isHittable, toEqual: true, timeout: 5))
    XCTAssertEqual(name.value as? String, "typo")
    let check = app.buttons["Check host key"]
    app.buttons["Clear username"].tap()
    name.tap()
    _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
    name.typeText("user@studio")
    XCTAssertTrue(app.staticTexts["Enter just the username, without spaces or the host address."].waitForExistence(timeout: 4))
    XCTAssertFalse(check.isEnabled)
    let clear = app.buttons["Clear username"]
    let fieldY = name.frame.midY
    clear.tap()
    XCTAssertTrue(clear.waitForNonExistence(timeout: 3), app.debugDescription)
    name.typeText("reader")
    capture("corrected", in: app)
    XCTAssertEqual(name.value as? String, "reader")
    XCTAssertTrue(check.wait(for: \.isEnabled, toEqual: true, timeout: 4), app.debugDescription)
    XCTAssertEqual(name.frame.midY, fieldY, accuracy: 2)
    check.tap()
    revealTrust(trust, in: app)
    trust.tap()
    let viewer = app.buttons["Open Screen"]
    XCTAssertTrue(viewer.wait(for: \.isHittable, toEqual: true, timeout: 10), app.debugDescription)
    if app.buttons["Show sidebar"].exists { app.buttons["Show sidebar"].tap() }
    let change = app.buttons["Switch host"]
    XCTAssertTrue(change.wait(for: \.isHittable, toEqual: true, timeout: 6), app.debugDescription)
    change.tap()
    XCTAssertTrue(edit.wait(for: \.isHittable, toEqual: true, timeout: 6))
    XCTAssertEqual(app.buttons.matching(identifier: "Edit username").count, 1)
    capture("saved", in: app)
    edit.tap()
    XCTAssertTrue(name.waitForExistence(timeout: 5))
    XCTAssertEqual(name.value as? String, "reader")
    app.buttons["Cancel"].tap()
    let add = app.buttons["Add host"]
    XCTAssertTrue(add.wait(for: \.isHittable, toEqual: true, timeout: 5))
    add.tap()
    XCTAssertTrue(name.waitForExistence(timeout: 5))
    XCTAssertEqual(name.value as? String, "reader")
    check.tap()
    XCTAssertTrue(viewer.wait(for: \.isHittable, toEqual: true, timeout: 8), app.debugDescription)
  }

  func testSavedTypoHasAnExit() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-empty", "--demo-saved-typo"]
    app.launch()
    let edit = app.buttons["Edit username"]
    XCTAssertTrue(edit.wait(for: \.isHittable, toEqual: true, timeout: 18))
    capture("old-host", in: app)
    edit.tap()
    let name = app.textFields["Username"]
    XCTAssertTrue(name.wait(for: \.isHittable, toEqual: true, timeout: 5))
    XCTAssertEqual(name.value as? String, "typo")
    XCTAssertTrue(app.staticTexts["workstation.research.example.net:2222"].exists)
    app.buttons["Clear username"].tap()
    name.tap()
    _ = app.keyboards.firstMatch.waitForExistence(timeout: 4)
    name.typeText("reader")
    app.buttons["Check host key"].tap()
    XCTAssertTrue(app.buttons["Open Screen"].wait(for: \.isHittable, toEqual: true, timeout: 12))
    if app.buttons["Show sidebar"].exists { app.buttons["Show sidebar"].tap() }
    let change = app.buttons["Switch host"]
    XCTAssertTrue(change.wait(for: \.isHittable, toEqual: true, timeout: 5))
    change.tap()
    XCTAssertTrue(app.staticTexts["Hosts"].waitForExistence(timeout: 5))
    XCTAssertEqual(app.buttons.matching(identifier: "Edit username").count, 2)
    capture("separate-accounts", in: app)
  }
}
