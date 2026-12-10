import Composition
import ReaderCore

extension Plugin {
    /// Prompt Search on this Mac: the shared definition, with its search text source in each place.
    public static let promptSearch = SharedPlugins.promptSearch.adding(nodes: [
        .at(MacReaderSites.Formats.self) { site in
            FeatureNode("prompt-search") { PromptSearchFeature(kinds: site.kinds) }
        }
    ])
}
