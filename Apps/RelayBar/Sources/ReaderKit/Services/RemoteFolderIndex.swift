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
  private struct Cached { let result: ScanResult; let date: Date; var used: Date }
  private struct Flight { let id: UUID; let task: Task<ScanResult, Error>; var consumers: Set<UUID> }
  // Listings and loads in flight are keyed by a folder's bytes: two folders whose names differ only in Unicode
  // spelling are two folders on the host, and one must never be served the other's listing.
  private var cache: [PathKey: Cached] = [:]
  private var flights: [PathKey: Flight] = [:]
  private let work = EffectScope()
  private let authorize: @MainActor () throws -> Void
  private var retirement: Task<Void, Never>?
  public private(set) var isStopped = false
  var didShutdown: (() -> Void)?

  public init(source: HostSource, path: String, authorize: @escaping @MainActor () throws -> Void = {}, rootLoader: Loader? = nil, loader: @escaping Loader) {
    self.source = source; rootPath = Self.normalize(path); self.loader = loader
    self.authorize = authorize
    self.rootLoader = rootLoader
    nodes[rootPath] = Node(path: rootPath)
    expanded = [rootPath]
  }
  deinit { for flight in flights.values { flight.task.cancel() } }

  public static func normalize(_ path: String) -> String { "/" + path.pathParts().joined(separator: "/") }
  public static func contains(_ path: String, in root: String) -> Bool {
    path.isSamePath(root) || path.isPath(inside: root)
  }
  public func setExpanded(_ path: String, _ value: Bool) {
    if value { expanded.insert(path) } else { expanded.remove(path) }
  }
  public func files(at path: String) -> [PhotoItem] { cachedFiles(at: path) ?? [] }
  /// The files of the listing cached for `path`: empty for an empty folder, nil when no listing is cached.
  public func cachedFiles(at path: String) -> [PhotoItem]? { cache[path.pathKey]?.result.files }
  /// The files of every listing still cached, folder by folder: what a search can know of the library.
  public var cachedListings: [[PhotoItem]] { cache.values.map(\.result.files) }
  func listed(since date: Date) -> Set<String> {
    Set(cache.compactMap { $0.value.date >= date ? String(decoding: $0.key.bytes, as: UTF8.self) : nil })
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
    for key in Array(cache.keys) where Self.contains(String(decoding: key.bytes, as: UTF8.self), in: path) { cache.removeValue(forKey: key) }
    for key in Array(flights.keys) where Self.contains(String(decoding: key.bytes, as: UTF8.self), in: path) {
      flights.removeValue(forKey: key)?.task.cancel(); loading.remove(String(decoding: key.bytes, as: UTF8.self))
    }
  }
  public func remove(_ items: [PhotoItem]) {
    let paths = Set(items.flatMap { $0.fileMembers.map(\.relativePath.pathKey) })
    revision += 1
    let folders = Set(items.map(\.folderRelativePath.pathKey))
    for path in Array(flights.keys) where folders.contains(path) {
      flights.removeValue(forKey: path)?.task.cancel(); loading.remove(String(decoding: path.bytes, as: UTF8.self))
    }
    for path in Array(cache.keys) {
      guard let old = cache[path] else { continue }
      let photos = old.result.photos.filter { !paths.contains($0.relativePath.pathKey) }
      let files = old.result.files.filter { !paths.contains($0.relativePath.pathKey) }
      var result = ScanResult(photos: photos, rootFolder: old.result.rootFolder, files: files)
      result.reviewLibrary = old.result.reviewLibrary; result.limitedHost = old.result.limitedHost
      cache[path] = Cached(result: result, date: old.date, used: old.used)
    }
    objectWillChange.send()
  }
  public func cancelAll() {
    for flight in flights.values { flight.task.cancel() }
    flights.removeAll(); loading.removeAll()
  }
  public func stop() {
    guard !isStopped else { return }
    isStopped = true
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
    guard RemoteFileRules.validPath(path), Self.contains(path, in: rootPath) else {
      throw HostError("Choose a folder within this tree.")
    }
    let key = path.pathKey
    if let cached = cache[key], cached.date.timeIntervalSinceNow > -60 {
      cache[key]?.used = .now
      return cached.result
    }
    let consumer = UUID(), flight: Flight
    if let current = flights[key] {
      flight = current; flights[key]?.consumers.insert(consumer)
    } else {
      let loader = path == rootPath ? (rootLoader ?? loader) : loader, source = source
      let task = Task { [work] in try await work.run { try await loader(source, path) } }
      flight = Flight(id: UUID(), task: task, consumers: [consumer])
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
        try install(result, path: path)
        release(path, id: flight.id, consumer: consumer)
        return result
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
    if flights[key]?.consumers.isEmpty == true {
      flights.removeValue(forKey: key)?.task.cancel(); loading.remove(path)
    }
  }
  private func install(_ result: ScanResult, path: String) throws {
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
    cache[path.pathKey] = Cached(result: result, date: .now, used: .now)
    var assets = cache.values.reduce(0) { $0 + $1.result.files.count }
    for key in cache.keys.sorted(by: { cache[$0]!.used < cache[$1]!.used })
      where key != path.pathKey && (cache.count > 64 || assets > Self.maximumAssets) {
      if let removed = cache.removeValue(forKey: key) { assets -= removed.result.files.count }
    }
  }
}
