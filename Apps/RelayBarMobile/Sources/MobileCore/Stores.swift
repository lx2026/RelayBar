import DocumentReview
import PreviewSupport
import Composition
import Foundation
import RelayWebRoutes

package enum LoginMethod: String, Codable, Sendable { case automatic, password, key }

package struct Profile: Codable, Equatable, Hashable, Identifiable, Sendable {
  package var id = UUID()
  package var host: String
  package var account: String
  private var internetResources: Bool?
  package var allowsInternetResources: Bool {
    get { internetResources ?? false }
    set { internetResources = newValue ? true : nil }
  }
  package var method: LoginMethod?
  package var port: UInt16 = 22
  package var realm: String { "host-" + id.uuidString.lowercased() }

  package init(host: String, account: String, port: UInt16 = 22) {
    self.host = host
    self.account = account
    self.port = port
  }
}

package struct ReadingPosition: Equatable, Codable, Sendable {
  package var heading: String?
  package var offset: Double = 0
  package var absoluteOffset: Double = 0
  package init(heading: String? = nil, offset: Double = 0, absoluteOffset: Double = 0) {
    self.heading = heading
    self.offset = offset
    self.absoluteOffset = absoluteOffset
  }
}

/// Reading history persists the original title. Derive its search field when it changes or is decoded.
@propertyWrapper package struct VisitTitle: Codable, Equatable, Sendable {
  package var wrappedValue: String { didSet { projectedValue = SearchMatching.fold(wrappedValue) } }
  package private(set) var projectedValue: String
  package init(wrappedValue: String) {
    self.wrappedValue = wrappedValue
    projectedValue = SearchMatching.fold(wrappedValue)
  }
  package init(from decoder: Decoder) throws { try self.init(wrappedValue: String(from: decoder)) }
  package func encode(to encoder: Encoder) throws { try wrappedValue.encode(to: encoder) }
}

package struct Visit: Codable, Equatable, Sendable {
  package var profile: UUID
  package var path: String
  @VisitTitle package var title: String
  package var pageKind: String?
  package var plainTable: Bool?
  package var excerpt: String
  package var date: Date
  package var stamp: FileStamp
  package var position: ReadingPosition

  package static func following(_ path: String, profile: UUID, stamp: FileStamp) -> Self {
    .init(
      profile: profile, path: path, title: (path as NSString).lastPathComponent, pageKind: "log",
      excerpt: "Log Follow", date: Date(), stamp: stamp, position: .init())
  }
}

