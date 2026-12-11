import Composition
import ReaderCore

extension Plugin {
    /// More Image Formats on this Mac: the shared definition, with the node that checks, in each place, that the catalog
    /// holds the addition it declares.
    public static let moreImageFormats = SharedPlugins.moreImageFormats.adding(nodes: [
        .at(MacReaderSites.Formats.self) { site in
            FeatureNode("preview.more-images") { MoreImageFormatsFeature(kinds: site.kinds) }
        }
    ])
}
