import Foundation
import ReaderCore
import DocumentReview
import PreviewSupport

/// A local file list or a host walk supplies the library column's search results.
@MainActor public protocol LibrarySearchProvider: AnyObject {
  /// Looks for `query`, handing each newer result to `publish`, and returns once everything it knows of has been
  /// looked at. Called again with the same query after `filesChanged`, to widen the result it already has; a
  /// different query starts again. Cancelling the calling task stops it.
  func search(_ query: SearchMatching.Query, publish: @escaping @MainActor (SearchProgress) -> Void) async
  /// The library's files changed. A search in progress takes the change in at its next step.
  func filesChanged()
  /// Forgets the result kept for the last query.
  func reset()
}

/// The search behind the library column's field: the query, the wait after typing, a newer query
/// superseding an older one, and results handed to the views no more often than every 150 ms. Finding the files is
/// the provider's work.
@MainActor public final class LibrarySearch {
  public private(set) var state = LibrarySearchStatus() {
    didSet {
      if state.isActive != oldValue.isActive || !state.progress.sharesRows(with: oldValue.progress) {
        textIndex = nil
        resultRevision &+= 1
      }
      onChange?()
    }
  }
  private(set) var resultRevision = 0
  /// Told after every change to `state`.
  var onChange: (() -> Void)?
  /// How long after the last change to the query a search starts. Tests shorten it.
  var wait: Duration = .milliseconds(200)
  var hostWait: Duration = .milliseconds(400)
  /// The shortest time between two results handed to the views, and between two widenings for changed files.
  var interval: Duration = .milliseconds(150)
  private(set) var provider: (any LibrarySearchProvider)?
  /// The pending or running search. Readable so tests can wait for it.
  private(set) var task: Task<Void, Never>?
  private var generation = 0
  private var running = false
  /// Files changed while a round ran; the provider may have finished before it could take them in.
  private var filesDirty = false
  private var lastRound: ContinuousClock.Instant?
  private var lastPublish: ContinuousClock.Instant?
  private var pending: SearchProgress?
  private var flushTask: Task<Void, Never>?
  private var finishPending = false

  public var query: String { state.query }
  public var isActive: Bool { state.isActive }
  public init() {}

  /// Searches for `text` with `provider` after the wait; an empty text ends the search at once. The previous result
  /// stays until the new query's first one arrives.
  func setQuery(_ text: String, provider: any LibrarySearchProvider, remote: Bool = false) {
    guard !text.isEmpty else { clear(); return }
    guard text != state.query || provider !== self.provider else { return }
    if provider !== self.provider { self.provider?.reset(); self.provider = provider }
    stop()
    var next = state
    next.query = text
    next.phase = .waiting
    state = next
    let generation = generation, wait = remote ? hostWait : wait
    running = true
    task = Task { [weak self] in
      try? await Task.sleep(for: wait)
      guard !Task.isCancelled, let self, self.generation == generation else { return }
      await self.run(generation)
    }
  }

  /// Ends the search: the query, the result and any pending work go together.
  func clear() {
    stop()
    provider?.reset(); provider = nil
    state = LibrarySearchStatus()
  }

  /// Starts the current query again at once, as when a source of text came or went.
  func restart() {
    guard state.isActive, let provider else { return }
    stop()
    provider.reset()
    state.phase = .searching
    let generation = generation
    running = true
    task = Task { [weak self] in
      guard let self, self.generation == generation else { return }
      await self.run(generation)
    }
  }

  /// The library's files changed: a search in progress takes them in, and a finished one is widened, at most once
  /// every `interval`. A pending search is not delayed: it reads the files as they are when its wait ends.
  func filesChanged() {
    guard state.isActive, let provider else { return }
    provider.filesChanged()
    guard !running else { filesDirty = true; return }
    running = true
    let generation = generation, interval = interval, last = lastRound
    task = Task { [weak self] in
      if let last, case let delay = interval - last.duration(to: .now), delay > .zero {
        try? await Task.sleep(for: delay)
      }
      guard !Task.isCancelled, let self, self.generation == generation else { return }
      await self.run(generation)
    }
  }

