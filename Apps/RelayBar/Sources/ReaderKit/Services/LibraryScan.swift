import Combine
import DocumentReview
import Foundation
import ReaderCore
import os
import PreviewSupport

/// The reader's own lines in the unified log. Counts and durations only: never a name or a path.
enum ReaderLog {
  static let library = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.lx2026.RelayBar", category: "library")
  static func milliseconds(_ duration: Duration) -> Int {
    Int(duration.components.seconds * 1_000 + duration.components.attoseconds / 1_000_000_000_000_000)
  }
}

/// Where the whole-library scan stops: the incomplete-scan notice says which limit it reached.
public struct LibraryScanLimits: Sendable, Equatable {
  public var folders: Int
  public var files: Int
  public init(folders: Int, files: Int) { self.folders = folders; self.files = files }
  public static let standard = LibraryScanLimits(folders: 10_000, files: 100_000)
}

/// One folder as the scan listed it: every regular file in it, companions folded as the tree folds them, and the
/// folders it holds, whether or not the scan went into them.
public struct ScannedFolder: Sendable {
  public let path: String
  public let files: [PhotoItem]
  public let children: [String]
  let quickName: QuickName
  public init(path: String, files: [PhotoItem], children: [String]) {
    self.path = path; self.files = files; self.children = children
    quickName = QuickName(path)
  }
}

/// What the scan hands to the main actor at once. Batches come no more often than every 150 ms; the last one
/// says how the scan ended and carries what only the end can know.
public struct LibraryScanBatch: Sendable {
  public internal(set) var folders: [ScannedFolder] = []
  /// Folders met on the way down and not entered because of their name, by path.
  public internal(set) var skipped: [String] = []
  /// Packages met on the way down; they are not entered either, as before, and not counted as skipped.
  public internal(set) var packages: [String] = []
  /// Folders that could not be read, by path.
  public internal(set) var unreadable: [String] = []
  public internal(set) var finished = false
  public internal(set) var limit: LibraryScanStatus.Limit?
  /// The library's folders as a tree, for a scan that started at the library root.
  public internal(set) var rootFolder: FolderNode?
  /// The library's Archive, read at the end of a scan that started at the library root.
  public internal(set) var archive: [PhotoItem]?
  /// Files an interrupted Archive move left where they were; the Archive lists them instead.
  public internal(set) var recovered: Set<URL> = []
  public internal(set) var warnings: [String] = []
  /// For a folder listed again after a change: folders listed before that are no longer there, by path. Everything
  /// below them is gone too.
  public internal(set) var gone: [String] = []
  public var fileCount: Int { folders.reduce(0) { $0 + $1.files.count } }
  init() {}
}

/// How the whole-library scan is getting on. Published by the store; Task 091's search reads it beside
/// `LibraryScanIndex`.
public struct LibraryScanStatus: Equatable, Sendable {
  public enum Phase: Equatable, Sendable {
    /// No scan has run for the library on show.
    case idle
    case scanning
    /// The walk ended by itself. `limit` says whether it stopped short.
    case finished
    /// Stop, Escape, turning Subfolders off, or a file operation ended it; what it found is kept.
    case stopped
    /// The library could not be read.
    case failed
  }
  public enum Limit: Equatable, Sendable { case folders(Int), files(Int) }
  public internal(set) var phase: Phase = .idle
  /// The library the status describes.
  public internal(set) var rootID: UUID?
  /// The folders the scan started from; "" is the library root.
  public internal(set) var starts: [String] = []
  public internal(set) var folders = 0
  public internal(set) var files = 0
  /// Folders not entered because of their name, by path. They are still listed and open when chosen.
  public internal(set) var skipped: [String] = []
  public internal(set) var unreadable = 0
  public internal(set) var limit: Limit?
  /// Increases each time a batch is applied.
  public internal(set) var revision = 0
  public var isScanning: Bool { phase == .scanning }
  /// True when every folder below the starts was read, apart from the skipped ones.
  public var isComplete: Bool { phase == .finished && limit == nil && unreadable == 0 }
  public init() {}
}

