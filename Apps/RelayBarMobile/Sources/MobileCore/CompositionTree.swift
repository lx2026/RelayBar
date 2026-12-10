import Combine
import Composition
import CompositionUI
import Foundation
import ReaderCore
import HouseStyle
import PreviewSupport
import WebKit

package enum AuthenticationPort: ServiceKey { package typealias Value = SignIn }
enum Session: ServiceKey { typealias Value = any HostConnection }
package enum Files: ServiceKey { package typealias Value = any RemoteFiles }
package enum Readers: ServiceKey { package typealias Value = Reader }
/// The registry a place opens documents through, over the formats its features give.
enum Formats: ServiceKey { typealias Value = FilePreviewRegistry<ReadRequest, ReadDocument> }
/// The preview formats of a place: the built-in ones and each preview plugin's. Each place collects its own.
enum PreviewFormats: ContributionKey {
  typealias Entry = PreviewFormat<ReadRequest, ReadDocument>
  static let plainName = "file type"
  static let inherits = false
}
/// Collects a place's preview formats into the registry it offers. The registry stops following them as the feature
/// goes, so a reload leaves no observer behind on the place's collection.
struct PreviewFormatsFeature: Feature {
  @Collect(PreviewFormats.self) var formats
  @Offer(Formats.self) var registry
  func run(_ context: FeatureContext) async throws {
    let made = FilePreviewRegistry(formats)
    try context.effect("Preview registry", cancel: { made.stopFollowing() }) {}
    registry.set(made)
  }
}
/// What features give a host's workspace: its page kinds, start sections and the places typed text can go. Its file
/// actions are ReaderCore's `ReaderKeys.FileActions`, as on the Mac. A host's realm sees its own first, then the app's.
package enum Pages: ContributionKey {
  package typealias Entry = PageKind
  package static let plainName = "kind of page"
}
package enum Sections: ContributionKey {
  package typealias Entry = HomeSection
  package static let plainName = "start page section"
}
package enum Locations: ContributionKey {
  package typealias Entry = LocationResolver
  package static let plainName = "place typed text can go"
}

package enum Location: Equatable {
  case path(String)
  case host(String)
  case profile(Profile)
  case otherService(Profile, ServiceAddress)
  case service(ServiceAddress)
}
package typealias ConnectionFactory =
  @MainActor (Profile, SignIn, any KeyProvider) -> any HostConnection

struct SessionFeature: Feature {
  let profile: Profile
  @Constant var states: HostStates
  @Constant var policy: TransferPolicy
  let attempt: Int
  @Constant var factory: ConnectionFactory
  @Constant var pins: PreferenceStore<[String: Identity]>
  @Constant var profiles: PreferenceStore<Preferences>
  @Constant var keys: any KeyProvider
  @Offer(WebUpstream.self) var upstream
  @Offer(Session.self) var connected
  @Offer(AuthenticationPort.self) var auth

  func run(_ context: FeatureContext) async throws {
    let preferences = profiles
    let signIn = SignIn(profile, pins, profiles: { preferences.value.hosts })
    let connection = factory(profile, signIn, keys)
    states.values[profile.id] = .connecting
    try context.effect(
      "Host status",
      cancel: {
        if case .failed = self.states.values[self.profile.id] { return }
        self.states.values[self.profile.id] = .idle
      }
    ) {}
    let (paths, sender) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let subscription = policy.changes.sink { sender.yield(()) }
    try context.effect(
      "Network path",
      cancel: {
        subscription.cancel()
        sender.finish()
      }
    ) {}
    try context.task("Check SSH on path change") {
      for await _ in paths {
        guard context.isActive, !Task.isCancelled else { return }
        await connection.networkPathChanged()
      }
    }
    auth.set(signIn)
    try context.task("SSH connection") {
      var routesAvailable = false
      await connection.run { state in
        guard context.isActive else { return }
        switch state {
        case .ready:
          if !routesAvailable, let opener = connection.routeOpener {
            self.upstream.set(opener)
            routesAvailable = true
          }
          self.states.values[self.profile.id] = .connected
          self.connected.set(connection)
          signIn.connected()
        case .lost, .connecting:
          self.connected.clear()
          self.states.values[self.profile.id] = .connecting
          signIn.update("Reconnecting…")
        case .failed(let message, let refused):
          self.upstream.clear()
          routesAvailable = false
          self.connected.clear()
          self.states.values[self.profile.id] = .failed(message)
          signIn.failed(message, passwordRefused: refused)
        }
      }
    }
    try context.effect("Host session", cancel: { signIn.cancel() }) { await connection.suspend() }
  }
}

