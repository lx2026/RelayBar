import Composition
import ReaderCore

extension Plugin {
  /// More Image Formats on mobile: the shared definition, whose addition to the image kind holds from the declaration
  /// alone, with the node that checks, at the app's root and in each host, that the catalog holds that addition.
  package static let moreImageFormats = SharedPlugins.moreImageFormats.adding(nodes: [
    .at(MobileSites.AppFormats.self, check), .at(MobileSites.HostFormats.self, check),
  ])

  private static func check(_ place: MobilePluginPlace) -> [FeatureNode] {
    [FeatureNode("preview.more-images") { KindAdditionFeature(kinds: place.kinds) }]
  }
}