  /// Waits until nothing is pending: the search has run, and its last result has been handed over.
  func settled() async {
    while true {
      if let task { await task.value; continue }
      if let flushTask { await flushTask.value; continue }
      return
    }
  }

  private func stop() {
    generation += 1
    task?.cancel(); task = nil
    flushTask?.cancel(); flushTask = nil
    pending = nil; finishPending = false; running = false; filesDirty = false
  }

  private func run(_ generation: Int) async {
    defer { if self.generation == generation { running = false; task = nil } }
    guard let provider, let query = SearchMatching.Query(state.query) else {
      state.progress = SearchProgress(); state.progress.isComplete = true; state.phase = .finished
      return
    }
    if state.phase != .searching { state.phase = .searching }
    var again = false
    repeat {
      // A further round for files that changed during the last one, at most once every `interval`.
      if again, let lastRound, case let delay = interval - lastRound.duration(to: .now), delay > .zero {
        try? await Task.sleep(for: delay)
      }
      again = true
      guard self.generation == generation, !Task.isCancelled else { return }
      filesDirty = false
      lastRound = .now
      await provider.search(query) { [weak self] progress in self?.receive(progress, generation) }
      guard self.generation == generation, !Task.isCancelled else { return }
    } while filesDirty
    if pending != nil { finishPending = true } else { state.phase = .finished }
  }

  /// A newer result: handed over now, or at the end of the interval with whatever is newest then.
  private func receive(_ progress: SearchProgress, _ generation: Int) {
    guard generation == self.generation else { return }
    let previous = pending ?? state.progress
    if lastPublish != nil, progress.sharesRows(with: previous), progress.covered == previous.covered,
       progress.total == previous.total, progress.isComplete == previous.isComplete, progress.notice == previous.notice {
      return
    }
    pending = progress
    guard flushTask == nil else { return }
    if let last = lastPublish, case let delay = interval - last.duration(to: .now), delay > .zero {
      flushTask = Task { [weak self] in
        try? await Task.sleep(for: delay)
        guard !Task.isCancelled, let self, self.generation == generation else { return }
        self.flushTask = nil
        self.flush()
      }
    } else {
      flush()
    }
  }

  private func flush() {
    let stage = ReaderStage.start()
    defer { ReaderStage.end("handover", stage) }
    guard let progress = pending else { return }
    pending = nil
    lastPublish = .now
    var next = state
    next.progress = progress
    if finishPending { finishPending = false; next.phase = .finished }
    state = next
  }

  /// Files the reader moved or deleted leave the result at once; the provider takes the change in with the next files.
  func drop(_ ids: Set<PhotoItem.ID>) {
    guard state.isActive else { return }
    var next = state
    next.progress.nameHits.removeAll { ids.contains($0.id) }
    next.progress.textHits.removeAll { ids.contains($0.id) }
    if var waiting = pending {
      waiting.nameHits.removeAll { ids.contains($0.id) }
      waiting.textHits.removeAll { ids.contains($0.id) }
      pending = waiting
    }
    state = next
  }

  /// A text match for the file with this identifier, if the latest result has one.
  func textHit(_ id: PhotoItem.ID) -> SearchHit? {
    if textIndex == nil { textIndex = Dictionary(state.progress.textHits.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first }) }
    return textIndex?[id].map { state.progress.textHits[$0] }
  }
  private var textIndex: [PhotoItem.ID: Int]?
}

