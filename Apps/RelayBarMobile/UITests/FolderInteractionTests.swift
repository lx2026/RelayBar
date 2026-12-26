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

  private func isDuoCover(_ app: XCUIApplication) -> Bool {
    app.windows.firstMatch.frame.size == CGSize(width: 466, height: 678)
  }

  private func tapTool(_ button: XCUIElement, in app: XCUIApplication) {
    // The system can expose just the symbol's frame to accessibility. Exercise
    // the glass around it, 20 points from the center, on the Duo cover.
    if isDuoCover(app) {
      button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        .withOffset(CGVector(dx: -20, dy: 0)).tap()
    } else {
      button.tap()
    }
  }

  private func captureWorkspace(_ name: String) {
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = name
    shot.lifetime = .keepAlways
    add(shot)
  }

  func testMediaHome() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host", "--demo-recent-media"]
    #if targetEnvironment(simulator)
    if UIDevice.current.userInterfaceIdiom == .pad {
      app.launchArguments += ["--resize-demo", "--demo-duo"]
    }
    #endif
    app.launch()
    func file(_ name: String) -> XCUIElement {
      app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
    }
    let latest = file("night-train.mp4")
    XCTAssertTrue(latest.waitForExistence(timeout: 20), app.debugDescription)
    XCTAssertTrue(latest.label.contains("Play video"))
    XCTAssertEqual(latest.label.components(separatedBy: "night-train.mp4").count, 2)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "media-home"
    shot.lifetime = .keepAlways
    add(shot)
    XCTAssertTrue(latest.wait(for: \.isHittable, toEqual: true, timeout: 5), latest.debugDescription)
    let location = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Search,")).firstMatch
    let resize = app.buttons["Change workspace width"]
    if resize.exists {
      XCTAssertTrue(app.buttons["Switch host"].isHittable)
      XCTAssertTrue(app.buttons["Open Screen"].isHittable)
      XCTAssertTrue(file("coastal-light.mp4").isHittable)
      XCTAssertLessThanOrEqual(latest.frame.width, 669)
      resize.tap()
      XCTAssertTrue(location.waitForExistence(timeout: 5))
      XCTAssertLessThanOrEqual(latest.frame.width, 382)
    } else if app.buttons["Show sidebar"].exists || app.buttons["Hide sidebar"].exists {
      return
    }
    XCTAssertTrue(location.isHittable)
    for button in ["Switch host", "Settings", "Open Screen"] {
      XCTAssertTrue(app.buttons[button].isHittable, button)
    }
    // The cover reserves a side strip outside the Home column. The iPad
    // resize fixture exercises the same content width without a system strip.
    let cover = !resize.exists && isDuoCover(app)
    let column = latest.frame
    let search = location.frame
    if cover {
      let tools = [search, app.buttons["Open Screen"].frame, app.buttons["Settings"].frame]
      for frame in tools {
        XCTAssertTrue(frame.minX >= column.maxX || frame.maxX <= column.minX, "\(frame) overlaps \(column)")
        XCTAssertEqual(frame.midX, search.midX, accuracy: 2)
      }
      let centers = tools.map(\.midY).sorted()
      for (upper, lower) in zip(centers, centers.dropFirst()) {
        XCTAssertGreaterThanOrEqual(lower - upper, 44)
      }
      tapTool(app.buttons["Settings"], in: app)
      let done = app.buttons["Close Settings"]
      XCTAssertTrue(done.wait(for: \.isHittable, toEqual: true, timeout: 5))
      done.tap()
      XCTAssertTrue(location.wait(for: \.isHittable, toEqual: true, timeout: 5))
    } else {
      XCTAssertLessThanOrEqual(search.maxY, column.minY)
    }
    let recent = file("coastal-light.mp4")
    XCTAssertTrue(recent.isHittable)
    XCTAssertEqual(recent.label.components(separatedBy: "coastal-light.mp4").count, 2)
    XCTAssertLessThanOrEqual(recent.frame.height, 76)
    let show = app.buttons["Show All"]
    XCTAssertTrue(show.isHittable)
    show.tap()
    XCTAssertTrue(app.buttons["Show Less"].waitForExistence(timeout: 5))
    reveal(file("grid-0031.png"), in: app)
    app.swipeDown()
    let folder = app.buttons["Home folder"]
    XCTAssertTrue(folder.wait(for: \.isHittable, toEqual: true, timeout: 5))
    folder.tap()
    let back = app.buttons[cover ? "BackButton" : "Back"]
    XCTAssertTrue(back.wait(for: \.isHittable, toEqual: true, timeout: 5))
    if cover {
      let folderShot = XCTAttachment(screenshot: app.screenshot())
      folderShot.name = "folder"
      folderShot.lifetime = .keepAlways
      add(folderShot)
      XCTAssertEqual(back.frame.midX, search.midX, accuracy: 2)
      XCTAssertEqual(location.frame.midX, search.midX, accuracy: 2)
    }
    tapTool(back, in: app)
    XCTAssertTrue(latest.wait(for: \.isHittable, toEqual: true, timeout: 5))
    XCTAssertFalse(back.exists)
  }

  func testCompactWebsiteBack() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host"]
    app.launch()
    XCTAssertTrue(continueButton(in: app).waitForExistence(timeout: 20))
    let search = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Search,")).firstMatch
    try XCTSkipUnless(search.exists, "Expanded windows have an inline website picker.")
    let homeX = search.frame.midX
    search.tap()
    let field = app.textFields["Path, port or host"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    field.typeText(":6006\n")
    let chart = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "learning rate")).firstMatch
    XCTAssertTrue(chart.waitForExistence(timeout: 15), app.debugDescription)
    let back = app.buttons["Back"]
    XCTAssertTrue(back.isHittable, app.debugDescription)
    if isDuoCover(app) {
      XCTAssertEqual(back.frame.midX, homeX, accuracy: 2)
      let shot = XCTAttachment(screenshot: app.screenshot())
      shot.name = "website"
      shot.lifetime = .keepAlways
      add(shot)
    }
    tapTool(back, in: app)
    XCTAssertTrue(continueButton(in: app).wait(for: \.isHittable, toEqual: true, timeout: 5))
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
    let location = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Search,")).firstMatch
    if location.exists {
      XCTAssertTrue(location.isHittable)
      tapTool(location, in: app)
      XCTAssertTrue(app.textFields["Path, port or host"].waitForExistence(timeout: 5))
      if isDuoCover(app) {
        XCTAssertFalse(location.exists && location.isHittable)
      }
      app.buttons["Cancel"].tap()
      XCTAssertTrue(location.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }
    let viewer = app.buttons["Open Screen"]
    XCTAssertTrue(viewer.wait(for: \.isHittable, toEqual: true, timeout: 5),
                  "The viewer shortcut should be reachable without scrolling Home or Start.")
    XCTAssertTrue(viewer.wait(for: \.isEnabled, toEqual: true, timeout: 10))
    tapTool(viewer, in: app)
    let port = app.textFields["VNC port"]
    XCTAssertTrue(port.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(port.value as? String, "5900")
    let form = XCTAttachment(screenshot: app.screenshot())
    form.name = "viewer-login"
    form.lifetime = .keepAlways
    add(form)
    XCTAssertFalse(app.switches["Save in Keychain"].exists)
    XCTAssertEqual(app.textFields["Mac username"].value as? String, "reader")
    XCTAssertFalse(app.buttons["Connect"].isEnabled)
    app.buttons["VNC Password"].tap()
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

  #if targetEnvironment(simulator)
  // A missing resource still leaves a tappable button. Check the blue ink at its leading edge.
  private func assertRouteMark(in host: XCUIElement) throws {
    let image = try XCTUnwrap(host.screenshot().image.cgImage)
    let side = min(image.width, image.height)
    let square = try XCTUnwrap(image.cropping(to: CGRect(x: 0, y: 0, width: side, height: side)))
    let bitmap = try XCTUnwrap(CGContext(data: nil, width: 44, height: 44, bitsPerComponent: 8,
      bytesPerRow: 44 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
    bitmap.draw(square, in: CGRect(x: 0, y: 0, width: 44, height: 44))
    let pixels = try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self)
    var blue = 0
    for offset in stride(from: 0, to: 44 * 44 * 4, by: 4) {
      let b = Int(pixels[offset + 2])
      if b > Int(pixels[offset]) + 75 && b > Int(pixels[offset + 1]) + 35 { blue += 1 }
    }
    XCTAssertGreaterThan(blue, 60, "Expected the RelayBar route beside the host name")
  }

  func testRelayBarHeader() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host"]
    app.launch()
    let host = app.buttons["Switch host"]
    XCTAssertTrue(host.wait(for: \.isHittable, toEqual: true, timeout: 20), app.debugDescription)
    XCTAssertGreaterThanOrEqual(host.frame.height, 44)
    XCTAssertTrue((host.value as? String)?.contains("poster-studio") == true)
    XCTAssertTrue((host.value as? String)?.contains("Connected") == true)
    captureWorkspace("relay-home")
    try assertRouteMark(in: host)
    // The mark at the leading end of the header shares the host switcher's target.
    host.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
    let hosts = app.staticTexts["Hosts"]
    XCTAssertTrue(hosts.waitForExistence(timeout: 6), app.debugDescription)
    captureWorkspace("relay-hosts")
    app.buttons["Settings"].tap()
    let version = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'RelayBar · '")).firstMatch
    XCTAssertTrue(version.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertTrue(app.buttons["Close Settings"].isHittable)
  }

  #if targetEnvironment(simulator)
  private func openProjects(accessible: Bool = false) throws -> XCUIApplication {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
    continueAfterFailure = false
    let device = XCUIDevice.shared
    let original = device.orientation
    addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = original }
    device.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host", "--demo-projects"]
    if accessible {
      app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
    }
    app.launch()
    let drawer = app.buttons["Show sidebar"]
    if drawer.exists { drawer.tap() }
    let study = app.buttons["poster-study"].firstMatch
    XCTAssertTrue(study.wait(for: \.isHittable, toEqual: true, timeout: 20))
    study.tap()
    let projects = app.buttons["projects"].firstMatch
    XCTAssertTrue(projects.wait(for: \.isHittable, toEqual: true, timeout: 10))
    projects.tap()
    XCTAssertTrue(app.staticTexts["9 folders"].waitForExistence(timeout: 8))
    return app
  }

  func testProjectFoldersOnIPad() throws {
    let app = try openProjects()
    let layout = app.buttons["Change layout"]
    let first = app.buttons["2026-01-desktop-workspace"]
    let second = app.buttons["2026-02-design-library"]
    let long = app.buttons["2026-07-user-research-interviews-and-accessibility-notes"]
    XCTAssertEqual(layout.value as? String, "List")
    XCTAssertTrue(first.wait(for: \.isHittable, toEqual: true, timeout: 8))
    XCTAssertEqual(first.frame.minX, second.frame.minX, accuracy: 1)
    XCTAssertGreaterThanOrEqual(second.frame.minY, first.frame.maxY)
    XCTAssertGreaterThanOrEqual(first.frame.height, 44)
    let counted = expectation(for: NSPredicate(format: "value == '1 item'"), evaluatedWith: first)
    wait(for: [counted], timeout: 6)
    captureWorkspace("project-list")
    XCUIDevice.shared.orientation = .portrait
    XCTAssertTrue(first.wait(for: \.isHittable, toEqual: true, timeout: 8))
    XCTAssertEqual(layout.value as? String, "List")
    captureWorkspace("project-list-portrait")
    reveal(long, in: app)
    long.tap()
    let brief = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Brief.md'")).firstMatch
    XCTAssertTrue(brief.waitForExistence(timeout: 8))
  }

  func testGridIsOptionalPerFolderOnIPad() throws {
    let app = try openProjects()
    let layout = app.buttons["Change layout"]
    layout.tap()
    XCTAssertEqual(layout.value as? String, "Grid")
    let first = app.buttons["2026-01-desktop-workspace"]
    let second = app.buttons["2026-02-design-library"]
    let long = app.buttons["2026-07-user-research-interviews-and-accessibility-notes"]
    XCTAssertTrue(long.waitForExistence(timeout: 10))
    captureWorkspace("project-grid")
    XCTAssertGreaterThanOrEqual(first.frame.width, 232)
    if app.windows.firstMatch.frame.width >= 820 {
      XCTAssertEqual(first.frame.minY, second.frame.minY, accuracy: 1)
    }
    XCTAssertLessThanOrEqual(first.frame.height, 96)
    XCTAssertEqual(first.frame.height, long.frame.height, accuracy: 1)
    XCTAssertFalse(first.frame.intersects(second.frame))
    XCUIDevice.shared.orientation = .portrait
    XCTAssertTrue(first.wait(for: \.isHittable, toEqual: true, timeout: 8))
    captureWorkspace("project-grid-portrait")
    XCTAssertGreaterThanOrEqual(first.frame.width, 232)
    XCTAssertFalse(first.frame.intersects(second.frame))
    reveal(long, in: app)
    long.tap()
    let brief = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Brief.md'")).firstMatch
    XCTAssertTrue(brief.waitForExistence(timeout: 8))
    XCTAssertEqual(layout.value as? String, "List")
    app.buttons["Back"].tap()
    XCTAssertTrue(first.waitForExistence(timeout: 8))
    XCTAssertEqual(layout.value as? String, "Grid")
    layout.tap()
    XCTAssertEqual(layout.value as? String, "List")
    XCTAssertGreaterThanOrEqual(second.frame.minY, first.frame.maxY)
  }

  func testAccessibleProjectFoldersOnIPad() throws {
    let app = try openProjects(accessible: true)
    let first = app.buttons["2026-01-desktop-workspace"]
    let second = app.buttons["2026-02-design-library"]
    XCTAssertTrue(second.waitForExistence(timeout: 8))
    XCTAssertEqual(app.buttons["Change layout"].value as? String, "List")
    captureWorkspace("project-list-accessible")
    XCTAssertGreaterThanOrEqual(second.frame.minY, first.frame.maxY)
    app.buttons["Change layout"].tap()
    captureWorkspace("project-grid-accessible")
    XCTAssertEqual(first.frame.minX, second.frame.minX, accuracy: 1)
    XCTAssertGreaterThan(second.frame.minY, first.frame.maxY)
    XCTAssertGreaterThan(first.frame.height, 80)
  }
  #endif

  func testExpandedFolderAlignment() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Requires a landscape workspace.")
    continueAfterFailure = false
    let app = XCUIApplication()
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    app.launchArguments = ["--demo-host", "--resize-demo", "--demo-duo-landscape"]
    app.launch()
    let sidebar = app.buttons["Hide sidebar"]
    XCTAssertTrue(sidebar.waitForExistence(timeout: 20), app.debugDescription)
    let notes = app.buttons.matching(NSPredicate(format: "label == %@", "notes")).firstMatch
    XCTAssertTrue(notes.wait(for: \.isHittable, toEqual: true, timeout: 8), app.debugDescription)
    notes.tap()
    let pin = app.buttons["Unpin notes"]
    XCTAssertTrue(pin.waitForExistence(timeout: 8), app.debugDescription)
    let change = app.buttons["Change layout"]
    let results = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "comparison.md")).firstMatch
    XCTAssertTrue(results.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertEqual(change.value as? String, "List")
    XCTAssertGreaterThanOrEqual(results.frame.height, 44)
    XCTAssertLessThan(results.frame.height, 96)
    captureWorkspace("expanded-folder-list")
    change.tap()
    captureWorkspace("expanded-folder")
    for tool in [pin, change, app.buttons["Forward"], app.buttons["Folder menu"], app.buttons["Switch host"]] {
      XCTAssertEqual(tool.frame.midY, sidebar.frame.midY, accuracy: 2, tool.label)
    }
    XCTAssertLessThan(results.frame.height, 180)
    XCTAssertFalse(results.label.contains("Not Opened Yet"))
    XCTAssertEqual(results.label.components(separatedBy: "comparison.md").count, 2)
    XCTAssertTrue(pin.isHittable)
    pin.tap()
    XCTAssertTrue(app.buttons["Pin notes"].waitForExistence(timeout: 5))
    app.buttons["Pin notes"].tap()
    XCTAssertTrue(pin.waitForExistence(timeout: 5))
  }

  func testVNCKeychainRecall() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host", "--demo-vnc-logins"]
    app.launch()
    let viewer = app.buttons["Open Screen"]
    XCTAssertTrue(viewer.wait(for: \.isHittable, toEqual: true, timeout: 20))
    viewer.tap()
    let port = app.textFields["VNC port"]
    let password = app.secureTextFields.firstMatch
    let remember = app.switches["Save in Keychain"]
    let forget = app.buttons["Forget saved login"]
    XCTAssertTrue(remember.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertEqual(remember.value as? String, "1")
    app.buttons["VNC Password"].tap()
    XCTAssertEqual(port.value as? String, "5900")
    port.tap()
    port.typeText("5907")
    XCTAssertEqual(port.value as? String, "5907")
    password.tap()
    password.typeText("demo")
    let connect = app.buttons["Connect"]
    func reopen() {
      app.buttons["Close"].tap()
      XCTAssertTrue(viewer.wait(for: \.isHittable, toEqual: true, timeout: 6), app.debugDescription)
      viewer.tap()
    }
    func connectAndReturn(usingKeyboard: Bool = false) {
      if usingKeyboard {
        password.typeText(XCUIKeyboardKey.return.rawValue)
      } else {
        reveal(connect, in: app)
        connect.tap()
      }
      let control = app.descendants(matching: .any)["Control remote desktop"].firstMatch
      XCTAssertTrue(control.waitForExistence(timeout: 12), app.debugDescription)
      XCTAssertTrue(control.wait(for: \.isEnabled, toEqual: true, timeout: 12), app.debugDescription)
      app.declinePasswordOffer()
      app.disconnectDesktop()
      XCTAssertTrue(port.waitForExistence(timeout: 8), app.debugDescription)
    }
    connectAndReturn(usingKeyboard: true)
    XCTAssertTrue(forget.waitForExistence(timeout: 6))
    reopen()
    XCTAssertTrue(forget.waitForExistence(timeout: 8))
    XCTAssertEqual(port.value as? String, "5907")
    XCTAssertTrue(app.buttons["Saved ports"].exists)
    captureWorkspace("saved-vnc")
    // The synthetic server requires a password. A second desktop proves reuse.
    connectAndReturn()
    reveal(forget, in: app)
    forget.tap()
    app.buttons["Forget Login"].tap()
    XCTAssertTrue(forget.waitForNonExistence(timeout: 5))
    reopen()
    XCTAssertTrue(port.waitForExistence(timeout: 6))
    // The port survives in the live draft even though its persistent shortcut is gone.
    XCTAssertEqual(port.value as? String, "5907")
    XCTAssertFalse(app.buttons["Saved ports"].exists)
  }
  #endif

  func testVNCEditing() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host", "--demo-desktop"]
    app.launch()
    let viewer = app.buttons["Open Screen"]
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
    let exit = app.buttons["screen.disconnect"]
    XCTAssertTrue(exit.isHittable)
    XCTAssertFalse(exit.frame.intersects(control.frame))
    XCTAssertEqual(exit.label, "Disconnect from Sample desktop")
    captureWorkspace("screen-live")
    exit.tap()
    let confirm = app.buttons["Disconnect"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertFalse(app.staticTexts["Your SSH connection stays open."].exists)
    captureWorkspace("screen-confirm")
    let cancel = app.buttons["Cancel"]
    if cancel.isHittable {
      cancel.tap()
    } else {
      // iPad and unfolded Duo anchor the popover to the toolbar. Tap the visible window.
      app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.7)).tap()
    }
    XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
    XCTAssertTrue(show.isHittable, "Cancel must preserve control and the live frame.")
    show.tap()
    let hide = app.buttons["keyboard.chevron.compact.down"]
    XCTAssertTrue(hide.waitForExistence(timeout: 5))
    app.typeText("sample" + XCUIKeyboardKey.delete.rawValue + "e")
    let remoteTab = app.buttons["remote-key-Tab"]
    XCTAssertTrue(remoteTab.wait(for: \.isHittable, toEqual: true, timeout: 8), app.debugDescription)
    remoteTab.tap()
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
    app.buttons["Edit remote desktop"].tap()
    app.buttons["Send Shortcut"].tap()
    XCTAssertTrue(app.buttons["Control-Space"].waitForExistence(timeout: 5))
    app.buttons["Control-Space"].tap()
    control.tap()
    XCTAssertTrue(show.waitForNonExistence(timeout: 5))
    app.disconnectDesktop()
    XCTAssertTrue(connect.waitForExistence(timeout: 5))
  }

  func testVNCMiniKeyboard() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host", "--demo-desktop"]
    app.launch()
    let viewer = app.buttons["Open Screen"]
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
    app.disconnectDesktop()
    XCTAssertTrue(connect.waitForExistence(timeout: 5))
  }

  func testVNCZoomAndRemoteResolution() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host", "--demo-desktop"]
    app.launch()
    let viewer = app.buttons["Open Screen"]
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
    app.disconnectDesktop()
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

  /// A pinned sidebar can leave a compact reader even on an expanded device.
  private func openBesideReader(in app: XCUIApplication) {
    let beside = app.buttons["Open beside reader"]
    if !beside.exists || !beside.isHittable {
      let actions = app.buttons["Document actions"]
      XCTAssertTrue(actions.wait(for: \.isHittable, toEqual: true, timeout: 6), app.debugDescription)
      actions.tap()
    }
    XCTAssertTrue(beside.wait(for: \.isHittable, toEqual: true, timeout: 6), app.debugDescription)
    beside.tap()
  }

  private func openRunMonitor(in app: XCUIApplication) {
    let port = app.textFields["Website port"]
    XCTAssertTrue(port.wait(for: \.isHittable, toEqual: true, timeout: 8), app.debugDescription)
    let choices = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Run monitor"))
    XCTAssertTrue(choices.firstMatch.wait(for: \.isHittable, toEqual: true, timeout: 6), app.debugDescription)
    XCTAssertEqual(choices.count, 1, "The covered sidebar must not expose a duplicate website action.")
    choices.element.tap()
    XCTAssertTrue(port.waitForNonExistence(timeout: 6), app.debugDescription)
  }

  /// The iPad sheet can move between two XCTest frame queries as the keypad settles.
  /// Compare the controls in a single layout, including the cancel button in the bar.
  private func websiteButtonOffset(in app: XCUIApplication) throws -> CGFloat {
    var items = [try app.snapshot()]
    var port, open, cancel: CGRect?
    while let item = items.popLast() {
      switch (item.elementType, item.label) {
      case (.textField, "Website port"): port = item.frame
      case (.button, "Open"): open = item.frame
      case (.button, "Cancel"): cancel = item.frame
      default: items.append(contentsOf: item.children)
      }
    }
    let field = try XCTUnwrap(port)
    let button = try XCTUnwrap(open)
    XCTAssertGreaterThan(button.minY, field.maxY)
    XCTAssertFalse(try XCTUnwrap(cancel).intersects(field))
    return button.midY - field.midY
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
    openBesideReader(in: app)
    XCTAssertTrue(port.wait(for: \.isHittable, toEqual: true, timeout: 8))
    let open = app.buttons["Open"]
    XCTAssertFalse(open.isEnabled)
    port.tap()
    _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
    port.typeText("65536")
    XCTAssertTrue(app.staticTexts["Enter a port from 1 to 65535."].waitForExistence(timeout: 4))
    let offset = try websiteButtonOffset(in: app)
    XCTAssertFalse(open.isEnabled)
    capture("invalid-port")
    port.typeText("\n")
    XCTAssertEqual(port.value as? String, "65536")
    XCTAssertTrue(cancel.isHittable)
    let clear = app.buttons["Clear port"]
    clear.tap()
    XCTAssertTrue(clear.waitForNonExistence(timeout: 3))
    port.typeText("6006")
    XCTAssertEqual(port.value as? String, "6006")
    XCTAssertTrue(open.isHittable && open.isEnabled)
    XCTAssertEqual(try websiteButtonOffset(in: app), offset, accuracy: 2)
    capture("beside")
    port.typeText("\n")
    XCTAssertTrue(port.waitForNonExistence(timeout: 6), app.debugDescription)
    let close = app.buttons["Close this page"]
    XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 12), app.debugDescription)
    let chart = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "learning rate")).firstMatch
    XCTAssertTrue(chart.waitForExistence(timeout: 15))
    capture("two-pages")
    close.tap()
    XCTAssertTrue(page.staticTexts.matching(NSPredicate(
      format: "label CONTAINS %@", "preferred template B")).firstMatch.waitForExistence(timeout: 10))
    openBesideReader(in: app)
    XCTAssertTrue(cancel.waitForExistence(timeout: 5))
    cancel.tap()
    XCTAssertTrue(port.waitForNonExistence(timeout: 5))

    if drawer.exists { drawer.tap() }
    let home = app.buttons["Home folder"]
    XCTAssertTrue(home.wait(for: \.isHittable, toEqual: true, timeout: 6), app.debugDescription)
    home.tap()
    XCTAssertTrue(app.staticTexts["1 folder"].waitForExistence(timeout: 6), app.debugDescription)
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
    openBesideReader(in: app)
    let cancel = app.buttons["Cancel"]
    XCTAssertTrue(cancel.waitForExistence(timeout: 5))
    cancel.tap()
    XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
    resize.tap()
    XCTAssertTrue(beside.waitForNonExistence(timeout: 5))
    XCTAssertTrue(report.waitForExistence(timeout: 10))
    XCTAssertLessThanOrEqual(page.frame.width, 382)
    resize.tap()
    openBesideReader(in: app)
    openRunMonitor(in: app)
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
    XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    openBesideReader(in: app)
    XCTAssertTrue(cancel.waitForExistence(timeout: 5))
    cancel.tap()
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

  #if targetEnvironment(simulator)
  func testSampleWorkspaceFromWelcome() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-empty"]
    app.launch()
    let samples = app.buttons["Explore sample files"]
    XCTAssertTrue(samples.waitForExistence(timeout: 18))
    reveal(samples, in: app)
    samples.tap()
    let open = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Continue reading")).firstMatch
    XCTAssertTrue(open.wait(for: \.isHittable, toEqual: true, timeout: 15))
    open.tap()
    XCTAssertTrue(app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "preferred template B"))
      .firstMatch.waitForExistence(timeout: 25))
    captureWorkspace("sample-review")
    app.buttons["Close sample workspace"].tap()
    XCTAssertTrue(samples.waitForExistence(timeout: 6))
    XCTAssertFalse(open.exists)
  }

  /// Native App Store captures. The demo profile has no saved user data.
  func testStoreScreens() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host"]
    let pad = UIDevice.current.userInterfaceIdiom == .pad
    XCUIDevice.shared.orientation = pad ? .landscapeLeft : .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    app.launch()
    let open = continueButton(in: app)
    XCTAssertTrue(open.waitForExistence(timeout: 20))
    reveal(open, in: app)
    captureWorkspace("store-home")
    open.tap()
    let report = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "preferred template B")).firstMatch
    XCTAssertTrue(report.waitForExistence(timeout: 25))
    app.webViews.firstMatch.swipeDown()
    XCTAssertTrue(report.wait(for: \.isHittable, toEqual: true, timeout: 8))
    captureWorkspace("store-report")
    let chart = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "learning rate")).firstMatch
    if pad {
      openBesideReader(in: app)
      openRunMonitor(in: app)
      XCTAssertTrue(chart.waitForExistence(timeout: 18))
      XCTAssertTrue(report.exists)
      captureWorkspace("store-split")
      app.buttons["Close this page"].tap()
    } else {
      app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Search,")).firstMatch.tap()
      let input = app.textFields["Path, port or host"]
      XCTAssertTrue(input.waitForExistence(timeout: 6))
      input.tap()
      input.typeText(":6006\n")
      XCTAssertTrue(chart.waitForExistence(timeout: 18))
      captureWorkspace("store-web")
    }
    app.terminate()
    app.launch()
    XCTAssertTrue(open.waitForExistence(timeout: 20))
    let study = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "poster-study")).firstMatch
    XCTAssertTrue(study.waitForExistence(timeout: 8))
    reveal(study, in: app)
    study.tap()
    let samples = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "samples")).firstMatch
    XCTAssertTrue(samples.waitForExistence(timeout: 15))
    captureWorkspace("store-folder")
    reveal(samples, in: app)
    samples.tap()
    let grid = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "grid-0031.png")).firstMatch
    XCTAssertTrue(grid.waitForExistence(timeout: 15))
    captureWorkspace("store-gallery")
    reveal(grid, in: app)
    grid.tap()
    XCTAssertTrue(app.images.matching(NSPredicate(format: "label CONTAINS %@", "grid-0031"))
      .firstMatch.waitForExistence(timeout: 12))
    captureWorkspace("store-image")
  }

  /// Start with the Duo open. XCUIScreen.main can return the inactive cover, so
  /// allow a host capture of primary-1 at each checkpoint.
  func testUnfoldedStoreScreens() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] == "iPhone19,4")
    func capture(_ name: String) {
      if ProcessInfo.processInfo.environment["DUO_STORE_CAPTURE"] == "1" {
        print("Duo capture: " + name)
        Thread.sleep(forTimeInterval: 4)
      }
    }
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host"]
    app.launch()
    let hide = app.buttons["Hide sidebar"]
    let open = continueButton(in: app)
    XCTAssertTrue(open.waitForExistence(timeout: 20))
    try XCTSkipUnless(hide.waitForExistence(timeout: 5), "Open the Duo in landscape with its sidebar visible.")
    hide.tap()
    XCTAssertTrue(app.buttons["Show sidebar"].waitForExistence(timeout: 5))
    XCTAssertGreaterThan(app.staticTexts["Recent"].frame.minX, app.staticTexts["Places"].frame.minX)
    capture("wide")
    open.tap()
    let report = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "preferred template B")).firstMatch
    XCTAssertTrue(report.waitForExistence(timeout: 25))
    // The outer WebView may report the floating Home bar as its own frame.
    let page = try XCTUnwrap(app.webViews.allElementsBoundByIndex.max { $0.frame.height < $1.frame.height })
    page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).press(
      forDuration: 0.08, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)))
    let actions = app.buttons["Document actions"]
    XCTAssertTrue(actions.waitForExistence(timeout: 8))
    capture("reader")
    actions.tap()
    let beside = app.buttons["Open beside reader"]
    XCTAssertTrue(beside.waitForExistence(timeout: 6))
    beside.tap()
    openRunMonitor(in: app)
    let chart = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "learning rate")).firstMatch
    XCTAssertTrue(chart.waitForExistence(timeout: 18))
    XCTAssertTrue(report.exists)
    XCTAssertLessThan(report.frame.midX, chart.frame.midX)
    capture("split")

    app.terminate()
    app.launch()
    let study = app.buttons.matching(NSPredicate(format: "label == %@", "poster-study")).firstMatch
    XCTAssertTrue(study.waitForExistence(timeout: 15))
    study.tap()
    let samples = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "samples")).firstMatch
    XCTAssertTrue(samples.waitForExistence(timeout: 12))
    XCTAssertTrue(hide.exists)
    capture("folder")
    samples.tap()
    let grid = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "grid-0031.png")).firstMatch
    XCTAssertTrue(grid.waitForExistence(timeout: 12))
    grid.tap()
    XCTAssertTrue(app.images.matching(NSPredicate(format: "label CONTAINS %@", "grid-0031"))
      .firstMatch.waitForExistence(timeout: 12))
    capture("poster")
  }

  func testExpandedHomeBar() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Uses an inner-display sized window.")
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = XCUIApplication()
    let page = openReport(in: app, arguments: ["--resize-demo", "--demo-duo-landscape", "--demo-side-layout"])
    let bar = app.buttons["workspace.homeBar"]
    let hide = app.buttons["Hide sidebar"]
    XCTAssertTrue(bar.wait(for: \.isHittable, toEqual: true, timeout: 8))
    XCTAssertTrue(hide.waitForExistence(timeout: 5))
    XCTAssertLessThan(bar.frame.height, 80, "The tap target must stay on the visible bar.")
    captureWorkspace("inner-reader")
    bar.tap()
    let handle = app.buttons["workspace.dismissHome"]
    XCTAssertTrue(handle.waitForExistence(timeout: 5))
    captureWorkspace("inner-home")
    handle.tap()
    XCTAssertTrue(page.wait(for: \.isHittable, toEqual: true, timeout: 5))
    // The outer WebView can inherit the floating bar's accessibility frame.
    func viewport() throws -> CGRect {
      try XCTUnwrap(app.webViews.allElementsBoundByIndex.map(\.frame).max { $0.height < $1.height })
    }
    let pinned = try viewport()
    XCTAssertGreaterThan(pinned.height, 400)
    hide.tap()
    let show = app.buttons["Show sidebar"]
    XCTAssertTrue(show.wait(for: \.isHittable, toEqual: true, timeout: 5))
    XCTAssertTrue(page.staticTexts.firstMatch.exists)
    captureWorkspace("wide-reader")
    let reader = try viewport()
    XCTAssertEqual(reader.minY, pinned.minY, accuracy: 2)
    XCTAssertEqual(reader.height, pinned.height, accuracy: 2)
    XCTAssertGreaterThan(reader.width, pinned.width)
    bar.tap()
    XCTAssertTrue(handle.waitForExistence(timeout: 5))
    func checkHome(_ name: String) {
      let resume = continueButton(in: app)
      XCTAssertTrue(resume.wait(for: \.isHittable, toEqual: true, timeout: 5))
      captureWorkspace(name)
      XCTAssertEqual(resume.frame.midX, reader.midX, accuracy: 3)
      XCTAssertGreaterThan(resume.frame.width, reader.width - 56)
      let places = app.staticTexts["Places"]
      let recent = app.staticTexts["Recent"]
      XCTAssertTrue(places.exists && recent.exists)
      XCTAssertEqual(places.frame.minY, recent.frame.minY, accuracy: 2)
      XCTAssertGreaterThan(recent.frame.minX - places.frame.minX, 260)
    }
    checkHome("wide-home")
    handle.tap()
    app.buttons["Back"].tap()
    checkHome("wide-start")
    XCTAssertLessThan(app.buttons["Switch host"].frame.minY - reader.minY, 36)
    show.tap()
    app.buttons.matching(NSPredicate(format: "label == %@", "notes")).firstMatch.tap()
    XCTAssertTrue(app.buttons["Folder menu"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "comparison.md"))
      .firstMatch.waitForExistence(timeout: 8))
    captureWorkspace("inner-folder")
  }

  func testDuoHomeColumnsAdaptToCover() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Uses both Duo window sizes.")
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host", "--demo-recent-media", "--resize-demo",
                           "--demo-duo-landscape", "--demo-side-layout"]
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    app.launch()
    let hide = app.buttons["Hide sidebar"]
    XCTAssertTrue(hide.waitForExistence(timeout: 15))
    hide.tap()
    let resize = app.buttons["Change workspace width"]
    let show = app.buttons["Show sidebar"]
    let latest = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "night-train.mp4")).firstMatch
    XCTAssertTrue(show.wait(for: \.isHittable, toEqual: true, timeout: 5))
    XCTAssertTrue(latest.isHittable)
    captureWorkspace("wide-media")
    let places = app.staticTexts["Places"]
    let recent = app.staticTexts["Recent"]
    XCTAssertEqual(places.frame.minY, recent.frame.minY, accuracy: 2)
    resize.tap()
    XCTAssertTrue(show.waitForNonExistence(timeout: 5))
    XCTAssertTrue(latest.wait(for: \.isHittable, toEqual: true, timeout: 5))
    XCTAssertLessThanOrEqual(latest.frame.width, 382)
    captureWorkspace("cover-media")
    // The media fixture has no pins. Its single Home folder needs no heading on the cover.
    let folder = app.buttons["Home folder"]
    XCTAssertTrue(folder.isHittable)
    XCTAssertFalse(places.exists)
    XCTAssertGreaterThan(recent.frame.minY, folder.frame.maxY)
    XCTAssertEqual(recent.frame.minX, latest.frame.minX + 4, accuracy: 2)
    resize.tap()
    XCTAssertTrue(show.wait(for: \.isHittable, toEqual: true, timeout: 5))
    XCTAssertEqual(places.frame.minY, recent.frame.minY, accuracy: 2)
    XCTAssertGreaterThan(recent.frame.minX, places.frame.maxX)
  }

  func testDuoLargeTextStacksHome() throws {
    try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Uses an inner-display sized window.")
    continueAfterFailure = false
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host", "--resize-demo", "--demo-duo-landscape", "--demo-side-layout",
                           "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
    app.launch()
    let hide = app.buttons["Hide sidebar"]
    XCTAssertTrue(hide.waitForExistence(timeout: 15))
    hide.tap()
    XCTAssertTrue(app.buttons["Show sidebar"].wait(for: \.isHittable, toEqual: true, timeout: 5))
    captureWorkspace("large-home")
    let places = app.staticTexts["Places"]
    let recent = app.staticTexts["Recent"]
    XCTAssertLessThan(places.frame.maxY, recent.frame.minY)
    XCTAssertEqual(places.frame.minX, recent.frame.minX, accuracy: 2)
    XCTAssertTrue(continueButton(in: app).isHittable)
  }
  #endif

  func testHTMLMenuPermission() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--demo-host"]
    app.launch()
    let search = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Search,")).firstMatch
    XCTAssertTrue(search.waitForExistence(timeout: 10))
    search.tap()
    let input = app.textFields["Path, port or host"]
    XCTAssertTrue(input.waitForExistence(timeout: 5))
    input.tap()
    input.typeText("/runs/poster-study/eval.html\n")
    let page = app.webViews.staticTexts["Template preferences"]
    XCTAssertTrue(page.waitForExistence(timeout: 15), app.debugDescription)
    XCTAssertFalse(app.buttons["Allow internet resources for this host"].exists)
    captureWorkspace("html-reader")
    let actions = app.buttons["Document actions"]
    func change(_ title: String, prefix: String) {
      XCTAssertTrue(actions.wait(for: \.isHittable, toEqual: true, timeout: 8))
      actions.tap()
      let option = app.buttons[title]
      XCTAssertTrue(option.waitForExistence(timeout: 5), app.debugDescription)
      option.tap()
      let decision = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
      XCTAssertTrue(decision.waitForExistence(timeout: 5), app.debugDescription)
      if prefix == "Cancel" { captureWorkspace("html-host-confirmation") }
      decision.tap()
    }
    change("Internet resources blocked…", prefix: "Cancel")
    change("Internet resources blocked…", prefix: "Allow for ")
    change("Internet resources allowed…", prefix: "Block for ")
    XCTAssertTrue(page.waitForExistence(timeout: 10))
    actions.tap()
    XCTAssertTrue(app.buttons["Internet resources blocked…"].waitForExistence(timeout: 5))
  }

  func testReaderHomeGesture() throws {
    let app = XCUIApplication()
    let page = openReport(in: app)
    let bar = app.buttons["workspace.homeBar"]
    let handle = app.buttons["workspace.dismissHome"]
    let menu = app.buttons["Document actions"]
    captureWorkspace("reader-start")
    XCTAssertTrue(bar.wait(for: \.isHittable, toEqual: true, timeout: 10), app.debugDescription)
    XCTAssertTrue(menu.waitForExistence(timeout: 5))
    XCTAssertGreaterThanOrEqual(bar.frame.height, 44)
    if isDuoCover(app) {
      XCTAssertTrue(menu.isHittable)
      XCTAssertGreaterThan(menu.frame.midX, bar.frame.maxX)
      XCTAssertFalse(app.buttons["Settings"].isHittable)
      XCTAssertFalse(app.buttons["Open Screen"].isHittable)
    }
    captureWorkspace("floating-reader")
    let startWidth = bar.frame.width
    let point = page.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.66))
    point.press(forDuration: 0.12, thenDragTo: point.withOffset(CGVector(dx: 0, dy: -150)))
    XCTAssertFalse(handle.exists)
    let shrunk = expectation(for: NSPredicate { element, _ in
      ((element as? XCUIElement)?.frame.width ?? startWidth) < startWidth - 10
    }, evaluatedWith: bar)
    wait(for: [shrunk], timeout: 6)
    captureWorkspace("minimized")
    let line = page.staticTexts.firstMatch
    let originalY = line.frame.minY
    let origin = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    origin.press(forDuration: 0.12, thenDragTo: origin.withOffset(CGVector(dx: 0, dy: -126)))
    XCTAssertTrue(handle.wait(for: \.isHittable, toEqual: true, timeout: 5), app.debugDescription)
    XCTAssertTrue(app.buttons["Home folder"].exists)
    XCTAssertFalse(menu.isHittable)
    if isDuoCover(app) {
      XCTAssertTrue(app.buttons["Settings"].isHittable)
      XCTAssertTrue(app.buttons["Open Screen"].isHittable)
    }
    captureWorkspace("temporary-home")
    let grabber = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    grabber.press(forDuration: 0.12, thenDragTo: grabber.withOffset(CGVector(dx: 0, dy: 146)))
    XCTAssertTrue(bar.wait(for: \.isHittable, toEqual: true, timeout: 5))
    XCTAssertEqual(originalY, line.frame.minY, accuracy: 3)
    bar.tap()
    XCTAssertTrue(handle.waitForExistence(timeout: 5))
    handle.tap()
    XCTAssertTrue(menu.wait(for: \.isHittable, toEqual: true, timeout: 5))
    menu.tap()
    let find = app.buttons["Find in Document"]
    XCTAssertTrue(find.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertFalse(app.buttons["Open Location"].exists)
    captureWorkspace("document-actions")
    find.tap()
    XCTAssertTrue(app.textFields["Find in document"].waitForExistence(timeout: 5))
  }

  func testCompactOutlineMotion() throws {
    for mode in ["full", "reduced", "off"] {
      let app = XCUIApplication()
      app.launchEnvironment["RELAYBAR_MOTION"] = mode
      let page = openReport(in: app)
      try XCTSkipIf(app.buttons["Show sidebar"].exists || app.buttons["Hide sidebar"].exists,
                    "The expanded reader uses a native popover or a pinned outline.")
      let location = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Search,")).firstMatch
      XCTAssertTrue(location.wait(for: \.isHittable, toEqual: true, timeout: 5))
      let actions = app.buttons["Document actions"]
      actions.tap()
      let outline = app.buttons["On this page"]
      XCTAssertTrue(outline.waitForExistence(timeout: 5))
      outline.tap()
      let done = app.buttons["Close outline"]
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
      XCTAssertTrue(actions.wait(for: \.isHittable, toEqual: true, timeout: 5))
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
    try XCTSkipUnless(app.windows.firstMatch.frame.width >= 652, "Two pages need a wider window.")
    openBesideReader(in: app)
    openRunMonitor(in: app)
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
