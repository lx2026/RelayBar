import PreviewSupport
import Composition

/// The reader's optional features. The app lists them in its one catalog and keeps the choices; a plugin's nodes are
/// part of the reader's tree only while it is on. Feature ids are relative to the reader's subtree.
public enum ReaderPlugins {
    /// Notebook Preview and Table Preview, as the mobile app offers them (`PreviewPlugins`), with the reader's own
    /// feature ids: a format on this Mac and one in the remote realm.
    public static let notebook = rendering(PreviewPlugins.notebook, feature: "preview.notebook")
    public static let table = rendering(PreviewPlugins.table, feature: "preview.table")

    private static func rendering(_ plugin: PluginDescriptor, feature: String) -> PluginDescriptor {
        plugin.mounted(features: [feature, "remote/" + feature])
    }

    /// More Image Formats, as the mobile app offers it (`PreviewPlugins`). Its feature puts it on the map here and in the
    /// remote realm; the formats themselves are part of `preview.image`, which takes its state as configuration.
    public static let moreImages = PreviewPlugins.moreImages.mounted(
        features: ["preview.more-images", "remote/preview.more-images"],
        reconfigures: ["preview.image", "remote/preview.image"])

    /// Lets library search find images and videos by the words in their companions and a PNG's text, as the mobile
    /// app's Prompt Search does (`PreviewPlugins`).
    public static let promptSearch = PreviewPlugins.promptSearch.mounted(features: ["prompt-search", "remote/prompt-search"])

    /// Comments attached to passages of documents, kept beside each document.
    public static let comments = PluginDescriptor(
        id: "comments",
        title: "Comments",
        summary: "Attach comments to passages of a document. They are saved beside it, for a coding agent or a person with a terminal to read.",
        symbol: "text.bubble",
        isOnByDefault: true,
        features: ["comments", "remote/comments"]
    )
}
