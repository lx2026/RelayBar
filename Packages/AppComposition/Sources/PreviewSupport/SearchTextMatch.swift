import Foundation

/// Finding the query in a file's text and the line it is first found on.
public enum SearchTextMatch {
  public static let extensions = PreviewFileTypes.markdown.union(["txt", "text"])
  public struct Found: Sendable, Equatable {
    public let snippet: String
    public let line: Int
  }

  /// The folded copy of `text`, and what it costs the cache.
  public static func prepare(_ text: String) -> (folded: String, cost: Int) {
    var folded = SearchMatching.fold(text)
    if !folded.utf8.allSatisfy({ $0 < 128 }) { folded = folded.decomposedStringWithCanonicalMapping }
    folded.makeContiguousUTF8()
    if folded.utf8.elementsEqual(text.utf8) { return (text, text.utf8.count) }
    return (folded, text.utf8.count + folded.utf8.count)
  }

  /// When every one of `words` is in `folded`: the first line holding any of them, trimmed around it, and that
  /// line's number. Words never contain a line break, so a line holds a word only if the text does.
  public static func snippet(words: [String], text: @autoclosure () -> String, folded: String, ascii: Bool = false, normalized: Bool = false) -> Found? {
    // In decomposed text an ASCII word must occur as bytes. A non-ASCII neighbour can
    // affect a match boundary, in which case Foundation resolves the original rule.
    if ascii || normalized && words.allSatisfy({ $0.utf8.allSatisfy { $0 < 128 } }) {
      var needsUnicodeComparison = false
      var bytes = folded
      let offset: Int? = bytes.withUTF8 { haystack in
        guard let base = haystack.baseAddress else { return nil }
        var first = Int.max
        for var word in words {
          let found = word.withUTF8 { needle -> Int? in
            guard let start = needle.baseAddress,
                  let hit = memmem(base, haystack.count, start, needle.count) else { return nil }
            return UnsafeRawPointer(base).distance(to: hit)
          }
          guard let found else { return nil }
          let end = found + word.utf8.count
          if !ascii && ((end < haystack.count && haystack[end] >= 128) || (found > 0 && haystack[found - 1] >= 128)) {
            needsUnicodeComparison = true
          }
          first = min(first, found)
        }
        return first == Int.max ? nil : first
      }
      guard let offset else { return nil }
      if !needsUnicodeComparison {
        let index = folded.utf8.prefix(offset).reduce(0) { $1 == 10 ? $0 + 1 : $0 }
        return Found(snippet: trim(line(index, of: text()), around: words), line: index + 1)
      }
    }
    var first: String.Index?
    for word in words {
      guard let range = folded.range(of: word) else { return nil }
      if first.map({ range.lowerBound < $0 }) ?? true { first = range.lowerBound }
    }
    guard let first else { return nil }
    let index = folded.utf8[..<first].reduce(0) { $1 == UInt8(ascii: "\n") ? $0 + 1 : $0 }
    let line = Self.line(index, of: text())
    return Found(snippet: trim(line, around: words), line: index + 1)
  }

  /// The line at `index`, counted from 0, without its line break. Counted in bytes, as the folded copy's lines were.
  private static func line(_ index: Int, of text: String) -> Substring {
    let bytes = text.utf8, newline = UInt8(ascii: "\n")
    var start = bytes.startIndex, remaining = index
    while remaining > 0, let next = bytes[start...].firstIndex(of: newline) {
      start = bytes.index(after: next); remaining -= 1
    }
    let end = bytes[start...].firstIndex(of: newline) ?? bytes.endIndex
    var line = Substring(String(decoding: bytes[start..<end], as: UTF8.self))
    if line.hasSuffix("\r") { line = line.dropLast() }
    return line
  }

  /// At most about 120 characters of `line`. When the first word found in it is further in than `lead` characters,
  /// the snippet starts at a word shortly before it, so a narrow column still shows the match.
  public static func trim(_ line: Substring, around words: [String], width: Int = 120, lead: Int = 18) -> String {
    let line = line.trimmingCharacters(in: .whitespaces)
    let hit = words.compactMap { line.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive])?.lowerBound }.min()
    var start = line.startIndex
    if let hit, line.distance(from: line.startIndex, to: hit) > lead {
      start = line.index(hit, offsetBy: -lead)
      // Start at a word, not inside one.
      if let space = line[start..<hit].firstIndex(where: \.isWhitespace) { start = line.index(after: space) }
    }
    let end = line.index(start, offsetBy: width, limitedBy: line.endIndex) ?? line.endIndex
    return (start == line.startIndex ? "" : "…") + String(line[start..<end]) + (end == line.endIndex ? "" : "…")
  }
}