struct FileFeature: Feature {
  /// While a plugin placed in the realm saves data, transfers on a costly network are held back.
  @Declared(MobileDeclarations.SavesData.self) var saving
  @Constant var policy: TransferPolicy
  let host: UUID
  @Constant var states: HostStates
  @Need(Session.self) var session
  @Need(AuthenticationPort.self) var signIn
  @Offer(SessionFiles.self) var files
  func run(_ context: FeatureContext) async throws {
    do {
      let service = try await session.files()
      try context.checkActive()
      if var adapter = service as? RemoteAdapter {
        let policy = policy
        let enabled = !saving.isEmpty
        adapter.restrict = {
          await TransferPolicy.restrict(
            enabled: enabled, expensive: policy.costly, constrained: false)
        }
        files.set(adapter)
      } else {
        files.set(service)
      }
    } catch {
      if context.isActive {
        let message = error.localizedDescription
        states.values[host] = .failed(message)
        signIn.update(message)
      }
      throw error
    }
  }
}


/// A kind addition's node in a realm. The realm's formats read the addition from what the tree declares there; this
/// node fails, with a reason, when the catalog holds no addition the plugin declares.
struct KindAdditionFeature: Feature {
  let kinds: KindCatalog
  @Declared(ReaderDeclarations.KindAdditions.self) var additions
  func run(_ context: FeatureContext) async throws {
    for addition in additions where !kinds.additions.contains(where: { $0.id == addition }) {
      throw CompositionError("No file kind addition \(addition).")
    }
  }
  static func == (a: Self, b: Self) -> Bool { a.kinds === b.kinds }
}


/// The formats a built-in plugin brings to each place's `formats` node, written in the plugin's own file. The node
/// registers them in a place until the viewer stage gives each plugin a node of its own; the node keeps its id, so the
/// Feature Map shows what it did before.
package struct BuiltInFormats: PluginPart {
  /// The kinds read: by their format, or whole for their plugin's own viewer (`KindReading`).
  package let kinds: [FileKindID]
  package init(_ formats: [Format]) { kinds = formats.map(\.kind) }
  package init(kinds: [FileKindID]) { self.kinds = kinds }
}

/// The built-in formats of the mounted plugins, in list order. Each takes
/// its kind's extensions with the kind additions placed in the realm; text takes delimited files while the table kind
/// is not placed there. Read from what the tree declares, so a plugin's node loading late never reloads these formats.
struct FormatFeature: Feature {
  let formats: [FileKindID]
  @Constant var kinds: KindCatalog
  @Declared(ReaderDeclarations.KindAdditions.self) var additions
  @Declared(ReaderDeclarations.Kinds.self) var placedKinds
  @Contribute(PreviewFormats.self) var registry
  func run(_ context: FeatureContext) async throws {
    let place = PlaceKinds(kinds, additionsOn: Set(additions), kindsOn: Set(placedKinds))
    for format in formats {
      var descriptor = KindReading.descriptor(format, place)
      if format == Format.text.kind, !place.kindIsOn(Format.table.kind) {
        descriptor = PreviewDescriptor(
          id: descriptor.id, title: descriptor.title,
          extensions: descriptor.extensions.union(PreviewFileTypes.table),
          maximumBytes: descriptor.maximumBytes)
      }
      try registry.register(descriptor, in: context) { request in
        try await PreviewResource(
          KindReading.read(format, path: request.path, file: request.file, kinds: kinds, form: request.form))
      }
    }
  }
}

