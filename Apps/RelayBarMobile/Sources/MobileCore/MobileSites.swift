import Composition

/// Where the mobile app's tree places a plugin's nodes, besides the shared sites (`PluginSites.AppRoot` and
/// `PluginSites.EachHost` for Paper Appearance, `ReaderSite` for a reader plugin's features in a host). A plugin names
/// the site in its own file; the tree places, at each site in turn, the nodes of every mounted plugin that has nodes
/// there, in the list's order. Each site is a position in the tree, so the order the tree mounts nodes in is kept.
package enum MobileSites {
  /// The app's root, after its built-in formats: the preview plugins that also serve the app's own pages.
  package enum AppFormats: PluginSite { package typealias Environment = MobilePluginPlace }
  /// A host's realm, after its built-in formats: preview plugins, file actions and pages.
  package enum HostFormats: PluginSite { package typealias Environment = MobilePluginPlace }
  /// A host's realm, after its built-in routes and location resolvers: websites, places and searches.
  package enum HostLocations: PluginSite { package typealias Environment = MobilePluginPlace }
  /// A host's realm, after its session and files: what reads the host's files.
  package enum HostFiles: PluginSite { package typealias Environment = MobilePluginPlace }
  /// The end of a host's realm, after its reader and before reader plugins' features (`ReaderSite`).
  package enum Host: PluginSite { package typealias Environment = MobilePluginPlace }
}
