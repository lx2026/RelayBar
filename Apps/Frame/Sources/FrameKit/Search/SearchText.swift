import Foundation
import os
import Compression
import PreviewSupport

/// Which files a text source reads and what changes when their text can have changed. Pure and sendable, so the
/// matching that runs off the main actor can ask it.
public struct SearchTextRule: Sendable {
  /// Names the source; each cached text remembers the source it came from.
  public let source: String
  public let reads: @Sendable (PhotoItem) -> Bool
  /// Differs whenever the file, or anything its text comes from, has changed.
  public let stamp: @Sendable (PhotoItem) -> String
  public init(source: String, reads: @escaping @Sendable (PhotoItem) -> Bool, stamp: @escaping @Sendable (PhotoItem) -> String) {
    self.source = source; self.reads = reads; self.stamp = stamp
  }
}

/// What a source read for one file. Text that could only be read in part is matched but not cached, so it is read
/// again next time.
public struct SearchTextRead: Sendable {
  public let text: String
  public let isComplete: Bool
  public init(text: String, isComplete: Bool = true) { self.text = text; self.isComplete = isComplete }
}

/// Text search can read for some files, besides their names. Core search reads Markdown and plain text; the Prompt
/// Search plugin adds an image's companions and PNG text. A source is a feature's object: its reads are owned work,
/// joined before the feature finishes unloading, and a read after withdrawal throws.
@MainActor public protocol LibrarySearchTextSource: AnyObject, Sendable {
  var isActive: Bool { get }
  var rule: SearchTextRule { get }
  /// Reads one file's text. Nil when it has none to search, such as a file too large or not text.
  func read(_ photo: PhotoItem) async throws -> SearchTextRead?
}

typealias SearchBatchReader = @MainActor @Sendable ([PhotoItem]) async throws -> [SearchTextRead?]

/// Local sources borrow the active root once for several files. A missing element is a
/// failed read; successful files without searchable text return an empty string.
@MainActor protocol BatchedSearchTextSource: LibrarySearchTextSource {
  var supportsBatches: Bool { get }
  func makeBatchReader() -> SearchBatchReader
  func readBatch(_ photos: [PhotoItem]) async throws -> [SearchTextRead?]
}

extension BatchedSearchTextSource {
  func makeBatchReader() -> SearchBatchReader { { try await self.readBatch($0) } }
}

/// A byte-budgeted least-recently-used cache shared by the text readers and matching jobs.
public final class SearchTextCache: @unchecked Sendable {
  struct Entry: Sendable {
    let stamp: String
    let source: String
    private let original: Payload
    private let folded: Payload?
    let cost: Int
    let ascii: Bool
    private let lowercaseOnRead: Bool

    init(stamp: String, source: String, text: String, folded: String, cost: Int) {
      self.stamp = stamp; self.source = source
      original = Payload(text)
      let originalASCII = text.utf8.allSatisfy { $0 < 128 }
      let identical = cost == text.utf8.count && text.utf8.elementsEqual(folded.utf8)
      lowercaseOnRead = originalASCII && !identical
      self.folded = originalASCII || identical ? nil : Payload(folded)
      self.cost = original.cost + (self.folded?.cost ?? 0)
      ascii = folded.utf8.allSatisfy { $0 < 128 }
    }

    func match(_ words: [String]) -> SearchTextMatch.Found? {
      let stored = (folded ?? original).string
      let searchable = lowercaseOnRead ? stored.lowercased() : stored
      return SearchTextMatch.snippet(words: words, text: folded == nil ? stored : original.string,
                                     folded: searchable, ascii: ascii, normalized: true)
    }
  }

  /// A library's PNG and sidecar text shares the budget with its documents.
  /// Compress longer strings only when this saves space.
  private enum Payload: Sendable {
    case plain(String)
    case compressed(Data, length: Int)
    init(_ text: String) {
      var text = text
      guard text.utf8.count >= 1_024 else { self = .plain(text); return }
      let length = text.utf8.count
      var bytes = Data(count: length / 2)
      let size = text.withUTF8 { source in
        bytes.withUnsafeMutableBytes { target in
          compression_encode_buffer(target.bindMemory(to: UInt8.self).baseAddress!, target.count,
                                    source.baseAddress!, source.count, nil, COMPRESSION_LZ4)
        }
      }
      if size > 0 {
        self = .compressed(Data(bytes.prefix(size)), length: length)
      } else { self = .plain(text) }
    }
    var cost: Int {
      switch self { case .plain(let text): text.utf8.count; case .compressed(let data, _): data.count }
    }
    var string: String {
      switch self {
      case .plain(let text): return text
      case .compressed(let data, let length):
        return String(unsafeUninitializedCapacity: length) { destination in
          data.withUnsafeBytes { source in
            compression_decode_buffer(destination.baseAddress!, length, source.bindMemory(to: UInt8.self).baseAddress!,
                                      source.count, nil, COMPRESSION_LZ4)
          }
        }
      }
    }
  }

