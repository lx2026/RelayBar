import Composition
import ReaderCore

extension Plugin {
  /// The reader's built-in image kind.
  package static let images = Plugin(builtIn: "image", parts: [BuiltInKinds.imageExtension])
}