/// Library search over the files the store knows: every file's name and its path within the library, then, for the
/// files whose names do not hold every word, the text a source reads for them. The files are looked at off the main
/// actor in chunks, so a list of 100,000 never holds it; text is read at most six files at a time and cached.
@MainActor final class FileListSearch: LibrarySearchProvider {
  /// The files to search, as the store has them now.
  struct Files: Sendable {
    var lists: [[PhotoItem]]
    /// The library's root folder for files whose paths are absolute, as a remote library's are; empty on this Mac.
    var root = ""
    var rootID: UUID?
    /// Folders a scan did not enter, by path within the library; nothing below them is searched.
    var skipped: Set<String> = []
    func sharesListings(with other: Self) -> Bool {
      rootID == other.rootID && root == other.root && skipped == other.skipped && lists.count == other.lists.count &&
        zip(lists, other.lists).allSatisfy { lhs, rhs in
          lhs.count == rhs.count && lhs.withUnsafeBufferPointer { a in
            rhs.withUnsafeBufferPointer { b in a.baseAddress == b.baseAddress }
          }
        }
    }
  }

  /// One searchable file.
  struct Entry: Sendable {
    let photo: PhotoItem
    /// Its folder's path within the library.
    let folder: String
    /// Its path within the library.
    let path: String
    let time: Double
    let prepared: SearchMatching.Candidate
    /// The file as the text sources see it.
    let file: SearchFile
  }

  /// A file with text to read for the query.
  struct Candidate: Sendable {
    let entry: Entry
    /// The words its name and path lack.
    let missing: [String]
    let source: Int
  }

  /// What is kept between rounds of one query, so changed files widen the result rather than start it again.
  private struct Kept {
    let query: SearchMatching.Query
    /// Only a finished round has accounted for all dequeued reads and matching chunks.
    var finishedRound = false
    /// Every file looked at, by its content identifier.
    var seen: [PhotoItem.ID: String] = [:]
    var nameHits: [SearchHit] = []
    var textHits: [SearchHit] = []
    /// Text matches read since the result was last handed over; merged in then, so one read costs no copy.
    var newText: [SearchHit] = []
    var formatCounts: [KindFacts: Int] = [:]
    var queue: [Candidate] = []
    var head = 0
    var unmatched = 0
    var total = 0
    var reading = 0
    init(_ query: SearchMatching.Query) { self.query = query }
    mutating func next() -> Candidate? {
      guard head < queue.count else { queue = []; head = 0; return nil }
      defer { head += 1 }
      return queue[head]
    }
    var queued: Int { queue.count - head }
  }

  private enum Read: Sendable {
    case none(Candidate)
    case text(Candidate, match: SearchTextMatch.Found?)
  }

  /// What one chunk of files gave, worked out off the main actor.
  private struct Chunk: Sendable {
    var nameHits: [SearchHit]
    var textHits: [SearchHit]
    var unread: [Candidate]
  }

  /// The most files whose text is read at once.
  static let concurrentReads = 6
  /// Files matched in one job off the main actor.
  nonisolated static let chunk = 8_000
  private let readPriority: SearchReadPriority?
  private let files: @MainActor () -> Files
  private let sources: @MainActor () -> SearchSources
  let cache: SearchTextCache

  private var kept: Kept?
  private var dirty = true
  private var lastPublish: ContinuousClock.Instant?
  /// While text is being read, a result is handed over at most this often; the engine spaces them further.
  private static let readPublishInterval = Duration.milliseconds(100)
  /// Changes whenever the kept result is dropped, so a superseded search that resumes changes nothing.
  private var token = UUID()

  init(cache: SearchTextCache, readPriority: SearchReadPriority? = nil, files: @escaping @MainActor () -> Files,
       sources: @escaping @MainActor () -> SearchSources) {
    self.readPriority = readPriority
    self.cache = cache; self.files = files; self.sources = sources
  }

  private var entries: (files: Files, values: [Entry], stamps: [PhotoItem.ID: String])?
  private var revision = 0
  private var preparation: Task<Void, Never>?
  func prepare() {
    preparation?.cancel()
    let snapshot = files()
    preparation = Task { [weak self] in
      guard let values = try? await Self.offMain({ try Self.difference(snapshot, seen: [:]) }),
            !Task.isCancelled, let self, files().sharesListings(with: snapshot) else { return }
      entries = (snapshot, values.fresh, values.stamps)
    }
  }
  func finishPreparation() async {
    preparation?.cancel()
    await preparation?.value
    preparation = nil
  }
  func filesChanged() { preparation?.cancel(); dirty = true; entries = nil; revision += 1 }
  func reset() { preparation?.cancel(); entries = nil; kept = nil; dirty = true; token = UUID() }

