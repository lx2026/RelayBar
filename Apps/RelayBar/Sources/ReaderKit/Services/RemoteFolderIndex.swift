import DocumentReview
import RemoteHostContracts
import Combine
import Composition
import Foundation

/// Folder metadata only. Expanding a row never downloads media or walks descendants.
@MainActor public final class RemoteFolderIndex: ObservableObject {
  public typealias Loader = @Sendable (HostSource, String) async throws -> ScanResult
  public struct Node: Sendable {
    public let path: String
    let quickName: QuickName
    init(path: String, children: [String] = [], isLoaded: Bool = false, prepared: QuickName? = nil) {
      self.path = path
      self.children = children
      self.isLoaded = isLoaded
      quickName = prepared ?? QuickName(path)
    }
    public var children: [String] = []
    public var isLoaded = false
    public var error: String?
  }
  public nonisolated static let maximumFolders = 512
  public nonisolated static let maximumAssets = 20_000
  public nonisolated static let maximumNodes = 20_000
  public nonisolated static let maximumDepth = 64
  public let source: HostSource
  @Published public private(set) var rootPath: String
  @Published public private(set) var nodes: [String: Node] = [:]
  @Published public private(set) var expanded: Set<String> = []
  @Published public private(set) var loading: Set<String> = []
  public private(set) var revision = 0
  public private(set) var reviewLibrary: RemoteReviewLibrary?
  /// The host has no Python 3, as its latest listing said.
  public private(set) var limitedHost = false
  private let rootLoader: Loader?
  private let loader: Loader
  private struct Flight { let id: UUID; let asked: Date; let ask: RemoteListings.Ask; let task: Task<ScanResult, Error>; var consumers: Set<UUID> }
  /// The session's listings. What this tree shows is what it last loaded, kept there under `viewer`: another writer's
  /// listing never changes the grid, and a folder this tree listed within the last minute is shown again from there.
  private let listings: RemoteListings
  private let viewer = UUID()
  // Loads in flight are keyed by a folder's bytes: two folders whose names differ only in Unicode spelling are two
  // folders on the host, and one must never be served the other's listing.
  private var flights: [PathKey: Flight] = [:]
  private let work = EffectScope()
  private let authorize: @MainActor () throws -> Void
  private var retirement: Task<Void, Never>?
  public private(set) var isStopped = false
  var didShutdown: (() -> Void)?
  /// Told when another tree of the same host removed files, after this tree's views have been told: its owner leaves
  /// them out of what it took from earlier loads, as the tree that removed them does.
  public var onRemoval: ((Set<PathKey>) -> Void)?
  /// Every removal from this host, made by this tree or another, as it is made: what a running scan holds from earlier
  /// loads leaves the files out at once.
  public let removals = PassthroughSubject<Set<PathKey>, Never>()

  public init(source: HostSource, path: String, listings: RemoteListings = RemoteListings(), authorize: @escaping @MainActor () throws -> Void = {},
              rootLoader: Loader? = nil, loader: @escaping Loader) {
    self.source = source; rootPath = Self.normalize(path); self.loader = loader; self.listings = listings
    self.authorize = authorize
    self.rootLoader = rootLoader
    nodes[rootPath] = Node(path: rootPath)
    expanded = [rootPath]
    listings.observe(viewer: viewer, source: source.id) { [weak self] paths in self?.removedElsewhere(paths) }
  }
  deinit {
    for flight in flights.values { flight.task.cancel(); listings.settled(flight.ask) }
    listings.forget(viewer: viewer)
  }

