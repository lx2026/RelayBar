import CompositionFixtures
import Foundation
import PreviewSupport
import SwiftUI
import Testing

@testable import MobileUI

/// Nothing a test does can put the share sheet, Save to Files or another app on the screen: every such effect goes
/// through `ScreenEffects`, whose live form refuses in a test process.
@Suite struct ScreenEffectsTests {
  static let seam = "Apps/RelayBarMobile/Sources/MobileUI/ScreenEffects.swift"

  @Test func noProductionCodeShowsASheetOrAnotherAppOutsideTheSeam() throws {
    #expect(try ScreenEffectScan.calls(under: "Apps/RelayBarMobile/Sources", allowing: Self.seam) == [])
  }

  @Test func theScanFindsEachKindOfCall() {
    for line in ["UIApplication.shared.open(url)", "UIActivityViewController(activityItems: [file], applicationActivities: nil)",
                 "openURL(url)", ".fileExporter(isPresented: $x, item: y, contentTypes: [.data])", "NSWorkspace.shared.open(url)"] {
      #expect(ScreenEffectScan.isCall(line), "\(line)")
    }
    for line in ["ScreenEffects.open(url, with: openURL)", "// openURL(url)", "@Environment(\\.openURL) private var openURL"] {
      #expect(!ScreenEffectScan.isCall(line), "\(line)")
    }
  }

  @MainActor @Test func theLiveSeamRefusesInATestProcessAndSaysWhatWasAsked() {
    #expect(TestProcess.isRunning)
    let seen = Seen()
    let opened = Seen()
    ScreenEffectRefusals.$witness.withValue({ seen.add($0) }) {
      ScreenEffects.open(URL(string: "https://example.com/a")!, with: OpenURLAction { opened.add($0.absoluteString); return .handled })
      #expect(!ScreenEffects.presentsShareSheet(URL(fileURLWithPath: "/tmp/notes.md")))
      #expect(!ScreenEffects.presentsSaveToFiles(URL(fileURLWithPath: "/tmp/notes.md")))
    }
    #expect(seen.all == ["another app opening https://example.com/a", "the share sheet for notes.md", "Save to Files for notes.md"])
    #expect(opened.all.isEmpty)
  }
}

/// What a seam's test saw.
final class Seen: @unchecked Sendable {
  private let lock = NSLock()
  private var seen: [String] = []
  func add(_ value: String) { lock.withLock { seen.append(value) } }
  var all: [String] { lock.withLock { seen } }
}