  func search(_ query: SearchMatching.Query, publish: @escaping @MainActor (SearchProgress) -> Void) async {
    if kept?.query != query || kept?.finishedRound != true {
      ReaderStage.measure("replaceQuery") { kept = Kept(query) }
      dirty = true; token = UUID()
    }
    kept!.finishedRound = false
    let token = token
    let current = sources()
    let sources = current.entries, lend = current.lend
    // One access per search: the sources reach only the files it admits, below the folder lent for their batch.
    let access = LibrarySearchAccess(remote: current.remote)
    let readers: [SearchTextBatch?] = sources.map { $0.batch?(access) }
    let cache = cache
    // The folder lent to each batch in flight, given back when its read ends or the search stops.
    var lent: [Int: (rootID: UUID, lease: ReaderLocalAccessLease)] = [:], tickets = 0
    defer { for folder in lent.values { folder.lease.release(); access.returned(folder.rootID) } }
    do {
      try await withThrowingTaskGroup(of: BatchEvent.self) { group in
        var workers = 0, preparing = 0, activeSource: Int?
        var sourceStarted: ContinuousClock.Instant?
        func finishSource() {
          if let activeSource { SearchReadTiming.end(sources[activeSource].id + "Wall", sourceStarted) }
        }
        defer { finishSource() }
        while true {
          try check(token)
          if dirty {
            try await take(sources: sources, token: token, publish: publish)
            try check(token)
          }
          // At most two extra batches may overlap their text preparation with reads.
          while workers < Self.concurrentReads, workers + preparing < Self.concurrentReads + 2, kept!.queued > 0 {
            let index = kept!.queue[kept!.head].source
            if workers + preparing > 0 && activeSource != index { break }
            if activeSource != index {
              finishSource()
              activeSource = index
              sourceStarted = SearchReadTiming.start()
            }
            let source = sources[index]
            let batch = readers[index]
            let limit = batch == nil ? 1 : 16
            var candidates: [Candidate] = []
            while candidates.count < limit, kept!.queued > 0, kept!.queue[kept!.head].source == index,
                  let next = kept!.next() { candidates.append(next) }
            kept!.reading += candidates.count
            workers += 1
            let photos = candidates.map(\.entry.photo)
            access.admit(photos)
            tickets += 1
            let ticket = tickets
            // A batch on this Mac reads under its library's folder, lent before the read and bound to it.
            if let lend, let first = photos.first, first.remote == nil, let folder = try? lend(first.rootID) {
              access.lent(first.rootID, path: folder.path)
              lent[ticket] = (first.rootID, folder.lease)
            }
            group.addTask { [candidates, readPriority] in
              await SearchReadPriority.$current.withValue(readPriority) {
                await Self.read(candidates, from: source, batch: batch, access: access, ticket: ticket, cache: cache)
              }
            }
          }
          guard workers + preparing > 0, let event = try await group.next() else { break }
          try check(token)
          switch event {
          case .loaded(let batch):
            workers -= 1
            if let folder = lent.removeValue(forKey: batch.ticket) {
              folder.lease.release()
              access.returned(folder.rootID)
            }
            access.dismiss(batch.candidates.map(\.entry.photo))
            preparing += 1
            group.addTask { .matched(Self.match(batch, cache: cache)) }
          case .matched(let reads):
            preparing -= 1
            kept!.reading -= reads.count
            for read in reads { apply(read) }
            if lastPublish.map({ $0.duration(to: .now) >= Self.readPublishInterval }) ?? true { publish(progress()) }
          }
        }
      }
    } catch { return }
    guard (try? check(token)) != nil else { return }
    kept!.queue.removeAll()
    kept!.head = 0
    if kept!.total > Self.chunk, !sources.isEmpty {
      // Large independent matching jobs leave unused pages in the worker heaps.
      // Check the cache and reclaim those pages off the main actor when search becomes idle.
      await Task.detached(priority: .utility) {
        if cache.cost >= 32 << 20 { _ = malloc_zone_pressure_relief(nil, 0) }
      }.value
      guard (try? check(token)) != nil else { return }
    }
    kept!.finishedRound = true
    publish(progress())
  }

