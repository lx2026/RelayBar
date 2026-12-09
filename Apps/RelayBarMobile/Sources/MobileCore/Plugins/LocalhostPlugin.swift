import Composition

package let localhostPlugin = PluginDescriptor(
  id: "localhost", title: "Localhost Compatibility",
  summary: "Open trusted websites that require localhost.", symbol: "arrow.triangle.2.circlepath",
  isOnByDefault: true, group: .network, position: 10)

/// Localhost Compatibility's choice per port: whether a website on it opens through the exact-localhost route.
package enum LocalhostSettings: PluginSettingsKey {
  package static let owner = localhostPlugin.id
  package static let defaultValue: [UInt16: Bool] = [:]
}

extension Plugin {
  /// Localhost Compatibility: a website that requires localhost opens through the exact-localhost route.
  package static let localhost = Plugin(describedBy: localhostPlugin, declares: [
    .declare(PluginEffect.self, "Opens websites as localhost", needs: "exact-localhost"),
  ], settings: [LocalhostSettings.self], nodes: [
    .at(MobileSites.HostLocations.self) { _ in [FeatureNode("exact-localhost") { RouteFeature(route: .localhost) }] }
  ])
}
