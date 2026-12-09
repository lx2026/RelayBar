import Combine
import Composition
import Foundation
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
