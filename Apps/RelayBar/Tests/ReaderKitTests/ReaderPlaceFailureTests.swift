import Combine
import Composition
import Foundation
import PreviewSupport
import ReaderCore
import XCTest
@testable import ReaderKit

/// At `8e6d4d5` the reader told every failure under its place, the app's own `reader/host` included, through its error
/// handler, in the words "<id>: <reason>", once; the app told only the rest. It does so again.
@MainActor
final class ReaderPlaceFailureTests: XCTestCase {
  private struct Failing: Feature {
    func run(_ context: FeatureContext) async throws { throw CompositionError("No broker.") }
  }

  func testAFailureOfTheAppsNodeBelowTheReadersPlaceIsShownByTheReaderOnce() async throws {
    let runtime = FeatureRuntime()
    try runtime.set {
      FeatureNode("reader") { ReaderPlaceNothing() } children: {
        FeatureNode("host") { Failing() }
      }
      FeatureNode("elsewhere") { Failing() }
    }
    let reader = ReaderComposition(runtime: runtime, at: "reader", plugins: BuiltInKinds.plugins,
                                   pluginChoices: Just(PluginChoices()).eraseToAnyPublisher())
    var shown: [String] = []
    reader.errorHandler = { shown.append($0.localizedDescription) }
    await runtime.settled()
    XCTAssertEqual(shown, ["reader/host: No broker."], "the reader's own place, and nothing of the app's elsewhere")
    withExtendedLifetime(reader) {}
    await runtime.shutdown()
  }
}

private struct ReaderPlaceNothing: Feature {
  func run(_ context: FeatureContext) async throws {}
}

/// The reader's tree, with a host's session so its remote realm runs, refuses no entry: no feature in the host's
/// realm gives an id an enclosing place gives without declaring that it replaces it.
@MainActor
final class ReaderNearerEntryTests: XCTestCase {
  func testTheReadersTreeWithAHostRefusesNoEntry() async throws {
    let preferences = FileManager.default.temporaryDirectory.appendingPathComponent("nearer-\(UUID()).json")
    defer { try? FileManager.default.removeItem(at: preferences) }
    let reader = ReaderComposition(preferencesURL: preferences, remoteSession: FixedRemoteSession(PartialRemoteSession()))
    try await reader.start()
    await reader.runtime.settled()
    let refused = reader.runtime.statuses.compactMap { status -> String? in
      guard case .failed(let reason) = status.phase, reason.contains("enclosing") else { return nil }
      return "\(status.id): \(reason)"
    }
    XCTAssertEqual(refused, [])
    let realm = reader.remoteRealm + "/"
    XCTAssertTrue(reader.runtime.statuses.contains { $0.id.hasPrefix(realm) && $0.isActive }, "the host's realm runs")
    await reader.stop()
  }
}

/// A file is listed as its kind from the first paint: before the reader's tree has loaded anything, the additions on
/// are those its tree places, and they do not change as its nodes load.
@MainActor
final class ReaderFirstPaintTests: XCTestCase {
  func testAdditionsAreKnownBeforeAnythingLoadsAndHoldWhileTheTreeLoads() async throws {
    let preferences = FileManager.default.temporaryDirectory.appendingPathComponent("first-paint-\(UUID()).json")
    defer { try? FileManager.default.removeItem(at: preferences) }
    let reader = ReaderComposition(preferencesURL: preferences, remoteSession: FixedRemoteSession(PartialRemoteSession()))
    let moreImages = KindAddition.moreImages.id
    XCTAssertTrue(reader.runtime.placements.isEmpty, "nothing planned yet")
    XCTAssertTrue(reader.activeAdditions().contains(moreImages))
    XCTAssertEqual(reader.placeKinds().facts(forName: "a.heic").id, "image")
    var seen: [Set<String>] = []
    let watch = reader.activeAdditionChanges.sink { seen.append($0) }
    try await reader.start()
    await reader.runtime.settled()
    watch.cancel()
    XCTAssertFalse(seen.isEmpty)
    XCTAssertTrue(seen.allSatisfy { $0.contains(moreImages) }, "never off while the tree loads: \(seen)")

    // Off: the first answer after the switch is off, with nothing waiting on a load.
    var after: [Set<String>] = []
    let next = reader.activeAdditionChanges.dropFirst().sink { after.append($0) }
    try await reader.setPlugin(ReaderPlugins.moreImages, enabled: false)
    next.cancel()
    XCTAssertEqual(after.first.map { $0.contains(moreImages) }, false, "\(after)")
    XCTAssertEqual(reader.placeKinds().facts(forName: "a.heic").id, "file")
    await reader.stop()
  }
}

/// Gives a Markdown format of its own, so one of the two fails when Markdown is switched on beside it.
private struct OccupiesMarkdown: Feature {
  @Contribute(ReaderServices.PreviewFormats.self) var previews
  func run(_ context: FeatureContext) async throws {
    let descriptor = PreviewDescriptor(id: "markdown", title: "Occupied", extensions: ["md"], maximumBytes: 1)
    try previews.register(descriptor, in: context) { (_: ReaderPreviewRequest) -> PreviewResource<ReaderPreviewContent> in
      throw CompositionError("unused")
    }
  }
}

/// A Settings switch whose feature fails to load once the switch is applied: as at build 44, the switch itself
/// succeeds in Settings, and the failure is shown once, where the reader shows a failure, with its reason. An error in
/// applying the switch is thrown to Settings and not shown by the reader (`ReaderHostTests`).
@MainActor
final class SettingsSwitchFailureTests: XCTestCase {
  func testAFeatureThatFailsAfterASwitchIsShownOnceByTheReader() async throws {
    let preferences = FileManager.default.temporaryDirectory.appendingPathComponent("switch-\(UUID()).json")
    defer { try? FileManager.default.removeItem(at: preferences) }
    let reader = ReaderComposition(preferencesURL: preferences)
    try await reader.start()
    try await reader.setEnabled("markdown", false)
    try await reader.setAdditionalFeatures([FeatureNode("occupies-markdown") { OccupiesMarkdown() }])
    var shown: [String] = []
    reader.errorHandler = { shown.append($0.localizedDescription) }
    try await reader.setEnabled("markdown", true)
    await reader.runtime.settled()
    XCTAssertEqual(shown.count, 1, "\(shown)")
    // The reader's own format keeps its place in the tree's order; the other one fails, with its reason.
    XCTAssertTrue(shown.first?.hasPrefix("occupies-markdown: ") == true, "\(shown)")
    XCTAssertTrue(shown.first?.contains("also given by preview.markdown") == true, "\(shown)")
    await reader.stop()
  }
}
