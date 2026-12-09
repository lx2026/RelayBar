import CompositionFixtures
import Foundation
import PreviewSupport
import ReaderCore
import XCTest
@testable import ReaderKit

/// Nothing a test does can put a panel, an alert, Finder or another app on the screen: every such effect goes through
/// `ScreenEffects`, whose live form refuses in a test process.
@MainActor
final class ScreenEffectsTests: XCTestCase {
  /// The seam's own file, the one place RelayBar may call AppKit for these.
  static let seam = "Apps/RelayBar/Sources/ReaderKit/Services/ScreenEffects.swift"

  func testNoProductionCodeShowsAPanelAnAlertFinderOrAnotherAppOutsideTheSeam() throws {
    let found = try ScreenEffectScan.calls(under: "Apps/RelayBar/Sources", allowing: Self.seam)
    XCTAssertEqual(found, [], "a direct call that can put something on the screen, outside ScreenEffects.swift")
  }

  func testTheScanFindsEachKindOfCall() {
    let lines = ["let panel = NSSavePanel()", "let p = NSOpenPanel()", "let alert = NSAlert()", "panel.runModal()",
                 "window.beginSheet(sheet)", "NSWorkspace.shared.open(url)", "NSWorkspace.shared.activateFileViewerSelecting([u])",
                 "UIApplication.shared.open(url)", "UIActivityViewController(activityItems: [], applicationActivities: nil)",
                 "_ = NSWorkspace .shared .open(url)"]
    for line in lines { XCTAssertTrue(ScreenEffectScan.isCall(line), line) }
    for line in ["// NSAlert() in a comment", "window is NSSavePanel", "/// shows NSWorkspace.shared.open(url)"] {
      XCTAssertFalse(ScreenEffectScan.isCall(line), line)
    }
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
    }
    XCTAssertEqual(witnessed.all, [
      "the alert “A question”", "the panel “Export”", "another app opening https://example.com", "Finder showing a.png",
      "the alert “Go on?”", "the panel “Choose a file to upload”", "the alert “Replace “a.png” on the remote server?”",
      "the panel “Choose where to download photos”", "the alert “Replace exported files?”"
    ])
    XCTAssertTrue(ScreenEffectRefusals.refused.contains("Finder showing a.png"))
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
      store.revealInFinder(URL(fileURLWithPath: "/tmp/b.png"))
      store.openInDefaultApp(URL(fileURLWithPath: "/tmp/b.png"))
      store.presentOpenPanel()
      XCTAssertFalse(store.panels.confirmAction(ActionConfirmation(title: "Delete?", confirm: "Delete", isDestructive: true)))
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