package struct Preferences: Codable, Equatable {
  package var hosts: [Profile] = []
  package var lastHost: UUID?
  package var history: [Visit] = []
  package var homeFolders: [UUID: String]?
  package var currentPlaces: [UUID: String]?
  package var folderOrder: [UUID: FolderOrder]?
  package var favourites: [UUID: [String]]?
  package var serviceTabs: [UUID: [ServiceAddress]]?
  package var plugins = PluginChoices()
  package var hostPlugins: [UUID: PluginChoices]?
  /// What each plugin keeps for a host, under the plugin's id and scoped by the host's id: forgotten with the host.
  package var pluginSettings = PluginSettings()
  /// Pinned Places' places for each host.
  package var pinnedPlaces: [UUID: [Place]]? {
    get { perHost(PinnedPlacesSettings.self, \.self) }
    set { setPerHost(PinnedPlacesSettings.self, \.self, newValue) }
  }
  /// Pinned Websites' websites for each host.
  package var pinnedServices: [UUID: [ServiceAddress]]? {
    get { perHost(PinnedWebsitesSettings.self, \.self) }
    set { setPerHost(PinnedWebsitesSettings.self, \.self, newValue) }
  }
  /// The page titles Website Labels found, by port, for each host.
  package var serviceTitles: [UUID: [UInt16: String]]? {
    get { perHost(WebsiteLabelsSettings.self, \.self) }
    set { setPerHost(WebsiteLabelsSettings.self, \.self, newValue) }
  }
  /// Localhost Compatibility's answer for each port of each host.
  package var localhostChoices: [UUID: [UInt16: Bool]]? {
    get { perHost(LocalhostSettings.self, \.self) }
    set { setPerHost(LocalhostSettings.self, \.self, newValue) }
  }
  /// The prompts Prompt Search read, by path, for each host.
  package var prompts: [UUID: [String: String]]? {
    get { perHost(PromptSearchSettings.self, \.self) }
    set { setPerHost(PromptSearchSettings.self, \.self, newValue) }
  }
  /// The machines The Host's Network may open, for each host.
  package var destinations: [UUID: Set<Destination>]? {
    get { perHost(HostNetworkSettings.self, \.destinations) }
    set { setPerHost(HostNetworkSettings.self, \.destinations, newValue) }
  }
  /// The certificates The Host's Network trusts, for each host.
  package var certificates: [UUID: [Destination: CertificateInfo]]? {
    get { perHost(HostNetworkSettings.self, \.certificates) }
    set { setPerHost(HostNetworkSettings.self, \.certificates, newValue) }
  }
  package func enabled(_ plugin: PluginDescriptor, host: UUID) -> Bool {
    hostPlugins?[host]?.overrides[plugin.id] ?? plugins.isEnabled(plugin)
  }
  package func enabled(_ id: String, host: UUID) -> Bool {
    MobileComposition.plugins.first { $0.id == id }.map { enabled($0, host: host) } ?? false
  }
  package func missingPlugin(kind: String, path: String, host: UUID) -> PluginDescriptor? {
    let plugin: PluginDescriptor
    switch (kind, (path as NSString).pathExtension.lowercased()) {
    case (let kind, let ext) where ["image", "document"].contains(kind) && PreviewFileTypes.additionalImages.contains(ext): plugin = moreImagesPlugin
    case ("log", _): plugin = logPlugin
    case ("document", "ipynb"): plugin = notebookPlugin
    case ("document", "csv"), ("document", "tsv"):
      if history.first(where: { $0.profile == host && $0.path == path })?.plainTable == true {
        return nil
      }
      plugin = tablePlugin
    default: return nil
    }
    return enabled(plugin, host: host) ? nil : plugin
  }
  package mutating func set(_ plugin: PluginDescriptor, for host: UUID, enabled: Bool?) {
    var choices = hostPlugins ?? [:]
    var overrides = choices[host]?.overrides ?? [:]
    overrides[plugin.id] = enabled
    var hostChoice = PluginChoices()
    for descriptor in MobileComposition.plugins {
      if let value = overrides[descriptor.id] { hostChoice.pin(descriptor, enabled: value) }
    }
    choices[host] = hostChoice.overrides.isEmpty ? nil : hostChoice
    hostPlugins = choices
  }
  package func missingPlugin(for address: ServiceAddress, host: UUID) -> PluginDescriptor? {
    address.destination != nil && !enabled(networkPlugin, host: host) ? networkPlugin : nil
  }
  package mutating func open(_ address: ServiceAddress, host: UUID) {
    var tabs = serviceTabs ?? [:]
    if !tabs[host, default: []].contains(address.saved) {
      tabs[host, default: []].append(address.saved)
    }
    serviceTabs = tabs
  }

  /// Everything saved for one host: the profile, its places, recents, website tabs, choices and plugin overrides.
  package mutating func forget(host: UUID) {
    hosts.removeAll { $0.id == host }
    if lastHost == host { lastHost = nil }
    history.removeAll { $0.profile == host }
    homeFolders?[host] = nil
    currentPlaces?[host] = nil
    folderOrder?[host] = nil
    favourites?[host] = nil
    serviceTabs?[host] = nil
    hostPlugins?[host] = nil
    pluginSettings.forget(scope: host.uuidString)
  }

  package mutating func record(_ visit: Visit) {
    history.removeAll { $0.profile == visit.profile && $0.path == visit.path }
    history.insert(visit, at: 0)
    history = Array(history.prefix(100))
  }
}

// MARK: Plugin settings

package enum PinnedPlacesSettings: PluginSettingsKey {
  package static let owner = favoritesPlugin.id
  package static let defaultValue: [Place] = []
}

package enum PinnedWebsitesSettings: PluginSettingsKey {
  package static let owner = pinsPlugin.id
  package static let defaultValue: [ServiceAddress] = []
}

package enum WebsiteLabelsSettings: PluginSettingsKey {
  package static let owner = labelsPlugin.id
  package static let defaultValue: [UInt16: String] = [:]
}

