import CompositionFixtures
import Foundation
import PreviewSupport
import ScreenEffectReports
import SwiftUI
import Testing

@testable import MobileUI

/// Nothing a test does can put the share sheet, Save to Files or another app on the screen: every such effect goes
/// through `ScreenEffects`, whose live form refuses in a test process.
@Suite struct ScreenEffectsTests {
  static let seam = "Apps/RelayBarMobile/Sources/MobileUI/ScreenEffects.swift"
  /// The files besides the seam allowed such calls, each with why.
  static let allowances: [ScreenEffectScan.Allowance] = [
    .init(seam, because: "the seam itself, whose live form refuses in a test process"),
    .init("Packages/AppComposition/Sources/CompositionFixtures/QuietWindow.swift",
          because: "the tests' window, which keeps itself off screen and the test process from becoming active"),
    .init("Packages/AppComposition/Sources/CompositionFixtures/SourceScans.swift", because: "the scan's own patterns and self-test lines"),
  ]

  @Test func noProductionCodeShowsASheetOrAnotherAppOutsideTheSeam() throws {
    #expect(try ScreenEffectScan.calls(under: ["Apps/RelayBarMobile/Sources", "Packages/AppComposition/Sources"],
                                       allowing: Self.allowances) == [])
  }

  /// Every spelling the reviews named is caught, and nothing that shows nothing is.
  @Test func theScanCatchesEveryWayAroundIt() {
    #expect(ScreenEffectScan.missedDodges() == [])
  }

  /// A test that reaches a live effect without its own answers fails, naming the effect, and the run goes on: the failure
  /// the reporter would record is handed to this test, so the run keeps its known issues.
  @Test func aRefusalFailsTheTestThatReachedItAndTheRunGoesOn() {
    #expect(ScreenEffectRefusals.failsTheTest)
    let failures = Seen()
    var after = false
    ScreenEffectRefusalReporter.$intercept.withValue({ failures.add($0) }) {
      #expect(!ScreenEffects.presentsShareSheet(URL(fileURLWithPath: "/tmp/notes.md")))
      after = true
    }
    #expect(after)
    #expect(failures.all.count == 1)
    #expect(failures.all.first?.contains("the share sheet for notes.md") == true)
  }

  /// A refusal from a detached task has no test to fail, as `Test.current` is not carried into it: the run fails at its
  /// end, naming the refusal. Shown by a child run of this bundle that runs only the test below.
  @Test func aRefusalFromADetachedTaskFailsTheRun() throws {
    try #require(!ChildTestRun.isChild)
    let run = try ChildTestRun.run("ScreenEffectsTests/aRefusalFromADetachedTaskInAChildRun")
    #expect(run.status != 0)
    #expect(run.output.contains("that no test was failed for: the share sheet for detached.md. The run fails."))
    #expect(run.output.contains("aRefusalFromADetachedTaskInAChildRun() passed"))
  }

  /// Run only in the child run above: its own test passes, and the refusal fails the run.
  @Test(.enabled(if: ChildTestRun.isChild, "runs only in the child run of aRefusalFromADetachedTaskFailsTheRun"))
  func aRefusalFromADetachedTaskInAChildRun() async {
    let shown = await Task.detached { ScreenEffects.presentsShareSheet(URL(fileURLWithPath: "/tmp/detached.md")) }.value
    #expect(!shown)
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
