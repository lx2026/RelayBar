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
  /// An extension the plugin adds to the image kind, as More Image Formats adds its own: built in, so always on.
  static let addedExt = "smpx"
  static let addition = KindAddition(id: "test-sample-addition", kind: "image", extensions: [addedExt])
  static let plugin = ReaderPlugin(shared: ReaderExtension(id: "test-sample", kinds: [kind], additions: [addition]))

  /// A switchable plugin of the test target, mounted through the same plugins input: a feature of its own in each
  /// place the reader runs, offering a typing field. The Plugins screens list it, with what it offers, from the
  /// placements and stamps the runtime reports, with no change to any screen.
  static let switchable = PluginDescriptor(
    id: "test-sample-switch", title: "Sample Switch", summary: "A plugin only the tests define.", symbol: "testtube.2",
    isOnByDefault: true, group: PluginHeading(title: "Tests", position: 100), position: 10)
  static let field = "test-sample-field"
  static let screenPlugin = ReaderPlugin(
    shared: ReaderExtension(id: "test-sample-screen", plugin: switchable) { place in
      // One field per place: the key is seen from nested places, so each gives its own id.
      [FeatureNode("test-sample.field") { SampleField(id: place == .localRoot ? field : "\(field) \(place)") }]
    })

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

/// The test-only plugin's feature: it gives one typing field while it runs.
struct SampleField: Feature {
  let id: String
  @Contribute(ReaderKeys.TypingFields.self) var fields
  @MainActor func run(_ context: FeatureContext) async throws {
    try fields.add(TypingFieldEntry(TypingField(identifier: id, leavesOn: [])))
  }
}