  private func check(_ token: UUID) throws {
    guard !Task.isCancelled, token == self.token, kept != nil else { throw CancellationError() }
  }

  private func progress() -> SearchProgress {
    guard kept != nil else { return SearchProgress() }
    lastPublish = .now
    if !kept!.newText.isEmpty {
      kept!.textHits = Self.merge(kept!.textHits, kept!.newText.sorted(by: SearchHit.textOrder), by: SearchHit.textOrder)
      kept!.newText = []
    }
    let kept = kept!
    var value = SearchProgress()
    value.nameHits = kept.nameHits
    value.textHits = kept.textHits
    value.formatCounts = kept.formatCounts
    value.total = kept.total
    value.covered = max(0, kept.seen.count - kept.unmatched - kept.queued - kept.reading)
    value.isComplete = kept.unmatched == 0 && kept.queued == 0 && kept.reading == 0 && !dirty
    return value
  }

  /// Takes in the files as they are now: drops what has gone or changed, then matches what is new in chunks off the
  /// main actor, publishing after each. Text already cached under a file's stamp is matched in the same job.
  private func take(sources: [SearchTextSourceContribution], token: UUID, publish: @escaping @MainActor (SearchProgress) -> Void) async throws {
    dirty = false
    _ = progress()
    let query = kept!.query
    let snapshot = files(), cache = cache
    let diff: (fresh: [Entry], dropped: Set<PhotoItem.ID>, stamps: [PhotoItem.ID: String])
    do {
      // The immutable stamp table is shared by every query over this listing.
      let seen = kept!.seen
      if seen.isEmpty, let entries, snapshot.sharesListings(with: entries.files) {
        diff = (entries.values, [], entries.stamps)
      } else {
        let revision = revision
        diff = try await Self.offMain { try Self.difference(snapshot, seen: seen) }
        if seen.isEmpty, self.revision == revision { entries = (snapshot, diff.fresh, diff.stamps) }
      }
    }
    try check(token)
    if !diff.dropped.isEmpty {
      let dropped = diff.dropped
      for list in [kept!.nameHits, kept!.textHits] {
        for hit in list where dropped.contains(hit.id) { kept!.formatCounts[hit.photo.facts, default: 0] -= 1 }
      }
      kept!.nameHits.removeAll { dropped.contains($0.id) }
      kept!.textHits.removeAll { dropped.contains($0.id) }
      let waiting = kept!.queue[kept!.head...].filter { !dropped.contains($0.entry.photo.id) }
      kept!.queue = Array(waiting); kept!.head = 0
    }
    kept!.total = diff.stamps.count
    kept!.unmatched = diff.fresh.count
    ReaderStage.measure("indexMatches") { kept!.seen = diff.stamps }
    // Small first chunks can reach the window while independent chunks match cached texts.
    let size = diff.fresh.count <= Self.chunk ? Self.chunk : 2_000
    let fresh = diff.fresh
    try await withThrowingTaskGroup(of: (Range<Int>, Chunk).self) { group in
      var start = 0, active = 0
      while start < fresh.count || active > 0 {
        while start < fresh.count && active < Self.concurrentReads {
          let range = start..<min(start + size, fresh.count)
          start = range.upperBound; active += 1
          group.addTask {
            var result = try autoreleasepool { try Self.match(fresh[range], query: query, sources: sources, cache: cache) }
            result.nameHits.sort(by: SearchHit.nameOrder)
            result.textHits.sort(by: SearchHit.textOrder)
            result.unread.sort { $0.entry.time > $1.entry.time }
            return (range, result)
          }
        }
        guard let (range, result) = try await group.next() else { break }
        active -= 1
        try check(token)
        let names = kept!.nameHits, texts = kept!.textHits
        let merged = try await Self.offMain {
          (Self.merge(names, result.nameHits, by: SearchHit.nameOrder),
           Self.merge(texts, result.textHits, by: SearchHit.textOrder))
        }
        try check(token)
        kept!.unmatched -= range.count
        for list in [result.nameHits, result.textHits] {
          for hit in list { kept!.formatCounts[hit.photo.facts, default: 0] += 1 }
        }
        kept!.nameHits = merged.0
        kept!.textHits = merged.1
        kept!.queue += result.unread
        if kept!.nameHits.count + kept!.textHits.count > 0 || kept!.queued == 0 { publish(progress()) }
      }
    }
    // Finish the document source before admitting the first image prompt.
    if sources.count > 1 {
      try check(token)
      let waiting = kept!.queue[kept!.head...]
      kept!.queue = sources.indices.flatMap { index in waiting.filter { $0.source == index } }
      kept!.head = 0
    }
  }

