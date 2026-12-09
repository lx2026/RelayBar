import Composition
import ReaderCore

extension Plugin {
  /// The reader's built-in video kind.
  package static let video = Plugin(builtIn: "video", parts: [BuiltInKinds.videoExtension])
}
