import Composition
import PreviewSupport

extension PreviewPlugins {
    /// Image text for search, in both apps.
    public static let promptSearch = PluginDescriptor(
        id: "prompt-search", title: "Prompt Search",
        summary: "Lets search find images by the words in their prompts and notes.",
        symbol: "text.magnifyingglass", isOnByDefault: true, group: .pages, position: 30)
}

extension SharedPlugins {
    /// Prompt Search, as both apps describe it, with what it does, which needs its `prompt-search` node. The node is each
    /// app's own until search text sources are one engine in both (`Plugin.promptSearch` in each app).
    public static let promptSearch = Plugin(describedBy: PreviewPlugins.promptSearch, declares: [
        .declare(PluginEffect.self, "Finds images by their prompts", needs: "prompt-search"),
    ])
}
