import Foundation

/// The one rule for finding files by what was typed, used by the Mac reader's library search and the mobile app's File
/// Search. Case and diacritics are folded, the query is split on white space and every word must appear in one of
/// the fields searched; quotes and other punctuation are ordinary characters. A name match is also ranked by how
/// the whole query meets the name.
public enum SearchMatching {
  #if DEBUG
  @TaskLocal public static var didFold: (@Sendable () -> Void)?
  #endif
  /// Folds case and diacritics, the same way for the query and for everything it is compared with.
  public static func fold(_ value: String) -> String {
    #if DEBUG
    didFold?()
    #endif
    if value.utf8.allSatisfy({ $0 < 128 }) { return value.lowercased() }
    return value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
  }

  /// A query ready to match: its folded, trimmed text and that text's words. Nil when nothing but white space was typed.
  public struct Query: Equatable, Sendable {
    /// The whole query, folded and trimmed; the ranking compares this with names.
    public let text: String
    /// The words of `text`, in the order typed.
    fileprivate let ascii: Bool
    fileprivate let mask: UInt64
    public let words: [String]
    public let isSingleASCIIAlphanumeric: Bool
    public init?(_ typed: String) {
      let text = SearchMatching.fold(typed).trimmingCharacters(in: .whitespacesAndNewlines)
      let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
      guard !words.isEmpty else { return nil }
      let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
      isSingleASCIIAlphanumeric = trimmed.utf8.count == 1 && trimmed.first.map { $0.isLetter || $0.isNumber } == true
      self.text = text
      ascii = text.utf8.allSatisfy { $0 < 128 }
      mask = !ascii ? 0 : words.reduce(0) { $0 | SearchMatching.mask($1) }
      self.words = words
    }
  }

  /// How a name match ranks, best first.
  public enum Tier: Int, Comparable, Sendable {
    /// A name starts with the whole query.
    case namePrefix
    /// A word inside a name starts with it.
    case wordPrefix
    /// A name contains it.
    case contains
    /// The words are found only across the names and the path.
    case path

    public static func < (lhs: Tier, rhs: Tier) -> Bool { lhs.rawValue < rhs.rawValue }
  }

  /// True when every word of `query` is in the folded `path` or one of the folded `names`.
  public static func matches(_ query: Query, path: String, names: [String]) -> Bool {
    query.words.allSatisfy { word in path.contains(word) || names.contains(where: { $0.contains(word) }) }
  }

  /// The words of `query` that are in none of the folded `fields`.
  public static func missingWords(_ query: Query, in fields: [String]) -> [String] {
    query.words.filter { word in !fields.contains(where: { $0.contains(word) }) }
  }

  /// The rank of a match among the folded `names`.
  public static func tier(_ query: Query, names: [String]) -> Tier {
    let text = query.text
    if names.contains(where: { $0.hasPrefix(text) }) { return .namePrefix }
    if names.contains(where: { name in
      var startOfWord = true
      for index in name.indices {
        if startOfWord && name[index...].hasPrefix(text) { return true }
        startOfWord = !name[index].isLetter && !name[index].isNumber
      }
      return false
    }) {
      return .wordPrefix
    }
    if names.contains(where: { $0.contains(text) }) { return .contains }
    return .path
  }
}

extension SearchMatching {
  /// Tie breaks shared by the quick file pickers on Mac, iPhone and iPad.
  public static func order(tier: Int, recent: Int, title: String, modified: Double, path: String)
    -> (Int, Int, Int, Double, String) {
    (tier, recent, title.count, -modified, path)
  }

  /// Quick Open opts into two further ranks, after the four literal ranks.
  public static func quickRank(_ query: Query, name: String, path: String) -> Int? {
    Candidate(name: name, path: path).quickRank(query)
  }

  /// The first of the two letters-in-order ranks `quickRank` adds.
  public static let lettersInOrder = 4
  /// How many names that contain the typed text make letters-in-order matches unwanted.
  public static let enoughContaining = 5

  /// The quick pickers' list for what was typed: matches whose rank says a name holds only the typed letters in order
  /// are kept only while fewer than `enoughContaining` names contain the text. Everything else keeps its place.
  public static func quickMatches<Item>(_ items: [Item], rank: (Item) -> Int) -> [Item] {
    let containing = items.count { rank($0) <= Tier.contains.rawValue }
    guard containing >= enoughContaining else { return items }
    return items.filter { !(lettersInOrder...lettersInOrder + 1).contains(rank($0)) }
  }

  private static func mask(_ value: String) -> UInt64 {
    value.utf8.reduce(0) { $0 | (UInt64(1) << ($1 & 63)) }
  }

  /// A listing prepares these fields once. A missing byte rules out both literal and
  /// letters-in-order matches on ASCII candidates. Unicode keeps Character matching.
  public struct Candidate: Hashable, Sendable {
    public let name: String
    public let path: String
    private let mask: UInt64
    private let nameMarks: EmphasisMap?
    private let pathMarks: EmphasisMap?
    public init(name: String, path: String) {
      nameMarks = name.utf8.allSatisfy { $0 < 128 } ? nil : EmphasisMap(name)
      pathMarks = path.utf8.allSatisfy { $0 < 128 } ? nil : EmphasisMap(path)
      self.name = fold(name)
      self.path = name == path ? self.name : fold(path)
      if self.name.utf8.allSatisfy({ $0 < 128 }) && self.path.utf8.allSatisfy({ $0 < 128 }) {
        mask = SearchMatching.mask(self.path) | SearchMatching.mask(self.name)
      } else { mask = .max }
    }