  public static func normalize(_ path: String) -> String { "/" + path.pathParts().joined(separator: "/") }
  public static func contains(_ path: String, in root: String) -> Bool {
    path.isSamePath(root) || path.isPath(inside: root)
  }
  public func setExpanded(_ path: String, _ value: Bool) {
    if value { expanded.insert(path) } else { expanded.remove(path) }
  }
  public func files(at path: String) -> [PhotoItem] { cachedFiles(at: path) ?? [] }
  /// `files`, however they were kept, without those a person removed after their listing was asked for: the one rule
  /// every list of this host's files is read through.
  public func leavingOutRemovals<Item>(_ items: [Item], file: (Item) -> PhotoItem) -> [Item] {
    listings.leavingOutRemovals(items, source: source.id, file: file)
  }
  /// Paths the host named when asked at `asked`, without those removed since.
  public func leavingOutRemovals<Item>(_ items: [Item], listedAt asked: Date, path: (Item) -> String) -> [Item] {
    listings.leavingOutRemovals(items, source: source.id, listedAt: asked, path: path)
  }
  /// The files of the listing cached for `path`: empty for an empty folder, nil when no listing is cached.
  public func cachedFiles(at path: String) -> [PhotoItem]? {
    nodes[path]?.isLoaded == true ? listings.shown(source: source.id, path: path, viewer: viewer)?.files : nil
  }
  /// The files of every listing still cached, folder by folder: what a search can know of the library.
  public var cachedListings: [[PhotoItem]] { listed(since: .distantPast).compactMap(cachedFiles(at:)) }
  /// The folders this tree loaded whose listing was made at or after `date`.
  func listed(since date: Date) -> Set<String> {
    Set(listings.shownFolders(source: source.id, viewer: viewer, since: date).filter { nodes[$0]?.isLoaded == true })
  }
  /// Moving up extends the existing tree rather than discarding its hierarchy.
  public func reveal(_ path: String) {
    let path = Self.normalize(path)
    if Self.contains(rootPath, in: path), path != rootPath {
      var child = rootPath
      while child != path {
        let parent = (child as NSString).deletingLastPathComponent
        if nodes[parent] == nil { nodes[parent] = Node(path: parent, children: [child]) }
        else if nodes[parent]?.children.contains(child) == false { nodes[parent]?.children.append(child) }
        expanded.insert(parent); child = parent
      }
      reviewLibrary = nil
      rootPath = path
    }
    var ancestor = (path as NSString).deletingLastPathComponent
    while Self.contains(ancestor, in: rootPath) {
      expanded.insert(ancestor)
      if ancestor == rootPath || ancestor == "/" { break }
      ancestor = (ancestor as NSString).deletingLastPathComponent
    }
  }
  public func invalidate(_ path: String) {
    revision += 1
    listings.setAside(source: source.id, under: path, viewer: viewer, where: { Self.contains($0, in: $1) })
    for key in Array(flights.keys) where Self.contains(String(decoding: key.bytes, as: UTF8.self), in: path) { land(key) }
  }
  public func remove(_ items: [PhotoItem]) {
    let paths = Set(items.flatMap { $0.fileMembers.map(\.relativePath.pathKey) })
    revision += 1
    let folders = Set(items.map(\.folderRelativePath.pathKey))
    for path in Array(flights.keys) where folders.contains(path) { land(path) }
    listings.remove(paths, source: source.id, by: viewer)
    objectWillChange.send()
    if !paths.isEmpty { removals.send(paths) }
  }
  /// Another tree of this host removed `paths`: what this tree shows already leaves them out; its owner is told.
  private func removedElsewhere(_ paths: Set<PathKey>) {
    guard !isStopped else { return }
    revision += 1
    objectWillChange.send()
    removals.send(paths)
    onRemoval?(paths)
  }
  public func cancelAll() {
    for key in Array(flights.keys) { land(key) }
    loading.removeAll()
  }
  /// Ends the load of `key`, whatever it brought, cancelling it if it is still running.
  private func land(_ key: PathKey) {
    guard let flight = flights.removeValue(forKey: key) else { return }
    flight.task.cancel(); loading.remove(String(decoding: key.bytes, as: UTF8.self))
    listings.settled(flight.ask)
  }
  public func stop() {
    guard !isStopped else { return }
    isStopped = true; onRemoval = nil
    let pending = Array(flights.values)
    cancelAll(); work.invalidate()
    retirement = Task { [self] in
      await work.dispose()
      for flight in pending { _ = try? await flight.task.value }
      didShutdown?(); didShutdown = nil
    }
  }
  public func shutdown() async { stop(); await retirement?.value }

