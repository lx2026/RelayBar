import Composition
import Foundation
import ReaderCore
import Testing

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

  /// The production sources that name the plugin, its kind or its extension; empty when none does.
  static func productionFilesNamingIt(sources: URL) throws -> [String] {
    let files =
      FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?
      .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
    #expect(!files.isEmpty)
    return try files.filter { url in
      let text = try String(contentsOf: url, encoding: .utf8)
      return ["test-sample", "\"\(ext)\"", "SampleKindPlugin"].contains { text.contains($0) }
    }.map(\.lastPathComponent)
  }
}
