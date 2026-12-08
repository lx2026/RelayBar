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
        PluginDescriptor(id: plugin.id, title: plugin.title, summary: plugin.summary, symbol: plugin.symbol,
                         isOnByDefault: plugin.isOnByDefault, features: [feature, "remote/" + feature])
    }

    /// Lets library search find images and videos by the words in their companions and a PNG's text.
    public static let promptSearch = PluginDescriptor(
        id: "prompt-search",
        title: PreviewPlugins.searchTitle,
        summary: PreviewPlugins.searchSummary,
        symbol: "text.magnifyingglass",
        isOnByDefault: true,
        features: ["prompt-search", "remote/prompt-search"]
    )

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
