import Composition
import Foundation
import ReaderCore
import XCTest

/// A plugin defined only in this test target. It declares a file kind of its own through ReaderCore's contracts, both
/// as its extension's static kind and as a contribution its feature makes while it runs. Task 120 grows it with a page
/// tool, a file action and a search source as those contracts gain their hosts; no production file may name it.
enum SampleKindPlugin {
  static let ext = "smpl"
  static let kind = FileKindDefinition(
    id: "test-sample-kind", extensions: [ext], viewer: .page, title: "Sample", typeName: { _ in "Sample" },
    words: { "\($0) sample" }, symbol: "testtube.2", listGlyph: "testtube.2", group: .documents)
  static let plugin = ReaderPlugin(shared: ReaderExtension(id: "test-sample", kinds: [kind]))

  /// The plugin's feature, contributing its kind for as long as it runs.
  struct KindFeature: Feature {
    @Constant var into: ReaderContributions<ReaderKeys.FileKinds>
    func run(_ context: FeatureContext) async throws { try into.add(SampleKindPlugin.kind, in: context) }
  }

  @MainActor static func mounted(into kinds: ReaderContributions<ReaderKeys.FileKinds>) -> [FeatureNode] {
    [FeatureNode("test-sample") { KindFeature(into: kinds) }]
  }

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