extension FormatFeature {
  /// The formats the plugins in `plugins` bring as built in, in list order.
  static func formats(of plugins: [Plugin]) -> [FileKindID] {
    plugins.flatMap { $0.parts(BuiltInFormats.self) }.flatMap(\.kinds)
  }
}

/// One format a plugin adds: Notebook Preview's or Table Preview's. Its plugin declares the kind, which tells `formats`
/// to leave its files to it.
struct PluginFormatFeature: Feature {
  let format: Format
  @Constant var kinds: KindCatalog
  @Contribute(PreviewFormats.self) var registry
  func run(_ context: FeatureContext) async throws {
    let (format, kinds) = (format, kinds)
    try registry.register(format.descriptor(.all(kinds)), in: context) { request in
      try await PreviewResource(format.render(path: request.path, file: request.file, kinds: kinds, form: request.form))
    }
  }
}

struct ReaderFeature: Feature {
  let profile: Profile
  @Constant var cache: DocumentCache
  @Constant var kinds: KindCatalog
  @Constant var place: RealmServices
  @Need(Files.self) var files
  @Collect(DocumentObservers.self) var observers
  @Constant var preferences: PreferenceStore<Preferences>
  @Constant var pins: PreferenceStore<[String: Identity]>
  @Need(Formats.self) var formats
  @Offer(Readers.self) var readers
  func run(_ context: FeatureContext) async throws {
    guard let identity = pins.value[profile.id.uuidString] else {
      throw CompositionError("Missing host identity.")
    }
    readers.set(
      .init(
        files: files, cache: cache, registry: formats, profile: profile, identity: identity,
        prefs: preferences,
        observers: observers, context: context, kinds: kinds, place: place))
  }
}

@MainActor package final class SceneDemand: ObservableObject {
  @Published var visible: [UUID: UUID] = [:]
  package func show(_ profile: UUID?, in scene: UUID) { visible[scene] = profile }
}