/// Every file the whole-library scan found for the library on show, by folder, as the scan listed it (the tree's
/// own listings, which the views prefer, are not merged in here). Task 091 builds its library-wide index on this:
/// read `allFiles` or `files(in:)`, and follow `changes`, which is sent on the main actor after each batch.
@MainActor public final class LibraryScanIndex {
  /// One applied batch, or `reset` when a new scan replaces everything before it.
  public enum Change: Sendable {
    case reset(rootID: UUID?)
    case batch(LibraryScanBatch)
  }
  public private(set) var rootID: UUID?
  private var folders: [String: ScannedFolder] = [:]
  private(set) var quickFolders: [String: QuickName] = [:]
  /// Folders the scan met on the way down and did not enter: a name in `SkippedFolders`, or a package. Their
  /// files stay out of Subfolders above them even after a scan started from one of them has listed it.
  public private(set) var skipped: Set<String> = []
  /// Folders that could not be read and that no later scan has listed.
  public private(set) var unreadable: Set<String> = []
  /// Folders the scan has listed.
  public var listedFolders: Dictionary<String, ScannedFolder>.Keys { folders.keys }
  public private(set) var fileCount = 0
  /// Increases with every reset, so work begun for an earlier scan can tell it no longer applies.
  public private(set) var generation = 0
  public let changes = PassthroughSubject<Change, Never>()
  public init() {}

  public var allFiles: [PhotoItem] { folders.values.flatMap(\.files) }
  /// The files the scan found in one folder; nil when it has not listed that folder.
  public func files(in folder: String) -> [PhotoItem]? { folders[folder]?.files }
  public func children(of folder: String) -> [String]? { folders[folder]?.children }
  /// True when a scan has listed this folder.
  public func hasListed(_ folder: String) -> Bool { folders[folder] != nil }

  func reset(rootID: UUID?) {
    self.rootID = rootID; folders = [:]; quickFolders = [:]; skipped = []; unreadable = []; fileCount = 0; generation += 1
    changes.send(.reset(rootID: rootID))
  }
  /// Records a batch. Proportional to the batch, apart from a gone folder, whose descendants are looked for.
  func install(_ batch: LibraryScanBatch) {
    for path in batch.gone {
      let prefix = path + "/"
      // Folders on this Mac: by byte or else by character (`isSameFolder`).
      for folder in Array(folders.keys) where folder.isSameFolder(path, onThisMac: true) || folder.hasFolderPrefix(prefix, onThisMac: true) {
        quickFolders[folder] = nil
        fileCount -= folders.removeValue(forKey: folder)?.files.count ?? 0
      }
      skipped = skipped.filter { !$0.isSameFolder(path, onThisMac: true) && !$0.hasFolderPrefix(prefix, onThisMac: true) }
      unreadable = unreadable.filter { !$0.isSameFolder(path, onThisMac: true) && !$0.hasFolderPrefix(prefix, onThisMac: true) }
    }
    for folder in batch.folders {
      fileCount += folder.files.count - (folders[folder.path]?.files.count ?? 0)
      folders[folder.path] = folder
      quickFolders[folder.path] = folder.quickName
      unreadable.remove(folder.path)
    }
    skipped.formUnion(batch.skipped)
    skipped.formUnion(batch.packages)
    for path in batch.unreadable where folders[path] == nil { unreadable.insert(path) }
    changes.send(.batch(batch))
  }
}

/// Lets the store point a running scan at a folder before it would get there: the folder on show comes next.
final class LibraryScanInbox: @unchecked Sendable {
  private let lock = NSLock()
  private var extra: [String] = []
  private var closed = false
  /// False once the scan has finished taking folders; the caller starts a new scan instead.
  func add(_ path: String) -> Bool {
    lock.withLock {
      guard !closed else { return false }
      extra.append(path)
      return true
    }
  }
  func take(closing: Bool = false) -> [String] {
    lock.withLock {
      let value = extra
      extra = []
      if closing && value.isEmpty { closed = true }
      return value
    }
  }
  func close() { lock.withLock { closed = true } }
}

