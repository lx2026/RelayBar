import PreviewSupport
import Composition

/// The reader's optional features. The app lists them in its one catalog and keeps the choices; a plugin's nodes are
/// part of the reader's tree only while it is on. Feature ids are relative to the reader's subtree.
public enum ReaderPlugins {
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
