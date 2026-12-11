import Composition

package let logPlugin = PluginDescriptor(
  id: "log-follow", title: "Log Follow",
  summary: "Follow a growing text file.", symbol: "text.alignleft", isOnByDefault: false,
  group: .pages, position: 50)

extension Plugin {
  /// Log Follow: a file menu item that follows a growing text file on the log page it gives. The page needs the
  /// `pages.follow` node; with that node down, the menu item is gone and the page is not offered.
  package static let logFollow = Plugin(
    describedBy: logPlugin, declares: [.declare(MobileDeclarations.Pages.self, LogFeature.page, needs: "pages.follow")],
    nodes: [.at(MobileSites.HostFormats.self) { place in [FeatureNode("pages.follow") { LogFeature(kinds: place.kinds) }] }])
}
