import Composition

package let networkPlugin = PluginDescriptor(
  id: "host-network", title: "The Host’s Network",
  summary: "Open other machines the host can reach.", symbol: "network", isOnByDefault: false,
  group: .network, position: 20)

/// The Host's Network keeps two things for a host: the machines it may open and the certificates it trusts.
package enum HostNetworkSettings: PluginSettingsKey {
  package struct Value: Codable, Equatable, Sendable {
    package var destinations: Set<Destination> = []
    package var certificates: [Destination: CertificateInfo] = [:]
  }
  package static let owner = networkPlugin.id
  package static let defaultValue = Value()
}

extension Plugin {
  /// The Host's Network: websites on other machines the host can reach open through the host's `routes.network` node.
  package static let hostNetwork = Plugin(
    describedBy: networkPlugin,
    declares: [.declare(MobileDeclarations.ReachesOtherMachines.self, true, needs: "routes.network")],
    settings: [HostNetworkSettings.self],
    nodes: [
      .at(MobileSites.HostFormats.self) { place in
        guard let host = place.host else { return [] }
        return [FeatureNode("routes.network") { NetworkFeature(profile: host, preferences: place.preferences) }]
      }
    ])
}
