import Composition
import ReaderCore

extension Plugin {
    /// The reader's built-in PDF kinds, with their Settings > Previews rows. Their formats are still part of the
    /// reader's tree until the viewer stage moves them onto their plugin.
    public static let pdf = Plugin(builtIn: "pdf", parts: [BuiltInKinds.pdfExtension])
}
