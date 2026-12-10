import CompositionFixtures
import Foundation
import PreviewSupport
import ReaderCore
import ScreenEffectReports
import AppKit
import XCTest
@testable import ReaderKit

/// Nothing a test does can put a panel, an alert, Finder or another app on the screen: every such effect goes through
/// `ScreenEffects`, whose live form refuses in a test process.
@MainActor
final class ScreenEffectsTests: XCTestCase {
  /// The seam's own file, the one place RelayBar may call AppKit for these.
  static let seam = "Apps/RelayBar/Sources/ReaderKit/Services/ScreenEffects.swift"
  /// The files besides the seam allowed such calls, each with why.
  static let allowances: [ScreenEffectScan.Allowance] = [
    .init(seam, because: "the seam itself, whose live form refuses in a test process"),
    .init("Apps/RelayBar/Sources/RelayBar/InterfaceCheck.swift",
          because: "the owner's interface check, which starts a copy of the app on screen; it refuses to start in a test process"),
    .init("Apps/RelayBar/Sources/RelayBar/InterfaceCheckDriver.swift",
          because: "drives that copy on screen; it refuses to start in a test process"),
    .init("Packages/AppComposition/Sources/CompositionFixtures/QuietWindow.swift",
          because: "the tests' window, which keeps itself off screen and the test process from becoming active"),
    .init("Packages/AppComposition/Sources/CompositionFixtures/SourceScans.swift", because: "the scan's own patterns and self-test lines"),
  ]

  func testNoProductionCodeShowsAPanelAnAlertFinderOrAnotherAppOutsideTheSeam() throws {
    let found = try ScreenEffectScan.calls(under: ["Apps/RelayBar/Sources", "Packages/AppComposition/Sources"],
                                           allowing: Self.allowances)
    XCTAssertEqual(found, [], "a direct call that can put something on the screen, outside ScreenEffects.swift")
  }

  /// Every spelling the reviews named is caught, and nothing that shows nothing is.
  func testTheScanCatchesEveryWayAroundIt() {
    XCTAssertEqual(ScreenEffectScan.missedDodges(), [])
  }

