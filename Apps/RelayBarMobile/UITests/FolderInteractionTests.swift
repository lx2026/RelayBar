import XCTest

@MainActor
final class FolderInteractionTests: XCTestCase {
  private func continueButton(in app: XCUIApplication) -> XCUIElement {
    app.buttons.matching(NSPredicate(
      format: "label ENDSWITH %@ OR label CONTAINS %@ OR label CONTAINS %@",
      "Continue", "Continue reading", "Evaluation summary"
    )).firstMatch
  }

  private func reveal(_ button: XCUIElement, in app: XCUIApplication) {
    for _ in 0..<4 {
      if button.exists && button.isHittable { return }
      app.swipeUp()
    }
    XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 5), app.debugDescription)
  }

  /// The demo host has no VNC service. A refused connection should leave the workspace usable.
  func testVNCConnectionAndDismissal() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host"]
    app.launch()
    XCTAssertTrue(continueButton(in: app).waitForExistence(timeout: 20))
    let home = XCTAttachment(screenshot: app.screenshot())
    home.name = "workspace"
    home.lifetime = .keepAlways
    add(home)
    let location = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Open Location,")).firstMatch
    if location.exists {
      XCTAssertTrue(location.isHittable)
      location.tap()
      XCTAssertTrue(app.textFields["Path, port or host"].waitForExistence(timeout: 5))
      app.buttons["Cancel"].tap()
      XCTAssertTrue(location.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }
    let viewer = app.buttons["Open VNC"]
    XCTAssertTrue(viewer.wait(for: \.isHittable, toEqual: true, timeout: 5),
                  "The viewer shortcut should be reachable without scrolling Home or Start.")
    XCTAssertTrue(viewer.wait(for: \.isEnabled, toEqual: true, timeout: 10))
    viewer.tap()
    let port = app.textFields["VNC port"]
    XCTAssertTrue(port.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(port.value as? String, "5900")
    let form = XCTAttachment(screenshot: app.screenshot())
    form.name = "viewer-login"
    form.lifetime = .keepAlways
    add(form)
    XCTAssertFalse(app.switches["Remember in Keychain"].exists)
    XCTAssertTrue(app.secureTextFields.firstMatch.exists)
    XCTAssertFalse(app.switches["Control remote desktop"].exists)
    let connect = app.buttons["Connect"]
    reveal(connect, in: app)
    connect.tap()
    XCTAssertTrue(app.buttons["Try again"].waitForExistence(timeout: 10))
    app.buttons["Close"].tap()
    XCTAssertTrue(port.waitForNonExistence(timeout: 5))
    reveal(viewer, in: app)
  }

  func testVNCEditing() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host", "--demo-desktop"]
    app.launch()
    let viewer = app.buttons["Open VNC"]
    XCTAssertTrue(viewer.wait(for: \.isHittable, toEqual: true, timeout: 20))
    viewer.tap()
    let connect = app.buttons["Connect"]
    XCTAssertTrue(connect.wait(for: \.isEnabled, toEqual: true, timeout: 8))
    connect.tap()
    let control = app.descendants(matching: .any)["Control remote desktop"].firstMatch
    XCTAssertTrue(control.wait(for: \.isEnabled, toEqual: true, timeout: 10))
    let show = app.buttons["Show keyboard"]
    XCTAssertFalse(show.exists)
    control.tap()
    XCTAssertTrue(show.waitForExistence(timeout: 5), app.debugDescription)
    show.tap()
    let hide = app.buttons["keyboard.chevron.compact.down"]
    XCTAssertTrue(hide.waitForExistence(timeout: 5))
    app.typeText("sample" + XCUIKeyboardKey.delete.rawValue + "e")
    app.buttons["Tab"].tap()
    let picture = XCTAttachment(screenshot: app.screenshot())
    picture.name = "vnc-keyboard"
    picture.lifetime = .keepAlways
    add(picture)
    hide.tap()
    XCTAssertTrue(show.waitForExistence(timeout: 4))
    app.buttons["Edit remote desktop"].tap()
    XCTAssertTrue(app.buttons["Copy from Desktop"].waitForExistence(timeout: 4))
    XCTAssertTrue(app.buttons["Paste to Desktop"].exists)
    app.buttons["Select All"].tap()
    control.tap()
    XCTAssertTrue(show.waitForNonExistence(timeout: 5))
    app.buttons["Disconnect"].tap()
    XCTAssertTrue(connect.waitForExistence(timeout: 5))
  }

  func testVNCMiniKeyboard() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host", "--demo-desktop"]
    app.launch()
    let viewer = app.buttons["Open VNC"]
    XCTAssertTrue(viewer.wait(for: \.isHittable, toEqual: true, timeout: 20))
    viewer.tap()
    let connect = app.buttons["Connect"]
    XCTAssertTrue(connect.wait(for: \.isEnabled, toEqual: true, timeout: 8))
    connect.tap()
    let control = app.descendants(matching: .any)["Control remote desktop"].firstMatch
    XCTAssertTrue(control.wait(for: \.isEnabled, toEqual: true, timeout: 10))
    control.tap()
    let pad = app.descendants(matching: .any)["Remote trackpad"].firstMatch
    if app.buttons["Show keyboard"].waitForExistence(timeout: 2) {
      app.buttons["Edit remote desktop"].tap()
      app.buttons["Mini Keyboard & Trackpad"].tap()
    }
    XCTAssertTrue(pad.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(app.buttons["q"].isHittable)
    XCTAssertTrue(app.buttons["p"].isHittable)
    app.buttons["Shift"].tap()
    app.buttons["A"].tap()
    app.buttons["Space"].tap()
    app.buttons["123"].tap()
    app.buttons["2"].tap()
    app.buttons["ABC"].tap()
    pad.swipeRight()
    pad.tap()
    let picture = XCTAttachment(screenshot: app.screenshot())
    picture.name = "mini-keyboard"
    picture.lifetime = .keepAlways
    add(picture)
    app.buttons["Close mini keyboard"].tap()
    XCTAssertTrue(pad.waitForNonExistence(timeout: 4))
    app.buttons["Disconnect"].tap()
    XCTAssertTrue(connect.waitForExistence(timeout: 5))
  }

  func testVNCZoomAndRemoteResolution() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host", "--demo-desktop"]
    app.launch()
    let viewer = app.buttons["Open VNC"]
    XCTAssertTrue(viewer.wait(for: \.isHittable, toEqual: true, timeout: 20))
    viewer.tap()
    let connect = app.buttons["Connect"]
    XCTAssertTrue(connect.wait(for: \.isEnabled, toEqual: true, timeout: 8))
    connect.tap()
    let display = app.buttons["Display options"]
    let desktop = app.descendants(matching: .any)["Remote desktop"]
    XCTAssertTrue(display.wait(for: \.isEnabled, toEqual: true, timeout: 10), app.debugDescription)
    XCTAssertTrue(desktop.waitForExistence(timeout: 5), app.debugDescription)
    func snapshot(_ name: String) {
      let picture = XCTAttachment(screenshot: app.screenshot())
      picture.name = name
      picture.lifetime = .keepAlways
      add(picture)
    }
    func menu(_ name: String) {
      display.tap()
      let item = app.buttons[name]
      XCTAssertTrue(item.waitForExistence(timeout: 5), app.debugDescription)
      item.tap()
    }
    snapshot("desktop-fit")
    let original = desktop.value as? String
    XCTAssertTrue(original?.contains("2048 × 1152") == true)
    desktop.pinch(withScale: 1.7, velocity: 1.2)
    XCTAssertNotEqual(desktop.value as? String, original)
    desktop.swipeLeft()
    snapshot("desktop-zoom")
    menu("Actual Pixels (1:1)")
    XCTAssertTrue((desktop.value as? String)?.contains("100%") == true)
    menu("Fit to Window")
    XCTAssertEqual(desktop.value as? String, original)
    menu("Remote Resolution…")
    let choice = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Resolution")).firstMatch
    XCTAssertTrue(choice.waitForExistence(timeout: 5), app.debugDescription)
    snapshot("desktop-resolution")
    choice.tap()
    app.buttons["1920 × 1080"].tap()
    app.buttons["Apply"].tap()
    let changed = NSPredicate(format: "value CONTAINS %@", "1920 × 1080")
    let resized = expectation(for: changed, evaluatedWith: desktop)
    wait(for: [resized], timeout: 8)
    snapshot("desktop-resized")
    app.buttons["Disconnect"].tap()
    XCTAssertTrue(connect.waitForExistence(timeout: 5))
  }

  private func openReport(in app: XCUIApplication, arguments: [String] = []) -> XCUIElement {
    continueAfterFailure = false
    app.launchArguments = ["--demo-host"] + arguments
    app.launch()
    let open = continueButton(in: app)
    XCTAssertTrue(open.waitForExistence(timeout: 20), app.debugDescription)
    reveal(open, in: app)
    open.tap()
    let page = app.webViews.firstMatch
    XCTAssertTrue(page.waitForExistence(timeout: 30), app.debugDescription)
    XCTAssertTrue(page.staticTexts.firstMatch.waitForExistence(timeout: 30), "the page has words: \(app.debugDescription)")
    return page
  }

  func testDrawerAndWebsiteBesideReader() throws {
    let app = XCUIApplication()
    let page = openReport(in: app, arguments: ["--demo-sidebar"])
    let drawer = app.buttons["Show sidebar"]
    let host = app.buttons["Switch host"]
    if drawer.exists { drawer.tap() }
    XCTAssertTrue(host.wait(for: \.isHittable, toEqual: true, timeout: 8), app.debugDescription)
    XCTAssertLessThan(host.frame.minX - app.frame.minX, 70)
    func capture(_ name: String) {
      let picture = XCTAttachment(screenshot: app.screenshot())
      picture.name = name
      picture.lifetime = .keepAlways
      add(picture)
    }
    capture("navigation")
    XCTAssertFalse(app.staticTexts["Websites"].exists)
    let website = app.buttons["Open a website"]
    for action in [website, app.buttons["Settings"]] {
      XCTAssertTrue(action.wait(for: \.isHittable, toEqual: true, timeout: 4), app.debugDescription)
      XCTAssertGreaterThanOrEqual(action.frame.height, 44)
    }
    website.tap()
    let port = app.textFields["Website port"]
    let cancel = app.buttons["Cancel"]
    XCTAssertTrue(port.wait(for: \.isHittable, toEqual: true, timeout: 6), app.debugDescription)
    XCTAssertTrue(cancel.isHittable)
    cancel.tap()
    XCTAssertTrue(port.waitForNonExistence(timeout: 5))
    let beside = app.buttons["Open beside reader"]
    XCTAssertTrue(beside.wait(for: \.isHittable, toEqual: true, timeout: 6), app.debugDescription)
    beside.tap()
    XCTAssertTrue(port.wait(for: \.isHittable, toEqual: true, timeout: 8))
    let open = app.buttons["Open"]
    XCTAssertFalse(open.isEnabled)
    port.tap()
    _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
    port.typeText("65536")
    XCTAssertTrue(app.staticTexts["Enter a port from 1 to 65535."].waitForExistence(timeout: 4))
    let offset = open.frame.midY - port.frame.midY
    XCTAssertFalse(open.isEnabled)
    capture("invalid-port")
    let clear = app.buttons["Clear port"]
    clear.tap()
    XCTAssertTrue(clear.waitForNonExistence(timeout: 3))
    port.typeText("6006")
    XCTAssertEqual(port.value as? String, "6006")
    XCTAssertTrue(open.isHittable && open.isEnabled)
    XCTAssertFalse(open.frame.intersects(port.frame))
    XCTAssertEqual(open.frame.midY - port.frame.midY, offset, accuracy: 2)
    XCTAssertFalse(cancel.frame.intersects(port.frame))
    capture("beside")
    open.tap()
    let close = app.buttons["Close this page"]
    XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 12), app.debugDescription)
    let chart = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "learning rate")).firstMatch
    XCTAssertTrue(chart.waitForExistence(timeout: 15))
    capture("two-pages")
    close.tap()
    XCTAssertTrue(page.staticTexts.matching(NSPredicate(
      format: "label CONTAINS %@", "preferred template B")).firstMatch.waitForExistence(timeout: 10))
    XCTAssertTrue(beside.isHittable)

    if drawer.exists { drawer.tap() }
    let home = app.buttons["Home"]
    XCTAssertTrue(home.wait(for: \.isHittable, toEqual: true, timeout: 6), app.debugDescription)
    home.tap()
    XCTAssertTrue(app.staticTexts["0 files · 1 folder"].waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertFalse(app.buttons["Open /"].exists)
    capture("home")
  }

  #if targetEnvironment(simulator)
  func testCompactWorkspaceRestoresBothPages() throws {
    let app = XCUIApplication()
    let page = openReport(in: app, arguments: ["--resize-demo"])
    try XCTSkipUnless(app.frame.width >= 652, "Needs room for two pages in the expanded test window.")
    let resize = app.buttons["Change workspace width"]
    let beside = app.buttons["Open beside reader"]
    let report = page.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "preferred template B")).firstMatch
    XCTAssertTrue(beside.waitForExistence(timeout: 5))
    resize.tap()
    XCTAssertTrue(beside.waitForNonExistence(timeout: 5))
    XCTAssertTrue(report.waitForExistence(timeout: 10))
    XCTAssertLessThanOrEqual(page.frame.width, 382)
    resize.tap()
    XCTAssertTrue(beside.waitForExistence(timeout: 5))
    beside.tap()
    let monitor = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Run monitor")).firstMatch
    XCTAssertTrue(monitor.waitForExistence(timeout: 5))
    monitor.tap()
    let close = app.buttons["Close this page"]
    XCTAssertTrue(close.waitForExistence(timeout: 10))
    // The toolbar can survive even if the outgoing window detached the website.
    let chart = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "learning rate")).firstMatch
    XCTAssertTrue(chart.waitForExistence(timeout: 15))
    resize.tap()
    XCTAssertTrue(app.buttons["Open websites"].waitForExistence(timeout: 10))
    XCTAssertTrue(chart.waitForExistence(timeout: 10))
    XCTAssertFalse(report.exists)
    resize.tap()
    XCTAssertTrue(close.waitForExistence(timeout: 10))
    XCTAssertTrue(report.waitForExistence(timeout: 10))
    XCTAssertTrue(chart.waitForExistence(timeout: 10))
    let split = XCTAttachment(screenshot: app.screenshot())
    split.name = "restored-split"
    split.lifetime = .keepAlways
    add(split)
    close.tap()
    XCTAssertTrue(beside.waitForExistence(timeout: 5))
  }
  #endif

  /// Continue from compact Home or expanded Start, then resize without relaunching the app.
  func testReaderSurvivesWindowResize() {
    let device = XCUIDevice.shared
    let originalOrientation = device.orientation
    defer { device.orientation = originalOrientation }
    device.orientation = .portrait
    let app = XCUIApplication()
    let page = openReport(in: app)
    let report = page.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "preferred template B")).firstMatch
    let actions = app.buttons["Document actions"]
    XCTAssertTrue(report.waitForExistence(timeout: 10))
    for orientation in [UIDeviceOrientation.landscapeRight, .portrait] {
      let previous = page.frame.width
      device.orientation = orientation
      // The application can span multiple displays. Measure the actual reading surface.
      let resized = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
        page.exists && !page.frame.isEmpty && abs(page.frame.width - previous) > 20
          && report.exists && actions.isHittable && app.frame.contains(actions.frame)
      }, object: nil)
      let result = XCTWaiter.wait(for: [resized], timeout: 15)
      let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      picture.name = orientation.isLandscape ? "reader-landscape" : "reader-portrait"
      picture.lifetime = .keepAlways
      add(picture)
      XCTAssertEqual(result, .completed, "Reader width \(previous) → \(page.frame.width). \(app.debugDescription)")
    }
  }

  /// Continue opens the document in the reader, under iOS itself; its picture is kept with the run.
  func testContinueOpensTheDocumentInTheReader() {
    let app = XCUIApplication()
    _ = openReport(in: app)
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

  func testCompactOutlineMotion() throws {
    for mode in ["full", "reduced", "off"] {
      let app = XCUIApplication()
      app.launchEnvironment["RELAYBAR_MOTION"] = mode
      let page = openReport(in: app)
      try XCTSkipIf(app.buttons["Show sidebar"].exists || app.buttons["Hide sidebar"].exists,
                    "The expanded reader uses a native popover or a pinned outline.")
      let location = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Open Location,")).firstMatch
      XCTAssertTrue(location.wait(for: \.isHittable, toEqual: true, timeout: 5))
      let outline = app.buttons["On this page"]
      XCTAssertTrue(outline.waitForExistence(timeout: 5))
      outline.tap()
      let done = app.buttons["Done"]
      XCTAssertTrue(done.wait(for: \.isHittable, toEqual: true, timeout: 5))
      XCTAssertFalse(location.exists && location.isHittable, "The location bar cannot cover a modal outline.")
      if mode == "full" {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "reader-outline"
        picture.lifetime = .keepAlways
        add(picture)
      }
      done.tap()
      XCTAssertTrue(done.waitForNonExistence(timeout: 5))
      XCTAssertTrue(outline.wait(for: \.isHittable, toEqual: true, timeout: 5))
      XCTAssertTrue(location.wait(for: \.isHittable, toEqual: true, timeout: 5))
      XCTAssertTrue(page.staticTexts.firstMatch.waitForExistence(timeout: 5))
    }
  }

  /// Keep the reader visible while its available width changes. Measure hitches on hardware.
  func testReaderMotionOnIPad() throws {
    let app = XCUIApplication()
    let page = openReport(in: app)
    let hide = app.buttons["Hide sidebar"]
    let show = app.buttons["Show sidebar"]
    try XCTSkipUnless(hide.exists || show.exists, "Needs a workspace with a sidebar.")
    if show.exists { show.tap() }
    XCTAssertTrue(hide.waitForExistence(timeout: 10))
    func toggleAndScroll() {
      hide.tap()
      XCTAssertTrue(show.waitForExistence(timeout: 5))
      page.swipeUp()
      show.tap()
      XCTAssertTrue(hide.waitForExistence(timeout: 5))
      if !page.exists { hide.tap() } // A floating sidebar covers the reader.
      page.swipeDown()
      if show.exists { show.tap() }
    }
    #if targetEnvironment(simulator)
      toggleAndScroll()
    #else
      let options = XCTMeasureOptions()
      options.iterationCount = 2
      measure(metrics: [XCTHitchMetric(application: app)], options: options, block: toggleAndScroll)
    #endif
  }

  func testReaderSplitMotion() throws {
    let app = XCUIApplication()
    let page = openReport(in: app)
    let beside = app.buttons["Open beside reader"]
    try XCTSkipUnless(beside.exists, "Two pages need a wider window.")
    beside.tap()
    let monitor = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Run monitor")).firstMatch
    XCTAssertTrue(monitor.waitForExistence(timeout: 5))
    monitor.tap()
    let close = app.buttons["Close this page"]
    XCTAssertTrue(close.waitForExistence(timeout: 10))
    let divider = app.descendants(matching: .any)["Page divider"]
    // A fold separates the pages without an adjustable divider.
    if divider.exists {
      let chart = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "learning rate")).firstMatch
      XCTAssertTrue(chart.waitForExistence(timeout: 15))
      let across = divider.frame.height > divider.frame.width
      let start = across ? divider.frame.midX : divider.frame.midY
      func drag(_ points: CGFloat) {
        let grip = divider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let shift = across ? CGVector(dx: points, dy: 0) : CGVector(dx: 0, dy: points)
        grip.press(forDuration: 0.2, thenDragTo: grip.withOffset(shift))
      }
      func resize() {
        drag(100)
        let distance = (across ? divider.frame.midX : divider.frame.midY) - start
        if (across ? app.frame.width : app.frame.height) >= 900 {
          XCTAssertEqual(distance, 100, accuracy: 12)
        } else {
          XCTAssertGreaterThan(distance, 0)
          XCTAssertLessThanOrEqual(distance, 112)
        }
        drag(-distance)
        XCTAssertEqual(across ? divider.frame.midX : divider.frame.midY, start, accuracy: 12)
        XCTAssertTrue(chart.exists)
      }
      #if targetEnvironment(simulator)
        resize()
      #else
        let options = XCTMeasureOptions()
        options.iterationCount = 2
        measure(metrics: [XCTHitchMetric(application: app)], options: options, block: resize)
      #endif
    }
    close.tap()
    XCTAssertTrue(divider.waitForNonExistence(timeout: 5))
    XCTAssertTrue(page.staticTexts.firstMatch.exists)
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
      let hit = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "samples,")).firstMatch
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
