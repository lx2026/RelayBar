import Composition
import Foundation
import ReaderCore
import XCTest

/// A plugin defined only in this test target. It declares a file kind of its own through ReaderCore's contracts, as
/// its extension's static kind (kinds are static: read before any feature loads). No production file may name it.
enum SampleKindPlugin {
  static let ext = "smpl"
  /// The plugin's own viewer, which the stage does not show yet (Task 120, stage step 2).
  static let viewer: ViewerID = "test-sample-viewer"
  static let kind = FileKindDefinition(
    id: "test-sample-kind", extensions: [ext], viewer: viewer, title: "Sample", typeName: { _ in "Sample" },
    words: { "\($0) sample" }, chip: { _ in "SMPL" }, symbol: "testtube.2", listGlyph: "testtube.2", group: .documents)
  /// Its own file action, for files of its kind, with its placements listed once by role: the app menu's Media menu,
  /// a row's menu, the viewer's bar and its menu, which takes its shortcut where no menu bar does, and S in the viewer.
  /// Each app draws it where it has each role, after the app's own. Running it counts, so a test sees it ran; it opens
  /// nothing.
  static let action = FileActionContribution(
    id: "test-sample-action",
    placements: [.appMenu(.media, group: 3, order: 0), .rowMenu(order: 9, separatorBefore: true), .viewerBar(order: 9),
                 .viewerMenu(order: 11, separatorBefore: true, keyed: true)],
    shortcut: KeyShortcut("s", modifiers: [.control, .option, .command]),
    keys: [ActionKey("s", at: .viewer)],
    title: { _ in "Sample Action" },
    symbol: { _ in "testtube.2" },
    isVisible: { context in context.targets.contains { $0.file?.kind == kind.id } },
    act: { _ in runs += 1 })
  @MainActor static var runs = 0
  /// The kind, and at the app's root the feature that gives the action: one entry in an app's plugins list mounts both.
  static let plugin = ReaderPlugin(shared: ReaderExtension(id: "test-sample", kinds: [kind]), appFeatures: { place in
    place == .localRoot ? [FeatureNode("test-sample.action") { SampleActionFeature() }] : []
  })

  /// Fails when a production source names the plugin, its kind or its extension.
  static func assertNoProductionFileNamesIt(sources: URL, file: StaticString = #filePath, line: UInt = #line) throws {
    let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?
      .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
    XCTAssertFalse(files.isEmpty, "no sources under \(sources.lastPathComponent)", file: file, line: line)
    for url in files {
      let text = try String(contentsOf: url, encoding: .utf8)
      for name in ["test-sample", "\"\(ext)\"", "SampleKindPlugin"] {
        XCTAssertFalse(text.contains(name), "\(url.lastPathComponent) names \(name)", file: file, line: line)
      }
    }
  }
}

/// Gives the test plugin's file action.
struct SampleActionFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws { try actions.add(SampleKindPlugin.action.offered(by: context)) }
}
