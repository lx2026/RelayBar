import Foundation
import ReaderCore
import Testing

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
  /// An extension a second test-only plugin adds to the text kind, always on: a file of it opens as text only where
  /// the reader asks the catalog of the plugins it mounts.
  static let textExt = "smpt"
  static let textPlugin = ReaderPlugin(shared: ReaderExtension(
    id: "test-sample-text", additions: [KindAddition(id: "test-sample-text", kind: "text", extensions: [textExt])]))

  /// The production sources that name the plugin, its kind or its extension; empty when none does.
  static func productionFilesNamingIt(sources: URL) throws -> [String] {
    let files =
      FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?
      .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
    #expect(!files.isEmpty)
    return try files.filter { url in
      let text = try String(contentsOf: url, encoding: .utf8)
      return ["test-sample", "\"\(ext)\"", "\"\(addedExt)\"", "\"\(textExt)\"", "SampleKindPlugin"].contains { text.contains($0) }
    }.map(\.lastPathComponent)
  }
}
