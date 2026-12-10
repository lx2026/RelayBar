import DocumentReview
import PreviewSupport
import RemoteHostContracts
import AssetGrouping
import Combine
import CryptoKit
import Foundation
import ReaderCore

public struct RemoteAssetReference: Hashable, Sendable {
  public let source: HostSource
  public let listingID: UUID
  public let entry: HostEntry
  public internal(set) var companions: [HostEntry]
  public var sidecar: HostEntry? { companions.first { ($0.name as NSString).pathExtension.lowercased() == "json" } }
  public var archiveRoot: String? = nil
  public var recordID: UUID? = nil
  /// For an archived asset, where each member was before it was archived, in member order. Opened times are
  /// tracked under these paths; remote operations use the members' stored paths.
  public var originals: [String] = []
  /// Listed on a host with no Python 3: there are no host-made previews, so an image is shown from its original.
  public var limitedHost = false
  public init(source: HostSource, listingID: UUID, entry: HostEntry,
              companions: [HostEntry] = [], archiveRoot: String? = nil, recordID: UUID? = nil) {
    self.source = source; self.listingID = listingID; self.entry = entry
    self.companions = companions
    self.archiveRoot = archiveRoot; self.recordID = recordID
  }
}

@MainActor public final class RemoteTransferState: ObservableObject {
  public init() {}
  @Published public var messages: [String: String] = [:]
}

