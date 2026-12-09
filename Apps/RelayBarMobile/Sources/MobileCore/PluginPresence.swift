import Combine
import Composition
import Foundation
import HouseStyle
import ReaderCore

/// What a plugin's nodes declare they give a host's realm, besides the reader's kinds and Paper Appearance's form. The
/// tree places each declaration with its plugin; a screen or feature asks the realm's catalog, never a plugin by name.
package enum MobileDeclarations {
  /// A page kind the plugin gives a host's workspace, such as the log page.
  package enum Pages: DeclarationKey { package typealias Value = String }
  /// The realm saves data: thumbnails wait, the file index is built when a search asks for it.
  package enum SavesData: DeclarationKey { package typealias Value = Bool }
  /// Websites on other machines on the host's network open through the host.
  package enum ReachesOtherMachines: DeclarationKey { package typealias Value = Bool }
  /// Pinned websites keep their pictures.
  package enum PinsWebsites: DeclarationKey { package typealias Value = Bool }
  /// Folders and files can be pinned to Places, and pinned folders are indexed for search.
  package enum PinsPlaces: DeclarationKey { package typealias Value = Bool }
  /// The host's files are indexed by name for search.
  package enum IndexesFiles: DeclarationKey { package typealias Value = Bool }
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
