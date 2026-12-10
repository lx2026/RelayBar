#if os(macOS)
import AppKit
import Composition
import CompositionFixtures
@testable import CompositionUI
import Foundation
import ReaderCore
import SwiftUI
import Testing

@testable import MobileCore

/// Plugins defined only in this test target, mounted through the app's reader plugins input in each host's realm. No
/// production file or screen names them.
enum MobileScreenTestPlugins {
  static let heading = PluginHeading(title: "Tests", position: 100)
  static let field = "mobile-screen-test-field"
  static let reason = "The sample feature could not start."
  /// Gives the sample plugin's field again in each host: its entry is refused, the sample's comes first.
  static let rival = PluginDescriptor(
    id: "mobile-screen-test-rival", title: "Rival Field", summary: "Gives a field another plugin already gives.",
    symbol: "testtube.2", isOnByDefault: true, group: heading, position: 20)
  /// Adds an extension to the image kind, which stays in effect, while its own feature fails to start. Off app-wide,
  /// on for the demo host: a failure beside a host's own choice.
  static let failing = PluginDescriptor(
    id: "mobile-screen-test-failing", title: "Failing Sample", summary: "Its feature cannot start.",
    symbol: "testtube.2", isOnByDefault: false, group: heading, position: 30)

  static let plugins: [Plugin] = [
    SampleKindPlugin.screenPlugin,
    Plugin(describedBy: rival, nodes: [
      .at(ReaderSite.self) { place in
        [FeatureNode("mobile-screen-test.rival") {
          RivalField(id: place == .localRoot ? SampleKindPlugin.field : "\(SampleKindPlugin.field) \(place)")
        }]
      }
    ]),
    Plugin(
      describedBy: failing, declares: failingExtension.declarations(), parts: [failingExtension],
      nodes: [.at(ReaderSite.self) { _ in [FeatureNode("mobile-screen-test.failing") { Failing() }] }]),
  ]
  static let failingExtension = ReaderExtension(
    id: "mobile-screen-test-failing",
    additions: [KindAddition(id: "mobile-screen-test-addition", kind: "image", extensions: ["mscrtst"])])

  /// Gives the field the sample plugin gives in a host, under the same id.
  struct RivalField: Feature {
    let id: String
    @Contribute(ReaderKeys.TypingFields.self) var fields
    @MainActor func run(_ context: FeatureContext) async throws {
      try fields.add(TypingFieldEntry(TypingField(identifier: id, leavesOn: [])))
    }
  }

  struct Failing: Feature {
    @MainActor func run(_ context: FeatureContext) async throws {
      throw CompositionError(MobileScreenTestPlugins.reason)
    }
  }
}

/// Draws one layout of the Plugins screen off screen as Settings hosts it, and returns what it drew.
@MainActor func drawPlugins(
  _ core: MobileComposition, layout: PluginsLayout, size: NSSize, realmTitle: @escaping (String) -> String,
  selection: String? = nil
) -> PluginsDrawing {
  let drawing = PluginsDrawing()
  core.composer.selection = selection
  let host = NSHostingView(
    rootView: NavigationStack {
      PluginsWorkspace(composer: core.composer, layout: layout, realmTitle: realmTitle)
    }
    .environment(\.pluginHostRealms, core.profiles.value.hosts.map(\.realm))
    .environment(\.pluginsDrawing, drawing))
  let window = QuietWindow(size: size)
  window.contentView = host
  host.frame = NSRect(origin: .zero, size: size)
  host.layoutSubtreeIfNeeded()
  host.display()
  window.contentView = nil
  return drawing
}
#endif
