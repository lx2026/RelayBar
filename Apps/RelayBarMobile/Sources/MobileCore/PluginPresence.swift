import Combine
import Composition
import Foundation
import HouseStyle
import ReaderCore

/// Whether a host's realm runs a plugin's nodes, read when asked: the reader and the screens decide from these, never
/// from a saved choice. A node runs from the moment the tree places it until one of its nodes fails, so what it gives
/// is never shown missing while it loads (no file lists as another kind first).
@MainActor package final class RealmServices {
  private weak var runtime: FeatureRuntime?
  package let realm: String
  package init(runtime: FeatureRuntime?, realm: String) {
    self.runtime = runtime
    self.realm = realm
  }
  private func runs(_ plugin: PluginDescriptor) -> Bool { runtime?.runs(plugin, in: realm) ?? false }
  /// More Image Formats' node runs here: its extensions list as images.
  package var extendedImages: Bool { runs(moreImagesPlugin) }
  /// Data Saver's node runs here.
  package var savesData: Bool { runs(dataSaverPlugin) }
  /// Paper while Paper Appearance's node runs here, standard where it does not.
  package var form: HouseForm { runs(PaperAppearance.plugin) ? .paper : .standard }
}

/// Where the kernel mounts each plugin's nodes as the running tree has them, published when that changes, so a screen
/// can follow a plugin coming or going without reading a saved choice.
@MainActor package final class MountedPlugins: ObservableObject {
  @Published package private(set) var placements: [PluginPlacement] = []
  private var subscription: AnyCancellable?
  init(_ runtime: FeatureRuntime) {
    subscription = runtime.$graph.map(\.placements).removeDuplicates().sink { [weak self] in self?.placements = $0 }
  }
  /// The plugins whose nodes run for the host's realm, at the root or in the realm, as `realm#plugin` keys.
  package func active(for host: Profile) -> [String] {
    placements.filter { $0.isActive && ($0.realm == nil || $0.realm == host.realm) }
      .map { ($0.realm ?? "") + "#" + $0.plugin.id }.sorted()
  }
}

/// The pages a plugin gives a host's workspace, each declared by the feature that gives it, so the notice for such a
/// page while its plugin is off names that plugin.
package let pluginPages: [String: PluginDescriptor] = [LogFeature.page: logPlugin]

extension MobileComposition {
  /// Whether the tree mounts the plugin's nodes in the host's realm: as the live map places them while the realm is
  /// mounted, otherwise as the tree the app would set for the host. Never read from a saved choice.
  package func mounts(_ plugin: PluginDescriptor, host: Profile) -> Bool {
    let live = runtime.graph.placements.filter { $0.realm == host.realm }
    let placed = live.isEmpty ? placements(hosts: [host], choices: profiles.value) : live
    return placed.isActive(plugin, in: host.realm)
  }

  /// The plugin that would open `path` as a page of `kind` on the host while its nodes are not mounted there: the
  /// plugin whose reader extension declares what the file is listed as (for an image page, only through a kind
  /// addition), or whose feature gives the page. Nil when
  /// nothing is missing, and for a table last read as plain text.
  package func missingPlugin(page kind: String, path: String, host: Profile) -> PluginDescriptor? {
    let plugin: PluginDescriptor?
    if let owner = pluginPages[kind] {
      plugin = owner
    } else if kind == "document" || (kind == "image" && kinds.facts(forName: path).addition != nil) {
      // An image page is missing only a plugin whose kind addition lists the file as an image.
      plugin = readerPlugins.map(\.shared).plugin(listing: path, in: kinds)
    } else {
      plugin = nil
    }
    guard let plugin, !mounts(plugin, host: host) else { return nil }
    if plugin.id == tablePlugin.id,
      profiles.value.history.first(where: { $0.profile == host.id && $0.path == path })?.plainTable == true
    {
      return nil
    }
    return plugin
  }

  /// The Host's Network, when a website on another machine is asked for while its node is not mounted for the host.
  package func missingPlugin(for address: ServiceAddress, host: Profile) -> PluginDescriptor? {
    address.destination != nil && !mounts(networkPlugin, host: host) ? networkPlugin : nil
  }
}