/// The whole-library scan behind Subfolders: breadth-first, one folder listing at a time, through the same
/// listing the tree uses. It never enters a hidden folder, a package or a folder named in `SkippedFolders`
/// that it meets on the way down; the folders it starts from are always entered.
enum LibraryScanWalker {
  /// `kinds` decides the kind of every file listed.
  static func walk(rootURL: URL, rootID: UUID, kinds: KindCatalog, starts: [String], limits: LibraryScanLimits = .standard,
                   interval: Duration = .milliseconds(150), inbox: LibraryScanInbox? = nil,
                   emit: (LibraryScanBatch) -> Void) throws {
    let root = rootURL.resolvingSymlinksInPath().standardizedFileURL
    let rootValues = try root.resourceValues(forKeys: [.isDirectoryKey, .isReadableKey])
    guard rootValues.isDirectory == true, rootValues.isReadable != false else { throw CocoaError(.fileReadNoPermission) }
    let clock = ContinuousClock()
    var queue = starts, cursor = 0
    var entered = Set<String>(), folders = 0, files = 0
    var batch = LibraryScanBatch()
    var lastEmit = clock.now
    // Kept for the tree built at the end: each listed folder's children in listing order and its own file count.
    var shape: [String: (children: [String], own: Int)] = [:]
    var limit: LibraryScanStatus.Limit?
    walking: while true {
      try Task.checkCancellation()
      let extra = inbox?.take(closing: cursor == queue.count) ?? []
      if !extra.isEmpty { queue.insert(contentsOf: extra.filter { !entered.contains($0) }, at: cursor) }
      guard cursor < queue.count else { break }
      let path = queue[cursor]; cursor += 1
      guard entered.insert(path).inserted else { continue }
      guard folders < limits.folders else { limit = .folders(limits.folders); break }
      let listing: ScanResult
      do { listing = try autoreleasepool { try FileScanner.directory(rootURL: root, rootID: rootID, path: path, kinds: kinds) } }
      catch is CancellationError { throw CancellationError() }
      catch { batch.unreadable.append(path); continue }
      folders += 1
      var admitted = listing.files, own = listing.photos.count
      if files + admitted.count > limits.files {
        admitted = Array(admitted.prefix(limits.files - files))
        let ids = Set(admitted.map(\.id))
        own = listing.photos.filter { ids.contains($0.id) }.count
        limit = .files(limits.files)
      }
      files += admitted.count
      let children = listing.rootFolder.children.map(\.relativePath)
      batch.folders.append(ScannedFolder(path: path, files: admitted, children: children))
      shape[path] = (children, own)
      if limit != nil { break walking }
      // A folder skipped here is recorded even when it was a start of its own, so it never counts above itself.
      for child in listing.rootFolder.children {
        if child.name.hasPrefix(".") { continue }
        if SkippedFolders.contains(child.name) { batch.skipped.append(child.relativePath); continue }
        let url = root.appendingPathComponent(child.relativePath, isDirectory: true)
        if (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) == true {
          batch.packages.append(child.relativePath); continue
        }
        if !entered.contains(child.relativePath) { queue.append(child.relativePath) }
      }
      let publishInterval = files > 8_000 ? max(interval, .milliseconds(650)) : interval
      if lastEmit.duration(to: clock.now) >= publishInterval {
        emit(batch); batch = LibraryScanBatch(); lastEmit = clock.now
      }
    }
    inbox?.close()
    try Task.checkCancellation()
    batch.finished = true
    batch.limit = limit
    if starts.contains("") {
      batch.rootFolder = tree(at: "", name: root.lastPathComponent, shape: shape)
      let archive = ArchiveService.load(root: root, rootID: rootID, kinds: kinds)
      batch.archive = archive.photos
      batch.warnings = archive.warnings
      // An interrupted grouped move can leave a member at its original location.
      batch.recovered = Set(archive.photos.flatMap(\.exportMembers).map(\.url))
    }
    emit(batch)
  }