  func testTheLiveSeamRefusesInATestProcessAndSaysWhatWasAsked() async throws {
    XCTAssertTrue(TestProcess.isRunning)
    let witnessed = Witnessed()
    ScreenEffectRefusals.$witness.withValue({ witnessed.add($0) }) {
      let panels = ReaderPanels.live
      XCTAssertNil(ScreenEffects.ask(.init(title: "A question", buttons: ["Yes", "No"])))
      XCTAssertNil(ScreenEffects.choose(.init(.save, title: "Export", prompt: "Export")))
      XCTAssertFalse(ScreenEffects.open(URL(string: "https://example.com")!))
      ScreenEffects.revealInFinder([URL(fileURLWithPath: "/tmp/a.png")])
      XCTAssertFalse(panels.confirmAction(ActionConfirmation(title: "Go on?", confirm: "Go On")))
      XCTAssertNil(panels.chooseUploadFile())
      XCTAssertFalse(panels.confirmUploadReplacement("a.png"))
      XCTAssertNil(panels.chooseFolderDownload("photos"))
      XCTAssertFalse(panels.confirmExportReplacement(["a.png"]))
      let shown = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.titled], backing: .buffered,
                           defer: true)
      shown.title = "Plain"
      ScreenEffects.bringForward(shown, restoringFromDock: true)
      ScreenEffects.toggleFullScreen(shown)
      XCTAssertFalse(shown.isVisible)
      ScreenEffects.setActivationPolicy(.regular)
      ScreenEffects.unhideWithoutActivation()
      ScreenEffects.showAboutPanel()
      ScreenEffects.quit()
      XCTAssertFalse(ScreenEffects.allowsInterfaceCheck())
      let menu = NSMenu(title: "Library actions")
      menu.addItem(withTitle: "Refresh", action: nil, keyEquivalent: "")
      let button = NSButton(title: "", target: nil, action: nil)
      button.toolTip = "Library actions"
      ScreenEffects.popUp(menu, at: .zero, in: button)
    }
    XCTAssertEqual(witnessed.all, [
      "the alert “A question”", "the panel “Export”", "another app opening https://example.com", "Finder showing a.png",
      "the alert “Go on?”", "the panel “Choose a file to upload”", "the alert “Replace “a.png” on the remote server?”",
      "the panel “Choose where to download photos”", "the alert “Replace exported files?”",
      "the window “Plain” coming forward", "the window “Plain” going full screen", "RelayBar joining the Dock",
      "RelayBar's windows unhidden", "the About panel", "RelayBar quitting", "the interface check",
      "the menu “Library actions” shown from code"
    ])
    XCTAssertTrue(ScreenEffectRefusals.refused.contains("Finder showing a.png"))
  }

  /// A test's own window keeps itself off screen, so it may be ordered in and keyed; the process cannot become active, so
  /// coming forward is nothing to refuse.
  func testATestsOwnWindowMayComeForwardOffScreen() {
    let window = QuietWindow(size: NSSize(width: 20, height: 20))
    let witnessed = Witnessed()
    ScreenEffectRefusals.$witness.withValue({ witnessed.add($0) }) {
      ScreenEffects.bringForward(window)
      ScreenEffects.toggleFullScreen(window)
      ScreenEffects.activate()
    }
    XCTAssertEqual(witnessed.all, [])
    XCTAssertTrue(window.isVisible)
    XCTAssertFalse(NSScreen.screens.contains { $0.frame.intersects(window.frame) })
    window.orderOut(nil)
  }

  /// A test that reaches a live effect without its own answers fails, naming the effect, and the run goes on: the failure
  /// the reporter would record is handed to this test, so the run keeps its known issues.
  func testARefusalFailsTheTestThatReachedItAndTheRunGoesOn() {
    XCTAssertTrue(ScreenEffectRefusals.failsTheTest)
    let failures = Witnessed()
    var after = false
    ScreenEffectRefusalReporter.$intercept.withValue({ failures.add($0) }) {
      ScreenEffects.showAboutPanel()
      after = true
    }
    XCTAssertTrue(after)
    XCTAssertEqual(failures.all.count, 1)
    XCTAssertTrue(failures.all.first?.contains("the About panel") == true)
  }

  /// A refusal from a detached task fails the run: XCTest takes the reporter's failure for the test that is running, and
  /// a refusal no test was failed for fails the run at its end. Shown by a child run of this bundle.
  func testARefusalFromADetachedTaskFailsTheRun() throws {
    guard !ChildTestRun.isChild else { return }
    let run = try ChildTestRun.run("ReaderKitTests.ScreenEffectsTests/testARefusalFromADetachedTaskInAChildRun")
    XCTAssertNotEqual(run.status, 0, run.output)
    XCTAssertTrue(run.output.contains("A test reached the About panel through the live screen effects"), run.output)
  }

  /// Run only in the child run above.
  func testARefusalFromADetachedTaskInAChildRun() async throws {
    try XCTSkipUnless(ChildTestRun.isChild, "runs only in the child run of testARefusalFromADetachedTaskFailsTheRun")
    await Task.detached { await MainActor.run { ScreenEffects.showAboutPanel() } }.value
  }

  /// A store a test forgot to give its own panels still shows nothing: Open in Default App, Reveal in Finder and the
  /// folder panel all reach the live seam and are refused.
  func testAStoreLeftWithTheLivePanelsShowsNothing() async throws {
    let composition = ReaderComposition(preferencesURL: nil)
    let store = LibraryStore(defaults: UserDefaults(suiteName: "ScreenEffects-\(UUID())")!, previews: composition)
    try await composition.start()
    XCTAssertTrue(store.canChooseLocalFolder)
    let witnessed = Witnessed()
    ScreenEffectRefusals.$witness.withValue({ witnessed.add($0) }) {
      store.transfers.revealInFinder(URL(fileURLWithPath: "/tmp/b.png"))
      store.openInDefaultApp(URL(fileURLWithPath: "/tmp/b.png"))
      store.presentOpenPanel()
      XCTAssertFalse(store.transfers.panels.confirmAction(ActionConfirmation(title: "Delete?", confirm: "Delete", isDestructive: true)))
    }
    XCTAssertEqual(witnessed.all, ["Finder showing b.png", "another app opening b.png", "the panel “Choose a folder”",
                                   "the alert “Delete?”"])
  }
}

/// What a seam's test saw refused.
final class Witnessed: @unchecked Sendable {
  private let lock = NSLock()
  private var seen: [String] = []
  func add(_ request: String) { lock.withLock { seen.append(request) } }
  var all: [String] { lock.withLock { seen } }
}
