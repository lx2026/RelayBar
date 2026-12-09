import Composition
import ReaderCore

extension Plugin {
  /// The reader's built-in PDF kind, read whole into the document cache so a saved one opens offline (Task 118).
  package static let pdf = Plugin(builtIn: "pdf", parts: [BuiltInKinds.pdfExtension])
}
