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

/// The library's search text cache, keyed by file. One copy in `PreviewSupport` serves both apps.
public typealias SearchTextCache = KeyedSearchTextCache<PhotoItem.ID>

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
