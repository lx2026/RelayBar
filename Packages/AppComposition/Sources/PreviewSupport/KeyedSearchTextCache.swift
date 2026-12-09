import Compression
import Foundation

/// What every `KeyedSearchTextCache` shares whatever its key: the hook the tests use to see where a lookup runs. A generic
/// class cannot hold a static stored value, so it lives here and each cache inherits it.
open class SearchTextCacheAccess: @unchecked Sendable {
  /// Called on every lookup and store with whether it ran on the main thread.
  @TaskLocal public static var observeAccess: (@Sendable (Bool) -> Void)?
  public init() {}
}

/// A byte-budgeted least-recently-used cache of the text search reads from files, shared by the text readers and the
/// matching jobs. RelayBar keys it by a library file's id and keeps 96 MiB; the mobile app keys it by a host path's
/// bytes and sets no bound, as its index chooses which documents it keeps. Longer texts are kept LZ4-compressed when
/// that saves space.
public final class KeyedSearchTextCache<Key: Hashable & Sendable>: SearchTextCacheAccess, @unchecked Sendable {
  public struct Entry: Sendable {
    public let stamp: String
    public let source: String
    private let original: Payload
    private let folded: Payload?
    public let cost: Int
    let ascii: Bool
    private let lowercaseOnRead: Bool

    /// `folded` and `cost` are `SearchTextMatch.prepare(text)`'s. A `compact` entry keeps a longer text
    /// LZ4-compressed and an ASCII text's folding undone until it is matched, which saves memory at the price of that
    /// work on every match. RelayBar's budgeted cache is compact; the mobile index, which matches every kept document
    /// on each typed letter, keeps texts and their folding as they are, as it did before this cache was shared.
    public init(stamp: String, source: String, text: String, folded: String, cost: Int, compact: Bool = true) {
      self.stamp = stamp; self.source = source
      original = Payload(text, compress: compact)
      let originalASCII = text.utf8.allSatisfy { $0 < 128 }
      let identical = cost == text.utf8.count && text.utf8.elementsEqual(folded.utf8)
      lowercaseOnRead = compact && originalASCII && !identical
      self.folded = identical || (compact && originalASCII) ? nil : Payload(folded, compress: compact)
      self.cost = original.cost + (self.folded?.cost ?? 0)
      ascii = folded.utf8.allSatisfy { $0 < 128 }
    }

    /// An entry for `text`, folded here.
    public init(stamp: String, source: String, text: String, compact: Bool = true) {
      let prepared = SearchTextMatch.prepare(text)
      self.init(stamp: stamp, source: source, text: text, folded: prepared.folded, cost: prepared.cost, compact: compact)
    }

    /// The text as it was read.
    public var text: String { original.string }

    /// Where `words` all occur in the text, with the snippet around the first.
    public func match(_ words: [String]) -> SearchTextMatch.Found? {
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
    init(_ text: String, compress: Bool) {
      var text = text
      guard compress, text.utf8.count >= 1_024 else { self = .plain(text); return }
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
  private var entries: [Key: Node] = [:]
  private var total = 0
  private var generation = 0
  /// Changes whenever a source's texts are dropped; a read begun before then is not stored.
  public var writeGeneration: Int { lock.withLock { generation } }
  private var misses = 0
  public var cacheMisses: Int { lock.withLock { misses } }
  private var bound: Int
  private final class Node {
    let id: Key
    let entry: Entry
    weak var older: Node?
    weak var newer: Node?
    init(_ id: Key, _ entry: Entry) { self.id = id; self.entry = entry }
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
  /// RelayBar's bound, 96 MiB, unless another is given.
  public init(limit: Int = 96 << 20) { bound = limit }

  /// The text cached for a file, if it was read under this stamp from this source.
  public func entry(_ id: Key, stamp: String, source: String) -> Entry? {
    Self.observeAccess?(Thread.isMainThread)
    return lock.withLock {
      guard let node = entries[id], node.entry.stamp == stamp, node.entry.source == source else { misses += 1; return nil }
      touch(node)
      return node.entry
    }
  }
  /// Keeps `entry` for `id` in place of what it had, unless the sources' texts were dropped since `expected` or, when
  /// `unlessCancelled`, the calling task is cancelled. Text longer than the whole bound is never kept.
  public func store(_ id: Key, _ entry: Entry, generation expected: Int? = nil, unlessCancelled: Bool = true) {
    Self.observeAccess?(Thread.isMainThread)
    lock.withLock {
      guard !unlessCancelled || !Task.isCancelled, expected == nil || expected == generation else { return }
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
  /// Drops the text held for `id`, without counting as a drop of a source.
  public func remove(_ id: Key) { lock.withLock { if let node = entries[id] { remove(node) } } }
  /// Drops the texts `drop` picks, without counting as a drop of a source.
  public func removeAll(where drop: (Key, Entry) -> Bool) {
    lock.withLock { for node in Array(entries.values) where drop(node.id, node.entry) { remove(node) } }
  }
  /// Every text held, without changing which was used last.
  public var snapshot: [(key: Key, entry: Entry)] { lock.withLock { entries.map { ($0.key, $0.value.entry) } } }
  /// The entry held for `id` whatever its stamp, without changing which was used last.
  public func peek(_ id: Key) -> Entry? { lock.withLock { entries[id]?.entry } }
  /// The stamp a file's cached text was read under, for the tests.
  public func stamp(of id: Key) -> String? { lock.withLock { entries[id]?.entry.stamp } }
  /// How many texts a source gave are kept, for the tests.
  public func count(from source: String) -> Int { lock.withLock { entries.values.filter { $0.entry.source == source }.count } }
}