  private func apply(_ read: Read) {
    switch read {
    case .none: break
    case .text(let candidate, let match):
      let photo = candidate.entry.photo
      // A file that changed or went while its text was read has been looked at again, or is gone.
      guard kept?.seen[photo.id] == photo.contentID, let match else { return }
      kept!.formatCounts[photo.facts, default: 0] += 1
      kept!.newText.append(Self.textHit(candidate, match))
    }
  }

  private nonisolated static func textHit(_ candidate: Candidate, _ match: SearchTextMatch.Found) -> SearchHit {
    SearchHit(photo: candidate.entry.photo, match: .text(snippet: match.snippet, line: match.line),
              folder: candidate.entry.folder, time: candidate.entry.time)
  }

  private struct LoadedBatch: Sendable {
    let candidates: [Candidate]
    let values: [SearchTextResult?]
    let source: SearchTextSourceContribution
    let ticket: Int
    let generation: Int
    let readTime: Duration?
  }

  private enum BatchEvent: Sendable {
    case loaded(LoadedBatch)
    case matched([Read])
  }

  private nonisolated static func read(_ candidates: [Candidate], from source: SearchTextSourceContribution,
                                       batch: SearchTextBatch?, access: LibrarySearchAccess, ticket: Int,
                                       cache: SearchTextCache) async -> BatchEvent {
    let generation = cache.writeGeneration
    let start = SearchReadTiming.observeRead == nil ? nil : ContinuousClock.now
    let values: [SearchTextResult?]
    do {
      if let batch { values = try await batch(candidates.map(\.entry.file)) }
      else { values = [try await source.read(candidates[0].entry.file, access) ?? SearchTextResult(text: "")] }
    } catch { values = [] }
    return .loaded(LoadedBatch(candidates: candidates, values: values, source: source, ticket: ticket,
                               generation: generation, readTime: start?.duration(to: .now)))
  }

  private nonisolated static func match(_ batch: LoadedBatch, cache: SearchTextCache) -> [Read] {
    let observeRead = SearchReadTiming.observeRead
    let start = observeRead == nil ? nil : ContinuousClock.now
    defer { if let start, let readTime = batch.readTime { observeRead?(readTime, start.duration(to: .now)) } }
    return batch.candidates.enumerated().map { index, candidate in
      guard !Task.isCancelled, batch.values.indices.contains(index), let value = batch.values[index] else { return .none(candidate) }
      return prepare(candidate, value, source: batch.source, cache: cache, generation: batch.generation)
    }
  }

