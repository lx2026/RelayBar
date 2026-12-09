import Combine
import Composition
import CompositionUI
import Foundation
import ReaderCore
import HouseStyle
import PreviewSupport
import WebKit

package enum Profiles: ServiceKey { package typealias Value = PreferenceStore<Preferences> }
enum Trust: ServiceKey { typealias Value = PreferenceStore<[String: Identity]> }
package enum Keys: ServiceKey { package typealias Value = any KeyProvider }
package enum AuthenticationPort: ServiceKey { package typealias Value = SignIn }
enum Session: ServiceKey { typealias Value = any HostConnection }
package enum Files: ServiceKey { package typealias Value = any RemoteFiles }
package enum Readers: ServiceKey { package typealias Value = Reader }
enum Formats: ServiceKey { typealias Value = FilePreviewRegistry<ReadRequest, ReadDocument> }
package enum Demand: ServiceKey { package typealias Value = SceneDemand }
package enum Pages: ServiceKey { package typealias Value = Registry<PageKind> }
package enum Sections: ServiceKey { package typealias Value = Registry<HomeSection> }
package enum FileActions: ServiceKey { package typealias Value = Registry<FileAction> }
package enum Locations: ServiceKey { package typealias Value = Registry<LocationResolver> }

package enum Location: Equatable {
  case path(String)
  case host(String)
  case profile(Profile)
  case otherService(Profile, ServiceAddress)
  case service(ServiceAddress)
}
struct Provide<K: ServiceKey>: Feature {
  @Constant var value: K.Value
  @Offer<K> var port: Slot<K.Value>
  init(_ key: K.Type, _ value: K.Value) {
    _value = Constant(wrappedValue: value)
    _port = Offer(key)
  }
  func run(_ context: FeatureContext) async throws { port.set(value) }
}

package typealias ConnectionFactory =
  @MainActor (Profile, SignIn, any KeyProvider) -> any HostConnection

