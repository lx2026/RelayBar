import AssetGrouping
import DocumentReview
import Composition
import Foundation
import PreviewSupport
import ReaderCore
import RelayTransport


package enum FileSearch: ServiceKey { package typealias Value = NameIndex }

package struct NameHit: Identifiable, Sendable {
  package let place: Place
  package let subtitle: String
  package var words: [String] = []
  package var line = 0
  package var prepared: SearchMatching.Candidate?
  package var id: String { place.path }
}

struct IndexedName: Codable, Sendable, Equatable {
  let name: String
  let directory: Bool
  var modified: UInt32? = nil
  var stamp: FileStamp? = nil

  init(name: String, directory: Bool, modified: UInt32? = nil, stamp: FileStamp? = nil) {
    self.name = name; self.directory = directory; self.modified = modified; self.stamp = stamp
  }

  // Saved as a short list, [name, directory, modified, size, stamp's time, stamp's directory], so a place of 20,000
  // files reads back as fast as it did before every file's stamp was saved; a list saved as keyed objects still loads.
  private enum CodingKeys: CodingKey { case name, directory, modified, stamp }
  init(from decoder: any Decoder) throws {
    guard var row = try? decoder.unkeyedContainer() else {
      let values = try decoder.container(keyedBy: CodingKeys.self)
      name = try values.decode(String.self, forKey: .name)
      directory = try values.decode(Bool.self, forKey: .directory)
      modified = try values.decodeIfPresent(UInt32.self, forKey: .modified)
      stamp = try values.decodeIfPresent(FileStamp.self, forKey: .stamp)
      return
    }
    name = try row.decode(String.self)
    directory = try row.decode(Bool.self)
    modified = try row.decodeIfPresent(UInt32.self)
    guard !row.isAtEnd else { return }
    let size = try row.decodeIfPresent(UInt64.self), time = try row.decodeIfPresent(UInt32.self)
    stamp = FileStamp(size: size, modified: time, directory: try row.decode(Bool.self))
  }
  func encode(to encoder: any Encoder) throws {
    var row = encoder.unkeyedContainer()
    try row.encode(name)
    try row.encode(directory)
    if let modified { try row.encode(modified) } else { try row.encodeNil() }
    guard let stamp else { return }
    if let size = stamp.size { try row.encode(size) } else { try row.encodeNil() }
    if let time = stamp.modified { try row.encode(time) } else { try row.encodeNil() }
    try row.encode(stamp.directory)
  }
}

/// File Search's ranking on the shared rule (`SearchMatching`): its tier, then a visited page's title, then the
/// shorter path. Letters-in-order matches are listed only while fewer than five names contain the text.
enum NameMatcher {
  struct Candidate {
    let path: String
    let relative: String
    let rootLabel: String?
    let entry: IndexedName
    let prepared: SearchMatching.Candidate
    init(path: String, relative: String, rootLabel: String?, entry: IndexedName) {
      self.path = path; self.relative = relative; self.rootLabel = rootLabel; self.entry = entry
      prepared = .init(name: entry.name, path: relative)
    }
  }

  /// `bodies` hold only text read for the file as it is listed now, from the source that reads it (`NameIndex` checks
  /// both before it asks). Titles, recency and text are keyed by a path's bytes: two folders whose names differ only in Unicode
  /// spelling are two places on the host and each keeps its own text. Hits are keyed by `String`: a hit's id is its
  /// path, which takes the two spellings as one, so the better ranked stands for both, as before item 10, until a
  /// file's identity is byte-exact everywhere.
  static func matches(_ query: String, candidates: some Sequence<Candidate>, foldedTitles: [PathKey: String], recency: [PathKey: Int] = [:], bodies: [PathKey: KeyedSearchTextCache<PathKey>.Entry] = [:])
    -> [NameHit]
  {
    guard let query = SearchMatching.Query(query) else { return [] }
    typealias Rank = (Int, Int, Int, Double, String)
    var best: [String: (rank: Rank, hit: NameHit)] = [:]
    var cutoff: Rank?
    for item in candidates {
      if Task.isCancelled { return [] }
      let key = item.path.pathKey
      let title = foldedTitles[key]
      let prepared = item.prepared
      var nameTier = prepared.literalTier(query)?.rawValue
      var missing: [String] = []
      if let title {
        let names = [prepared.name, title]
        missing = SearchMatching.missingWords(query, in: names + [prepared.path])
        if missing.isEmpty { nameTier = SearchMatching.tier(query, names: names).rawValue }
      }
      var found: SearchTextMatch.Found?
      if nameTier == nil {
        if let body = bodies[key] {
          if title == nil { missing = SearchMatching.missingWords(query, in: [prepared.name, prepared.path]) }
          found = body.match(missing)
        }
        nameTier = prepared.quickRank(query)
      }
      guard let tier = nameTier ?? (found == nil ? nil : 6) else { continue }
      let rank = SearchMatching.order(tier: tier, recent: recency[key] ?? (title == nil ? .max : 0),
                                      title: item.entry.name, modified: Double(item.entry.modified ?? 0), path: item.path)
      if let cutoff, cutoff < rank { continue }
      if let previous = best[item.path], previous.rank <= rank { continue }
      let parent = (item.relative as NSString).deletingLastPathComponent
      let subtitle = [
        item.rootLabel, parent.isEmpty ? (item.rootLabel == nil ? "." : nil) : parent,
      ]
      .compactMap { $0 }.joined(separator: " · ")
      best[item.path] = (
        rank,
        NameHit(place: .init(path: item.path, directory: item.entry.directory), subtitle: found?.snippet ?? subtitle,
                words: found == nil ? [] : query.words, line: found?.line ?? 0, prepared: prepared)
      )
      if best.count == 64 {
        let top = best.sorted { $0.value.rank < $1.value.rank }.prefix(30)
        cutoff = top.last?.value.rank
        best = Dictionary(uniqueKeysWithValues: top.map { ($0.key, $0.value) })
      }
    }
    let ranked = best.values.sorted { $0.rank < $1.rank }
    return SearchMatching.quickMatches(ranked, rank: \.rank.0).prefix(30).map(\.hit)
  }
}

/// A file's text as saved beside a place's names, in the shape build 44 saved a document's text. In memory it is held in
/// the shared `KeyedSearchTextCache`, under the stamp its source gives (for a document, the file's stamp written as
/// `FileStamp.searchStamp`).
struct IndexedBody: Codable, Sendable {
  /// The source a text saved without one was read by: every text build 44 saved was a document's.
  static let source = "text"
  let stamp: FileStamp
  let text: String
  /// The text as the cache keeps it.
  var entry: KeyedSearchTextCache<PathKey>.Entry { .init(stamp: stamp.searchStamp, source: Self.source, text: text, compact: false) }
}