@MainActor package final class MobileComposition {
  private let policy = TransferPolicy()
  package let routes = WebRoutePool()
  /// Whether the network is costly, as the transfers and thumbnails of a place that saves data follow it.
  package var transferPolicy: TransferPolicy { policy }
  package let states = HostStates()
  package let runtime = FeatureRuntime()
  private let preferences: PreferenceStore<Preferences>
  private let pins: PreferenceStore<[String: Identity]>
  private let keys: any KeyProvider
  package let cache: DocumentCache
  /// Which host each scene shows; the tree mounts a realm for each host on show.
  package let demand = SceneDemand()
  /// Each host's catalog a screen observes, made once.
  var catalogs: [UUID: PlaceCatalog] = [:]
  /// The preference document, which the app's features are handed as a constant.
  package var profiles: PreferenceStore<Preferences> { preferences }
  /// The pinned host identities, handed to the features that connect.
  package var trust: PreferenceStore<[String: Identity]> { pins }
  /// The device's SSH key, handed to the features that connect.
  package var keyProvider: any KeyProvider { keys }
  private let searchDirectory: URL
  private let factory: ConnectionFactory
  private var attempts: [UUID: Int] = [:]
  /// Removes a host's saved password; tests replace the device Keychain.
  var forgetPassword: (String) throws -> Void = Keychain.remove
  package private(set) var treeError: String?
  private var subscriptions = Set<AnyCancellable>()
  /// The plugins the app mounts, in order: one line mounts one plugin. Each is one value in its own file under
  /// `Plugins`; its kinds join the catalog in this order, and at each site the tree places its nodes in this order.
  nonisolated package static let plugins: [Plugin] = [
    .paperAppearance,
    .pages,
    .images,
    .video,
    .moreImageFormats,
    .notebookPreview,
    .tablePreview,
    .pdf,
    .comments,
    SharedPlugins.open,
    SharedPlugins.export,
    SharedPlugins.find,
    SharedPlugins.fileSteps,
    SharedPlugins.comment,
    .clearHighlights,
    .share,
    .focus,
    .openCompanion,
    .htmlScripts,
    .deleteWithUndo,
    .logFollow,
    .hostNetwork,
    .localhost,
    .pinnedWebsites,
    .websiteLabels,
    .pinnedPlaces,
    .promptSearch,
    .dataSaver,
    .fileSearch,
  ]
  /// The catalog of the mounted plugins' kinds, handed to each host's reader.
  package let kinds: KindCatalog
  /// The plugins this composition mounts: `MobileComposition.plugins`, or a test's list through the same input.
  package let mountedPlugins: [Plugin]

  package lazy var composer = PluginComposer(
    runtime: runtime, placements: declaredPlacements,
    globalChoice: { [preferences] in preferences.value.plugins.overrides[$0.id] },
    setEnabled: { [preferences] plugin, on in
      try preferences.update { $0.plugins.set(plugin, enabled: on) }
    },
    hostChoice: { [preferences] plugin, realm in
      guard let host = preferences.value.hosts.first(where: { $0.realm == realm }),
        let choice = preferences.value.hostPlugins?[host.id]?.overrides[plugin.id]
      else { return .inherit }
      return choice ? .on : .off
    },
    setHostChoice: { [preferences, listed = declaredPlacements.map(\.plugin)] plugin, realm, choice in
      guard let host = preferences.value.hosts.first(where: { $0.realm == realm }) else {
        throw CompositionError("This host is no longer saved.")
      }
      try preferences.update {
        $0.set(plugin, for: host.id, enabled: choice == .inherit ? nil : choice == .on, listed: listed)
      }
    })

  /// `plugins` are the plugins the app mounts (`MobileComposition.plugins`).
  package init(
    directory: URL, cache: URL, plugins: [Plugin],
    keys: any KeyProvider = EnclaveKeys(), factory: @escaping ConnectionFactory = TransportConnection.init
  ) throws {
    kinds = plugins.catalog
    mountedPlugins = plugins
    preferences = PreferenceStore(
      url: directory.appendingPathComponent("preferences.json"), initial: Preferences()
    ) { value in
      guard Set(value.hosts.map(\.id)).count == value.hosts.count,
        value.hosts.allSatisfy({ !$0.host.isEmpty && !$0.account.isEmpty && $0.port > 0 })
      else {
        throw CompositionError("Invalid host profile in preferences.")
      }
    }
    pins = PreferenceStore(url: directory.appendingPathComponent("trust.json"), initial: [:])
    self.searchDirectory = cache.appending(path: "file-search")
    self.keys = keys
    self.cache = DocumentCache(directory: cache)
    self.factory = factory
    try preferences.load()
    // The form the tree's `paper-appearance` node will draw is drawn before the first scene; later changes come from
    // the node.
    PaperAppearance.prepare(placements(hosts: [], choices: preferences.value))
    if preferences.value.favourites != nil { try preferences.update { $0.migratePlaces() } }
    try pins.load()
    preferences.$value.combineLatest(pins.$value).map { [weak self] prefs, identities in
      guard let self else { return [] }
      let placed = placements(hosts: prefs.hosts, choices: prefs)
      return Set(
        prefs.hosts.flatMap { host -> [CacheIdentity] in
          guard let identity = identities[host.id.uuidString] else { return [] }
          // Pinned websites keep their pictures where a plugin placed for the host pins websites.
          let pins = placed.declarations(in: host.realm).declares(MobileDeclarations.PinsWebsites.self)
            ? prefs.pinnedServices?[host.id] ?? [] : []
          return (pins + (prefs.serviceTabs?[host.id] ?? [])).compactMap {
            Self.pictureKey($0, host, identity)
          }
        })
    }.removeDuplicates().sink { [cache = self.cache] keys in
      Task { try? await cache.keepWebsitePictures(keys) }
    }.store(in: &subscriptions)
    // Every plugin's `needs` checked once, against every site of the tree, a host's realm included: a faulty plugin is
    // refused by itself, with its reason on the Plugins screen, and never fails the tree or a change of a choice.
    try runtime.refusePlugins(plugins.refusals(at: everySite()))
    try rebuild(demand.visible)
    demand.$visible.dropFirst().sink { [weak self] visible in
      self?.refresh(visible)
    }.store(in: &subscriptions)
    preferences.$value.removeDuplicates {
      $0.plugins == $1.plugins && $0.hosts == $1.hosts && $0.hostPlugins == $1.hostPlugins
        && $0.pinnedPlaces == $1.pinnedPlaces && $0.homeFolders == $1.homeFolders
    }
    .dropFirst().sink { [weak self] next in
      guard let self else { return }
      refresh(demand.visible, preferences: next)
    }.store(in: &subscriptions)
  }

  private static func pictureKey(_ address: ServiceAddress, _ host: Profile, _ identity: Identity)
    -> CacheIdentity?
  {
    address.saved.url(host: host.host).map {
      CacheIdentity(
        profile: host.id, account: host.account, fingerprint: identity.fingerprint,
        path: $0.absoluteString)
    }
  }
  package func websiteKey(_ address: ServiceAddress, host: Profile) -> CacheIdentity? {
    pins.value[host.id.uuidString].flatMap { Self.pictureKey(address, host, $0) }
  }

  private func refresh(_ visible: [UUID: UUID], preferences: Preferences? = nil) {
    do {
      try rebuild(visible, choices: preferences)
      treeError = nil
    } catch { treeError = error.localizedDescription }
  }

  package func retry(_ host: UUID) throws {
    attempts[host, default: 0] += 1
    try rebuild(demand.visible)
  }

  private func rebuild(_ visible: [UUID: UUID], choices: Preferences? = nil) throws {
    let choices = choices ?? preferences.value
    NameIndex.prune(directory: searchDirectory, keeping: searchRoots(choices))
    let hosts = choices.hosts.filter { visible.values.contains($0.id) }.map { profile in
      // Internet permission belongs to the HTML reader. Updating it must not restart SSH.
      var connection = profile
      connection.allowsInternetResources = false
      return connection
    }
    try runtime.set(tree(hosts: hosts, choices: choices))
  }

  /// Where the tree places each plugin, read from the tree for one host without running it: so the Plugins screens
  /// know a plugin is chosen per host while no host's realm is mounted.
  private var declaredPlacements: [PluginPlacement] {
    placements(hosts: [Profile(host: "host", account: "account")], choices: Preferences())
  }

  /// Where the app's tree would place each plugin for `hosts` under `choices`, and whether it would mount the plugin's
  /// nodes there: read from the tree itself, without running it. What a host whose realm is not live would have.
  package func placements(hosts: [Profile], choices: Preferences) -> [PluginPlacement] {
    tree(hosts: hosts, choices: choices).pluginPlacements
  }

  /// The folders each host's name index keeps: its home folder and, where a plugin placed for it pins places, its
  /// pinned folders; a host where no plugin placed for it indexes files keeps none.
  func searchRoots(_ choices: Preferences) -> [UUID: [String]] {
    let placed = placements(hosts: choices.hosts, choices: choices)
    var roots: [UUID: [String]] = [:]
    for host in choices.hosts {
      let place = placed.declarations(in: host.realm)
      guard place.declares(MobileDeclarations.IndexesFiles.self) else { continue }
      let pinned = place.declares(MobileDeclarations.PinsPlaces.self) ? choices.places(for: host.id) : []
      roots[host.id] = pinned.filter { $0.directory != false }.map(\.path)
        + [choices.homeFolders?[host.id]].compactMap { $0 }
    }
    return roots
  }

  /// Each site of the tree, at the app's root and in a host's realm, built as for a host with no choices of its own:
  /// what the check at launch builds each plugin's nodes from. No node built here runs.
  package func everySite() -> [PluginSiteEnvironment] {
    let host = Profile(host: "example.invalid", account: "reader")
    let place = { (host: Profile?) in
      MobilePluginPlace(
        host: host, choices: Preferences(), preferences: self.preferences, pins: self.pins, policy: self.policy,
        searchDirectory: self.searchDirectory, kinds: self.kinds)
    }
    return [
      .site(PluginSites.AppRoot.self), .site(ReaderActionSite.self), .site(MobileSites.AppFormats.self, place(nil)),
      .site(PluginSites.EachHost.self, host.id), .site(MobileSites.HostFormats.self, place(host)),
      .site(MobileSites.HostLocations.self, place(host)), .site(MobileSites.HostFiles.self, place(host)),
      .site(MobileSites.Host.self, place(host)), .site(ReaderSite.self, .host(host.id)),
    ]
  }

  /// The whole tree, decided in one place from the choices and the hosts on show. Each plugin's choice is read here
  /// alone, as where its nodes are placed.
  @FeatureTreeBuilder
  private func tree(hosts: [Profile], choices: Preferences) -> [FeatureNode] {
    let (preferences, pins, keys, cache, factory, attempts) = (
      self.preferences, self.pins, self.keys, self.cache, self.factory, self.attempts
    )
    let kinds = self.kinds
    let mounted = mountedPlugins
    let builtIn = FormatFeature.formats(of: mounted)
    let runtime = self.runtime
    let searchDirectory = self.searchDirectory
    let states = states
    let policy = policy
    let app = MobilePluginPlace(
      host: nil, choices: choices, preferences: preferences, pins: pins, policy: policy, searchDirectory: searchDirectory,
      kinds: kinds)
      mounted.actionNodes(enabled: choices.plugins.isEnabled)
      mounted.place(.site(PluginSites.AppRoot.self), enabled: choices.plugins.isEnabled)
      FeatureNode("preview-formats") { PreviewFormatsFeature() }
      FeatureNode("built-in-entries") { BuiltInEntries() }
      FeatureNode("formats") { FormatFeature(formats: builtIn, kinds: kinds) }
      mounted.place(.site(MobileSites.AppFormats.self, app), enabled: choices.plugins.isEnabled)
      for host in hosts {
        let place = MobilePluginPlace(
          host: host, choices: choices, preferences: preferences, pins: pins, policy: policy,
          searchDirectory: searchDirectory, kinds: kinds)
        // Each plugin in a host's realm by the host's choice, else the app's.
        let enabled = { (plugin: PluginDescriptor) in choices.enabled(plugin, host: host.id) }
        FeatureNode.realm(
          host.realm,
          isolating: [
            NetworkAccess.self, Pages.self, Formats.self, PreviewFormats.self, HTMLScripts.self,
            Session.self, SessionFiles.self, FileSearch.self, Files.self, Readers.self,
            AuthenticationPort.self, Sections.self,
            Locations.self, ReaderKeys.FileActions.self, ReaderKeys.SearchTextSources.self, ReaderKeys.SearchReads.self,
            ThumbnailLimit.self,
            DocumentObservers.self,
            WebRoutes.self, WebUpstream.self, PinnedServices.self, ServiceLabellers.self,
          ]
        ) {
          mounted.place(.site(PluginSites.EachHost.self, host.id), enabled: enabled)
          FeatureNode("preview-formats") { PreviewFormatsFeature() }
          FeatureNode("formats") { FormatFeature(formats: builtIn, kinds: kinds) }
          mounted.place(.site(MobileSites.HostFormats.self, place), enabled: enabled)
          FeatureNode("direct") { RouteFeature(route: .direct) }
          FeatureNode("private-name") { RouteFeature(route: .privateName) }
          FeatureNode("file-locations") { PathResolverFeature() }
          FeatureNode("service-locations") { ServiceResolvers(preferences: preferences, profile: host) }
          mounted.place(.site(MobileSites.HostLocations.self, place), enabled: enabled)
          FeatureNode("session") {
            SessionFeature(
              profile: host, states: states, policy: policy, attempt: attempts[host.id, default: 0],
              factory: factory, pins: pins, profiles: preferences, keys: keys)
          }
          FeatureNode("files") { FileFeature(policy: policy, host: host.id, states: states) }
          FeatureNode("search-reads") { SearchReadsFeature(kinds: kinds) }
          mounted.place(.site(MobileSites.HostFiles.self, place), enabled: enabled)
          FeatureNode("readers") {
            ReaderFeature(
              profile: host, cache: cache, kinds: kinds, place: RealmServices(runtime: runtime, realm: host.realm, catalog: kinds),
              preferences: preferences, pins: pins)
          }
          mounted.place(
            .site(MobileSites.Host.self, place), .site(ReaderSite.self, .host(host.id)), enabled: enabled)
        }
      }
  }
}

