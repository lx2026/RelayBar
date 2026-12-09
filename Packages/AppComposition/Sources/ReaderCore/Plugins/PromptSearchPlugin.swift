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
    /// Prompt Search, as both apps describe it, with what it does, which needs its `prompt-search` node. Each app places
    /// its own node (`Plugin.promptSearch` in each app); on a host both give the one source below, which RelayBar's
    /// library search and mobile's File Search read.
    public static let promptSearch = Plugin(describedBy: PreviewPlugins.promptSearch, declares: [
        .declare(PluginEffect.self, "Finds images by their prompts", needs: "prompt-search"),
    ])
}

/// Prompt Search's source on a host, written once for both apps.
extension PromptText {
    /// Prompt Search's source of search text on a host, the one both apps give: each image's or video's companions'
    /// text as the search's access gives it (`SearchTextAccess.hostCompanionText`), read again when the file or any of
    /// its companions changes. A host's image itself is not read, so a read costs its companions' bytes. `own` runs each
    /// read as owned work of the feature that gave the source, so it is joined before that feature finishes unloading.
    public static func hostSource(
        kinds: KindCatalog,
        own: @escaping @Sendable (@escaping @Sendable () async throws -> SearchTextResult) async throws -> SearchTextResult
    ) -> SearchTextSourceContribution {
        SearchTextSourceContribution(
            id: sourceID, order: sourceOrder, reads: { reads($0, kinds: kinds) }, stamp: { $0.groupStamp },
            cost: { hostCost($0) },
            read: { file, access in
                guard file.file.isOnHost else { throw CompositionError("Search location changed.") }
                return try await own { host(await access.hostCompanionText(of: file)) }
            })
    }

    /// The id the search cache keeps Prompt Search's text under, and its place among a search's sources.
    public static let sourceID = PreviewPlugins.promptSearch.id
    public static let sourceOrder = 2

    /// The bytes a host read of `file` fetches: the companions read for it, each no larger than a companion may be.
    public static func hostCost(_ file: SearchFile) -> Int64 {
        file.companions.prefix(PreviewLimits.companions).lazy.map(\.size)
            .filter { $0 <= Int64(PreviewLimits.companionBytes) }.reduce(0, +)
    }
}