  private let lock = NSLock()
  private var entries: [PhotoItem.ID: Node] = [:]
  private var total = 0
  @TaskLocal static var observeAccess: (@Sendable (Bool) -> Void)?
  private var generation = 0
  var writeGeneration: Int { lock.withLock { generation } }
  private var misses = 0
  var cacheMisses: Int { lock.withLock { misses } }
  private var bound = 96 << 20
  private final class Node {
    let id: PhotoItem.ID
    let entry: Entry
    weak var older: Node?
    weak var newer: Node?
    init(_ id: PhotoItem.ID, _ entry: Entry) { self.id = id; self.entry = entry }
  }
  private var oldest: Node?, newest: Node?
  private func unlink(_ node: Node) {
    if oldest === node { oldest = node.newer }
    if newest === node { newest = node.older }
    node.older?.newer = node.newer
    node.newer?.older = node.older
    node.older = nil
    node.newer = nil
  }
  private func touch(_ node: Node) {
    if newest === node { return }
    unlink(node)
    node.older = newest
    newest?.newer = node
    newest = node
    if oldest == nil { oldest = node }
  }
  private func remove(_ node: Node) {
    unlink(node)
    entries[node.id] = nil
    total -= node.entry.cost
  }
  private func trim() {
    while total > bound, let oldest { remove(oldest) }
  }
  /// The most UTF-8 bytes the cache holds, counting each text and its folded copy.
  public var limit: Int {
    get { lock.withLock { bound } }
    set { lock.withLock { bound = max(0, newValue); trim() } }
  }
  /// The UTF-8 bytes it holds now.
  public var cost: Int { lock.withLock { total } }
  public var count: Int { lock.withLock { entries.count } }
  public init() {}

  /// The text cached for a file, if it was read under this stamp from this source.
  func entry(_ id: PhotoItem.ID, stamp: String, source: String) -> Entry? {
    Self.observeAccess?(Thread.isMainThread)
    return lock.withLock {
      guard let node = entries[id], node.entry.stamp == stamp, node.entry.source == source else { misses += 1; return nil }
      touch(node)
      return node.entry
    }
  }
  func store(_ id: PhotoItem.ID, _ entry: Entry, generation expected: Int? = nil) {
    Self.observeAccess?(Thread.isMainThread)
    lock.withLock {
      guard !Task.isCancelled, expected == nil || expected == generation else { return }
      if let existing = entries[id] { remove(existing) }
      guard entry.cost <= bound else { return }
      let node = Node(id, entry)
      entries[id] = node
      touch(node)
      total += entry.cost
      trim()
    }
  }
  /// Drops every text a source gave, as when its plugin is switched off.
  public func removeAll(from source: String) {
    lock.withLock {
      generation += 1
      for node in entries.values where node.entry.source == source { remove(node) }
    }
  }
  public func removeAll() { lock.withLock { generation += 1; while let oldest { remove(oldest) } } }
  /// The stamp a file's cached text was read under, for the tests.
  func stamp(of id: PhotoItem.ID) -> String? { lock.withLock { entries[id]?.entry.stamp } }
  /// How many texts a source gave are kept, for the tests.
  func count(from source: String) -> Int { lock.withLock { entries.values.filter { $0.entry.source == source }.count } }
}

/// The release probe sums elapsed worker time. Detached file jobs explicitly inherit the observer.
enum SearchReadTiming {
  @TaskLocal static var observe: (@Sendable (String, Duration) -> Void)?
  /// Reports the time spent reading a batch and matching its text.
  @TaskLocal static var observeRead: (@Sendable (Duration, Duration) -> Void)?
  static func start() -> ContinuousClock.Instant? { observe == nil ? nil : .now }
  static func end(_ name: String, _ start: ContinuousClock.Instant?) {
    if let start { observe?(name, start.duration(to: .now)) }
  }
  static func measure<T>(_ name: String, _ body: () throws -> T) rethrows -> T {
    let start = start()
    defer { end(name, start) }
    return try body()
  }
}

/// A document open goes straight to its reader. Search workers park between files until
/// the open finishes or is superseded, without holding the main actor or the root owner.
final class SearchReadPriority: Sendable {
  @TaskLocal static var current: SearchReadPriority?
  private let opening = OSAllocatedUnfairLock(initialState: false)
  func setOpening(_ value: Bool) { opening.withLock { $0 = value } }
  func waitForDocument() async throws {
    while opening.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(2)) }
  }
}