package enum LocalhostSettings: PluginSettingsKey {
  package static let owner = localhostPlugin.id
  package static let defaultValue: [UInt16: Bool] = [:]
}

package enum PromptSearchSettings: PluginSettingsKey {
  package static let owner = PreviewPlugins.promptSearch.id
  package static let defaultValue: [String: String] = [:]
}

/// The Host's Network keeps two things for a host: the machines it may open and the certificates it trusts.
package enum HostNetworkSettings: PluginSettingsKey {
  package struct Value: Codable, Equatable, Sendable {
    package var destinations: Set<Destination> = []
    package var certificates: [Destination: CertificateInfo] = [:]
  }
  package static let owner = networkPlugin.id
  package static let defaultValue = Value()
}

extension Preferences {
  private enum CodingKeys: String, CodingKey {
    case hosts, lastHost, history, homeFolders, currentPlaces, folderOrder, favourites, serviceTabs, plugins, hostPlugins,
      pluginSettings
  }

  /// Where build 44 and earlier kept each plugin's values for a host, before they were the plugin's settings.
  private enum FormerKeys: String, CodingKey {
    case pinnedPlaces, pinnedServices, serviceTitles, localhostChoices, prompts, destinations, certificates
  }

  /// Reads today's document and one saved before plugin settings, whose per-host values move into them.
  package init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    hosts = try values.decode([Profile].self, forKey: .hosts)
    lastHost = try values.decodeIfPresent(UUID.self, forKey: .lastHost)
    history = try values.decode([Visit].self, forKey: .history)
    homeFolders = try values.decodeIfPresent([UUID: String].self, forKey: .homeFolders)
    currentPlaces = try values.decodeIfPresent([UUID: String].self, forKey: .currentPlaces)
    folderOrder = try values.decodeIfPresent([UUID: FolderOrder].self, forKey: .folderOrder)
    favourites = try values.decodeIfPresent([UUID: [String]].self, forKey: .favourites)
    serviceTabs = try values.decodeIfPresent([UUID: [ServiceAddress]].self, forKey: .serviceTabs)
    plugins = try values.decode(PluginChoices.self, forKey: .plugins)
    hostPlugins = try values.decodeIfPresent([UUID: PluginChoices].self, forKey: .hostPlugins)
    pluginSettings = try values.decodeIfPresent(PluginSettings.self, forKey: .pluginSettings) ?? PluginSettings()
    let former = try decoder.container(keyedBy: FormerKeys.self)
    if let old = try former.decodeIfPresent([UUID: [Place]].self, forKey: .pinnedPlaces) { pinnedPlaces = old }
    if let old = try former.decodeIfPresent([UUID: [ServiceAddress]].self, forKey: .pinnedServices) { pinnedServices = old }
    if let old = try former.decodeIfPresent([UUID: [UInt16: String]].self, forKey: .serviceTitles) { serviceTitles = old }
    if let old = try former.decodeIfPresent([UUID: [UInt16: Bool]].self, forKey: .localhostChoices) { localhostChoices = old }
    if let old = try former.decodeIfPresent([UUID: [String: String]].self, forKey: .prompts) { prompts = old }
    if let old = try former.decodeIfPresent([UUID: Set<Destination>].self, forKey: .destinations) { destinations = old }
    if let old = try former.decodeIfPresent([UUID: [Destination: CertificateInfo]].self, forKey: .certificates) {
      certificates = old
    }
  }

  /// One plugin's value for every host that has one. Never nil, so a value set through it for a new host is kept.
  private func perHost<K: PluginSettingsKey, V: Collection>(_ key: K.Type, _ path: KeyPath<K.Value, V>) -> [UUID: V]? {
    var all: [UUID: V] = [:]
    for (scope, value) in pluginSettings.scopes(key) {
      guard let host = UUID(uuidString: scope), !value[keyPath: path].isEmpty else { continue }
      all[host] = value[keyPath: path]
    }
    return all
  }

  /// Replaces one plugin's value for every host: a host left out, or given an empty value, keeps none.
  private mutating func setPerHost<K: PluginSettingsKey, V: Collection>(
    _ key: K.Type, _ path: WritableKeyPath<K.Value, V>, _ all: [UUID: V]?
  ) {
    let hosts = Set(pluginSettings.scopes(key).keys).union((all ?? [:]).keys.map(\.uuidString))
    for scope in hosts {
      var value = pluginSettings[key, scope: scope]
      value[keyPath: path] = UUID(uuidString: scope).flatMap { all?[$0] } ?? K.defaultValue[keyPath: path]
      pluginSettings[key, scope: scope] = value
    }
  }
}