/// A file's text as a source read it, before it is folded for search.
struct ReadText: Sendable {
  let stamp: String
  let source: String
  let text: String
  /// The text as the cache keeps it.
  var entry: KeyedSearchTextCache<PathKey>.Entry { .init(stamp: stamp, source: source, text: text, compact: false) }
}

extension FileStamp {
  /// The stamp as the search text cache compares it: equal exactly when the stamps are.
  var searchStamp: String {
    "\(size.map { String($0) } ?? "-") \(modified.map { String($0) } ?? "-") \(directory ? "d" : "f")"
  }
  /// The stamp `searchStamp` was written from.
  init?(searchStamp: String) {
    let parts = searchStamp.split(separator: " ", omittingEmptySubsequences: false)
    guard parts.count == 3, parts[2] == "d" || parts[2] == "f" else { return nil }
    func number<T: FixedWidthInteger>(_ part: Substring) -> T?? { part == "-" ? .some(nil) : T(part).map { .some($0) } }
    guard let size: UInt64? = number(parts[0]), let modified: UInt32? = number(parts[1]) else { return nil }
    self.init(size: size, modified: modified, directory: parts[2] == "d")
  }
}

package actor NameIndex {
  /// One place's names, saved as a cache. Folders are keyed by their bytes in memory and saved as a list, so two
  /// folders whose names differ only in Unicode spelling stay apart (a JSON object's keys would be joined on reading).
  /// A cache saved in the earlier shape, an object keyed by path, does not decode and the place is walked again.
  private struct Tree: Codable {
    var textVersion: Int? = 1
    var folders: [PathKey: [IndexedName]] = [:]
    var pending: [String]
    var files = 0
    var directories = 0
    var limited = false
    var refreshing = false
    var finished: Date?
    init(pending: [String]) { self.pending = pending }
    private struct Folder: Codable {
      let path: String
      let names: [IndexedName]
    }
    private enum CodingKeys: CodingKey { case textVersion, folderList, pending, files, directories, limited, refreshing, finished }
    init(from decoder: Decoder) throws {
      let values = try decoder.container(keyedBy: CodingKeys.self)
      textVersion = try values.decodeIfPresent(Int.self, forKey: .textVersion)
      for folder in try values.decode([Folder].self, forKey: .folderList) { folders[folder.path.pathKey] = folder.names }
      pending = try values.decode([String].self, forKey: .pending)
      files = try values.decode(Int.self, forKey: .files)
      directories = try values.decode(Int.self, forKey: .directories)
      limited = try values.decode(Bool.self, forKey: .limited)
      refreshing = try values.decode(Bool.self, forKey: .refreshing)
      finished = try values.decodeIfPresent(Date.self, forKey: .finished)
    }
    func encode(to encoder: Encoder) throws {
      var values = encoder.container(keyedBy: CodingKeys.self)
      try values.encodeIfPresent(textVersion, forKey: .textVersion)
      try values.encode(folders.map { Folder(path: String(decoding: $0.key.bytes, as: UTF8.self), names: $0.value) }, forKey: .folderList)
      try values.encode(pending, forKey: .pending)
      try values.encode(files, forKey: .files)
      try values.encode(directories, forKey: .directories)
      try values.encode(limited, forKey: .limited)
      try values.encode(refreshing, forKey: .refreshing)
      try values.encodeIfPresent(finished, forKey: .finished)
    }
  }
  /// A file's text as saved: a list, for the same reason. A cache in the earlier shape, a dictionary keyed by path,
  /// does not decode and the text is read again. A document's text is saved as build 44 saved it; text another source
  /// read also names its source and the stamp that source gives, keys build 44 did not write and ignores.
  private struct SavedBody: Codable {
    let path: String
    let body: IndexedBody
    var source: String?
    var textStamp: String?
  }
  /// What a file's text must be for search to use it, as the last choice of what to read made it: the source that
  /// reads the file and the stamp that source gives it as listed.
  private struct Expected: Sendable {
    let source: String
    let stamp: String
    let file: FileStamp
  }

  package static let limitNotice = "Limit reached. Pin a deeper folder to search it."
  package static func textLimitNotice(_ count: Int) -> String { "Text index limit reached · \(count) documents" }
  package static func progress(_ count: Int) -> String { "Indexing · \(count) items" }
  private let files: any RemoteFiles
  private let home: String
  private let roots: [String]
  private let directory: URL
  private let profileID: UUID
  private let identity: String
  private let fileLimit: Int
  private let folderLimit: Int
  /// Files' text and its folding, kept as read (`ReadText.entry`), uncompressed. The index chooses which files it keeps,
  /// so the cache has no bound of its own.
  private let bodies = KeyedSearchTextCache<PathKey>(limit: .max)
  private var textPending = true
  private var textLimited = false
  /// The notices of the sources other than documents whose budget left files unread, each naming its plugin.
  private var otherLimits: [String] = []
  /// What each source may read on the host, as its plugin declares it; documents' own is File Search's, at most
  /// `documentLimit` files and `byteLimit` bytes. A source with none reads nothing.
  private let budgets: [SearchReadBudget]
  /// While Data Saver is on, every source's reads share one ceiling, documents first (`SearchReadPlan`).
  private let saving: Bool
  /// The text sources the realm's features give to `ReaderKeys.SearchTextSources`, in order: a file is read by the
  /// first that reads it, as RelayBar's library search reads. The index names none of them.
  private var sources: [SearchTextSourceContribution] { didSet { choiceInputs &+= 1 } }
  /// The kinds of the place's files, for each file as the sources see it.
  private let kinds: PlaceKinds
  private let access: HostSearchAccess
  private var expected: [PathKey: Expected] = [:]
  /// Files whose text could be read only in part: matched, never saved, and read again on the next pass.
  private var incomplete: Set<PathKey> = []
  /// Changes whenever a kept text or what a file's text must be changes; the texts a query matches are copied once per
  /// change, not once per query.
  private var textGeneration = 0
  private var searchable: (generation: Int, bodies: [PathKey: KeyedSearchTextCache<PathKey>.Entry])?
  /// Folds a file's text for search. It runs in the task that read the file, never on the index, so a query is
  /// answered while a large document is folded; tests pass a fold that waits to pin that.
  private let fold: @Sendable (ReadText) -> KeyedSearchTextCache<PathKey>.Entry
  private var trees: [PathKey: Tree] = [:] { didSet { choiceInputs &+= 1 } }
  private var candidates: [PathKey: [PathKey: [NameMatcher.Candidate]]] = [:]

  private func prepareNames(_ entries: [IndexedName], root: String, folder: String) {
    let label = roots.count == 1 ? nil : (root.isSamePath(home) ? "Home" : (root as NSString).lastPathComponent)
    candidates[root.pathKey, default: [:]][folder.pathKey] = entries.map { entry in
      let path = (folder as NSString).appendingPathComponent(entry.name)
      return .init(path: path, relative: String(decoding: path.utf8.dropFirst(root.isSamePath("/") ? 1 : root.utf8.count + 1), as: UTF8.self),
                   rootLabel: label, entry: entry)
    }
  }

  private var checkedRoots = Set<PathKey>()
  private var walking: Task<Void, Never>?
  private var requested = false
  private var stopped = false
  private var traffic = 0
  private var revision = 0
  private var dirty: Set<PathKey> = []
  private var checkpoint = ContinuousClock.now

  init(
    files: any RemoteFiles, directory: URL, profile: Profile, fingerprint: String, home: String,
    pins: [String], sources: [SearchTextSourceContribution], kinds: PlaceKinds, fileLimit: Int = 20_000,
    folderLimit: Int = 3_000, documentLimit: Int = MobileDocumentText.budget.files,
    byteLimit: Int = Int(MobileDocumentText.budget.bytes), budgets: [SearchReadBudget] = [], saving: Bool = false,
    fold: @escaping @Sendable (ReadText) -> KeyedSearchTextCache<PathKey>.Entry = { $0.entry }
  ) {
    self.files = files
    self.sources = sources.sorted { $0.order < $1.order }
    self.kinds = kinds
    access = HostSearchAccess(files: files)
    profileID = profile.id
    self.directory = directory.appending(path: profile.id.uuidString)
    identity = Self.hash(profile.account + "\u{0}" + fingerprint)
    self.home = home
    var seen = Set<PathKey>()
    roots = ([home] + pins).filter { seen.insert($0.pathKey).inserted && !ReaderReservedNames.isReserved(path: $0) }
    self.fileLimit = fileLimit
    self.folderLimit = folderLimit
    let documents = MobileDocumentText.budget
    self.budgets = [SearchReadBudget(source: documents.source, title: documents.title, noun: documents.noun,
                                     files: documentLimit, bytes: Int64(byteLimit), firstClaim: true)]
      + budgets.filter { $0.source != documents.source }
    self.saving = saving
    self.fold = fold
  }

  private static func hash(_ text: String) -> String {
    ContentDigest.sha256Hex(text)
  }

  // Place directories let an offline unpin remove every account/key version of that place.
  /// Keeps the index of each host in `keeping`, and of each of its folders there, and removes every other.
  static func prune(directory: URL, keeping: [UUID: [String]]) {
    let fm = FileManager.default
    func children(_ url: URL) -> [URL] {
      (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
    }
    for host in children(directory) {
      guard let id = UUID(uuidString: host.lastPathComponent), let roots = keeping[id] else {
        try? fm.removeItem(at: host)
        continue
      }
      let keep = Set(roots.map(hash))
      for place in children(host) where !keep.contains(place.lastPathComponent) {
        try? fm.removeItem(at: place)
      }
    }
  }

  private func url(_ root: String) -> URL {
    directory.appending(path: Self.hash(root)).appending(path: identity)
  }

  func prepare(deferred: Bool, now: Date = Date()) {
    guard !stopped else { return }
    for root in roots {
      let url = url(root)
      try? FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      var tree =
        (try? JSONDecoder().decode(Tree.self, from: Data(contentsOf: url))) ?? Tree(pending: [root])
      if let data = try? Data(contentsOf: url.appendingPathExtension("text")),
         let saved = try? PropertyListDecoder().decode([SavedBody].self, from: data) {
        for item in saved where bodies.peek(item.path.pathKey) == nil {
          let text = ReadText(stamp: item.textStamp ?? item.body.stamp.searchStamp, source: item.source ?? IndexedBody.source,
                              text: item.body.text)
          bodies.store(item.path.pathKey, text.entry, unlessCancelled: false)
        }
      }
      // Version 2 lists every file's stamp, which a source other than documents needs; a place listed before is listed
      // again, keeping its names and documents' text meanwhile.
      if tree.textVersion != Self.textVersion || tree.finished.map({ now.timeIntervalSince($0) >= 900 }) == true {
        tree.textVersion = Self.textVersion
        tree.pending = [root]
        tree.refreshing = true
        tree.finished = nil
        tree.limited = false
      }
      trees[root.pathKey] = tree
      for (folder, entries) in tree.folders { prepareNames(entries, root: root, folder: String(decoding: folder.bytes, as: UTF8.self)) }
    }
    // What each file's text is to be is worked out when first needed: by a query, if text was saved before, or by the
    // pass, as at build 44, which chose in the pass and not here.
    chosenIsStale = true
    if !deferred { start() }
  }

  private static let textVersion = 2

  /// The realm's text sources changed, as a plugin came or went: text no source reads any more is not searched from
  /// now on, and what a new source reads is read.
  func update(sources: [SearchTextSourceContribution]) {
    guard !stopped else { return }
    self.sources = sources.sorted { $0.order < $1.order }
    // What no source reads any more is not searched from now on: the next query chooses again.
    chosenIsStale = true
    searchable = nil
    textPending = true
    revision += 1
    if requested { start() }
  }

  private func start() {
    requested = true
    guard !stopped, walking == nil, textPending || roots.contains(where: { trees[$0.pathKey]?.pending.isEmpty == false })
    else { return }
    revision += 1
    walking = Task(priority: .background) { await walk() }
  }

  func stop() async {
    stopped = true
    walking?.cancel()
    await walking?.value
    save()
  }

  private func save() {
    for root in roots where dirty.contains(root.pathKey) {
      if let tree = trees[root.pathKey] {
        try? JSONEncoder().encode(tree).write(to: url(root), options: .atomic)
      }
    }
    dirty.removeAll()
    checkpoint = .now
  }

  func foreground<T: Sendable>(_ operation: @Sendable () async throws -> T) async rethrows -> T {
    traffic += 1
    defer { traffic -= 1 }
    return try await operation()
  }

  // The SFTP listing visitor calls this before consuming the next entry or requesting another page.
  @TaskLocal static var walker: NameIndex?
  func yieldToPages() async throws {
    if traffic > 0 {
      yielding += 1
      defer { yielding -= 1 }
      while traffic > 0 { try await Task.sleep(for: .milliseconds(15)) }
    }
    try Task.checkCancellation()
  }
  /// How many listings are waiting for a page a person asked for: what a test waits on to know the walk has given way.
  private(set) var yielding = 0

  /// The ids of the sources the index reads now, in order: for a test or log line on what search reads.
  package var sourceIDs: [String] { sources.map(\.id) }

  private var lastFailure: String?
  /// What the walk is waiting on, for a test or log line when indexing does not finish.
  package var diagnostics: String {
    let pending = trees.values.reduce(0) { $0 + $1.pending.count }
    return "stopped=\(stopped) walking=\(walking != nil) traffic=\(traffic) pending=\(pending)"
      + " lastFailure=\(lastFailure ?? "none")"
  }
  private func canList(_ root: String) async throws -> Bool {
    if root.isSamePath(home) || checkedRoots.contains(root.pathKey) { return true }
    // A pinned folder can itself be a link, even when its parent is outside every place.
    guard try await files.resolve(root).isSamePath(root) else {
      trees[root.pathKey] = Tree(pending: [])
      finishFolder(root)
      return false
    }
    checkedRoots.insert(root.pathKey)
    return true
  }

  private func interruptsWalk(_ error: any Error) -> Bool {
    if error is CancellationError || error is TransportError { return true }
    switch error as? SFTPError {
    case .closed, .handleLimit, .handleInUse, .malformedPacket: return true
    default: return false
    }
  }

  private func walk() async {
    defer {
      save()
      walking = nil
      revision += 1
    }
    let files = files
    while !Task.isCancelled {
      // Four folders at a time, shallowest first. One at a time made a large place take minutes,
      // because each small folder costs several round trips.
      var batch: [(root: String, folder: String)] = []
      do { try await yieldToPages() } catch { return }
      for root in roots where batch.count < 4 && trees[root.pathKey]?.pending.isEmpty == false {
        do {
          guard try await canList(root) else { continue }
        } catch {
          lastFailure = "\(type(of: error))"
          if Task.isCancelled || interruptsWalk(error) {
            return
          }
          // A place that cannot be resolved is left out; the others are still walked.
          trees[root.pathKey] = Tree(pending: [])
          finishFolder(root)
          continue
        }
        for folder in trees[root.pathKey]?.pending.prefix(4 - batch.count) ?? [] {
          batch.append((root, folder))
        }
      }
      if batch.isEmpty {
        if textPending { await indexBodies(); continue }
        return
      }
      let listings = await withTaskGroup(of: (Int, Result<FolderListing, any Error>).self) {
        group in
        for (index, item) in batch.enumerated() {
          group.addTask {
            do {
              let listing = try await Self.$walker.withValue(self) {
                try await files.listing(item.folder)
              }
              return (index, .success(listing))
            } catch { return (index, .failure(error)) }
          }
        }
        var done: [(Int, Result<FolderListing, any Error>)] = []
        for await result in group { done.append(result) }
        return done.sorted { $0.0 < $1.0 }
      }
      // A listing that returned is whole, so it is kept even when its neighbours were interrupted.
      var interrupted = Task.isCancelled
      for (index, result) in listings {
        let (root, folder) = batch[index]
        // A foreground listing can supersede either a successful walk request or a failed one.
        guard trees[root.pathKey]?.pending.contains(where: { $0.isSamePath(folder) }) == true else { continue }
        switch result {
        case .success(let listing):
          apply(listing, folder: folder, root: root)
        case .failure(let error):
          lastFailure = "\(type(of: error))"
          if interruptsWalk(error) {
            interrupted = true
            continue
          }
          // Leave inaccessible folders out; other branches can still be searched.
          apply(FolderListing(rows: [], truncated: false), folder: folder, root: root)
        }
      }
      if interrupted { return }
      await Task.yield()
    }
  }

  /// Each file as the text sources see it, the source that reads it and what its text must be; within each source,
  /// the newest files first, up to its file and byte limits. Chosen once across overlapping places, so the limits
  /// apply to the host. Sets `expected` and `textLimited`; gives the chosen files in reading order.
  /// What each file's text is to be, chosen on the index: the lazy choice a query makes when text was saved before.
  private func choose() -> [(key: PathKey, source: Int, file: SearchFile)] {
    apply(Self.choice(folders(), overlapping: trees.count > 1, kinds: kinds, host: profileID.uuidString,
                      sources: sources, budgets: budgets, saving: saving))
  }

  /// The same choice made off the index, so names are found meanwhile; made again on the index if the places or the
  /// sources changed while it was made.
  private func chooseOffIndex() async -> [(key: PathKey, source: Int, file: SearchFile)] {
    let inputs = choiceInputs
    let folders = folders(), overlapping = trees.count > 1, kinds = kinds, host = profileID.uuidString
    let sources = sources, budgets = budgets, saving = saving
    let made = await Task.detached(priority: .userInitiated) {
      Self.choice(folders, overlapping: overlapping, kinds: kinds, host: host, sources: sources, budgets: budgets,
                  saving: saving)
    }.value
    guard inputs == choiceInputs else { return choose() }
    return apply(made)
  }

  /// Changes whenever the places' files or the sources change, so a choice made off the index is known to be current.
  private var choiceInputs = 0

  /// Each place's folders, with their files as the sources see them where already made.
  private func folders() -> [[(key: PathKey, names: [IndexedName], files: SearchFiles?)]] {
    let asks = sources.map(\.asks)
    return trees.values.map { tree in
      tree.folders.map { ($0.key, $0.value, searchFiles[$0.key].flatMap { $0.asks == asks ? $0 : nil }) }
    }
  }

  private struct Choice: Sendable {
    var chosen: [(key: PathKey, source: Int, file: SearchFile)] = []
    var expected: [PathKey: Expected] = [:]
    var textLimited = false
    var otherLimits: [String] = []
    /// Every folder's files as the sources see them; nil when no source reads, which keeps those already made.
    var made: [PathKey: SearchFiles]?
  }

  private func apply(_ choice: Choice) -> [(key: PathKey, source: Int, file: SearchFile)] {
    chosenIsStale = false
    textGeneration += 1
    expected = choice.expected
    textLimited = choice.textLimited
    otherLimits = choice.otherLimits
    // Each folder's files as the sources see them, kept while its list is unchanged.
    if let made = choice.made { searchFiles = made }
    return choice.chosen
  }

  private nonisolated static func choice(
    _ folders: [[(key: PathKey, names: [IndexedName], files: SearchFiles?)]], overlapping: Bool, kinds: PlaceKinds,
    host: String, sources: [SearchTextSourceContribution], budgets: [SearchReadBudget], saving: Bool
  ) -> Choice {
    var result = Choice()
    guard !sources.isEmpty else { return result }
    var made: [PathKey: SearchFiles] = [:]
    typealias Candidate = (key: PathKey, file: SearchFile, plan: SearchReadPlan.Candidate, modified: UInt32, stamp: FileStamp)
    var bySource = [[Candidate]](repeating: [], count: sources.count)
    // A file two overlapping places both list is chosen once; one place lists each file once.
    var seen = Set<PathKey>()
    for tree in folders {
      for folder in tree {
        let files = folder.files ?? searchFiles(folder.key, folder.names, kinds: kinds, host: host, asks: sources.map(\.asks))
        made[folder.key] = files
        for item in files.files {
          if overlapping { guard seen.insert(item.key).inserted else { continue } }
          let searched = item.file
          // A file the first source that reads it can give no text for is not read, and takes no part of a budget.
          guard let index = sources.firstIndex(where: { $0.isAsked(searched) }), sources[index].givesText(searched) else {
            continue
          }
          bySource[index].append((item.key, searched, SearchReadPlan.Candidate(searched, source: sources[index]),
                                  item.modified, item.stamp))
        }
      }
    }
    result.made = made
    for index in bySource.indices {
      bySource[index].sort {
        $0.modified == $1.modified ? $0.key.bytes.lexicographicallyPrecedes($1.key.bytes) : $0.modified > $1.modified
      }
    }
    // Within each source the newest first, up to its declared budget; under Data Saver all within one ceiling.
    let plan = SearchReadPlan.choose(bySource.map { $0.map(\.plan) },
                                     sources: sources.map(\.id), budgets: budgets, saving: saving)
    for (index, positions) in plan.chosen.enumerated() {
      let source = sources[index]
      for position in positions {
        let candidate = bySource[index][position]
        result.expected[candidate.key] = Expected(source: source.id, stamp: source.stamp(candidate.file),
                                                  file: candidate.stamp)
        result.chosen.append((candidate.key, index, candidate.file))
      }
    }
    for index in plan.limited.sorted() {
      if sources[index].id == IndexedBody.source { result.textLimited = true; continue }
      if let budget = budgets.first(where: { $0.source == sources[index].id }) {
        result.otherLimits.append(budget.limitNotice(plan.chosen[index].count))
      }
    }
    return result
  }

  /// One folder's files as the text sources see them: each with its kind, its stamp and, for an image or a video, its
  /// companions in the folder. Made once per change of the folder's list (`apply` drops it).
  private struct SearchFiles: Sendable {
    let names: [IndexedName]
    /// The filters of the sources it was made for; made again once they change.
    let asks: [SearchFileFilter]
    let files: [(key: PathKey, file: SearchFile, stamp: FileStamp, modified: UInt32)]
  }
  private var searchFiles: [PathKey: SearchFiles] = [:]

  /// Makes the files of every folder whose list changed, off the index, so queries are answered meanwhile; a pass then
  /// chooses from them at once.
  private func prepareSearchFiles() async {
    let asks = sources.map(\.asks)
    guard !asks.isEmpty else { return }
    var missing: [(PathKey, [IndexedName])] = []
    for tree in trees.values {
      for (folder, names) in tree.folders where searchFiles[folder]?.asks != asks { missing.append((folder, names)) }
    }
    guard !missing.isEmpty else { return }
    let kinds = kinds, host = profileID.uuidString, work = missing
    let made = await Task.detached(priority: .utility) {
      work.map { ($0.0, Self.searchFiles($0.0, $0.1, kinds: kinds, host: host, asks: asks)) }
    }.value
    // A folder listed again meanwhile is made again from its new list, and every folder once the sources change.
    for (folder, files) in made where sources.map(\.asks) == files.asks
      && trees.values.contains(where: { $0.folders[folder] == files.names }) {
      searchFiles[folder] = files
    }
  }

  private nonisolated static func searchFiles(
    _ folderKey: PathKey, _ names: [IndexedName], kinds: PlaceKinds, host: String, asks: [SearchFileFilter]
  ) -> SearchFiles {
    let media = kinds.mediaExtensions
    let folder = String(decoding: folderKey.bytes, as: UTF8.self)
    let prefix = folder.hasSuffix("/") ? folder : folder + "/"
    // Each extension once per name, and each extension's kind once per folder.
    let exts = names.map { $0.directory ? "" : SearchFile.lowercasedExtension($0.name) }
    var kindOf: [String: FileKindID] = [:]
    func kind(_ entry: IndexedName, _ ext: String) -> FileKindID {
      if let known = kindOf[ext] { return known }
      let kind = kinds.facts(forName: entry.name).id
      kindOf[ext] = kind
      return kind
    }
    // Only a file some source can be asked about is made a search file.
    let everyFile = asks.contains(.every)
    var admitted: [String: Bool] = [:]
    func isAsked(_ entry: IndexedName, _ ext: String) -> Bool {
      if everyFile { return true }
      if let known = admitted[ext] { return known }
      let kind = kind(entry, ext)
      let asked = asks.contains { $0.admits(fileExtension: ext, kind: kind) }
      admitted[ext] = asked
      return asked
    }
    func viewerFile(_ entry: IndexedName, _ stamp: FileStamp, _ ext: String) -> (PathKey, ViewerFile) {
      let path = prefix + entry.name
      let kind = kind(entry, ext)
      return (path.pathKey, ViewerFile(
        id: path, name: entry.name, kind: kind, place: .host(source: host, path: path),
        size: Int64(clamping: stamp.size ?? 0), modified: stamp.modified.map { Date(timeIntervalSince1970: TimeInterval($0)) },
        stamp: stamp.searchStamp))
    }
    // An image's or a video's companions, as the folder's list shows them.
    let owners = names.indices.filter { !names[$0].directory && media.contains(exts[$0]) }.map { names[$0].name }
    var groups: [String: [String]] = [:], companions = Set<PathKey>(), byName: [PathKey: Int] = [:]
    if !owners.isEmpty {
      groups = AssetCompanionNames.groups(media: owners, files: names.filter { !$0.directory }.map(\.name))
      companions = Set(groups.values.joined().map(\.pathKey))
      for index in names.indices where !names[index].directory { byName[names[index].name.pathKey] = index }
    }
    var files: [(key: PathKey, file: SearchFile, stamp: FileStamp, modified: UInt32)] = []
    files.reserveCapacity(everyFile ? names.count : 0)
    for (index, entry) in names.enumerated() where !entry.directory && isAsked(entry, exts[index]) {
      guard let stamp = entry.stamp, stamp.size != nil, let modified = stamp.modified else { continue }
      let (key, file) = viewerFile(entry, stamp, exts[index])
      let own = groups.isEmpty ? [] : groups[entry.name]?.compactMap { name in
        byName[name.pathKey].flatMap { companion in
          names[companion].stamp.map { viewerFile(names[companion], $0, exts[companion]).1 }
        }
      } ?? []
      let searched = SearchFile(file: file, isCompanion: !companions.isEmpty && companions.contains(entry.name.pathKey),
                                companions: own, fileExtension: exts[index])
      files.append((key, searched, stamp, modified))
    }
    return SearchFiles(names: names, asks: asks, files: files)
  }

  /// Set when the sources or the places' files were taken in and nothing has chosen since.
  private var chosenIsStale = true

  /// Whether the text kept for `key` is the text search may use now.
  private func isCurrent(_ key: PathKey, _ body: KeyedSearchTextCache<PathKey>.Entry) -> Bool {
    guard let expected = expected[key] else { return false }
    return expected.source == body.source && expected.stamp == body.stamp
  }

  private func indexBodies() async {
    textPending = false
    await prepareSearchFiles()
    let chosen = await chooseOffIndex()
    let oldCount = bodies.count
    bodies.removeAll { key, body in !isCurrent(key, body) }
    textGeneration += 1
    incomplete = incomplete.filter { expected[$0] != nil }
    let pending = chosen.filter { bodies.peek($0.key) == nil || incomplete.contains($0.key) }
    guard !pending.isEmpty || bodies.count != oldCount else { return }
    defer {
      // Store each path under the deepest owning place. Unpinning deletes that place's cache.
      var groups: [PathKey: [SavedBody]] = [:]
      let deepest = roots.sorted { $0.utf8.count > $1.utf8.count }
      for (key, body) in bodies.snapshot where !incomplete.contains(key) {
        let path = String(decoding: key.bytes, as: UTF8.self)
        guard let expected = expected[key], let root = deepest.first(where: { path.isPath(inside: $0) }) else { continue }
        var saved = SavedBody(path: path, body: IndexedBody(stamp: expected.file, text: body.text))
        if body.source != IndexedBody.source || body.stamp != expected.file.searchStamp {
          saved.source = body.source
          saved.textStamp = body.stamp
        }
        groups[root.pathKey, default: []].append(saved)
      }
      for root in roots {
        try? PropertyListEncoder().encode(groups[root.pathKey] ?? []).write(to: url(root).appendingPathExtension("text"), options: .atomic)
      }
    }
    // A file more than one pending read fetches is read once in this pass.
    var uses: [String: Int] = [:]
    for item in pending {
      for file in sources[item.source].fetches(item.file) { uses[SharedReads.key(file), default: 0] += 1 }
    }
    let access = HostSearchAccess(files: access.files, shared: SharedReads(uses))
    for start in stride(from: 0, to: pending.count, by: 4) {
      guard !Task.isCancelled, !textPending else { return }
      // Each file's text is folded in its own task, as it is read, so the index keeps answering queries.
      await withTaskGroup(of: (PathKey, KeyedSearchTextCache<PathKey>.Entry?, Bool).self) { group in
        for item in pending[start..<min(start + 4, pending.count)] {
          guard let stamp = expected[item.key]?.stamp else { continue }
          let source = sources[item.source]
          group.addTask { [fold] in
            do {
              try await self.yieldToPages()
              let result = try await Self.$walker.withValue(self) { try await source.read(item.file, access) }
              let read = result ?? SearchTextResult(text: "")
              return (item.key, fold(ReadText(stamp: stamp, source: source.id, text: read.text)), read.isComplete)
            } catch { return (item.key, nil, false) }
          }
        }
        for await (key, entry, complete) in group {
          textGeneration += 1
          if let entry {
            bodies.store(key, entry, unlessCancelled: false)
            if complete { incomplete.remove(key) } else { incomplete.insert(key) }
          } else {
            bodies.remove(key)
            incomplete.remove(key)
          }
        }
      }
      revision += 1
    }
  }

  func observed(_ listing: FolderListing, folder: String) async {
    guard !stopped else { return }
    for root in roots {
      // By byte: a "/" before a combining mark is still a "/", and a root in another Unicode spelling is another folder.
      let atRoot = folder.isSamePath(root)
      guard atRoot || folder.isPath(inside: root) else { continue }
      let prefix = root.isSamePath("/") ? "/" : root + "/"
      let components = atRoot ? [] : String(decoding: folder.utf8.dropFirst(prefix.utf8.count), as: UTF8.self).pathParts()
      guard components.count < (root.isSamePath(home) ? 2 : 12),
        components.allSatisfy({ !$0.hasPrefix(".") && !SkippedFolders.contains($0) })
      else { continue }
      guard (try? await canList(root)) == true, !stopped else { continue }
      // A directly opened folder may precede the walk. Resolve it before adopting its
      // ancestors so navigation through a symlink cannot extend the walk outside a place.
      if !atRoot && trees[root.pathKey]?.folders[folder.pathKey] == nil
        && trees[root.pathKey]?.pending.contains(where: { $0.isSamePath(folder) }) != true
      {
        guard (try? await files.resolve(folder))?.isSamePath(folder) == true, !stopped,
          var tree = trees.removeValue(forKey: root.pathKey)
        else { continue }
        var parent = root
        for component in components {
          let name = String(component)
          if tree.folders[parent.pathKey]?.contains(where: { $0.directory && $0.name.isSamePath(name) }) != true {
            guard tree.directories < folderLimit else {
              tree.limited = true
              break
            }
            tree.folders[parent.pathKey, default: []].append(.init(name: name, directory: true))
            tree.directories += 1
            prepareNames(tree.folders[parent.pathKey] ?? [], root: root, folder: parent)
          }
          parent = (parent as NSString).appendingPathComponent(name)
          if tree.folders[parent.pathKey] == nil && !tree.pending.contains(where: { $0.isSamePath(parent) }) {
            tree.pending.append(parent)
          }
        }
        trees[root.pathKey] = tree
        guard parent.isSamePath(folder) else {
          finishFolder(root)
          continue
        }
      }
      apply(listing, folder: folder, root: root)
    }
    if requested { start() }
  }

  private func apply(_ listing: FolderListing, folder: String, root: String) {
    guard var tree = trees.removeValue(forKey: root.pathKey) else { return }
    let old = tree.folders.removeValue(forKey: folder.pathKey) ?? []
    // The folder's files as the sources see them are made again from its new list.
    searchFiles[folder.pathKey] = nil
    tree.files -= old.filter { !$0.directory }.count
    tree.directories -= old.filter(\.directory).count
    tree.pending.removeAll { $0.isSamePath(folder) }
    let depth = folder.pathParts().count - root.pathParts().count + 1
    let rows = listing.rows.filter {
      !$0.name.hasPrefix(".") && !($0.stamp.directory && ($0.symbolicLink || SkippedFolders.contains($0.name)))
    }
    // Names by their bytes: two folders whose names differ only in Unicode spelling are two folders.
    let known = Set(old.filter(\.directory).map(\.name.pathKey))
    let retained = known.intersection(rows.lazy.filter { $0.stamp.directory }.map(\.name.pathKey))
    let removed = known.subtracting(retained)
    if !removed.isEmpty {
      let prefix = folder == "/" ? "/" : folder + "/"
      func inRemovedFolder(_ path: String) -> Bool {
        guard path.hasPathPrefix(prefix),
          let child = path.utf8.dropFirst(prefix.utf8.count).split(separator: UInt8(ascii: "/"), maxSplits: 1).first
        else { return false }
        return removed.contains(PathKey(String(decoding: child, as: UTF8.self)))
      }
      tree.pending.removeAll(where: inRemovedFolder)
      for key in tree.folders.keys.filter({ inRemovedFolder(String(decoding: $0.bytes, as: UTF8.self)) }) {
        candidates[root.pathKey]?[key] = nil
        searchFiles[key] = nil
        for entry in tree.folders.removeValue(forKey: key) ?? [] {
          if entry.directory { tree.directories -= 1 } else { tree.files -= 1 }
        }
      }
    }
    // Reserve the surviving subtrees before assigning newly freed slots.
    tree.directories += retained.count
    var entries: [IndexedName] = []
    tree.limited = tree.limited || listing.truncated
    for row in rows {
      if row.stamp.directory, !retained.contains(row.name.pathKey) {
        guard tree.directories < folderLimit else {
          tree.limited = true
          continue
        }
        tree.directories += 1
      } else if !row.stamp.directory {
        guard tree.files < fileLimit else {
          tree.limited = true
          continue
        }
        tree.files += 1
      }
      // Every file keeps its stamp: a text source decides what it reads, and its text is read again when it changes.
      let readable = !row.stamp.directory && !row.symbolicLink
      entries.append(.init(name: row.name, directory: row.stamp.directory, modified: row.stamp.modified, stamp: readable ? row.stamp : nil))
    }
    // A file changed here is not searched by its text until that is chosen again; nor is the text of a file read with
    // the files beside it (an image's companions), whose stamp is not its own, once any file here was added, removed
    // or changed. A document whose own stamp is unchanged keeps its text.
    func files(_ names: [IndexedName]) -> [PathKey: FileStamp?] {
      Dictionary(names.lazy.filter { !$0.directory }.map { ($0.name.pathKey, $0.stamp) }, uniquingKeysWith: { first, _ in first })
    }
    // Nothing is to be dropped while no file's text is expected, as on a place's first listing.
    let before = expected.isEmpty ? [:] : files(old), after = expected.isEmpty ? [:] : files(entries)
    if before != after {
      let prefix = folder.hasSuffix("/") ? folder : folder + "/"
      for name in Set(before.keys).union(after.keys) {
        let key = (prefix + String(decoding: name.bytes, as: UTF8.self)).pathKey
        guard let kept = expected[key] else { continue }
        if before[name] != after[name] || kept.stamp != kept.file.searchStamp {
          expected[key] = nil
          textGeneration += 1
        }
      }
    }
    for entry in entries where entry.directory {
      let child = (folder as NSString).appendingPathComponent(entry.name)
      if depth < (root.isSamePath(home) ? 2 : 12) {
        if tree.refreshing || (!known.contains(entry.name.pathKey) && tree.folders[child.pathKey] == nil) {
          tree.pending.append(child)
        }
      } else {
        tree.limited = true
      }
    }
    if tree.refreshing {  // A page can refresh a folder already in the queue.
      var seen = Set<PathKey>()
      tree.pending = tree.pending.filter { seen.insert($0.pathKey).inserted }
    }
    prepareNames(entries, root: root, folder: folder)
    tree.folders[folder.pathKey] = entries
    trees[root.pathKey] = tree
    finishFolder(root)
  }

  private func finishFolder(_ root: String) {
    let key = root.pathKey
    if trees[key]?.pending.isEmpty == true {
      trees[key]?.refreshing = false
      if trees[key]?.finished == nil { trees[key]?.finished = Date() }
    } else {
      trees[key]?.finished = nil
    }
    textPending = true
    dirty.insert(key)
    revision += 1
    if checkpoint.duration(to: .now) >= .seconds(2) { save() }
  }

  package func results(_ query: String, visits: [Visit], since previous: Int?, waitForIndex: Bool = false) async -> (
    Int, [NameHit], String?
  )? {
    if previous == nil { start() }
    if waitForIndex { await walking?.value }
    guard revision != previous else { return nil }
    let count = trees.values.reduce(0) { $0 + $1.files + $1.directories }
    // Documents, as the status line counted them before any other source was read.
    let documents = bodies.snapshot.lazy.filter { $0.entry.source == IndexedBody.source }.count
    let status =
      walking != nil
      ? Self.progress(count) + " · " + String(documents) + " documents"
      : textLimited ? Self.textLimitNotice(documents)
        : trees.values.contains(where: \.limited) ? Self.limitNotice
        : otherLimits.isEmpty ? nil : otherLimits.joined(separator: " · ")
    let current = revision
    let hits = await Self.match(query, visits: visits.filter { $0.profile == profileID }, groups: roots.flatMap { candidates[$0.pathKey]?.values.map { $0 } ?? [] },
      bodies: searchableBodies())
    return (current, hits, status)
  }

  /// The texts as the index holds them when asked, each read for the file as listed now by the source that reads it
  /// now: one copy, made again only once they change.
  private func searchableBodies() -> [PathKey: KeyedSearchTextCache<PathKey>.Entry] {
    // Text kept from before is searched only once it is known to be what its source would read now.
    if chosenIsStale, bodies.count > 0 { _ = choose() }
    if let searchable, searchable.generation == textGeneration { return searchable.bodies }
    let made = Dictionary(bodies.snapshot.filter { isCurrent($0.key, $0.entry) }, uniquingKeysWith: { first, _ in first })
    searchable = (textGeneration, made)
    return made
  }

  @concurrent private static func match(
    _ query: String, visits: [Visit], groups: [[NameMatcher.Candidate]], bodies: [PathKey: KeyedSearchTextCache<PathKey>.Entry]
  ) async -> [NameHit] {
    let ordered = visits.filter { !ReaderReservedNames.isReserved(path: $0.path) }.sorted { $0.date > $1.date }
    if SearchMatching.Query(query) == nil {
      // By `String`, as hits are (above).
      var seen = Set<String>()
      return ordered.filter { seen.insert($0.path).inserted }.prefix(10).map {
        NameHit(place: Place(path: $0.path, directory: false), subtitle: ($0.path as NSString).deletingLastPathComponent)
      }
    }
    return NameMatcher.matches(
      query, candidates: groups.joined(),
      foldedTitles: Dictionary(
        visits.map { ($0.path.pathKey, $0.$title) }, uniquingKeysWith: { first, _ in first }),
      recency: Dictionary(ordered.enumerated().map { ($1.path.pathKey, $0) }, uniquingKeysWith: min), bodies: bodies)
  }
}

enum SessionFiles: ServiceKey { typealias Value = any RemoteFiles }

struct PlainFilesFeature: Feature {
  @Need(SessionFiles.self) var source
  @Offer(Files.self) var files
  func run(_ context: FeatureContext) async throws { files.set(source) }
}

struct SearchFilesFeature: Feature {
  /// The realm's sources with File Search's own among them, whether or not the collection has taken it in yet.
  static func withDocuments(_ sources: [SearchTextSourceContribution], _ own: SearchTextSourceContribution)
    -> [SearchTextSourceContribution]
  {
    sources.contains { $0.id == own.id } ? sources : [own] + sources
  }
  let profile: Profile
  let directory: URL
  let home: String?
  /// The host's pinned folders, kept only while Pinned Places' node runs in the realm.
  let places: [String]
  @Declared(MobileDeclarations.PinsPlaces.self) var pinned
  /// While a plugin placed in the realm saves data, the index is not built until a search asks for it, and every
  /// source's reads share one ceiling.
  @Declared(MobileDeclarations.SavesData.self) var saving
  /// What each source may read per host, as the realm's plugins declare it.
  @Declared(ReaderDeclarations.SearchReads.self) var budgets
  @Need(SessionFiles.self) var source
  @Constant var pins: PreferenceStore<[String: Identity]>
  /// The kinds of the mounted plugins, with the additions and kinds the realm's plugins declare on.
  @Constant var kinds: KindCatalog
  @Declared(ReaderDeclarations.KindAdditions.self) var additions
  @Declared(ReaderDeclarations.Kinds.self) var placedKinds
  /// What the index reads besides names: every text source the realm's features give, the same key RelayBar's library
  /// search reads. File Search names none of them.
  @Collect(ReaderKeys.SearchTextSources.self) var sources
  /// File Search's own source, document text, given before the index starts, so its first search reads documents.
  @Contribute(ReaderKeys.SearchTextSources.self) var documents
  @Offer(FileSearch.self) var search
  @Offer(Files.self) var files
  func run(_ context: FeatureContext) async throws {
    let documentText = MobileDocumentText.source { try await context.ownedSearchRead($0) }
    try documents.add(documentText, order: documentText.order)
    // File browsing is available even before a pin or home directory is known.
    guard let fingerprint = pins.value[profile.id.uuidString]?.fingerprint else {
      files.set(source)
      return
    }
    let base: String
    if let home {
      base = home
    } else {
      guard let resolved = try? await source.home() else {
        files.set(source)
        return
      }
      base = resolved
    }
    let index = NameIndex(
      files: source, directory: directory, profile: profile,
      fingerprint: fingerprint, home: base, pins: pinned.isEmpty ? [] : places,
      sources: Self.withDocuments(sources.entries, documentText),
      kinds: PlaceKinds(kinds, additionsOn: Set(additions), kindsOn: Set(placedKinds)), budgets: budgets,
      saving: !saving.isEmpty)
    try context.checkActive()
    try context.effect("File name index") { await index.stop() }
    await index.prepare(deferred: !saving.isEmpty)
    // A source coming or going (a plugin switched for this host) reaches the index in the order it happened.
    let (changes, sent) = AsyncStream.makeStream(of: [SearchTextSourceContribution].self, bufferingPolicy: .bufferingNewest(1))
    let observation = sources.observe { sent.yield(Self.withDocuments($0.map(\.value), documentText)) }
    try context.effect("Search text sources", cancel: { observation.cancel(); sent.finish() }) {}
    try context.task("Search text sources") {
      for await entries in changes { await index.update(sources: entries) }
    }
    try context.checkActive()
    search.set(index)
    func observing(_ base: some RemoteFiles) -> any RemoteFiles {
      IndexedFiles(base: base, index: index)
    }
    files.set(observing(source))
  }
}

struct IndexedFiles<Base: RemoteFiles>: RemoteFiles {
  let base: Base
  var reviewFiles: (any ReviewFiles)? { base.reviewFiles }
  let index: NameIndex
  func home() async throws -> String { try await base.home() }
  func resolve(_ path: String) async throws -> String { try await base.resolve(path) }
  func stat(_ path: String) async throws -> FileStamp {
    try await index.foreground { try await base.stat(path) }
  }
  func listing(_ path: String) async throws -> FolderListing {
    let result = try await index.foreground { try await base.listing(path) }
    await index.observed(result, folder: path)
    return result
  }
  func list(_ path: String) async throws -> [FileRow] { try await listing(path).rows }
  func read(_ path: String, limit: Int) async throws -> Data {
    try await index.foreground { try await base.read(path, limit: limit) }
  }
}

extension IndexedFiles: RangeFiles where Base: RangeFiles {
  func bytes(_ path: String, range: Range<UInt64>, interactive: Bool) async throws -> Data {
    try await index.foreground {
      try await base.bytes(path, range: range, interactive: interactive)
    }
  }
}
