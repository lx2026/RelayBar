import XCTest

@MainActor
final class FirstConnectionTests: XCTestCase {
  private func capture(_ name: String, in app: XCUIApplication) {
    let image = XCTAttachment(screenshot: app.screenshot())
    image.name = name
    image.lifetime = .keepAlways
    add(image)
  }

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
    for element in [settings, field, next, help] {
      XCTAssertTrue(element.isHittable && app.frame.contains(element.frame), element.debugDescription)
    }
    XCTAssertGreaterThanOrEqual(settings.frame.minY - app.frame.minY, 12)
    capture("first-open", in: app)
    help.tap()
    XCTAssertTrue(app.staticTexts["Tailscale"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["ssh -p 2222 alex@studio"].exists)
    capture("examples", in: app)
    app.buttons["Done"].tap()
    XCTAssertTrue(settings.wait(for: \.isHittable, toEqual: true, timeout: 5))
    settings.tap()
    let done = app.buttons["Done"]
    XCTAssertTrue(done.wait(for: \.isHittable, toEqual: true, timeout: 5))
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
    XCTAssertFalse(app.buttons["Check host key"].isEnabled)
    username.tap()
    username.typeText("alex")
    _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
    XCTAssertTrue(app.buttons["Check host key"].isEnabled)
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
    XCTAssertTrue(trust.wait(for: \.isHittable, toEqual: true, timeout: 8), app.debugDescription)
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
    XCTAssertTrue(trust.wait(for: \.isHittable, toEqual: true, timeout: 6))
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
    XCTAssertTrue(trust.wait(for: \.isHittable, toEqual: true, timeout: 6))
    trust.tap()
    let viewer = app.buttons["Open VNC"]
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
    XCTAssertTrue(app.buttons["Open VNC"].wait(for: \.isHittable, toEqual: true, timeout: 12))
    if app.buttons["Show sidebar"].exists { app.buttons["Show sidebar"].tap() }
    let change = app.buttons["Switch host"]
    XCTAssertTrue(change.wait(for: \.isHittable, toEqual: true, timeout: 5))
    change.tap()
    XCTAssertTrue(app.staticTexts["Hosts"].waitForExistence(timeout: 5))
    XCTAssertEqual(app.buttons.matching(identifier: "Edit username").count, 2)
    capture("separate-accounts", in: app)
  }
}
