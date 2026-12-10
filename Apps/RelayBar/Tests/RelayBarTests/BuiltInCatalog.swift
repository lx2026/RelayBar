import Foundation
import ReaderCore
import PreviewSupport
@testable import ReaderKit
import ReaderViews

// The catalog of the reader's built-in extensions alone, for tests that list files as RelayBar's own plugins do.
// Production reads the catalog of the plugins it mounts.

extension BuiltInKinds {
  /// Every built-in kind and addition, as the reader's own plugins declare them.
  static let catalog = KindCatalog(extensions: ReaderPlugins.mounted.flatMap { $0.parts(ReaderExtension.self) })
}

extension ReaderComposition {
  /// The Settings > Previews rows of the reader's own plugins.
  nonisolated static var descriptors: [PreviewDescriptor] { descriptors(BuiltInKinds.catalog) }
}

extension PhotoFormat {
  /// A file that is not media, as the built-in catalog lists it.
  static func browsing(pathExtension: String) -> Self {
    Self(facts: BuiltInKinds.catalog.facts(forExtension: pathExtension), name: "x." + pathExtension)
  }
}
