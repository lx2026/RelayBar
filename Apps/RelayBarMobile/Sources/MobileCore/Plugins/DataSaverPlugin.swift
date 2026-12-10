import Composition

package let dataSaverPlugin = PluginDescriptor(
  id: "data-saver", title: "Data Saver", summary: "Reduce remote data use.", symbol: "leaf", isOnByDefault: true,
  group: .network, position: 50)

extension Plugin {
  /// Data Saver: the realm saves data, which holds transfers back on a costly network, gives no thumbnails there and
  /// defers the file index. That holds from the declaration alone; its node follows the network for the thumbnail
  /// budget.
  package static let dataSaver = Plugin(
    describedBy: dataSaverPlugin, declares: [.declare(MobileDeclarations.SavesData.self, true)],
    nodes: [
      .at(MobileSites.HostLocations.self) { place in
        [FeatureNode("thumbnail-budget") { ThumbnailPolicyFeature(policy: place.policy) }]
      }
    ])
}