  private nonisolated static func prepare(_ candidate: Candidate, _ read: SearchTextResult, source: SearchTextSourceContribution,
                                          cache: SearchTextCache, generation: Int) -> Read {
    let prepared = SearchTextMatch.prepare(read.text)
    let match = SearchTextMatch.snippet(words: candidate.missing, text: read.text, folded: prepared.folded, normalized: true)
    if read.isComplete {
      let entry = SearchTextCache.Entry(stamp: source.stamp(candidate.entry.file), source: source.id,
        text: read.text, folded: prepared.folded, cost: prepared.cost)
      cache.store(candidate.entry.photo.id, entry, generation: generation)
    }
    return .text(candidate, match: match)
  }

  // MARK: Off the main actor

  /// Runs `work` off the main actor; cancelling the caller cancels it.
  nonisolated static func offMain<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) async throws -> Value {
    let job = Task.detached(priority: .userInitiated) { try work() }
    return try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
  }

  /// The searchable files: not archived, not a companion, no dot name, nothing in a hidden or skipped folder, each
  /// once. `fresh` are those new or changed since they were last looked at; `dropped` those gone or changed, whose
  /// earlier results no longer hold.
  nonisolated static func difference(_ files: Files, seen: [PhotoItem.ID: String]) throws
    -> (fresh: [Entry], dropped: Set<PhotoItem.ID>, stamps: [PhotoItem.ID: String]) {
    var present: [PhotoItem.ID: String] = [:], fresh: [Entry] = [], dropped = Set<PhotoItem.ID>(), folders: [String: String?] = [:]
    let root = files.root, prefix = root == "/" ? "/" : root + "/"
    var libraryFolder: URL?
    let foldedPrefix = root.isEmpty ? "" : SearchMatching.fold(prefix)
    for list in files.lists {
      try Task.checkCancellation()
      for photo in list {
        guard photo.archiveID == nil, photo.companionOwnerID == nil, photo.rootID == files.rootID,
              !photo.name.hasPrefix(".") else { continue }
        let folder: String?
        if let known = folders[photo.folderRelativePath] { folder = known } else {
          folder = Self.folder(photo.folderRelativePath, root: root, prefix: prefix, skipped: files.skipped)
          folders[photo.folderRelativePath] = folder
        }
        guard let folder, present[photo.id] == nil else { continue }
        let stamp = seen[photo.id]
        let currentStamp = photo.contentID
        present[photo.id] = currentStamp
        guard stamp != currentStamp else { continue }
        if stamp != nil { dropped.insert(photo.id) }
        let path = root.isEmpty ? photo.relativePath : folder.isEmpty ? photo.name : folder + "/" + photo.name
        let time = ChangeTracking.modificationDate(of: photo)?.timeIntervalSince1970 ?? -.infinity
        // The library's folder on this Mac, worked out once from the first file; a host's files are named by path.
        if libraryFolder == nil, photo.remote == nil { libraryFolder = PDFFileRead.place(of: photo).root }
        fresh.append(Entry(photo: photo, folder: folder, path: path, time: time,
                           prepared: photo.searchName.below(foldedPrefix: foldedPrefix),
                           file: photo.searchFile(root: libraryFolder ?? photo.url.deletingLastPathComponent())))
      }
    }
    for id in seen.keys where present[id] == nil { dropped.insert(id) }
    return (fresh, dropped, present)
  }

  /// A folder's path within the library, or nil when nothing in it is searched: outside the library, hidden,
  /// named in `SkippedFolders`, or below a folder a scan did not enter.
  nonisolated static func folder(_ folder: String, root: String, prefix: String, skipped: Set<String>) -> String? {
    var relative = folder
    if !root.isEmpty {
      if folder.isSamePath(root) { relative = "" }
      else if folder.hasPathPrefix(prefix) { relative = folder.droppingPathPrefix(prefix) }
      else { return nil }
    }
    guard !relative.isEmpty else { return "" }
    var ancestor = ""
    for part in relative.pathParts() {
      if part.hasPrefix(".") || SkippedFolders.contains(part) { return nil }
      ancestor = ancestor.isEmpty ? part : ancestor + "/" + part
      if skipped.contains(ancestor) { return nil }
    }
    return relative
  }

  /// Name matches among `entries`; text matches from text already cached; and the files whose text could supply
  /// the words their names lack but has still to be read.
  private nonisolated static func match(_ entries: ArraySlice<Entry>, query: SearchMatching.Query, sources: [SearchTextSourceContribution],
                                        cache: SearchTextCache) throws -> Chunk {
    var chunk = Chunk(nameHits: [], textHits: [], unread: [])
    for (index, entry) in entries.enumerated() {
      if index % 1_024 == 0 { try Task.checkCancellation() }
      let (name, path) = (entry.prepared.name, entry.prepared.path)
      if let tier = entry.prepared.literalTier(query) {
        chunk.nameHits.append(SearchHit(photo: entry.photo, match: .name(tier),
                                        folder: entry.folder, time: entry.time))
        continue
      }
      guard let index = sources.firstIndex(where: { $0.reads(entry.file) }) else { continue }
      let candidate = Candidate(entry: entry, missing: SearchMatching.missingWords(query, in: [name, path]), source: index)
      let source = sources[index]
      if let cached = cache.entry(entry.photo.id, stamp: source.stamp(entry.file), source: source.id) {
        // Matching may bridge and trim large strings through Foundation. Drain each
        // file's temporary objects before moving on to the next cached body.
        if let found = autoreleasepool(invoking: { cached.match(candidate.missing) }) {
          chunk.textHits.append(textHit(candidate, found))
        }
      } else {
        chunk.unread.append(candidate)
      }
    }
    return chunk
  }

  /// Two lists sorted by `order`, as one.
  private nonisolated static func merge(_ a: [SearchHit], _ b: [SearchHit], by order: (SearchHit, SearchHit) -> Bool) -> [SearchHit] {
    guard !a.isEmpty else { return b }
    guard !b.isEmpty else { return a }
    var result: [SearchHit] = [], i = 0, j = 0
    result.reserveCapacity(a.count + b.count)
    while i < a.count, j < b.count {
      if order(b[j], a[i]) { result.append(b[j]); j += 1 } else { result.append(a[i]); i += 1 }
    }
    result += a[i...]; result += b[j...]
    return result
  }
}

