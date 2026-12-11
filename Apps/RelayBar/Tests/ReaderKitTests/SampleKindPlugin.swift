import Composition
import Foundation
import ReaderCore
import XCTest
@testable import ReaderKit

/// A plugin defined only in this test target. It declares a file kind of its own through ReaderCore's contracts, as
/// its extension's static kind (kinds are static: read before any feature loads). No production file may name it.
enum SampleKindPlugin {
  static let ext = "smpl"
  /// The plugin's own viewer, which shows its kind: the window asks it what it can do and makes its session.
  static let viewer: ViewerID = "test-sample-viewer"
  static let viewerDefinition = FileViewerDefinition(
    id: viewer, kinds: ["test-sample-kind"], capabilities: { _ in [] }, presentation: .column, rail: .document,
    limits: ViewerLimits(maximumBytes: ["test-sample-kind": 1 << 20]),
    remote: RemoteLoadPolicy(fetch: .wholeOriginal, cacheVersion: .content),
    tiles: { _ in TilePolicy(local: .glyph, remote: .glyph) }, makeSession: { _ in StageSession(viewer) })
  static let kind = FileKindDefinition(
    id: "test-sample-kind", extensions: [ext], viewer: viewer, title: "Sample", typeName: { _ in "Sample" },
    words: { "\($0) sample" }, chip: { _ in "SMPL" }, symbol: "testtube.2", listGlyph: "testtube.2", group: .documents)
  /// Its own file action, for files of its kind, in the smallest form a plugin adds one: one placement, a row's menu,
  /// and one shortcut. Nothing names an app: each app draws it in its rows' menus after the app's own and takes the
  /// shortcut wherever it has a keyboard. Running it counts, so a test sees it ran; it opens nothing.
  static let action = FileActionContribution(
    id: "test-sample-action", placements: [.rowMenu(order: 9, separatorBefore: true)],
    shortcut: KeyShortcut("s", modifiers: [.control, .option, .command]), title: { _ in "Sample Action" },
    isVisible: { context in context.targets.contains { $0.file?.kind == kind.id } }, act: { _ in runs += 1 })
  @MainActor static var runs = 0
  /// An extension the plugin adds to the image kind, as More Image Formats adds its own: built in, so always on.
  static let addedExt = "smpx"
  static let addition = KindAddition(id: "test-sample-addition", kind: "image", extensions: [addedExt])
  /// The kind and its addition, and at the app's root the feature that gives the action: one entry in an app's plugins
  /// list mounts them.
  static let plugin = Plugin(builtIn: "test-sample", parts: [ReaderExtension(id: "test-sample", kinds: [kind], viewers: [viewerDefinition], additions: [addition])], nodes: [
    .at(ReaderSite.self) { place in
      if place == .localRoot { FeatureNode("test-sample.action") { SampleActionFeature() } }
    }
  ])

  /// A switchable plugin of the test target, mounted through the same plugins input: a feature of its own in each
  /// place the reader runs, offering a typing field. The Plugins screens list it, with what it offers, from the
  /// placements and stamps the runtime reports, with no change to any screen.
  static let switchable = PluginDescriptor(
    id: "test-sample-switch", title: "Sample Switch", summary: "A plugin only the tests define.", symbol: "testtube.2",
    isOnByDefault: true, group: PluginHeading(title: "Tests", position: 100), position: 10)
  static let field = "test-sample-field"
  static let screenPlugin = Plugin(describedBy: switchable, nodes: [
    .at(ReaderSite.self) { place in
      // One field per place: the key is seen from nested places, so each gives its own id.
      FeatureNode("test-sample.field") { SampleField(id: place == .localRoot ? field : "\(field) \(place)") }
    }
  ])

  /// Fails when a production source names the plugin, its kind or its extension.
  static func assertNoProductionFileNamesIt(sources: URL, file: StaticString = #filePath, line: UInt = #line) throws {
    let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?
      .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
    XCTAssertFalse(files.isEmpty, "no sources under \(sources.lastPathComponent)", file: file, line: line)
    for url in files {
      let text = try String(contentsOf: url, encoding: .utf8)
      for name in ["test-sample", "\"\(ext)\"", "\"\(addedExt)\"", "SampleKindPlugin"] {
        XCTAssertFalse(text.contains(name), "\(url.lastPathComponent) names \(name)", file: file, line: line)
      }
    }
  }
}

/// Test-only contribution key offered by `SampleField`.
enum SampleOffers: ContributionKey {
  typealias Entry = String
}

/// The test-only plugin's feature: it gives one test offer while it runs.
struct SampleField: Feature {
  let id: String
  @Contribute(SampleOffers.self) var offers
  @MainActor func run(_ context: FeatureContext) async throws {
    try offers.add(id, id: id)
  }
}

/// Gives the test plugin's file action.
struct SampleActionFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws { try actions.add(SampleKindPlugin.action.offered(by: context)) }
}
