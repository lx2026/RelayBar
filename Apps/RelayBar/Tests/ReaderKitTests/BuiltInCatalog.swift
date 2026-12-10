import Foundation
import PreviewSupport
import ReaderCore
@testable import ReaderKit
import ReaderViews

// The catalog of the reader's built-in extensions alone, for tests that list files as RelayBar's own plugins do.
// Production reads the catalog of the plugins it mounts.

/// Whether the reader mounts a plugin; a test that uses one of its kinds as a sample checks it, so that taking the
/// plugin out leaves the rest passing.
func mounts(_ plugin: String) -> Bool { ReaderPlugins.mounted.contains { $0.id == plugin } }

extension BuiltInKinds {
  /// The reader extensions of the plugins RelayBar mounts, in their order.
  static let extensions = ReaderPlugins.mounted.flatMap { $0.parts(ReaderExtension.self) }
  static let viewers = extensions.flatMap(\.viewers)
  /// Every built-in kind and addition, as the reader's own plugins declare them.
  static let catalog = KindCatalog(extensions: extensions)

  /// The viewer that shows a kind; the page for a kind no viewer names.
  static func viewer(for kind: FileKindID) -> FileViewerDefinition {
    let id = catalog.definition(kind).viewer
    return viewers.first { $0.id == id } ?? page
  }
}

extension PhotoFormat {
  var definition: FileKindDefinition { BuiltInKinds.catalog.definition(kind) }
  /// The facts of the built-in kind this format is.
  var facts: KindFacts { BuiltInKinds.catalog.facts(kind) }

  /// The viewer that shows a file of this format, as its kind declares.
  var viewer: ViewerID { definition.viewer }
  var isVideo: Bool { viewer == .video }
  var isImage: Bool { viewer == .image }
  var isMedia: Bool { isImage || isVideo }
  var symbol: String { definition.symbol }

  /// A file a scan finds as media, or as a Markdown or HTML document; nil for one only listed among the others.
  init?(pathExtension: String) {
    guard let facts = BuiltInKinds.catalog.scannedFacts(forExtension: pathExtension) else { return nil }
    self.init(facts: facts, name: "x." + pathExtension)
  }

  /// A file that is not media: a PDF is its own format, as a listed file beside the media, never paired with them.
  static func browsing(pathExtension: String) -> Self {
    Self(facts: BuiltInKinds.catalog.facts(forExtension: pathExtension), name: "x." + pathExtension)
  }
}

extension ReaderComposition {
  /// The Settings > Previews rows of the reader's own plugins.
  nonisolated static var descriptors: [PreviewDescriptor] { descriptors(BuiltInKinds.catalog) }
}

extension ReaderPreferences {
  /// The reader's preference document at `url`, with the rows of the reader's own plugins.
  convenience init(url: URL?) { self.init(url: url, kinds: BuiltInKinds.catalog) }
}

extension ReaderPreferenceDocument {
  /// A format's switch and limit, stored unless it is the default of the reader's own row of that kind.
  @MainActor mutating func setPreview(_ kind: String, _ preview: Preview) {
    setPreview(kind, preview, limit: ReaderComposition.descriptors.first { $0.id == kind }?.maximumBytes ?? 0)
  }
  @MainActor func validate() throws { try validate(ReaderComposition.descriptors) }
}