  /// Lists `folders` again after the file system reported a change in them, by the walk's rules: a folder below one
  /// of them that is not in `known` is new and is walked too, up to `limit` folders in all. A folder that can no
  /// longer be listed because it is not there, and a child in `previous` that a listed folder no longer has, are
  /// reported as gone.
  static func relist(rootURL: URL, rootID: UUID, kinds: KindCatalog, folders: [String], known: Set<String>, previous: [String: [String]],
                     limit: Int) throws -> LibraryScanBatch {
    let root = rootURL.resolvingSymlinksInPath().standardizedFileURL
    var batch = LibraryScanBatch(), queue = folders.sorted(), cursor = 0, entered = Set<String>()
    while cursor < queue.count, entered.count < limit {
      try Task.checkCancellation()
      let path = queue[cursor]; cursor += 1
      guard entered.insert(path).inserted else { continue }
      let listing: ScanResult
      do { listing = try autoreleasepool { try FileScanner.directory(rootURL: root, rootID: rootID, path: path, kinds: kinds) } }
      catch is CancellationError { throw CancellationError() }
      catch {
        let url = path.isEmpty ? root : root.appendingPathComponent(path, isDirectory: true)
        if FileManager.default.fileExists(atPath: url.path) { batch.unreadable.append(path) } else { batch.gone.append(path) }
        continue
      }
      let children = listing.rootFolder.children.map(\.relativePath)
      batch.folders.append(ScannedFolder(path: path, files: listing.files, children: children))
      batch.gone += (previous[path] ?? []).filter { !children.contains($0) }
      for child in listing.rootFolder.children where !known.contains(child.relativePath) && !entered.contains(child.relativePath) {
        if child.name.hasPrefix(".") { continue }
        if SkippedFolders.contains(child.name) { batch.skipped.append(child.relativePath); continue }
        let url = root.appendingPathComponent(child.relativePath, isDirectory: true)
        if (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) == true { batch.packages.append(child.relativePath); continue }
        queue.append(child.relativePath)
      }
    }
    return batch
  }

  /// The folders below `path` as one tree, each counting the files in it and below it, as `FolderTreeBuilder` does.
  private static func tree(at path: String, name: String, shape: [String: (children: [String], own: Int)]) -> FolderNode {
    var nodes: [String: FolderNode] = [:]
    // Deepest first, so each folder's children are built before it; no recursion on deep trees.
    for folder in shape.keys.sorted(by: { $0.utf8.count > $1.utf8.count }) {
      guard let entry = shape[folder] else { continue }
      let children = entry.children.map { child in
        nodes.removeValue(forKey: child) ?? FolderNode(id: child, name: (child as NSString).lastPathComponent,
                                                       relativePath: child, photoCount: 0, children: [])
      }
      nodes[folder] = FolderNode(id: folder.isEmpty ? "root" : folder,
                                 name: folder.isEmpty ? name : (folder as NSString).lastPathComponent,
                                 relativePath: folder, photoCount: entry.own + children.reduce(0) { $0 + $1.photoCount },
                                 children: children)
    }
    return nodes[path] ?? FolderNode(id: "root", name: name, relativePath: "", photoCount: 0, children: [])
  }

  /// A scan supplied as one finished result, as tests do: handed over as a single last batch.
  static func batch(from result: ScanResult) -> LibraryScanBatch {
    var batch = LibraryScanBatch()
    let listed = result.files.filter { $0.archiveID == nil }
    let byFolder = Dictionary(grouping: listed, by: \.folderRelativePath)
    var stack = [result.rootFolder]
    var seen = Set<String>()
    while let node = stack.popLast() {
      seen.insert(node.relativePath)
      batch.folders.append(ScannedFolder(path: node.relativePath, files: byFolder[node.relativePath] ?? [],
                                         children: node.children.map(\.relativePath)))
      stack.append(contentsOf: node.children)
    }
    for (folder, files) in byFolder where !seen.contains(folder) {
      batch.folders.append(ScannedFolder(path: folder, files: files, children: []))
    }
    batch.finished = true
    batch.rootFolder = result.rootFolder
    batch.archive = result.files.filter { $0.archiveID != nil }
    batch.warnings = result.warnings
    return batch
  }
}

/// Optional synchronous main-actor spans for the off-screen interaction probe.
@MainActor public enum ReaderStage {
  static var topReadMeasured: (@Sendable (Duration) -> Void)?
  static var openingCheckpoint: ((String) -> Void)?
  public static var observer: ((String, ContinuousClock.Instant, ContinuousClock.Instant) -> Void)?
  public static func start() -> ContinuousClock.Instant? { observer == nil ? nil : .now }
  public static func end(_ name: String, _ start: ContinuousClock.Instant?) {
    if let start { observer?(name, start, .now) }
  }
  public static func measure<T>(_ name: String, _ body: () -> T) -> T {
    let start = start()
    defer { end(name, start) }
    return body()
  }
}