extension MobileComposition {
  /// Removes a saved host with everything the app keeps for it: its places, recents, website tabs and plugin
  /// choices, its saved password, pinned host key and website data, its cached files and its search index.
  /// Files on the host do not change.
  package func removeHost(_ id: UUID) async throws {
    guard let profile = preferences.value.hosts.first(where: { $0.id == id }) else { return }
    try forgetPassword(id.uuidString)
    try preferences.update { $0.forget(host: id) }
    attempts[id] = nil
    await runtime.settled()
    runtime.forgetPorts(realm: profile.realm)
    try pins.update { $0[id.uuidString] = nil }
    try await cache.clear(id)
    NameIndex.prune(directory: searchDirectory, keeping: searchRoots(preferences.value))
    guard await WKWebsiteDataStore.allDataStoreIdentifiers.contains(id) else { return }
    // A page that has just closed, here or in another window, can hold the store for a moment.
    for attempt in 0..<30 {
      do {
        try await WKWebsiteDataStore.remove(forIdentifier: id)
        return
      } catch {
        if attempt == 29 { throw CompositionError("The host was removed, but its website data was still in use.") }
        try await Task.sleep(for: .milliseconds(100))
      }
    }
  }

  /// The format a saved document is read as while its host has no live realm, by what the host's tree would place:
  /// a file a kind addition lists is read as its kind while the addition is placed, and is not read otherwise; a file
  /// of a kind a plugin gives is read as that kind while it is placed, and as the kind it falls back to otherwise.
  static func savedFormat(
    _ path: String, place: PlaceKinds, formats: FilePreviewRegistry<ReadRequest, ReadDocument>
  ) -> FileKindID? {
    let listed = place.catalog.facts(forName: path)
    if let addition = listed.addition {
      return place.additionIsOn(addition) ? listed.id : nil
    } else if place.catalog.switchableKinds.contains(listed.id), let kind = Format(rawValue: listed.id.rawValue) {
      return place.kindIsOn(listed.id) || kind == .notebook ? kind.kind : Format.text.kind
    } else {
      return formats.descriptor(for: path).map { FileKindID(rawValue: $0.id) }
    }
  }

