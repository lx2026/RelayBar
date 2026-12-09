import Composition

package let scriptsPlugin = PluginDescriptor(
  id: "html-scripts", title: "HTML Scripts", summary: "Run scripts in HTML files.",
  symbol: "chevron.left.forwardslash.chevron.right", isOnByDefault: true, group: .previews, position: 30)

extension Plugin {
  /// HTML Scripts: the reader runs a page's scripts where it is on, for the app and for each host.
  package static let htmlScripts = Plugin(
    describedBy: scriptsPlugin,
    nodes: [.at(MobileSites.AppFormats.self, scripts), .at(MobileSites.HostFormats.self, scripts)])

  private static func scripts(_ place: MobilePluginPlace) -> [FeatureNode] {
    [FeatureNode("reader.scripts") { HTMLScriptsFeature() }]
  }
}
