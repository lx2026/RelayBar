import Composition
import PreviewSupport
import ReaderCore

package let labelsPlugin = PreviewPlugins.websiteLabels

/// The names a person gave a host's websites, by port.
package enum WebsiteLabelsSettings: PluginSettingsKey {
  package static let owner = labelsPlugin.id
  package static let defaultValue: [UInt16: String] = [:]
}

extension Plugin {
  /// Website Labels on mobile: the shared definition, with the node that names a website by its title.
  package static let websiteLabels = SharedPlugins.websiteLabels.adding(settings: [WebsiteLabelsSettings.self], nodes: [
    .at(MobileSites.HostLocations.self) { _ in [FeatureNode("service-labels") { TitleFeature() }] }
  ])
}
