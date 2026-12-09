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