struct SessionFeature: Feature {
  let profile: Profile
  @Constant var states: HostStates
  @Constant var policy: TransferPolicy
  let attempt: Int
  @Constant var factory: ConnectionFactory
  @Need(Trust.self) var pins
  @Need(Profiles.self) var profiles
  @Need(Keys.self) var keys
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
  @OptionalNeed(DataSaving.self) var saver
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
        let enabled = saver != nil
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

let notebookPlugin = PreviewPlugins.notebook
let tablePlugin = PreviewPlugins.table
let moreImagesPlugin = PreviewPlugins.moreImages
package let scriptsPlugin = PluginDescriptor(
  id: "html-scripts", title: "HTML Scripts", summary: "Run scripts in HTML files.",
  symbol: "chevron.left.forwardslash.chevron.right", isOnByDefault: true, group: "Previews")
package let favoritesPlugin = PluginDescriptor(
  id: "favorites", title: "Pinned Places", summary: "Pin folders and files to Places.", symbol: "pin",
  isOnByDefault: true, group: "Pages")
package let dataSaverPlugin = PluginDescriptor(
  id: "data-saver", title: "Data Saver", summary: "Reduce remote data use.", symbol: "leaf", isOnByDefault: true,
  group: "Network")

/// More Image Formats' extensions, offered while the plugin is on; `formats` reads them as an optional need.
enum MoreImageFormats: ServiceKey { typealias Value = Set<String> }
/// Offered while Table Preview is on; `formats` then leaves delimited files to the table format.
enum TablePreview: ServiceKey { typealias Value = Set<String> }
/// Offered while Data Saver is on; a host's files and file search read it as an optional need.
enum DataSaving: ServiceKey { typealias Value = TransferPolicy }

/// More Image Formats: offers the extra image extensions to the realm's built-in formats.
struct MoreImagesFeature: Feature {
  @Offer(MoreImageFormats.self) var formats
  func run(_ context: FeatureContext) async throws { formats.set(PreviewFileTypes.additionalImages) }
}
package enum HTMLScripts: ServiceKey { package typealias Value = Bool }
/// HTML Scripts: lets the reader run a page's scripts in this realm.
struct HTMLScriptsFeature: Feature {
  @Offer(HTMLScripts.self) var scripts
  func run(_ context: FeatureContext) async throws { scripts.set(true) }
}

/// The built-in formats; a PDF is built in, as video is (Task 118). Images take More Image Formats' extensions when it
/// is on; text takes delimited files while Table Preview is off.
struct FormatFeature: Feature {
  var formats: [Format] = [.markdown, .text, .json, .image, .html, .video, .pdf]
  @OptionalNeed(MoreImageFormats.self) var moreImages
  @OptionalNeed(TablePreview.self) var tables
  @Need(Formats.self) var registry
  func run(_ context: FeatureContext) async throws {
    for format in formats {
      var descriptor = format.descriptor(extendedImages: moreImages != nil)
      if format == .text, tables == nil {
        descriptor = PreviewDescriptor(
          id: descriptor.id, title: descriptor.title,
          extensions: descriptor.extensions.union(PreviewFileTypes.table),
          maximumBytes: descriptor.maximumBytes)
      }
      try registry.register(descriptor, in: context) { request in
        try await PreviewResource(
          format.render(path: request.path, file: request.file, form: request.form))
      }
    }
  }
}

/// One format a plugin adds: Notebook Preview's, or Table Preview's, which also tells `formats` to leave delimited files
/// to it.
struct PluginFormatFeature: Feature {
  let format: Format
  @Need(Formats.self) var registry
  func run(_ context: FeatureContext) async throws {
    let format = format
    try registry.register(format.descriptor, in: context) { request in
      try await PreviewResource(format.render(path: request.path, file: request.file, form: request.form))
    }
  }
}
struct TableFormatFeature: Feature {
  @Need(Formats.self) var registry
  @Offer(TablePreview.self) var tables
  func run(_ context: FeatureContext) async throws {
    try registry.register(Format.table.descriptor, in: context) { request in
      try await PreviewResource(Format.table.render(path: request.path, file: request.file, form: request.form))
    }
    tables.set(PreviewFileTypes.table)
  }
}

struct ReaderFeature: Feature {
  let profile: Profile
  @Constant var cache: DocumentCache
  @Constant var kinds: KindCatalog
  @Need(Files.self) var files
  @Need(DocumentObservers.self) var observers
  @Need(Profiles.self) var preferences
  @Need(Trust.self) var pins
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
        observers: observers, context: context, kinds: kinds))
  }
}

@MainActor package final class SceneDemand: ObservableObject {
  @Published var visible: [UUID: UUID] = [:]
  package func show(_ profile: UUID?, in scene: UUID) { visible[scene] = profile }
}

