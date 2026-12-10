import Foundation
import ReaderCore
import PreviewSupport

/// One file a library search found.
public struct SearchHit: Identifiable, Equatable, Sendable {
  public enum Match: Equatable, Sendable {
    /// Every word is in the file's name or its path within the library, ranked by the shared rule.
    case name(SearchMatching.Tier)
    /// At least one word is only in the file's text: the first line holding one, trimmed around it, and that
    /// line's number, counted from 1.
    case text(snippet: String, line: Int)
  }

  public let photo: PhotoItem
  public let match: Match
  /// The folder's path within the library; empty at its top level.
  public let folder: String
  /// The file's modification time, newest first within a rank.
  let time: Double
  public var id: PhotoItem.ID { photo.id }
  public var isTextMatch: Bool { if case .text = match { return true }; return false }

  init(photo: PhotoItem, match: Match, folder: String, time: Double) {
    self.photo = photo; self.match = match; self.folder = folder; self.time = time
  }
  /// The same hit for the file as the list shows it.
  func showing(_ photo: PhotoItem) -> SearchHit { SearchHit(photo: photo, match: match, folder: folder, time: time) }

  /// Name matches in rank order, newest first within a rank, then by name; `textOrder` for text matches.
  static func nameOrder(_ a: SearchHit, _ b: SearchHit) -> Bool {
    if case .name(let left) = a.match, case .name(let right) = b.match, left != right { return left < right }
    return textOrder(a, b)
  }
  /// Newest first, then by name, then by path, so the order never depends on how the files were found.
  static func textOrder(_ a: SearchHit, _ b: SearchHit) -> Bool {
    if a.time != b.time { return a.time > b.time }
    switch a.photo.name.localizedStandardCompare(b.photo.name) {
    case .orderedAscending: return true
    case .orderedDescending: return false
    case .orderedSame: return a.photo.relativePath < b.photo.relativePath
    }
  }
}

/// What a search has found so far.
public struct SearchProgress: Equatable, Sendable {
  /// Name matches, best first.
  public var nameHits: [SearchHit] = [] { didSet { formatCounts = nil } }
  /// Text matches, newest first; they come after every name match.
  public var textHits: [SearchHit] = [] { didSet { formatCounts = nil } }
  /// Local matching maintains these totals as hits arrive. A provider replacing either list invalidates them.
  var formatCounts: [KindFacts: Int]?
  /// Files whose names, and text where search reads it, have been looked at.
  public var covered = 0
  /// Files the library is known to hold now.
  public var total = 0
  /// True once every known file has been looked at.
  public var notice: String?
  public var isComplete = false
  public var count: Int { nameHits.count + textHits.count }
  func sharesRows(with other: Self) -> Bool {
    func same(_ lhs: [SearchHit], _ rhs: [SearchHit]) -> Bool {
      lhs.count == rhs.count && lhs.withUnsafeBufferPointer { a in
        rhs.withUnsafeBufferPointer { b in a.baseAddress == b.baseAddress }
      }
    }
    return same(nameHits, other.nameHits) && same(textHits, other.textHits)
  }
  public init() {}
}

/// The search behind the library column's field, as the views see it.
public struct LibrarySearchStatus: Equatable, Sendable {
  public enum Phase: Equatable, Sendable {
    /// No query.
    case idle
    /// A query was typed and its search starts 200 ms after the last change.
    case waiting
    /// Looking at names or reading text.
    case searching
    /// Everything known has been looked at. A library that is still being read widens the result as it arrives.
    case finished
  }
  /// What was typed. Not empty while a search is active.
  public internal(set) var query = ""
  public internal(set) var phase: Phase = .idle
  /// The latest result; it can belong to the previous query until the new one's first result arrives.
  public internal(set) var progress = SearchProgress()
  public var isActive: Bool { !query.isEmpty }
  public init() {}
}

/// What the document on show marks while a search is active and the file is one of its text matches.
public struct SearchMarks: Equatable, Sendable {
  /// The query's words as typed; the page marks them ignoring case and diacritics.
  public let words: [String]
  /// The line, counted from 1, of the file's first match; the page opens scrolled to it.
  public let line: Int
}

/// What the line above the results says.
public struct SearchSummary: Equatable, Sendable {
  /// The count, "Searching…" with the files covered so far, or "No results".
  public let line: String
  /// What was not searched: folders a scan skipped or could not read, a limit, a stopped scan, or in a remote
  /// library that only names in the folders opened so far are searched.
  public let notices: [String]
  /// Under the list, when more results exist than it shows.
  public let more: String?
}
