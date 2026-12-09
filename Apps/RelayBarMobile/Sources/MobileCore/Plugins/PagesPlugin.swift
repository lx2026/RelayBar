import Composition
import ReaderCore

extension Plugin {
  /// The reader's built-in page kinds: Markdown, text, JSON and HTML. Their formats are still the tree's built-in
  /// `formats` node until the viewer stage moves them onto their plugin.
  package static let pages = Plugin(builtIn: "page", parts: [BuiltInKinds.pageExtension])
}