package struct Identity: Codable, Equatable, Sendable {
  package let algorithm: String
  package let fingerprint: String
}

package struct FileStamp: Codable, Equatable, Sendable {
  package var size: UInt64?
  package var modified: UInt32?
  package var directory: Bool
}

package struct FileRow: Identifiable, Sendable {
  package var remove: (@Sendable () async throws -> Void)?
  package var symbolicLink = false
  package var companions: [String] = []
  package var id: String { name }
  package let name: String
  package let stamp: FileStamp
  package init(name: String, stamp: FileStamp) {
    self.name = name
    self.stamp = stamp
  }
}

package struct FolderListing: Sendable {
  package let rows: [FileRow]
  package let truncated: Bool
  package init(rows: [FileRow], truncated: Bool) {
    self.rows = rows.filter { !ReaderReservedNames.isReserved($0.name) }
    self.truncated = truncated
  }
  package var notice: String { truncated ? "Showing the first 10,000 items" : "" }
}

extension RemoteFiles {
  package var reviewFiles: (any ReviewFiles)? { nil }
  package func listing(_ path: String) async throws -> FolderListing {
    try await .init(rows: list(path), truncated: false)
  }
}

package protocol RemoteFiles: Sendable {
  var reviewFiles: (any ReviewFiles)? { get }
  func home() async throws -> String
  func resolve(_ path: String) async throws -> String
  func stat(_ path: String) async throws -> FileStamp
  func listing(_ path: String) async throws -> FolderListing
  func list(_ path: String) async throws -> [FileRow]
  func read(_ path: String, limit: Int) async throws -> Data
}

package enum ConnectionEvent: Sendable {
  case connecting
  case ready
  case lost
  case failed(String, passwordRefused: Bool = false)
}

package protocol HostConnection: Sendable {
  var routeOpener: (any RouteStreamOpener)? { get }
  func files() async throws -> any RemoteFiles
  func run(_ publish: @escaping @MainActor @Sendable (ConnectionEvent) -> Void) async
  func networkPathChanged() async
  func suspend() async
}

package enum HostState: Equatable, Sendable {
  case idle, connecting, connected
  case failed(String)
  package var label: String {
    switch self {
    case .idle: "Not connected"
    case .connecting: "Reconnecting…"
    case .connected: "Connected"
    case .failed(let reason): reason
    }
  }
}

@MainActor package final class HostStates: ObservableObject {
  @Published package var values: [UUID: HostState] = [:]
}

package struct HostEndpoint {
  package let host: String
  package let account: String?
  package let port: UInt16
  package init(_ profile: Profile) {
    host = profile.host
    account = profile.account
    port = profile.port
  }
  package init(_ input: String) throws {
    let invalid = CompositionError("Enter a host, user@host:port or ssh -p PORT user@host.")
    var parts = input.split(whereSeparator: \.isWhitespace).map(String.init)
    if parts.first == "ssh" { parts.removeFirst() }
    var portText: String?
    if parts.first == "-p", parts.count == 3 {
      portText = parts[1]
      parts.removeFirst(2)
    }
    guard parts.count == 1 else { throw invalid }
    let address = parts[0].components(separatedBy: "@")
    guard address.count <= 2, address.allSatisfy({ !$0.isEmpty }) else { throw invalid }
    account = address.count == 2 ? address[0] : nil
    let pair = address[address.count - 1].components(separatedBy: ":")
    guard pair.count <= 2, !pair[0].isEmpty, !pair[0].hasPrefix("-"), !pair[0].contains("/"),
      pair.count == 1 || portText == nil
    else { throw invalid }
    host = pair[0]
    guard let number = UInt16(pair.count == 2 ? pair[1] : portText ?? "22"), number > 0 else {
      throw invalid
    }
    port = number
  }
}

extension HostConnection {
  package var routeOpener: (any RouteStreamOpener)? { nil }
  package func networkPathChanged() async {}
}
