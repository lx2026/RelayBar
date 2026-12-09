import Composition

package let favoritesPlugin = PluginDescriptor(
  id: "favorites", title: "Pinned Places", summary: "Pin folders and files to Places.", symbol: "pin",
  isOnByDefault: true, group: .pages, position: 20)

/// The places pinned for a host.
package enum PinnedPlacesSettings: PluginSettingsKey {
  package static let owner = favoritesPlugin.id
  package static let defaultValue: [Place] = []
}

extension Plugin {
  /// Pinned Places: where it is placed, a host's saved pinned places are listed in Places and indexed for search, and a
  /// row's menu and the reader's bar pin and unpin. The list is read from the saved places through this declaration,
  /// so it is right on the first paint, before the node loads, and stays while the node has failed: the declaration
  /// holds on its own, and only pinning and unpinning need the `saved-files` node.
  package static let pinnedPlaces = Plugin(
    describedBy: favoritesPlugin, declares: [.declare(MobileDeclarations.PinsPlaces.self, true)],
    settings: [PinnedPlacesSettings.self],
    nodes: [
      .at(MobileSites.HostLocations.self) { place in
        guard let host = place.host else { return [] }
        return [FeatureNode("saved-files") { FavouritesFeature(host: host.id, preferences: place.preferences) }]
      }
    ])
}
