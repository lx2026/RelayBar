import Composition

package let pinsPlugin = PluginDescriptor(
  id: "pinned-services", title: "Pinned Websites",
  summary: "Keep websites on Home and in Open Location.", symbol: "pin", isOnByDefault: true,
  group: .pages, position: 10)

/// The websites pinned for a host.
package enum PinnedWebsitesSettings: PluginSettingsKey {
  package static let owner = pinsPlugin.id
  package static let defaultValue: [ServiceAddress] = []
}

extension Plugin {
  /// Pinned Websites: websites kept on Home and in Open Location by its `services.pins` node, with their pictures.
  package static let pinnedWebsites = Plugin(
    describedBy: pinsPlugin, declares: [.declare(MobileDeclarations.PinsWebsites.self, true, needs: "services.pins")],
    settings: [PinnedWebsitesSettings.self],
    nodes: [
      .at(MobileSites.HostLocations.self) { place in
        guard let host = place.host else { return [] }
        return [FeatureNode("services.pins") { PinFeature(profile: host, preferences: place.preferences) }]
      }
    ])
}
