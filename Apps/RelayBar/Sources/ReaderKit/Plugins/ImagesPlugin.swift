import Composition
import ReaderCore

extension Plugin {
    /// The reader's built-in images kinds, with their Settings > Previews rows. Their formats are still part of the
    /// reader's tree until the viewer stage moves them onto their plugin.
    public static let images = Plugin(builtIn: "image", parts: [BuiltInKinds.imagesExtension])
}
