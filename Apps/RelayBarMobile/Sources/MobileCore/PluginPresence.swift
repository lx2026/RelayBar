import Combine
import Composition
import Foundation
import HouseStyle
import ReaderCore

/// Capabilities a plugin may declare for a host's realm, besides the reader's kinds and Paper Appearance's form. Each
/// names what the place does, not who does it: any plugin may declare any of them in its own file (`MobilePlugin`), the
/// tree places what it declares with it, and a screen or feature asks the realm's catalog and gets the same answer
/// whichever plugin gave it. While a plugin's nodes are mounted its declarations count, whatever phase its nodes are
/// in; the Plugins screens report them as in effect beside each node's status. New capabilities of this kind are not
/// added for one plugin's sake (`docs/system-specs/shared/composition.md`).
package enum MobileDeclarations {
  /// A page kind the plugin gives a host's workspace, such as the log page.
  package enum Pages: DeclarationKey {
    package typealias Value = String
    package static func describe(_ value: String) -> String { "Gives the \(value) page" }
  }
  /// The realm saves data: on a costly network transfers are held back and thumbnails wait, a folder's title says so,
  /// and the file index is built when a search asks for it.
  package enum SavesData: DeclarationKey {
    package typealias Value = Bool
    package static func describe(_ value: Bool) -> String { "Saves data" }
  }
  /// Websites on other machines on the host's network open through the host.
  package enum ReachesOtherMachines: DeclarationKey {
    package typealias Value = Bool
    package static func describe(_ value: Bool) -> String { "Opens other machines" }
  }
  /// Pinned websites keep their pictures.
  package enum PinsWebsites: DeclarationKey {
    package typealias Value = Bool
    package static func describe(_ value: Bool) -> String { "Keeps pinned websites" }
  }
  /// Folders and files can be pinned to Places, the saved pinned places are listed, and pinned folders are indexed
  /// for search.
  package enum PinsPlaces: DeclarationKey {
    package typealias Value = Bool
    package static func describe(_ value: Bool) -> String { "Lists pinned places" }
  }
  /// The host's files are indexed by name for search.
  package enum IndexesFiles: DeclarationKey {
    package typealias Value = Bool
    package static func describe(_ value: Bool) -> String { "Indexes files" }
  }
}

/// Where a mobile plugin's nodes go and what they are made from: the app's root (no host) or one host's realm.
package struct MobilePluginPlace {
  /// The host whose realm this is; nil at the app's root.
  package let host: Profile?
  /// The choices the tree is being built from.
  package let choices: Preferences
  let preferences: PreferenceStore<Preferences>
  let pins: PreferenceStore<[String: Identity]>
  let policy: TransferPolicy
  let searchDirectory: URL
  /// The catalog of the mounted reader plugins.
  let kinds: KindCatalog
}

/// One switchable part of the mobile app, written in its own file: its descriptor, what it declares wherever it is
/// placed, and the nodes it mounts (with any fallback mounted while it is off). The tree only says where each plugin
/// goes; nothing outside the plugin's file writes its declarations.
package struct MobilePlugin {
  package let descriptor: PluginDescriptor
  /// What it declares in every place it is placed: known when the tree is planned, before any node loads.
  package let declares: [PluginDeclaration]
  let nodes: @MainActor (MobilePluginPlace) -> [FeatureNode]
  let fallback: @MainActor (MobilePluginPlace) -> [FeatureNode]

  package init(
    _ descriptor: PluginDescriptor, declares: [PluginDeclaration] = [],
    nodes: @escaping @MainActor (MobilePluginPlace) -> [FeatureNode],
    fallback: @escaping @MainActor (MobilePluginPlace) -> [FeatureNode] = { _ in [] }
  ) {
    self.descriptor = descriptor
    self.declares = declares
    self.nodes = nodes
    self.fallback = fallback
  }

  /// Its place in the tree: its own nodes while `enabled`, its fallback's otherwise, with what it declares.
  @MainActor func node(_ place: MobilePluginPlace, enabled: Bool) -> FeatureNode {
    .plugin(descriptor, enabled: enabled, declares: declares) { nodes(place) } fallback: { fallback(place) }
  }

  /// Its place in a host's realm, by the host's choice, else the app's.
  @MainActor func node(in place: MobilePluginPlace) -> FeatureNode {
    node(place, enabled: place.host.map { place.choices.enabled(descriptor, host: $0.id) }
      ?? place.choices.plugins.isEnabled(descriptor))
  }
}

