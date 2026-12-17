import XCTest

extension XCUIApplication {
  /// Duo puts Back on the side rail, outside the navigation title's subtree.
  @MainActor func leaveMacSetup() {
    let title = navigationBars["Set up a Mac"]
    let barBack = title.buttons.firstMatch
    let railBack = buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'")).firstMatch
    let back = barBack.exists ? barBack : railBack
    XCTAssertTrue(back.wait(for: \.isHittable, toEqual: true, timeout: 6), debugDescription)
    back.tap()
    XCTAssertTrue(title.waitForNonExistence(timeout: 6), debugDescription)
  }

  @MainActor func disconnectDesktop() {
    let exit = buttons["screen.disconnect"]
    XCTAssertTrue(exit.wait(for: \.isHittable, toEqual: true, timeout: 6), debugDescription)
    exit.tap()
    let confirm = buttons["Disconnect"]
    XCTAssertTrue(confirm.wait(for: \.isHittable, toEqual: true, timeout: 6), debugDescription)
    confirm.tap()
  }

  /// Passwords presents a sheet on iPhone and an alert on iPad. The offer can
  /// appear after the first frame or again when the secure field is removed.
  @MainActor func declinePasswordOffer() {
    let prompt = descendants(matching: .any).matching(NSPredicate(
      format: "label == %@ AND elementType IN %@", "Save Password?",
      [XCUIElement.ElementType.alert.rawValue, XCUIElement.ElementType.sheet.rawValue] as NSArray
    )).firstMatch
    guard prompt.waitForExistence(timeout: 7) else { return }
    let cancel = prompt.buttons["Not Now"]
    for _ in 0..<2 {
      XCTAssertTrue(cancel.wait(for: \.isHittable, toEqual: true, timeout: 6), debugDescription)
      cancel.tap()
      if prompt.waitForNonExistence(timeout: 4) { return }
    }
    XCTFail("The system password offer remained visible. " + debugDescription)
  }
}

#if targetEnvironment(simulator)
/// A fresh demo profile on each launch. All credentials and desktops in these checks are synthetic.
@MainActor final class ScreenFlowTests: XCTestCase {
  private func capture(_ name: String) {
    let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    image.name = name
    image.lifetime = .keepAlways
    add(image)
  }

  private func launch(_ arguments: [String] = ["--demo-host", "--demo-vnc-logins"]) -> XCUIApplication {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = arguments
    app.launch()
    let screen = app.buttons["Open Screen"]
    XCTAssertTrue(screen.wait(for: \.isHittable, toEqual: true, timeout: 26), app.debugDescription)
    capture("entry")
    screen.tap()
    return app
  }

