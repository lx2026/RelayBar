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
  static let plugin = ReaderPlugin(shared: ReaderExtension(id: "test-sample", kinds: [kind]))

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
