import Foundation

/// Cases for the shared search rule (`SearchMatching`): the Mac reader's library search and the mobile app's File Search
/// both run every case and must find exactly `expected`, best first. Within a case each expected file ranks in a
/// different tier, so the order does not depend on either app's own tie-breaks (newest first in the Mac reader, a visited
/// page's title and the shorter path on mobile).
public enum SearchRuleFixture: String, CaseIterable, Sendable {
  case tiers, everyWord, diacritics, quotes, blank

  /// What was typed.
  public var query: String {
    switch self {
    case .tiers: "CAFE"
    case .everyWord: "golden harbor"
    case .diacritics: "creme BRULEE"
    case .quotes: "\"café\""
    case .blank: "   "
    }
  }

  /// Every file's path within its library, the name being the last component.
  public var candidates: [String] {
    switch self {
    case .tiers: ["café/z", "decafeteria", "big-cafe", "cafes", "x"]
    case .everyWord: ["harbor/golden.md", "golden harbor.md", "golden.md", "notes/harbor.txt"]
    case .diacritics: ["Crème Brûlée.md", "desserts/crème.txt"]
    case .quotes: ["\"café\" notes.md", "café.md"]
    case .blank: ["anything.md"]
    }
  }

  /// The paths found, best first: the name starts with the query, a word in it does, it contains the query, and
  /// then the words spread over the name and the path.
  public var expected: [String] {
    switch self {
    case .tiers: ["cafes", "big-cafe", "decafeteria", "café/z"]
    case .everyWord: ["golden harbor.md", "harbor/golden.md"]
    case .diacritics: ["Crème Brûlée.md"]
    case .quotes: ["\"café\" notes.md"]
    case .blank: []
    }
  }
}

/// Quick Open opts into the ordered-letter ranks. Other search fields keep their literal rule.
public enum QuickOpenFixture {
  public static let cases: [(query: String, path: String, rank: Int?, marks: Set<Int>)] = [
    ("rpmd", "rpmd.md", 0, [0, 1, 2, 3]),
    ("rpmd", "réport.md", 4, [0, 2, 7, 8]),
    ("rpmd", "reports/monday", 5, [0, 2, 8, 11]),
    ("rpmd absent", "report.md", nil, [0, 2, 7, 8]),
    ("ss", "Straße", 2, [4]),
  ]
}