  private func tap(_ element: XCUIElement, in app: XCUIApplication) {
    XCTAssertTrue(element.waitForExistence(timeout: 8), app.debugDescription)
    if !element.isHittable { app.swipeUp() }
    XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 6), app.debugDescription)
    element.tap()
  }

  private func chooseService(_ service: String, in app: XCUIApplication) {
    let from = service == "Amazon DCV" ? "Screen Sharing" : "Amazon DCV"
    let title = app.navigationBars.buttons.matching(NSPredicate(format: "label CONTAINS %@", from)).firstMatch
    tap(title, in: app)
    tap(app.buttons[service], in: app)
  }

  func testDraftAcrossFilesAndProviders() throws {
    let app = launch()
    let username = app.textFields["Mac username"]
    XCTAssertTrue(username.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(username.value as? String, "reader")
    XCTAssertEqual(app.switches["Save in Keychain"].value as? String, "1")
    XCTAssertFalse(app.buttons["Connect"].isEnabled)
    for field in [username, app.textFields["VNC port"], app.secureTextFields["Mac password"]] {
      XCTAssertGreaterThanOrEqual(field.frame.height, 44 - 0.001, field.debugDescription)
    }
    capture("mac-first")
    let dark = XCUIDevice.shared.appearance == .dark
    try checkContrast(of: app.secureTextFields["Mac password"], dark: dark)
    let port = app.textFields["VNC port"]
    port.tap()
    port.typeText("5909")
    XCTAssertEqual(port.value as? String, "5909")
    capture("port-keyboard")
    port.typeText("\n")
    tap(app.buttons["Clear username"], in: app)
    username.typeText("alex")
    capture("mac-keyboard")
    tap(app.buttons["Close"], in: app)
    tap(app.buttons["Open Screen"], in: app)
    XCTAssertTrue(username.waitForExistence(timeout: 6))
    XCTAssertEqual(username.value as? String, "alex")
    XCTAssertEqual(port.value as? String, "5909")
    chooseService("Amazon DCV", in: app)
    XCTAssertTrue(app.textFields["DCV address"].waitForExistence(timeout: 5))
    capture("dcv-chooser")
    try checkContrast(of: app.textFields["DCV address"], dark: dark)
    chooseService("Screen Sharing", in: app)
    XCTAssertTrue(username.waitForExistence(timeout: 5))
    XCTAssertEqual(username.value as? String, "alex")
    XCTAssertEqual(port.value as? String, "5909")
  }

  func testMacUserSaveReopenOneTimeAndForget() throws {
    let app = launch()
    let password = app.secureTextFields["Mac password"]
    let forget = app.buttons["Forget saved login"]
    func connect() {
      tap(app.buttons["Connect"], in: app)
      let control = app.descendants(matching: .any)["Control remote desktop"].firstMatch
      XCTAssertTrue(control.waitForExistence(timeout: 12), app.debugDescription)
      XCTAssertTrue(control.wait(for: \.isEnabled, toEqual: true, timeout: 15), app.debugDescription)
      app.declinePasswordOffer()
      XCTAssertFalse(app.buttons["Show keyboard"].exists)
      app.disconnectDesktop()
      XCTAssertTrue(forget.waitForExistence(timeout: 8), app.debugDescription)
    }
    tap(password, in: app)
    password.typeText("demo-secret-long")
    connect()
    tap(app.buttons["Close"], in: app)
    tap(app.buttons["Open Screen"], in: app)
    XCTAssertTrue(forget.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertFalse(app.switches["Save in Keychain"].exists)
    XCTAssertTrue(app.buttons["Connect"].isEnabled)
    capture("mac-saved")
    try checkConnect(in: app, dark: XCUIDevice.shared.appearance == .dark)
    tap(password, in: app)
    password.typeText("once")
    let update = app.switches["Update in Keychain"]
    XCTAssertTrue(update.waitForExistence(timeout: 6))
    update.switches.firstMatch.tap()
    XCTAssertEqual(update.value as? String, "0")
    capture("mac-replacement")
    connect()
    connect()
    tap(app.buttons["VNC Password"], in: app)
    XCTAssertTrue(app.secureTextFields["VNC password"].waitForExistence(timeout: 5))
    XCTAssertFalse(forget.exists)
    tap(app.buttons["Mac User"], in: app)
    tap(forget, in: app)
    tap(app.buttons["Forget Login"], in: app)
    XCTAssertTrue(forget.waitForNonExistence(timeout: 6), app.debugDescription)
    XCTAssertTrue(app.switches["Save in Keychain"].waitForExistence(timeout: 6))
    XCTAssertEqual(app.switches["Save in Keychain"].value as? String, "0")
    XCTAssertFalse(app.buttons["Connect"].isEnabled)
  }

  func testMacUserRejectionThenCancel() {
    let app = launch()
    let port = app.textFields["VNC port"]
    let password = app.secureTextFields["Mac password"]
    func submit(_ number: String, button: String) {
      tap(port, in: app)
      _ = app.keyboards.firstMatch.waitForExistence(timeout: 4)
      port.typeText(number)
      XCTAssertEqual(port.value as? String, number)
      tap(password, in: app)
      password.typeText("demo")
      tap(app.buttons[button], in: app)
      app.declinePasswordOffer()
    }
    submit("5911", button: "Connect")
    XCTAssertTrue(app.buttons["Try again"].waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(app.buttons["Try again"].isEnabled)
    XCTAssertFalse(app.buttons["Forget saved login"].exists)
    if !port.isHittable { app.declinePasswordOffer() }
    capture("mac-rejected")
    submit("5912", button: "Connect")
    tap(app.buttons["Cancel connection"], in: app)
    XCTAssertTrue(port.waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Forget saved login"].exists)
    XCTAssertFalse(app.buttons["Connect"].isEnabled)
  }

  func testLargeTextScreen() {
    let app = launch(["--demo-host", "--demo-vnc-logins",
                      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
    let username = app.textFields["Mac username"]
    let password = app.secureTextFields["Mac password"]
    XCTAssertTrue(password.waitForExistence(timeout: 10))
    XCTAssertFalse(username.frame.intersects(password.frame))
    XCTAssertLessThan(username.frame.maxY, password.frame.minY)
    XCTAssertFalse(app.segmentedControls.firstMatch.exists)
    capture("mac-accessible")
    let action = app.buttons["Connect"]
    if !action.isHittable { app.windows.firstMatch.swipeUp() }
    XCTAssertTrue(action.wait(for: \.isHittable, toEqual: true, timeout: 5))
    capture("mac-accessible-action")
  }

  private func checkConnect(in app: XCUIApplication, dark: Bool) throws {
    let button = app.buttons["Connect"]
    XCTAssertTrue(button.wait(for: \.isEnabled, toEqual: true, timeout: 6))
    XCTAssertGreaterThanOrEqual(button.frame.height, 44 - 0.001)
    try checkContrast(of: button, dark: dark)
  }

  private func checkContrast(of element: XCUIElement, dark: Bool) throws {
    let sample = try measureContrast(of: element)
    let isAction = element.elementType == .button
    XCTAssertEqual(sample.background > 0.30, isAction ? dark : !dark, "Unexpected background for \(element.label)")
    XCTAssertGreaterThanOrEqual(sample.ratio, 4.5, element.label)
  }

  /// Sample the rendered controls so the system's final tint and opacity are included.
  private func measureContrast(of element: XCUIElement) throws -> (background: Double, ratio: Double) {
    let isAction = element.elementType == .button
    let image = try XCTUnwrap(element.screenshot().image.cgImage)
    let w = image.width, h = image.height
    let rgb = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
      bytesPerRow: w * 4, space: rgb,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
    defer { withExtendedLifetime(context) {} }
    func channel(_ i: Int) -> Double {
      let v = Double(bytes[i]) / 255
      return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }
    func luminance(_ x: Int, _ y: Int) -> Double {
      let i = (w * y + x) * 4
      return 0.2126 * channel(i) + 0.7152 * channel(i + 1) + 0.0722 * channel(i + 2)
    }
    // The action has a centered title on tinted glass. Empty fields start at the leading edge.
    let fill = isAction ? luminance(w / 4, h / 2) : luminance(w / 2, h / 8)
    let columns = isAction ? (w * 2 / 5)..<(w * 3 / 5) : (w / 80)..<(w * 2 / 3)
    var contrast = [Double]()
    for y in (h / 3)..<(h * 2 / 3) {
      for x in columns {
        let text = luminance(x, y)
        contrast.append((max(text, fill) + 0.05) / (min(text, fill) + 0.05))
      }
    }
    // Ignore anti-aliased letter edges and single-pixel highlights.
    contrast.sort()
    return (fill, contrast[contrast.count * 97 / 100])
  }

  func testDarkScreen() throws {
    let device = XCUIDevice.shared
    let original = device.appearance
    addTeardownBlock { @MainActor in
      XCUIDevice.shared.appearance = original
    }
    let app = launch()
    let password = app.secureTextFields["Mac password"]
    XCTAssertTrue(password.wait(for: \.isHittable, toEqual: true, timeout: 10))
    // A cold launch can still show the light form after XCTest reports dark.
    device.appearance = .dark
    XCTAssertEqual(device.appearance, .dark)
    let darkForm = expectation(for: NSPredicate { _, _ in
      guard let sample = try? self.measureContrast(of: password) else { return false }
      return sample.background < 0.10
    }, evaluatedWith: password)
    wait(for: [darkForm], timeout: 8)
    capture("mac-dark-empty")
    try checkContrast(of: password, dark: true)
    tap(password, in: app)
    password.typeText("demo")
    capture("mac-dark")
    try checkConnect(in: app, dark: true)
  }

  func testRightToLeftSetup() {
    let app = launch(["--demo-empty", "-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection", "YES"])
    let address = app.textFields["DCV address"]
    XCTAssertTrue(address.waitForExistence(timeout: 8))
    let close = app.buttons["Close"]
    XCTAssertGreaterThan(close.frame.midX, app.windows.firstMatch.frame.midX)
    capture("dcv-rtl")
    close.tap()
    XCTAssertTrue(app.textFields["SSH host"].waitForExistence(timeout: 5))
  }

  func testDCVPortAdvancesToSessionWithoutOpening() {
    let app = launch(["--demo-host", "--demo-dcv-form"])
    chooseService("Amazon DCV", in: app)
    tap(app.buttons["Via SSH"], in: app)
    let port = app.textFields["DCV port"]
    let session = app.textFields["Session ID"]
    let open = app.buttons["Open over SSH"]
    tap(port, in: app)
    XCTAssertEqual(port.value as? String, "8443")
    port.typeText("\n")
    app.typeText("work")
    XCTAssertEqual(session.value as? String, "work")
    XCTAssertTrue(open.isEnabled)
    XCTAssertTrue(app.buttons["Close"].isHittable)
    capture("dcv-session")
    port.tap()
    port.typeText(".")
    XCTAssertFalse(open.isEnabled)
    XCTAssertTrue(app.staticTexts["Enter a port from 1 to 65535."].exists)
    XCTAssertEqual(session.value as? String, "work")
  }

  func testDCVBeforeSSH() {
    let app = launch(["--demo-empty"])
    let address = app.textFields["DCV address"]
    let open = app.buttons["Open in Browser"]
    XCTAssertTrue(address.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertFalse(open.isEnabled)
    address.tap()
    address.typeText("studio:8443#work")
    XCTAssertTrue(open.isEnabled)
    tap(app.buttons["Save Desktop"], in: app)
    XCTAssertTrue(app.staticTexts["Saved Desktops"].waitForExistence(timeout: 6))
    capture("dcv-saved")
    tap(app.buttons["Desktop options"], in: app)
    tap(app.buttons["Remove"], in: app)
    XCTAssertTrue(app.staticTexts["Saved Desktops"].waitForNonExistence(timeout: 6))
    chooseService("Screen Sharing", in: app)
    let guide = app.buttons["Set up a Mac"]
    tap(guide, in: app)
    let heading = app.navigationBars["Set up a Mac"]
    XCTAssertTrue(heading.waitForExistence(timeout: 6))
    capture("screen-setup")
    app.leaveMacSetup()
    tap(app.buttons["Add SSH Host"], in: app)
    XCTAssertTrue(app.textFields["SSH host"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
  }
}
#endif
