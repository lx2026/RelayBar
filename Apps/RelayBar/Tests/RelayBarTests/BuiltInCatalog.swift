import Foundation
import ReaderCore
@testable import ReaderKit

// The catalog of the reader's built-in extensions alone, for tests that list files as RelayBar's own plugins do.
// Production reads the catalog of the plugins it mounts.

extension BuiltInKinds {
  /// Every built-in kind and addition, as the reader's own plugins declare them.
  static let catalog = KindCatalog(extensions: extensions)
}

extension PhotoFormat {
  /// A file that is not media, as the built-in catalog lists it.
  static func browsing(pathExtension: String) -> Self {
    Self(facts: BuiltInKinds.catalog.facts(forExtension: pathExtension), name: "x." + pathExtension)
  }
}