    /// A host listing carries absolute paths. Strip its already-folded root before ranking.
    public func below(foldedPrefix: String) -> Self {
      // Cut by byte: a mark straight after the root's last "/" joins it as one character and stays with the name.
      guard !foldedPrefix.isEmpty, path.utf8.starts(with: foldedPrefix.utf8) else { return self }
      let relative = String(decoding: path.utf8.dropFirst(foldedPrefix.utf8.count), as: UTF8.self)
      // Where the cut splits a character, the emphasis falls back to the folded letters.
      return Self(name: name, path: relative, mask: mask, nameMarks: nameMarks,
                  pathMarks: path.hasPrefix(foldedPrefix) ? pathMarks?.dropping(foldedPrefix.count) : nil)
    }
    private init(name: String, path: String, mask: UInt64, nameMarks: EmphasisMap?, pathMarks: EmphasisMap?) {
      self.nameMarks = nameMarks; self.pathMarks = pathMarks
      self.name = name; self.path = path; self.mask = mask
    }

    public func emphasis(_ query: Query, inName: Bool) -> Set<Int> {
      if let marks = inName ? nameMarks : pathMarks { return marks.match(query) }
      return SearchMatching.offsets(query, letters: Array(inName ? name : path), offsets: nil)
    }

    public func literalTier(_ query: Query) -> Tier? {
      guard mask & query.mask == query.mask else { return nil }
      if mask != .max && query.ascii {
        guard query.words.allSatisfy({ Self.contains(path, word: $0) || Self.contains(name, word: $0) }) else { return nil }
        if name.hasPrefix(query.text) { return .namePrefix }
        guard Self.contains(name, word: query.text) else { return .path }
        return tier(query, names: [name])
      }
      guard matches(query, path: path, names: [name]) else { return nil }
      return tier(query, names: [name])
    }

    private static func contains(_ field: String, word: String) -> Bool {
      var field = field, word = word
      return field.withUTF8 { haystack in
        word.withUTF8 { needle in
          guard haystack.count >= needle.count, let base = haystack.baseAddress, let term = needle.baseAddress else { return false }
          return memmem(base, haystack.count, term, needle.count) != nil
        }
      }
    }

    public func quickRank(_ query: Query) -> Int? {
      guard mask & query.mask == query.mask else { return nil }
      if let literal = literalTier(query) { return literal.rawValue }
      if mask != .max && query.ascii {
        func ordered(_ word: String, in field: String) -> Bool {
          var word = word, field = field
          return field.withUTF8 { bytes in
            word.withUTF8 { needle in
              var index = 0
              for byte in bytes where byte == needle[index] {
                index += 1
                if index == needle.count { return true }
              }
              return false
            }
          }
        }
        if query.words.allSatisfy({ ordered($0, in: name) }) { return 4 }
        return query.words.allSatisfy { ordered($0, in: path) } ? 5 : nil
      }
      if query.words.allSatisfy({ inOrder($0, in: name) }) { return 4 }
      return query.words.allSatisfy { inOrder($0, in: path) } ? 5 : nil
    }
  }

  private static func inOrder(_ word: String, in text: String) -> Bool {
    var remaining = word[...]
    for letter in text where remaining.first == letter {
      remaining.removeFirst()
      if remaining.isEmpty { return true }
    }
    return false
  }

  /// Original character offsets for painting the visible rows. Folding can expand a single character.
  public static func emphasis(_ query: Query, in original: String) -> Set<Int> {
    EmphasisMap(original).match(query)
  }

  private struct EmphasisMap: Hashable, Sendable {
    var letters: [Character] = []
    var offsets: [Int] = []
    init(_ original: String) {
      for (offset, character) in original.enumerated() {
        for letter in fold(String(character)) { letters.append(letter); offsets.append(offset) }
      }
    }
    func match(_ query: Query) -> Set<Int> {
      SearchMatching.offsets(query, letters: letters, offsets: offsets)
    }
    func dropping(_ count: Int) -> Self {
      var relative = self
      guard count > 0, count <= offsets.count else { return self }
      let first = offsets[count - 1] + 1
      relative.letters = Array(letters.dropFirst(count))
      relative.offsets = offsets.dropFirst(count).map { $0 - first }
      return relative
    }
  }

  private static func offsets(_ query: Query, letters: [Character], offsets: [Int]?) -> Set<Int> {
    var result = Set<Int>()
    for word in query.words {
      let needle = Array(word)
      guard needle.count <= letters.count else { continue }
      if let start = (0...(letters.count - needle.count)).first(where: { letters[$0...].starts(with: needle) }) {
        for index in start..<start + needle.count { result.insert(offsets?[index] ?? index) }
      } else {
        var matched: [Int] = []
        for (index, letter) in letters.enumerated() where letter == needle[matched.count] {
          matched.append(offsets?[index] ?? index)
          if matched.count == needle.count { result.formUnion(matched); break }
        }
      }
    }
    return result
  }
}