  package func savedDocument(_ path: String, profile: Profile) async throws -> ReadDocument? {
    guard let identity = pins.value[profile.id.uuidString],
      let visit = preferences.value.history.first(where: {
        $0.profile == profile.id && $0.path == path
      }),
      let formats = runtime.service(Formats.self),
      let entry = await cache.cached(
        .init(
          profile: profile.id, account: profile.account, fingerprint: identity.fingerprint,
          path: path))
    else { return nil }
    guard missingPlugin(page: "document", path: path, host: profile) == nil else { return nil }
    let place = declarations(for: profile)
    let form = PaperAppearance.form(place)
    var doc: ReadDocument
    if let selected = runtime.service(Formats.self, realm: profile.realm) {
      let preview = try await selected.open(
        filename: path, bytes: Int64(entry.data.count),
        request: .init(path: path, file: entry, form: form))
      doc = preview.content
      await preview.close()
    } else {
      // With no live realm, use the format the host's tree would give the cached bytes.
      let kind = Self.savedFormat(path, place: PlaceKinds(kinds, place), formats: formats)
      guard let kind, entry.data.count <= KindReading.descriptor(kind, .all(kinds)).maximumBytes else { return nil }
      doc = try await KindReading.read(kind, path: path, file: entry, kinds: kinds, form: form)
    }
    doc.position = visit.position
    return doc
  }
}
