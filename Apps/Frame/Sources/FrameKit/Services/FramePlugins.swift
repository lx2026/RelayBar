import PreviewSupport
import Composition
import HouseStyle

/// Frame's optional features, declared in one place. A plugin's nodes are part of the tree only while it is on.
public enum FramePlugins {
    /// Lets library search find images and videos by the words in their companions and a PNG's text.
    public static let promptSearch = PluginDescriptor(
        id: "prompt-search",
        title: PreviewPlugins.searchTitle,
        summary: PreviewPlugins.searchSummary,
        symbol: "text.magnifyingglass",
        isOnByDefault: true,
        features: ["prompt-search", "remote/prompt-search"]
    )

    /// Comments attached to passages of local documents, kept beside each document.
    public static let comments = PluginDescriptor(
        id: "comments",
        title: "Comments",
        summary: "Attach comments to passages of a document. They are saved beside it, for a coding agent or a person with a terminal to read.",
        symbol: "text.bubble",
        isOnByDefault: true,
        features: ["comments"]
    )

    /// The palette's form, shared with RelayBar.
    public static let paperAppearance = PaperAppearance.plugin

    /// The catalog, in the order the Plugins window lists it.
    public static let all = [promptSearch, comments, paperAppearance, PreviewPlugins.moreImages]
}