/// What a host's realm declares, read when asked: the reader and the screens decide from these, never from a saved
/// choice and never by waiting for a node to load. A plugin's declarations hold from the moment the tree places its
/// nodes, so what it gives is never shown missing while it loads (no file lists as another kind first).
@MainActor package final class RealmServices {
  private weak var runtime: FeatureRuntime?
  package let realm: String
  private let catalog: KindCatalog
  package init(runtime: FeatureRuntime?, realm: String, catalog: KindCatalog) {
    self.runtime = runtime
    self.realm = realm
    self.catalog = catalog
  }
  package var declarations: PlaceDeclarations {
    runtime?.declarations(in: realm) ?? PlaceDeclarations(realm: realm, placements: [])
  }
  /// The kinds of files here: what each file is listed and shown as.
  package var kinds: PlaceKinds { PlaceKinds(catalog, declarations) }
  /// A plugin placed here saves data.
  package var savesData: Bool { declarations.declares(MobileDeclarations.SavesData.self) }
  /// The form documents here are drawn in.
  package var form: HouseForm { PaperAppearance.form(declarations) }
}

/// A host's realm's catalog for a screen: what the realm's placed plugins declare, live while the realm is mounted and
/// otherwise as the tree the app would set for the host. Published when it changes, so a screen follows a plugin
/// coming or going without reading a saved choice or waiting for a node to load.
@MainActor package final class PlaceCatalog: ObservableObject {
  @Published package private(set) var declarations: PlaceDeclarations
  package let catalog: KindCatalog
  private var subscription: AnyCancellable?
  init(_ core: MobileComposition, host: Profile) {
    catalog = core.kinds
    declarations = core.declarations(for: host)
    // Both publishers send a value before it is stored: read what they send.
    subscription = core.runtime.$placements.combineLatest(core.profiles.$value)
      .map { [weak core] placements, choices in
        core?.declarations(for: host, placements: placements, choices: choices)
          ?? PlaceDeclarations(realm: host.realm, placements: [])
      }
      .removeDuplicates().sink { [weak self] in self?.declarations = $0 }
  }
  package var kinds: PlaceKinds { PlaceKinds(catalog, declarations) }
  package var savesData: Bool { declarations.declares(MobileDeclarations.SavesData.self) }
  package var canPin: Bool { declarations.declares(MobileDeclarations.PinsPlaces.self) }
}

extension MobileComposition {
  /// What the plugins placed in the host's realm declare: as the live tree places them while the realm is mounted,
  /// otherwise as the tree the app would set for the host. Never read from a saved choice.
  package func declarations(for host: Profile) -> PlaceDeclarations {
    declarations(for: host, placements: runtime.placements, choices: profiles.value)
  }

  func declarations(for host: Profile, placements: [PluginPlacement], choices: Preferences) -> PlaceDeclarations {
    let live = placements.declarations(in: host.realm)
    guard live.isEmpty else { return live }
    return self.placements(hosts: [host], choices: choices).declarations(in: host.realm)
  }

  /// The kinds of files on the host, as its realm's plugins declare them.
  package func placeKinds(for host: Profile) -> PlaceKinds { PlaceKinds(kinds, declarations(for: host)) }

  /// The catalog a screen observes for the host, one per host.
  package func catalog(for host: Profile) -> PlaceCatalog {
    if let made = catalogs[host.id] { return made }
    let made = PlaceCatalog(self, host: host)
    catalogs[host.id] = made
    return made
  }

  /// The plugins whose nodes run for the host's realm, at the root or in the realm, as `realm#plugin` keys: what a
  /// reader reloads its page on.
  package static func mounted(_ placements: [PluginPlacement], host: Profile) -> [String] {
    placements.filter { $0.isActive && ($0.realm == nil || $0.realm == host.realm) }
      .map { ($0.realm ?? "") + "#" + $0.plugin.id }.sorted()
  }

  /// The plugin that would open `path` as a page of `kind` on the host while its nodes are not mounted there: the
  /// plugin that declares the page kind, or what the file is listed as (for an image page, only through a kind
  /// addition). Nil when nothing is missing, and for a table last read as plain text.
  package func missingPlugin(page kind: String, path: String, host: Profile) -> PluginDescriptor? {
    let place = declarations(for: host)
    let facts = kinds.facts(forName: path)
    let plugin: PluginDescriptor?
    if place.placed(MobileDeclarations.Pages.self).contains(kind) {
      plugin = place.missing(MobileDeclarations.Pages.self, kind)
    } else if let addition = facts.addition, kind == "document" || kind == "image" {
      // An image page is missing only a plugin whose kind addition lists the file as an image.
      plugin = place.missing(ReaderDeclarations.KindAdditions.self, addition)
    } else if kind == "document" {
      plugin = place.missing(ReaderDeclarations.Kinds.self, facts.id)
    } else {
      plugin = nil
    }
    guard let plugin else { return nil }
    // A file last read as plain text, while what renders it was off, is read so again.
    if profiles.value.history.first(where: { $0.profile == host.id && $0.path == path })?.plainTable == true {
      return nil
    }
    return plugin
  }

  /// The plugin that opens websites on other machines, when one is asked for while its nodes are not mounted for the
  /// host.
  package func missingPlugin(for address: ServiceAddress, host: Profile) -> PluginDescriptor? {
    guard address.destination != nil else { return nil }
    return declarations(for: host).missing(MobileDeclarations.ReachesOtherMachines.self, true)
  }
}
