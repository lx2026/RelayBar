import Composition

package let scriptsPlugin = PluginDescriptor(
  id: "html-scripts", title: "HTML Scripts", summary: "Run scripts in HTML files.",
  symbol: "chevron.left.forwardslash.chevron.right", isOnByDefault: true, group: .previews, position: 30)

extension Plugin {
  /// HTML Scripts: the reader runs a page's scripts where it is on, for each host. Only a host's reader reads the
  /// answer, so the app's realm has no node for it.
  package static let htmlScripts = Plugin(
    describedBy: scriptsPlugin, declares: [.declare(PluginEffect.self, "Runs scripts in HTML files", needs: "reader.scripts")],
    nodes: [.at(MobileSites.HostFormats.self, scripts)])

  private static func scripts(_ place: MobilePluginPlace) -> [FeatureNode] {
    [FeatureNode("reader.scripts") { HTMLScriptsFeature() }]
  }
}