public actor RelayRemoteClient: RemoteLibraryServing, RemoteFileReading, RemotePreviewServing, RemoteActionServing {
  /// Starts the text given in place of a companion that could not be read; the reason follows.
  public static let unreadableCompanionPrefix = "Cannot preview: "
  /// The text given in place of a companion larger than a preview reads.
  public static let oversizedCompanionText = "Preview exceeds 2 MiB."
  /// The catalog of the reader's plugins: what each listed file is.
  public let kinds: KindCatalog
  private let progress: @Sendable (String, String?) -> Void
  /// How long a call other than a transfer may take before it fails into the error state with Retry.
  public static let defaultDeadline: Duration = .seconds(180)
  /// How long a folder listing or a home folder may take: a host that does not answer gives up after 75 seconds, as
  /// the earlier reader and Remote Files window did.
  public static let defaultListingDeadline: Duration = .seconds(75)
  let deadline: Duration
  let listingDeadline: Duration
  private let host: RemoteHost
  private var stopped = false
  private var shutdownTask: Task<Void, Never>?
  private var draining: [UUID: Task<Void, Never>] = [:]
  /// The lanes and deadline every call passes.
  nonisolated let gate: RemoteCallGate
  public nonisolated let listings = RemoteListings()
  private struct Renewal { let id: UUID; let task: Task<ScanResult, Error>; var consumers: Set<UUID> }
  private var renewals: [String: Renewal] = [:]
  private var cache: [String: (AssetFile, Date)] = [:]
  private let cacheRoot: URL
  private let cacheLimit: Int64 = 512 * 1_024 * 1_024
  private var pinnedPrefix: String?
  private struct Flight { let task: Task<AssetFile, Error>; var consumers: Set<UUID> }
  private var flights: [String: Flight] = [:]
  private let previews: RemotePreviewCache
  private struct PreviewFlight { let task: Task<HostPreview, Error>; var consumers: Set<UUID> }
  private var previewFlights: [String: PreviewFlight] = [:]
  private var validatedPreviews: [String: String] = [:]
  /// Hosts whose next listing asks RelayBar to try the helper again.
  private var rechecks: Set<String> = []

  /// Told when RelayBar says this session is over, as when it is closing.
  private let ended: @Sendable (HostError) async -> Void

  /// `host` is the session RelayBar opened for this reader; `ended` is told when a call says it has ended.
  /// `kinds` is the catalog of the reader's plugins, which decides what each listed file is.
  public init(kinds: KindCatalog, host: RemoteHost, cacheRoot: URL? = nil,
              previewCache: RemotePreviewCache = RemotePreviewCache(),
              progress: @escaping @Sendable (String, String?) -> Void = { _, _ in },
              ended: @escaping @Sendable (HostError) async -> Void = { _ in },
              deadline: Duration = RelayRemoteClient.defaultDeadline,
              listingDeadline: Duration = RelayRemoteClient.defaultListingDeadline,
              clock: any Clock<Duration> = ContinuousClock()) {
    self.kinds = kinds
    self.gate = RemoteCallGate(clock: clock)
    self.progress = progress
    self.ended = ended
    self.deadline = deadline
    self.listingDeadline = min(listingDeadline, deadline)
    self.host = host
    self.previews = previewCache
    self.cacheRoot = cacheRoot ?? RemoteSessionStorage.root.appendingPathComponent("Originals-\(UUID())")
  }
  public func pin(_ photo: PhotoItem?) {
    guard !stopped else { return }
    pinnedPrefix = photo.flatMap { photo in photo.remote.map { "\(photo.id)|\($0.listingID)|" } }
  }
  public func catalog() async throws -> HostCatalog {
    // Answered at once from RelayBar's own records, so, as before, it has no deadline.
    // RelayBar's own records: sources named by its digest, paths it checked when it loaded them.
    try await call(bounded: false) { try await $0.catalog.catalog() }
  }
  public func list(source: HostSource, path: String) async throws -> ScanResult {
    try await list(source: source, path: path, openLibrary: false)
  }
  public func recheckHelper(_ source: HostSource) async { rechecks.insert(source.id) }
  /// `source` is one RelayBar named in its catalog, and RelayBar refuses any other; the home folder it answers is the
  /// host's and is checked.
  public func home(_ source: HostSource) async throws -> String {
    let path = try await call(deadline: listingDeadline) { try await $0.browsing.home(sourceID: source.id) }
    guard RemoteFileRules.validPath(path) else { throw HostError("Invalid home folder response.") }
    return path
  }

  func list(source: HostSource, path: String, openLibrary: Bool) async throws -> ScanResult {
    // The source is RelayBar's own, from its catalog; the path is checked, since a person may have typed it.
    guard RemoteFileRules.validPath(path) else { throw HostError("Choose a saved host and enter an absolute remote folder path.") }
    guard !ReaderReservedNames.isReserved(path: path) else { throw HostError("This folder stores comments. Choose a document folder.") }
    try Task.checkCancellation()
    return try await listDirectory(source: source, path: path, openLibrary: openLibrary)
  }
  /// A host folder's files as the reader lists them, named under `listingID`: each image or video with its companions,
  /// newest first, and every file with the companions left out, as the folder's list shows it. One rule for a listing
  /// and for a search walk's folder.
  static func photos(_ files: [HostEntry], source: HostSource, listingID: UUID, parent: String, rootID: UUID,
                     limited: Bool, kinds: KindCatalog) -> (photos: [PhotoItem], files: [PhotoItem]) {
    let filesByPath = Dictionary(files.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
    var photos = files.compactMap { entry -> PhotoItem? in
      guard let facts = kinds.scannedFacts(forExtension: (entry.name as NSString).pathExtension) else { return nil }
      return PhotoItem(id: FavoriteRecord.makeKey(rootID: rootID, relativePath: entry.path), rootID: rootID,
        url: Self.remoteURL(source: source.id, path: entry.path), relativePath: entry.path,
        folderRelativePath: parent, name: entry.name, kind: facts, fileSize: entry.size,
        createdAt: nil, modifiedAt: entry.date, fileIdentifier: nil)
    }
    let companions = files.filter { !AssetCompanionNames.isMedia($0.name) }.map {
      AssetFile(url: Self.remoteURL(source: source.id, path: $0.path), relativePath: $0.path,
                size: $0.size, modifiedAt: $0.date, identifier: nil)
    }
    photos = AssetPairing.pair(photos, sidecars: companions).map { photo in
      var photo = photo
      photo.remote = RemoteAssetReference(source: source, listingID: listingID,
        entry: filesByPath[photo.relativePath]!,
        companions: photo.companions.compactMap { filesByPath[$0.relativePath] })
      photo.remote?.limitedHost = limited
      return photo
    }.sorted(by: FileScanner.newestFirst)
    // The other files are those the listing did not make into items above, by the same declaration.
    let extraFiles = companions.filter { kinds.scannedFacts(forExtension: ($0.relativePath as NSString).pathExtension) == nil }
    let allFiles = FileScanner.allFiles(photos: photos, extras: extraFiles, rootID: rootID, kinds: kinds).map { item in
      var item = item
      if item.remote == nil, let entry = filesByPath[item.relativePath] {
        item.remote = RemoteAssetReference(source: source, listingID: listingID, entry: entry)
        item.remote?.limitedHost = limited
      }
      return item
    }
    return (photos, allFiles)
  }

  private func listDirectory(source: HostSource, path: String, openLibrary: Bool = false) async throws -> ScanResult {
    let recheck = rechecks.remove(source.id) != nil
    let listing = try await call(lane: .listings, deadline: listingDeadline) { try await $0.browsing.list(sourceID: source.id, path: path, openLibrary: openLibrary, recheck: recheck) }
    let listingID = listing.id, entries = listing.entries
    guard entries.count <= PreviewLimits.entries else { throw HostError("Invalid remote folder response.") }
    let prefix = path == "/" ? "/" : path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    let expectedParent = path == "/" ? "/" : "/" + prefix
    guard Set(entries.map(\.name)).count == entries.count,
          entries.allSatisfy({ RemoteFileRules.validName($0.name) && $0.size >= 0
            && $0.path == (expectedParent == "/" ? "/" : expectedParent + "/") + $0.name }) else {
      throw HostError("The remote listing contains invalid or ambiguous paths.")
    }
    let rootID = Self.rootID(source.id)
    let limited = listing.limited
    // The reserved comments folder is never listed, whatever the helper returns.
    let listed = entries.filter { !ReaderReservedNames.isReserved($0.name) }
    let (photos, allFiles) = Self.photos(listed.filter { !$0.directory }, source: source, listingID: listingID,
                                         parent: expectedParent, rootID: rootID, limited: limited, kinds: kinds)
    let folders = listed.filter(\.directory).sorted {
      FolderListing.precedes(($0.name, true, $0.date?.timeIntervalSince1970),
                             ($1.name, true, $1.date?.timeIntervalSince1970))
    }
      .map { FolderNode(id: $0.path, name: $0.name, relativePath: $0.path, photoCount: 0, children: []) }
    var result = ScanResult(photos: photos, rootFolder: FolderNode(id: path, name: path == "/" ? "/" : (path as NSString).lastPathComponent,
      relativePath: path, photoCount: photos.count, children: folders), files: allFiles)
    result.limitedHost = limited
    if openLibrary, !limited, let id = listing.libraryID {
      result.reviewLibrary = RemoteReviewLibrary(id: id, source: source, path: path)
    }
    return result
  }
  public static func rootID(_ sourceID: String) -> UUID {
    let bytes = Array(SHA256.hash(data: Data(sourceID.utf8)).prefix(16))
    return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                       bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
  }
  public func documentStats(source: HostSource, root: String, paths: [String]) async throws -> [HostEntry] {
    guard paths.count <= PreviewLimits.requests, paths.allSatisfy({ RemoteFileRules.validPath($0) && $0.isPath(inside: root) }) else {
      throw HostError("Document resource limit exceeded.")
    }
    let entries = try await call { try await $0.browsing.documentStats(sourceID: source.id, root: root, paths: paths) }
    // At most one entry for each path asked about; callers key the reply by path.
    let asked = Set(paths.map(\.pathKey))
    guard Set(entries.map(\.path.pathKey)).count == entries.count,
          entries.allSatisfy({ asked.contains($0.path.pathKey) && !$0.directory }) else { throw HostError("Invalid resource response.") }
    return entries
  }
  static func remoteURL(source: String, path: String) -> URL {
    var value = URLComponents(); value.scheme = "reader-remote"; value.host = source; value.path = path
    return value.url!
  }
  private func key(_ photo: PhotoItem, _ entry: HostEntry) -> String {
    let version = Self.keysByContent(photo) ? entry.fingerprint ?? entry.modified : photo.remote!.listingID.uuidString
    return "\(photo.id)|\(version)|\(entry.path)"
  }
  /// Whether a cached original is keyed by its content, so it outlives a new listing, or by the listing it came from.
  /// Any file but an image or a video is keyed by its content, as a page is, so its cached original outlives a refresh.
  static func keysByContent(_ photo: PhotoItem) -> Bool { !photo.isMedia }
  public func cachedMedia(_ photo: PhotoItem) -> PhotoItem? {
    guard !stopped, let remote = photo.remote, let value = cache[key(photo, remote.entry)],
          (try? value.0.validate()) != nil else { return nil }
    return localPhoto(photo, media: value.0, companions: [])
  }
  public func resolve(_ photo: PhotoItem, includeCompanions: Bool = false, allowVideo: Bool = false, priority: Int = 0) async throws -> PhotoItem {
    guard let remote = photo.remote else { return photo }
    if photo.isVideo && !allowVideo {
      if let cached = cachedMedia(photo) { return cached }
      throw HostError("Open this video to download it for playback (up to 100 MiB).")
    }
    let media = try await read(photo, entry: remote.entry, priority: priority)
    var companions: [AssetFile] = []
    if includeCompanions {
      for entry in remote.companions { companions.append(try await read(photo, entry: entry, priority: priority)) }
    }
    return localPhoto(photo, media: media, companions: companions)
  }
  public func companionText(_ photo: PhotoItem) async -> [HostCompanionText] {
    var remaining = PreviewLimits.companionCharacters
    return await CompanionText.read(photo.remote?.companions ?? [], remaining: &remaining) { entry -> String? in
      if entry.size > SidecarReader.maximumBytes { return Self.oversizedCompanionText }
      do {
        let file = try await read(photo, entry: entry, priority: 0)
        return await Task.detached { SidecarReader.read(file) }.value
      } catch { return Self.unreadableCompanionPrefix + error.localizedDescription }
    }.map { HostCompanionText(name: $0.name.name, text: $0.text) }
  }
  public func companionBytes(_ photo: PhotoItem, companion entry: HostEntry, limit: Int) async throws -> Data {
    guard entry.size <= Int64(limit) else { throw HostError(Self.oversizedCompanionText) }
    let file = try await read(photo, entry: entry, priority: 0)
    return try await Task.detached {
      try file.validate()
      let handle = try FileHandle(forReadingFrom: file.url)
      defer { try? handle.close() }
      let data = try handle.read(upToCount: limit + 1) ?? Data()
      guard Int64(data.count) == file.size else { throw AssetError("File changed while reading.") }
      return data
    }.value
  }
  private func localPhoto(_ photo: PhotoItem, media: AssetFile, companions: [AssetFile]) -> PhotoItem {
    // This resolved value is for decoding or a specifically requested export only.
    // The store retains the remote original, never this cache-backed value.
    PhotoItem(id: photo.id, rootID: photo.rootID, url: media.url, relativePath: photo.relativePath,
      folderRelativePath: photo.folderRelativePath, name: photo.name, kind: photo.facts,
      fileSize: media.size, createdAt: nil, modifiedAt: media.modifiedAt, fileIdentifier: media.identifier, companions: companions)
  }
  private func read(_ photo: PhotoItem, entry: HostEntry, priority: Int) async throws -> AssetFile {
    let cacheKey = key(photo, entry)
    if let value = cache[cacheKey], (try? value.0.validate()) != nil { cache[cacheKey]?.1 = .now; return value.0 }
    let consumer = UUID()
    let task: Task<AssetFile, Error>
    if let existing = flights[cacheKey] {
      task = existing.task; flights[cacheKey]?.consumers.insert(consumer)
    } else {
      task = Task { try await transfer(photo, entry: entry, priority: priority) }
      flights[cacheKey] = Flight(task: task, consumers: [consumer])
    }
    return try await withTaskCancellationHandler {
      do {
        let result = try await task.value
        releaseFlight(cacheKey, consumer: consumer)
        try Task.checkCancellation()
        return result
      } catch { releaseFlight(cacheKey, consumer: consumer); throw error }
    } onCancel: { Task { await self.releaseFlight(cacheKey, consumer: consumer) } }
  }
  private func releaseFlight(_ key: String, consumer: UUID) {
    guard flights[key]?.consumers.remove(consumer) != nil else { return }
    if flights[key]?.consumers.isEmpty == true, let task = flights.removeValue(forKey: key)?.task { retire(task) }
  }
  private func transfer(_ photo: PhotoItem, entry: HostEntry, priority: Int) async throws -> AssetFile {
    let key = key(photo, entry)
    if let value = cache[key], (try? value.0.validate()) != nil { cache[key]?.1 = .now; return value.0 }
    let limit = Int64(PreviewLimits.original(named: entry.name))
    guard entry.size <= limit else { throw HostError("\(entry.name) exceeds the remote viewer limit. Use Export Exact Copy… instead.") }
    return try await gated(.reads, priority: priority) { try await self.fetch(photo, entry: entry, key: key, limit: limit) }
  }
  /// Fetches an original straight into a new private folder of this client's cache.
  private func fetch(_ photo: PhotoItem, entry: HostEntry, key: String, limit: Int64) async throws -> AssetFile {
    try Task.checkCancellation()
    if let value = cache[key], (try? value.0.validate()) != nil { return value.0 }
    trimCache(incoming: entry.size)
    let directory = cacheRoot.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    do {
      let report = progress, id = photo.id, total = entry.size
      defer { report(id, nil) }
      let fetched = try await listed(photo, entry: entry) { host, listingID in
        try await host.transfers.fetch(listingID: listingID, name: entry.name, path: entry.path, into: directory) { done in
          report(id, FileTransfer.describe(done, of: total))
        }
      }
      // RelayBar moves the file to the requested name in the folder given; its size is the host's and is checked.
      let file = try AssetFile.snapshot(fetched, relativePath: entry.path)
      guard file.size == entry.size, file.size <= limit else { throw HostError("The remote file changed. Refresh and retry.") }
      try Task.checkCancellation()
      cache[key] = (file, .now)
      return file
    } catch { try? FileManager.default.removeItem(at: directory); throw error }
  }
  /// The broker retains 32 listings for one hour. Renew a stale listing on demand,
  /// and refuse changed media/JSON instead of downloading a different snapshot silently.
  private func listed<Value: Sendable>(_ photo: PhotoItem, entry: HostEntry,
                                       _ body: @escaping @MainActor @Sendable (RemoteHost, UUID) async throws -> Value) async throws -> Value {
    guard let remote = photo.remote else { throw HostError("Remote asset unavailable.") }
    let path = (entry.path as NSString).deletingLastPathComponent
    let key = remote.source.id + "|" + path
    func listingID(in result: ScanResult) throws -> UUID {
      guard let current = result.files.first(where: { $0.remote?.entry.path == remote.entry.path })?.remote,
            (entry == current.entry || current.companions.contains(entry)) else {
        throw HostError("The remote file changed. Refresh the folder before downloading.")
      }
      return current.listingID
    }
    let id = try listings.latest(source: remote.source.id, path: path).map { try listingID(in: $0) } ?? remote.listingID
    switch try await attempt({ try await body($0, id) }) {
    case .success(let value): return value
    case .failure(let refusal) where refusal.reason != .staleDownload: throw refusal
    case .failure:
      try Task.checkCancellation()
      let result = try await renew(source: remote.source, path: path, key: key)
      try Task.checkCancellation()
      let renewed = try listingID(in: result)
      return try await call { try await body($0, renewed) }
    }
  }
  public func preview(_ photo: PhotoItem, pixels: Int, priority: Int = 0) async throws -> HostPreview {
    guard let remote = photo.remote else { throw HostError("Not a remote asset.") }
    let pixels = pixels <= 512 ? 512 : 2048
    let key = [remote.source.id, remote.entry.path, remote.companions.map(\.path).joined(separator: "|"), String(pixels), "v2"].joined(separator: "|")
    let validation = photo.metadataContentID + "|" + ([remote.entry] + remote.companions).map { $0.fingerprint ?? "" }.joined(separator: "|")
    if validatedPreviews[key] == validation, let result = await previews.read(key) { return result }
    let consumer = UUID()
    let flightKey = key + "|" + validation
    let task: Task<HostPreview, Error>
    if let flight = previewFlights[flightKey] {
      task = flight.task; previewFlights[flightKey]?.consumers.insert(consumer)
    } else {
      task = Task {
        try await self.gated(.reads, priority: priority) {
          try await self.makePreview(photo, remote: remote, pixels: pixels, key: key, validation: validation)
        }
      }
      previewFlights[flightKey] = PreviewFlight(task: task, consumers: [consumer])
    }
    return try await withTaskCancellationHandler {
      do {
        let value = try await task.value
        finishPreview(flightKey, consumer: consumer)
        try Task.checkCancellation()
        return value
      } catch { finishPreview(flightKey, consumer: consumer); throw error }
    } onCancel: { Task { await self.finishPreview(flightKey, consumer: consumer) } }
  }
  /// Makes or renews `photo`'s preview, in its read's lane.
  private func makePreview(_ photo: PhotoItem, remote: RemoteAssetReference, pixels: Int, key: String,
                           validation: String) async throws -> HostPreview {
    try Task.checkCancellation()
    let cached = await previews.read(key)
    let entry = remote.entry, fingerprint = cached?.fingerprint
    let value = try await listed(photo, entry: entry) { host, listingID in
      try await host.previews.preview(listingID: listingID, name: entry.name, path: entry.path, pixels: pixels, fingerprint: fingerprint)
    }
    try Task.checkCancellation()
    let result: HostPreview
    if value.unchanged == true, let cached, value.fingerprint == cached.fingerprint { result = cached }
    else {
      guard let image = value.image, image.count <= 4 * 1_024 * 1_024, value.fingerprint != nil else {
        throw HostError("Remote preview unavailable.")
      }
      result = value
      try await previews.write(result, key: key)
    }
    validatedPreviews[key] = validation
    if validatedPreviews.count > 5_000 { validatedPreviews = [key: validation] }
    return result
  }
  private func finishPreview(_ key: String, consumer: UUID) {
    guard previewFlights[key]?.consumers.remove(consumer) != nil else { return }
    if previewFlights[key]?.consumers.isEmpty == true, let task = previewFlights.removeValue(forKey: key)?.task { retire(task) }
  }
  public func mutate(_ photo: PhotoItem, _ change: HostChange, root: String) async throws -> UUID? {
    guard let remote = photo.remote else { throw HostError("Not a remote asset.") }
    let parent = (remote.entry.path as NSString).deletingLastPathComponent
    let listingKey = remote.source.id + "|" + parent
    func currentListing(_ result: ScanResult) throws -> UUID {
      guard let current = result.photos.first(where: { $0.remote?.entry.path == remote.entry.path })?.remote,
            current.entry == remote.entry, current.companions == remote.companions else {
        throw HostError("The remote asset changed. Refresh before changing it.")
      }
      return current.listingID
    }
    func send(_ listingID: UUID) async throws -> Result<UUID?, HostError> {
      let root = remote.archiveRoot ?? root
      return try await attempt(change: true) {
        try await $0.mutations.change(change, sourceID: remote.source.id, root: root, listingID: listingID, name: remote.entry.name,
                            path: remote.entry.path, recordID: remote.recordID)
      }
    }
    var listingID = remote.listingID
    if change != .restore, let latest = listings.latest(source: remote.source.id, path: parent) { listingID = try currentListing(latest) }
    let record: UUID?
    switch try await send(listingID) {
    case .success(let value): record = value
    case .failure(let refusal) where refusal.reason == .staleDownload && change != .restore:
      record = try await send(try currentListing(try await renew(source: remote.source, path: parent, key: listingKey))).get()
    case .failure(let refusal): throw refusal
    }
    validatedPreviews.removeAll()
    return record
  }
  public func delete(_ photos: [PhotoItem], root: String) async -> [FileActionFailure] {
    var failures: [FileActionFailure] = []
    var batches: [[PhotoItem]] = [], pending: [PhotoItem] = [], listings = Set<UUID>()
    for photo in photos {
      let listing = photo.remote?.listingID
      // Leave room in the broker's 32-listing cache for concurrent preview renewals.
      if pending.count == RemoteFileRules.maximumBatchAssets
        || (listings.count == 16 && listing.map { !listings.contains($0) } == true) {
        batches.append(pending); pending = []; listings = []
      }
      pending.append(photo)
      if let listing { listings.insert(listing) }
    }
    if !pending.isEmpty { batches.append(pending) }
    for chunk in batches {
      do {
        guard let source = chunk.first?.remote?.source,
              chunk.allSatisfy({ $0.remote?.source == source }) else { throw HostError("Choose assets from one remote host.") }
        let batchRoot = chunk.first?.remote?.archiveRoot ?? root
        func send(_ photos: [PhotoItem]) async throws -> Result<[HostDeleteOutcome], HostError> {
          let targets = photos.compactMap { $0.remote.map { HostDeleteTarget(listingID: $0.listingID, path: $0.entry.path, recordID: $0.recordID) } }
          return try await attempt(change: true) { try await $0.mutations.delete(sourceID: source.id, root: batchRoot, targets: targets) }
        }
        let outcomes: [HostDeleteOutcome]
        switch try await send(chunk) {
        case .success(let value): outcomes = value
        case .failure(let refusal) where refusal.reason != .staleDelete: throw refusal
        case .failure:
          // The broker rejected the entire request before starting; renew each expired directory once.
          var current: [PhotoItem] = []
          if chunk.first?.archiveID != nil { current = try await archivedAssets(source: source, root: batchRoot) }
          else {
            for path in Set(chunk.map(\.folderRelativePath)).sorted() {
              current += try await list(source: source, path: path).photos
            }
          }
          let byPath = Dictionary(uniqueKeysWithValues: current.compactMap { photo in photo.remote.map { ($0.entry.path, photo) } })
          let renewed = try chunk.map { photo -> PhotoItem in
            guard let remote = photo.remote, let newer = byPath[remote.entry.path],
                  newer.remote?.entry == remote.entry, newer.remote?.companions == remote.companions else {
              throw HostError("The remote asset changed. Refresh before deleting.")
            }
            return newer
          }
          outcomes = try await send(renewed).get()
        }
        guard outcomes.count == chunk.count,
              Set(outcomes.map(\.path)) == Set(chunk.compactMap { $0.remote?.entry.path }) else {
          throw HostError("Deletion result unavailable. Refresh to check which files remain.")
        }
        let byPath = Dictionary(uniqueKeysWithValues: chunk.map { ($0.remote!.entry.path, $0) })
        for outcome in outcomes {
          if let error = outcome.error, let photo = byPath[outcome.path] {
            failures.append(FileActionFailure(photo: photo, reason: error))
          }
        }
      } catch { failures += chunk.map { FileActionFailure(photo: $0, reason: error.localizedDescription) } }
    }
    return failures
  }
  public func archivedAssets(source: HostSource, root: String) async throws -> [PhotoItem] {
    let archive = try await call { try await $0.mutations.archived(sourceID: source.id, root: root) }
    let records = archive.records, listingID = archive.listingID
    guard records.count <= PreviewLimits.entries else { throw HostError("Invalid archive response.") }
    // A record's id is its item's id in the list, and Delete keys members by path: neither may repeat.
    let members = records.flatMap { $0.members.map(\.path) }
    guard Set(records.map(\.id)).count == records.count, Set(members).count == members.count else {
      throw HostError("Invalid archive response.")
    }
    return try records.map { record in
      guard let media = record.members.first, let original = record.originals.first,
            record.members.count == record.originals.count, record.members.count <= PreviewLimits.entries,
            record.originals.allSatisfy(RemoteFileRules.validPath),
            record.members.allSatisfy({ RemoteFileRules.validPath($0.path) && RemoteFileRules.validName($0.name) && $0.size >= 0 }),
            let facts = kinds.scannedFacts(forExtension: (media.name as NSString).pathExtension) else { throw HostError("Invalid asset record.") }
      let rootID = Self.rootID(source.id)
      let companions = Array(record.members.dropFirst())
      var photo = PhotoItem(id: record.id.uuidString, rootID: rootID, url: Self.remoteURL(source: source.id, path: media.path),
        relativePath: original, folderRelativePath: "", name: media.name, kind: facts, fileSize: media.size,
        createdAt: nil, modifiedAt: nil, fileIdentifier: nil,
        companions: companions.map { AssetFile(url: Self.remoteURL(source: source.id, path: $0.path), relativePath: $0.path, size: $0.size, modifiedAt: nil, identifier: nil) },
        archiveID: record.id)
      photo.remote = RemoteAssetReference(source: source, listingID: listingID, entry: media, companions: companions,
        archiveRoot: root, recordID: record.id)
      photo.remote?.originals = record.originals
      return photo
    }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
  private func renew(source: HostSource, path: String, key: String) async throws -> ScanResult {
    let consumer = UUID(), renewal: Renewal
    if let pending = renewals[key] {
      renewal = pending; renewals[key]?.consumers.insert(consumer)
    } else {
      renewal = Renewal(id: UUID(), task: Task {
        let asked = Date()
        let result = try await self.list(source: source, path: path)
        self.listings.record(result, source: source.id, path: path, askedAt: asked)
        return result
      }, consumers: [consumer])
      renewals[key] = renewal
    }
    return try await withTaskCancellationHandler {
      do {
        let result = try await renewal.task.value
        releaseRenewal(key, id: renewal.id, consumer: consumer)
        try Task.checkCancellation()
        return result
      } catch { releaseRenewal(key, id: renewal.id, consumer: consumer); throw error }
    } onCancel: { Task { await self.releaseRenewal(key, id: renewal.id, consumer: consumer) } }
  }
  private func releaseRenewal(_ key: String, id: UUID, consumer: UUID) {
    guard renewals[key]?.id == id else { return }
    renewals[key]?.consumers.remove(consumer)
    if renewals[key]?.consumers.isEmpty == true, let task = renewals.removeValue(forKey: key)?.task { retire(task) }
  }
  private func trimCache(incoming: Int64) {
    var total = cache.values.reduce(Int64(0)) { $0 + $1.0.size }
    for (key, value) in cache.sorted(by: { $0.value.1 < $1.value.1 }) where total + incoming > cacheLimit {
      if let pinnedPrefix, key.hasPrefix(pinnedPrefix) { continue }
      try? FileManager.default.removeItem(at: value.0.url.deletingLastPathComponent())
      cache.removeValue(forKey: key); total -= value.0.size
    }
  }
  private func retire<Value: Sendable, Failure: Error>(_ task: Task<Value, Failure>) {
    task.cancel()
    let id = UUID()
    draining[id] = Task { _ = await task.result; self.draining.removeValue(forKey: id) }
  }
  public func shutdown() async {
    if let shutdownTask { await shutdownTask.value; return }
    stopped = true
    let task = Task { await self.clear() }
    shutdownTask = task
    await task.value
  }
  public func clear() async {
    for flight in previewFlights.values { retire(flight.task) }; previewFlights.removeAll()
    for flight in flights.values { retire(flight.task) }; flights.removeAll()
    for renewal in renewals.values { retire(renewal.task) }; renewals.removeAll()
    while !draining.isEmpty { for task in Array(draining.values) { await task.value } }
    cache.removeAll(); validatedPreviews.removeAll(); listings.clear(); pinnedPrefix = nil
    try? FileManager.default.removeItem(at: cacheRoot)
    await previews.clear()
  }
  /// Runs `body`, a read of several calls, once its lane has room, and makes room for the next when it ends.
  private func gated<Value: Sendable>(_ lane: RemoteCallGate.Lane, priority: Int = 0,
                                      _ body: @escaping @Sendable () async throws -> Value) async throws -> Value {
    try await gate.pass(lane, priority: priority, body)
  }
  /// One call to the session, failing with RelayBar's refusal as it gave it. A change that is cancelled says so, since
  /// some of it may have happened. Every call that reaches a host is bounded by the client's deadline, except a
  /// transfer, which reports its bytes until it ends.
  func call<Value: Sendable>(bounded: Bool = true, lane: RemoteCallGate.Lane? = nil, deadline chosen: Duration? = nil,
                             change: Bool = false,
                             _ body: @escaping @MainActor @Sendable (RemoteHost) async throws -> Value) async throws -> Value {
    try await attempt(bounded: bounded, lane: lane, deadline: chosen, change: change, body).get()
  }
  /// One call to the session, with RelayBar's refusal returned as the typed value it is, so a caller can answer a
  /// reason without a cast. A call RelayBar reports cancelled is this client's own cancellation and is thrown as such.
  func attempt<Value: Sendable>(bounded: Bool = true, lane: RemoteCallGate.Lane? = nil, deadline chosen: Duration? = nil,
                                change: Bool = false,
                                _ body: @escaping @MainActor @Sendable (RemoteHost) async throws -> Value)
    async throws -> Result<Value, HostError> {
    guard !stopped else { throw CancellationError() }
    try Task.checkCancellation()
    let host = host
    let outcome: Result<Value, HostError>
    do throws(HostError) {
      let limit = bounded ? (after: chosen ?? deadline, failure: HostError(RemoteCallGate.timedOut)) : nil
      outcome = .success(try await gate.pass(lane, deadline: limit, retire: { await self.retire($0) }) {
        () async throws(HostError) -> Value in try await HostError.across { try await body(host) }
      })
    } catch { outcome = .failure(error) }
    if case .failure(let refusal) = outcome, refusal.reason == .ended { await ended(refusal) }
    let cancelled: Bool
    switch outcome {
    case .failure(let refusal): cancelled = refusal.reason == .cancelled
    case .success: cancelled = stopped || Task.isCancelled
    }
    guard !cancelled else {
      if change { throw HostError("Remote change was interrupted. Refresh to check which files remain before trying again.") }
      throw CancellationError()
    }
    return outcome
  }

}
