import Composition
import ReaderCore

extension Plugin {
    /// Website Labels on this Mac: the shared definition, with the node that probes each tunnel's website for a name.
    static let websiteLabels = SharedPlugins.websiteLabels.adding(nodes: [
        .at(RelayBarSites.Root.self) { environment in
            FeatureNode("service-labels") { ServiceLabelsFeature(probe: environment.serviceProbe) }
        }
    ])
}