  public func load(_ path: String) async throws -> ScanResult {
    try Task.checkCancellation()
    guard !isStopped else { throw CancellationError() }
    try authorize()
    // The path is the tree's own node or the folder the store opened, both checked before; the client checks it
    // again as every listing is asked for. The tree only keeps a load inside itself.
    guard Self.contains(path, in: rootPath) else {
      throw HostError("Choose a folder within this tree.")
    }
    let key = path.pathKey
    // A folder this tree loaded within the last minute is shown again from what it loaded. The tree keeps what its
    // own load installed, such as the library opened at its root.
    // Whatever comes back leaves out what a person removed since it was asked for, as what the tree shows does.
    if nodes[path]?.isLoaded == true,
       let cached = listings.shown(source: source.id, path: path, viewer: viewer, notBefore: Date(timeIntervalSinceNow: -60)) {
      return cached
    }
    let consumer = UUID(), flight: Flight
    if let current = flights[key] {
      flight = current; flights[key]?.consumers.insert(consumer)
    } else {
      let loader = path == rootPath ? (rootLoader ?? loader) : loader, source = source, asked = Date()
      let task = Task { [work] in try await work.run { try await loader(source, path) } }
      flight = Flight(id: UUID(), asked: asked, ask: listings.asking(source: source.id, path: path, at: asked), task: task,
                      consumers: [consumer])
      flights[key] = flight; loading.insert(path)
      nodes[path]?.error = nil
    }
    return try await withTaskCancellationHandler {
      do {
        let result = try await flight.task.value
        try Task.checkCancellation()
        guard !isStopped, flights[key]?.id == flight.id else { throw CancellationError() }
        try authorize()
        // A cancelled/old request must never overwrite a replacement load.
        try install(result, path: path, asked: flight.asked)
        // Read before the load is let go, while what it must leave out is still kept for it.
        let handed = listings.leavingOutRemovals(result, source: source.id, path: path, askedAt: flight.asked)
        release(path, id: flight.id, consumer: consumer)
        return handed
      } catch {
        if !(error is CancellationError), flights[key]?.id == flight.id {
          revision += 1
          nodes[path]?.error = error.localizedDescription
        }
        release(path, id: flight.id, consumer: consumer)
        throw error
      }
    } onCancel: {
      Task { @MainActor [weak self] in self?.release(path, id: flight.id, consumer: consumer) }
    }
  }
  private func release(_ path: String, id: UUID, consumer: UUID) {
    let key = path.pathKey
    guard flights[key]?.id == id else { return }
    flights[key]?.consumers.remove(consumer)
    if flights[key]?.consumers.isEmpty == true { land(key) }
  }
  /// Use the connection's first listing immediately. Subsequent refreshes use the normal root loader.
  func installRoot(_ result: ScanResult, asked: Date) throws {
    try authorize()
    try install(result, path: rootPath, asked: asked)
  }
  private func install(_ result: ScanResult, path: String, asked: Date) throws {
    revision += 1
    let children = result.rootFolder.children.map(\.relativePath)
    let added = children.filter { nodes[$0] == nil }.count
    guard nodes.count + added <= Self.maximumNodes else {
      throw HostError("Folder tree limit reached. Open a smaller folder.")
    }
    if path == rootPath { reviewLibrary = result.reviewLibrary }
    limitedHost = result.limitedHost
    nodes[path] = Node(path: path, children: children, isLoaded: true, prepared: result.rootFolder.quickName)
    for child in result.rootFolder.children where nodes[child.relativePath] == nil {
      nodes[child.relativePath] = Node(path: child.relativePath, prepared: child.quickName)
    }
    listings.show(result, source: source.id, path: path, askedAt: asked, viewer: viewer)
  }
}
