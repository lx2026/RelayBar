import Composition
import PreviewSupport

extension PreviewPlugins {
    public static let moreImages = PluginDescriptor(
        id: "more-images", title: "More Image Formats",
        summary: "Preview BMP, GIF, HEIC, HEIF, TIFF and WebP images.",
        symbol: "photo.stack", isOnByDefault: true, group: .previews, position: 40)
}

extension SharedPlugins {
    /// More Image Formats: WebP, HEIC, GIF, TIFF and BMP listed and shown as images. Its addition to the image kind
    /// holds from the declaration alone: each place lists and opens those files as images from what it declares. Each
    /// app adds the node that checks its catalog holds the addition (`Plugin.moreImageFormats` in each app).
    public static let moreImageFormats = Plugin(
        describedBy: PreviewPlugins.moreImages, declares: moreImagesExtension.declarations(),
        parts: [moreImagesExtension])

    /// Its addition to the image kind, the same in both apps.
    public static let moreImagesExtension = ReaderExtension(id: "more-images", additions: [.moreImages])
}

extension KindAddition {
    /// More Image Formats: WebP, HEIC, GIF, TIFF and BMP read as images while its plugin is on. This is the one list
    /// of those extensions; each app's catalog carries it, and rows, icons, routes, Settings > Previews, file grouping
    /// and the host helper read it from there.
    public static let moreImages = KindAddition(
        id: PreviewPlugins.moreImages.id, kind: "image", extensions: ["bmp", "gif", "heic", "heif", "tif", "tiff", "webp"])
}