/// A host walk runs once per query. Already listed images can contribute extra hits as their companion text arrives.
@MainActor final class HostLibrarySearch: LibrarySearchProvider {
  private let library: RemoteReviewLibrary
  private let feature: ReaderRemoteLibraryFeature
  private let listed: FileListSearch
  private var cached: (query: String, progress: SearchProgress)?

  init(library: RemoteReviewLibrary, feature: ReaderRemoteLibraryFeature, listed: FileListSearch) {
    self.library = library
    self.feature = feature
    self.listed = listed
  }
  func reset() { cached = nil; listed.reset() }
  func filesChanged() { listed.filesChanged() }

  func search(_ query: SearchMatching.Query, publish: @escaping @MainActor (SearchProgress) -> Void) async {
    if query.isSingleASCIIAlphanumeric {
      await listed.search(query) { progress in
        var visible = progress
        visible.notice = "Type another character to search the host"
        publish(visible)
      }
      return
    }
    let host: SearchProgress
    if let cached, cached.query == query.text { host = cached.progress }
    else {
      do { host = try await feature.search(library, query: query.text) }
      catch {
        if !Task.isCancelled {
          var failed = SearchProgress()
          failed.notice = error.localizedDescription
          publish(failed)
        }
        return
      }
      guard !Task.isCancelled else { return }
      cached = (query.text, host)
    }
    publish(host)
    let ids = Set((host.nameHits + host.textHits).map(\.id))
    await listed.search(query) { listed in
      var combined = host
      combined.textHits += listed.textHits.filter { $0.photo.isMedia && !ids.contains($0.id) }
      combined.textHits.sort(by: SearchHit.textOrder)
      publish(combined)
    }
  }
}