@MainActor package final class MobileComposition {
  private let policy = TransferPolicy()
  package let routes = WebRoutePool()
  package let states = HostStates()
  package let runtime = FeatureRuntime()
  private let basePages = Registry<PageKind>()
  private let baseSections = Registry<HomeSection>()
  private let baseLocations = Registry<LocationResolver>()
  private let baseActions = Registry<FileAction>()
  private let preferences: PreferenceStore<Preferences>
  private let pins: PreferenceStore<[String: Identity]>
  private let keys: any KeyProvider
  package let cache: DocumentCache
  private let demand = SceneDemand()
  private let searchDirectory: URL
  private let factory: ConnectionFactory
  private var attempts: [UUID: Int] = [:]
  /// Removes a host's saved password; tests replace the device Keychain.
  var forgetPassword: (String) throws -> Void = Keychain.remove
  package private(set) var treeError: String?
  private var subscriptions = Set<AnyCancellable>()
  /// The reader plugins the app mounts, in order: one line mounts one plugin, and its kinds join the catalog.
  package static let readerPlugins: [ReaderPlugin] = BuiltInKinds.plugins
  /// The catalog of the mounted reader plugins' kinds, handed to each host's reader.
  package let kinds: KindCatalog
  nonisolated package static let plugins: [PluginDescriptor] = [
    notebookPlugin, tablePlugin, scriptsPlugin, pinsPlugin, moreImagesPlugin, favoritesPlugin,
    PreviewPlugins.promptSearch, fileSearchPlugin, logPlugin, localhostPlugin, networkPlugin, labelsPlugin,
    dataSaverPlugin, deletePlugin, PaperAppearance.plugin,
  ]

  package lazy var composer = PluginComposer(
    runtime: runtime, plugins: Self.plugins, placements: declaredPlacements,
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
    setHostChoice: { [preferences] plugin, realm, choice in
      guard let host = preferences.value.hosts.first(where: { $0.realm == realm }) else {
        throw CompositionError("This host is no longer saved.")
      }
      try preferences.update {
        $0.set(plugin, for: host.id, enabled: choice == .inherit ? nil : choice == .on)
      }
    })

  /// `readerPlugins` are the reader plugins the app mounts (`MobileComposition.readerPlugins`).
  package init(
    directory: URL, cache: URL, readerPlugins: [ReaderPlugin], keys: any KeyProvider = EnclaveKeys(),
    factory: @escaping ConnectionFactory = TransportConnection.init
  ) throws {
    kinds = readerPlugins.catalog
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
    // The saved form is drawn before the first scene; later changes come from the `paper-appearance` node.
    PaperAppearance.prepare(preferences.value.plugins)
    if preferences.value.favourites != nil { try preferences.update { $0.migratePlaces() } }
    try pins.load()
    preferences.$value.combineLatest(pins.$value).map { prefs, identities in
      Set(
        prefs.hosts.flatMap { host -> [CacheIdentity] in
          guard let identity = identities[host.id.uuidString] else { return [] }
          let pins =
            prefs.enabled("pinned-services", host: host.id)
            ? prefs.pinnedServices?[host.id] ?? [] : []
          return (pins + (prefs.serviceTabs?[host.id] ?? [])).compactMap {
            Self.pictureKey($0, host, identity)
          }
        })
    }.removeDuplicates().sink { [cache = self.cache] keys in
      Task { try? await cache.keepWebsitePictures(keys) }
    }.store(in: &subscriptions)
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
    NameIndex.prune(directory: searchDirectory, choices: choices)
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
    tree(hosts: [Profile(host: "host", account: "account")], choices: Preferences()).pluginPlacements
  }

  /// The whole tree, decided in one place from the choices and the hosts on show.
  @FeatureTreeBuilder
  private func tree(hosts: [Profile], choices: Preferences) -> [FeatureNode] {
    let (preferences, pins, keys, demand, cache, factory, attempts) = (
      self.preferences, self.pins, self.keys, self.demand, self.cache, self.factory, self.attempts
    )
    let searchDirectory = self.searchDirectory
    let (sections, locations, actions) = (baseSections, baseLocations, baseActions)
    let pages = basePages
    let states = states
    let policy = policy
      PaperAppearance.node(enabled: choices.plugins.isEnabled(PaperAppearance.plugin))
      FeatureNode("profiles") { Provide(Profiles.self, preferences) }
      FeatureNode("trust") { Provide(Trust.self, pins) }
      FeatureNode("keys") { Provide(Keys.self, keys) }
      FeatureNode("scene-demand") { Provide(Demand.self, demand) }
      FeatureNode("preview-formats") { Provide(Formats.self, FilePreviewRegistry()) }
      FeatureNode("page-kinds") { Provide(Pages.self, pages) }
      FeatureNode("locations") { Provide(Locations.self, locations) }
      FeatureNode("start-sections") { Provide(Sections.self, sections) }
      FeatureNode("file-actions") { Provide(FileActions.self, actions) }
      FeatureNode("built-in-entries") { BuiltInEntries() }
      FeatureNode("formats") { FormatFeature() }
      FeatureNode.plugin(moreImagesPlugin, enabled: choices.plugins.isEnabled(moreImagesPlugin)) {
        FeatureNode("preview.more-images") { MoreImagesFeature() }
      }
      FeatureNode.plugin(notebookPlugin, enabled: choices.plugins.isEnabled(notebookPlugin)) {
        FeatureNode("preview.notebook") { PluginFormatFeature(format: .notebook) }
      }
      FeatureNode.plugin(tablePlugin, enabled: choices.plugins.isEnabled(tablePlugin)) {
        FeatureNode("preview.table") { TableFormatFeature() }
      }
      FeatureNode.plugin(scriptsPlugin, enabled: choices.plugins.isEnabled(scriptsPlugin)) {
        FeatureNode("reader.scripts") { HTMLScriptsFeature() }
      }
      for host in hosts {
        let on = { (plugin: PluginDescriptor) in choices.enabled(plugin, host: host.id) }
        FeatureNode.realm(
          host.realm,
          isolating: [
            PaperSurface.self, NetworkAccess.self, Pages.self, Formats.self, HTMLScripts.self,
            Session.self, SessionFiles.self, FileSearch.self, Files.self, Readers.self,
            AuthenticationPort.self, Sections.self, MoreImageFormats.self, TablePreview.self, DataSaving.self,
            Locations.self, FileActions.self, ThumbnailLimit.self, DocumentObservers.self,
            WebRoutes.self, WebUpstream.self, PinnedServices.self, ServiceLabellers.self,
          ]
        ) {
          PaperAppearance.hostNode(enabled: on(PaperAppearance.plugin))
          FeatureNode("pages") { Provide(Pages.self, Registry(parent: pages)) }
          FeatureNode("preview-formats") { Provide(Formats.self, FilePreviewRegistry()) }
          FeatureNode("formats") { FormatFeature() }
          FeatureNode.plugin(moreImagesPlugin, enabled: on(moreImagesPlugin)) {
            FeatureNode("preview.more-images") { MoreImagesFeature() }
          }
          FeatureNode.plugin(notebookPlugin, enabled: on(notebookPlugin)) {
            FeatureNode("preview.notebook") { PluginFormatFeature(format: .notebook) }
          }
          FeatureNode.plugin(tablePlugin, enabled: on(tablePlugin)) {
            FeatureNode("preview.table") { TableFormatFeature() }
          }
          FeatureNode.plugin(scriptsPlugin, enabled: on(scriptsPlugin)) {
            FeatureNode("reader.scripts") { HTMLScriptsFeature() }
          }
          FeatureNode.plugin(deletePlugin, enabled: on(deletePlugin)) {
            FeatureNode("actions.remove") { DeleteFeature() }
          }
          FeatureNode.plugin(logPlugin, enabled: on(logPlugin)) {
            FeatureNode("pages.follow") { LogFeature() }
          }
          FeatureNode.plugin(networkPlugin, enabled: on(networkPlugin)) {
            FeatureNode("routes.network") { NetworkFeature(profile: host) }
          }
          FeatureNode("web-routes") { Provide(WebRoutes.self, Registry()) }
          FeatureNode("service-labellers") { Provide(ServiceLabellers.self, Registry()) }
          FeatureNode("direct") { RouteFeature(route: .direct) }
          FeatureNode("private-name") { RouteFeature(route: .privateName) }
          FeatureNode("file-locations") { PathResolverFeature() }
          FeatureNode("service-locations") { ServiceResolvers(profile: host) }
          FeatureNode.plugin(localhostPlugin, enabled: on(localhostPlugin)) {
            FeatureNode("exact-localhost") { RouteFeature(route: .localhost) }
          }
          FeatureNode.plugin(pinsPlugin, enabled: on(pinsPlugin)) {
            FeatureNode("services.pins") { PinFeature(profile: host) }
          }
          FeatureNode.plugin(labelsPlugin, enabled: on(labelsPlugin)) {
            FeatureNode("service-labels") { TitleFeature() }
          }
          FeatureNode("document-observers") { Provide(DocumentObservers.self, Registry()) }
          FeatureNode("locations") { Provide(Locations.self, Registry(parent: locations)) }
          FeatureNode("start-sections") { Provide(Sections.self, Registry(parent: sections)) }
          FeatureNode("file-actions") { Provide(FileActions.self, Registry(parent: actions)) }
          FeatureNode.plugin(favoritesPlugin, enabled: on(favoritesPlugin)) {
            FeatureNode("saved-files") { FavouritesFeature(host: host.id) }
          }
          FeatureNode.plugin(PreviewPlugins.promptSearch, enabled: on(PreviewPlugins.promptSearch)) {
            FeatureNode("prompt-search") { PromptSearchFeature(host: host.id) }
          }
          FeatureNode.plugin(dataSaverPlugin, enabled: on(dataSaverPlugin)) {
            FeatureNode("thumbnail-budget") { ThumbnailPolicyFeature(policy: policy) }
          }
          FeatureNode("session") {
            SessionFeature(
              profile: host, states: states, policy: policy, attempt: attempts[host.id, default: 0],
              factory: factory)
          }
          FeatureNode("files") { FileFeature(policy: policy, host: host.id, states: states) }
          FeatureNode.plugin(fileSearchPlugin, enabled: on(fileSearchPlugin)) {
            FeatureNode("search.files") {
              SearchFilesFeature(
                profile: host, directory: searchDirectory, home: choices.homeFolders?[host.id],
                places: choices.places(for: host.id).filter { $0.directory == true }.map(\.path))
            }
          } fallback: {
            FeatureNode("browse.files") { PlainFilesFeature() }
          }
          FeatureNode("readers") { [kinds] in ReaderFeature(profile: host, cache: cache, kinds: kinds) }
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
    NameIndex.prune(directory: searchDirectory, choices: preferences.value)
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

  /// The format a saved document is read as while its host has no live realm, by the host's own plugin choices.
  static func savedFormat(
    _ path: String, moreImages: Bool, tables: Bool, formats: FilePreviewRegistry<ReadRequest, ReadDocument>
  ) -> Format? {
    let ext = (path as NSString).pathExtension.lowercased()
    if PreviewFileTypes.additionalImages.contains(ext) {
      return moreImages ? .image : nil
    } else if Format.table.descriptor.extensions.contains(ext) {
      return tables ? .table : .text
    } else if Format.notebook.descriptor.extensions.contains(ext) {
      return .notebook
    } else {
      return formats.descriptor(for: path).flatMap { Format(rawValue: $0.id) }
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
    guard preferences.value.missingPlugin(kind: "document", path: path, host: profile.id) == nil
    else { return nil }
    let form: HouseForm =
      preferences.value.enabled(PaperAppearance.plugin, host: profile.id) ? .paper : .standard
    var doc: ReadDocument
    if let selected = runtime.service(Formats.self, realm: profile.realm) {
      let preview = try await selected.open(
        filename: path, bytes: Int64(entry.data.count),
        request: .init(path: path, file: entry, form: form))
      doc = preview.content
      await preview.close()
    } else {
      // With no live realm, use the saved host's effective format for the cached bytes.
      let kind = Self.savedFormat(
        path, moreImages: preferences.value.enabled(PreviewPlugins.moreImages, host: profile.id),
        tables: preferences.value.enabled(tablePlugin, host: profile.id), formats: formats)
      guard let kind, entry.data.count <= kind.descriptor.maximumBytes else { return nil }
      doc = try await kind.render(path: path, file: entry, form: form)
    }
    doc.position = visit.position
    return doc
  }
}
