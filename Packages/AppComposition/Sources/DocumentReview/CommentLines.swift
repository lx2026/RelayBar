import Foundation
import MarkdownRendering

/// Where a passage sits on the page, as the reader's page script reports it.
public struct PagePlace: Equatable, Sendable {
  /// Rendered Markdown: the lines of the positioned source covered by the blocks holding the passage's start and end.
  public var startBlock: CommentLineRange?
  public var endBlock: CommentLineRange?
  /// A plain-text page (source, text, JSON): the 1-based lines of the page's text the passage starts and ends on.
  public var textLines: CommentLineRange?
  public init(startBlock: CommentLineRange? = nil, endBlock: CommentLineRange? = nil, textLines: CommentLineRange? = nil) {
    self.startBlock = startBlock; self.endBlock = endBlock; self.textLines = textLines
  }
}

/// How the document on show was drawn.
public enum CommentPageKind: Equatable, Sendable {
  /// Rendered Markdown, with the text its block positions count lines of.
  case markdown(positioned: String)
  /// An HTML page drawn from the file's own bytes.
  case html
  /// The file's own text in a `pre`: Source, text and JSON.
  case text
}

/// Turns where a passage is on the page into lines of the file, and the other way round for choosing between repeats.
public struct CommentLineMapper: Sendable {
  public let kind: CommentPageKind
  /// The file's lines, with every line ending made "\n".
  private let lines: [Substring]
  private let normalized: String
  /// For each line of the positioned source, the file lines it came from (0-based); nil for a line the
  /// compatibility pass added.
  private let alignment: [ClosedRange<Int>?]
  /// An HTML parser drops a newline right after `<pre>`, so a plain-text page starting with one is a line short.
  private let textShift: Int

  public init(text: String, kind: CommentPageKind) {
    self.kind = kind
    normalized = MarkdownRenderer.normalizedLineEndings(text)
    lines = normalized.split(separator: "\n", omittingEmptySubsequences: false)
    textShift = normalized.hasPrefix("\n") ? 1 : 0
    if case .markdown(let positioned) = kind {
      let rendered = positioned.split(separator: "\n", omittingEmptySubsequences: false)
      alignment = LineAlignment.map(file: lines, rendered: rendered)
    } else {
      alignment = []
    }
  }

  /// The file lines of a passage, or nil when the reader cannot tell.
  public func lines(for place: PagePlace, quote: String) -> CommentLineRange? {
    switch kind {
    case .text:
      guard let page = place.textLines else { return nil }
      return clamp(CommentLineRange(start: page.start + textShift, end: page.end + textShift))
    case .html:
      return uniqueLines(of: quote)
    case .markdown:
      guard let first = place.startBlock ?? place.endBlock, let last = place.endBlock ?? place.startBlock,
            let start = fileRange(renderedLine: first.start, forward: true, within: first),
            let end = fileRange(renderedLine: last.end, forward: false, within: last) else { return uniqueLines(of: quote) }
      let block = CommentLineRange(start: start.lowerBound + 1, end: max(start.lowerBound, end.upperBound) + 1)
      return narrow(block, to: quote) ?? block
    }
  }

  /// The line on the page that corresponds to a file line: the hint the page script uses to choose between repeats.
  public func pageLine(forFileLine line: Int) -> Int? {
    switch kind {
    case .text: return max(1, line - textShift)
    case .html: return nil
    case .markdown:
      let index = line - 1
      if let exact = alignment.firstIndex(where: { $0?.contains(index) == true }) { return exact + 1 }
      return alignment.firstIndex(where: { ($0?.lowerBound ?? -1) >= index }).map { $0 + 1 }
    }
  }

  private func clamp(_ range: CommentLineRange) -> CommentLineRange? {
    guard !lines.isEmpty else { return nil }
    let start = min(max(1, range.start), lines.count)
    return CommentLineRange(start: start, end: min(max(start, range.end), lines.count))
  }

  /// The file lines a positioned-source line came from, looking inward from that end of the block when the line
  /// itself was added by the compatibility pass.
  private func fileRange(renderedLine: Int, forward: Bool, within block: CommentLineRange) -> ClosedRange<Int>? {
    let indices = forward ? Array(stride(from: renderedLine, through: block.end, by: 1))
                          : Array(stride(from: renderedLine, through: block.start, by: -1))
    for line in indices where alignment.indices.contains(line - 1) {
      if let range = alignment[line - 1] { return range }
    }
    return nil
  }

  /// Within a block's lines, the lines that hold the quote, comparing letters and digits only so that emphasis,
  /// links and soft line breaks do not matter.
  private func narrow(_ block: CommentLineRange, to quote: String) -> CommentLineRange? {
    let wanted = Array(Self.letters(quote))
    guard !wanted.isEmpty, block.start >= 1, block.end <= lines.count else { return nil }
    var text: [Character] = [], owners: [Int] = []
    for line in block.start...block.end {
      for character in Self.letters(lines[line - 1]) { text.append(character); owners.append(line) }
    }
    if let found = Self.find(wanted, in: text) {
      return CommentLineRange(start: owners[found], end: owners[found + wanted.count - 1])
    }
    // A link's address or a footnote inside the passage breaks the run; its two ends still place it.
    let size = min(12, wanted.count)
    guard let head = Self.find(Array(wanted.prefix(size)), in: text) else { return nil }
    let rest = Array(text[head...])
    guard let tail = Self.find(Array(wanted.suffix(size)), in: rest) else { return nil }
    return CommentLineRange(start: owners[head], end: owners[head + tail + size - 1])
  }

  /// The lines of the quote when it occurs exactly once in the file's text, comparing runs of white space as one space.
  public func uniqueLines(of quote: String) -> CommentLineRange? {
    let wanted = Array(Self.collapsed(quote).utf16)
    guard !wanted.isEmpty else { return nil }
    var text: [UInt16] = [], owners: [Int32] = []
    text.reserveCapacity(normalized.utf16.count)
    var line: Int32 = 1, space = false
    for unit in normalized.utf16 {
      let white = unit == 0x20 || unit == 0x0A || unit == 0x09 || unit == 0x0C || unit == 0x0D || unit == 0xA0
      if white {
        if !space, !text.isEmpty { text.append(0x20); owners.append(line) }
        space = true
      } else {
        text.append(unit); owners.append(line); space = false
      }
      if unit == 0x0A { line += 1 }
    }
    guard let first = Self.find(wanted, in: text), Self.find(wanted, in: text, from: first + 1) == nil else { return nil }
    return CommentLineRange(start: Int(owners[first]), end: Int(owners[first + wanted.count - 1]))
  }

  static func collapsed(_ text: String) -> String {
    text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
  }

  static func letters<S: StringProtocol>(_ text: S) -> [Character] {
    text.lowercased().filter { $0.isLetter || $0.isNumber }.map { $0 }
  }

  static func find<T: Equatable>(_ needle: [T], in haystack: [T], from start: Int = 0) -> Int? {
    guard !needle.isEmpty, haystack.count >= needle.count, start <= haystack.count - needle.count else { return nil }
    let first = needle[0]
    var index = start
    while index <= haystack.count - needle.count {
      if haystack[index] == first {
        var offset = 1
        while offset < needle.count, haystack[index + offset] == needle[offset] { offset += 1 }
        if offset == needle.count { return index }
      }
      index += 1
    }
    return nil
  }
}

/// Lines the compatibility pass kept are matched exactly (a patience diff); lines it rewrote are paired by their
/// letters and digits, or one for one where it rewrote as many lines as it read; the rest of a rewritten run
/// stands for the whole run.
enum LineAlignment {
  static func map(file: [Substring], rendered: [Substring]) -> [ClosedRange<Int>?] {
    var pairs: [(Int, Int)] = []
    var stack: [(Int, Int, Int, Int)] = [(0, file.count, 0, rendered.count)]
    while let (aLow, aHigh, bLow, bHigh) = stack.popLast() {
      var aStart = aLow, bStart = bLow, aEnd = aHigh, bEnd = bHigh
      while aStart < aEnd, bStart < bEnd, file[aStart] == rendered[bStart] { pairs.append((aStart, bStart)); aStart += 1; bStart += 1 }
      while aEnd > aStart, bEnd > bStart, file[aEnd - 1] == rendered[bEnd - 1] { pairs.append((aEnd - 1, bEnd - 1)); aEnd -= 1; bEnd -= 1 }
      guard aStart < aEnd, bStart < bEnd else { continue }
      let anchors = uniqueAnchors(file, aStart..<aEnd, rendered, bStart..<bEnd)
      guard !anchors.isEmpty else { continue }
      var previous = (aStart, bStart)
      for anchor in anchors {
        pairs.append(anchor)
        stack.append((previous.0, anchor.0, previous.1, anchor.1))
        previous = (anchor.0 + 1, anchor.1 + 1)
      }
      stack.append((previous.0, aEnd, previous.1, bEnd))
    }
    pairs.sort { $0.1 < $1.1 }
    var map = [ClosedRange<Int>?](repeating: nil, count: rendered.count)
    var lastA = -1, lastB = -1
    for pair in pairs + [(file.count, rendered.count)] {
      if pair.1 < rendered.count { map[pair.1] = pair.0...pair.0 }
      fillGap(&map, file: file, rendered: rendered, a: (lastA + 1)..<pair.0, b: (lastB + 1)..<pair.1)
      lastA = pair.0; lastB = pair.1
    }
    return map
  }

  /// Lines found exactly once on each side, kept in an order that rises on both (longest increasing run).
  private static func uniqueAnchors(_ a: [Substring], _ aRange: Range<Int>, _ b: [Substring], _ bRange: Range<Int>) -> [(Int, Int)] {
    var counts: [Substring: (a: Int, aIndex: Int, b: Int, bIndex: Int)] = [:]
    for index in aRange { counts[a[index], default: (0, 0, 0, 0)].a += 1; counts[a[index]]!.aIndex = index }
    for index in bRange { counts[b[index], default: (0, 0, 0, 0)].b += 1; counts[b[index]]!.bIndex = index }
    let candidates = counts.values.filter { $0.a == 1 && $0.b == 1 }.map { ($0.aIndex, $0.bIndex) }.sorted { $0.0 < $1.0 }
    guard !candidates.isEmpty else { return [] }
    // Patience sorting for the longest run whose second index rises.
    var tails: [Int] = [], previous = [Int](repeating: -1, count: candidates.count)
    for (index, candidate) in candidates.enumerated() {
      var low = 0, high = tails.count
      while low < high {
        let middle = (low + high) / 2
        if candidates[tails[middle]].1 < candidate.1 { low = middle + 1 } else { high = middle }
      }
      if low > 0 { previous[index] = tails[low - 1] }
      if low == tails.count { tails.append(index) } else { tails[low] = index }
    }
    var result: [(Int, Int)] = []
    var cursor = tails.last ?? -1
    while cursor >= 0 { result.append(candidates[cursor]); cursor = previous[cursor] }
    return result.reversed()
  }

  private static func fillGap(_ map: inout [ClosedRange<Int>?], file: [Substring], rendered: [Substring], a: Range<Int>, b: Range<Int>) {
    guard !b.isEmpty, !a.isEmpty else { return }
    // Pair similar lines where the run is small enough to compare every line with every other; what is left
    // between them is paired one for one when the counts agree.
    var matches: [(Int, Int)] = []
    if a.count * b.count <= 250_000 {
      let left = a.map { CommentLineMapper.letters(file[$0]) }, right = b.map { CommentLineMapper.letters(rendered[$0]) }
      func similar(_ x: [Character], _ y: [Character]) -> Bool {
        guard x.count >= 3, y.count >= 3 else { return false }
        return x == y || CommentLineMapper.find(x, in: y) != nil || CommentLineMapper.find(y, in: x) != nil
      }
      var table = [[Int]](repeating: [Int](repeating: 0, count: right.count + 1), count: left.count + 1)
      for i in stride(from: left.count - 1, through: 0, by: -1) {
        for j in stride(from: right.count - 1, through: 0, by: -1) {
          table[i][j] = similar(left[i], right[j]) ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
        }
      }
      var i = 0, j = 0
      while i < left.count, j < right.count {
        if similar(left[i], right[j]), table[i][j] == table[i + 1][j + 1] + 1 { matches.append((a.lowerBound + i, b.lowerBound + j)); i += 1; j += 1 }
        else if table[i + 1][j] >= table[i][j + 1] { i += 1 } else { j += 1 }
      }
    }
    var lastA = a.lowerBound - 1, lastB = b.lowerBound - 1
    for pair in matches + [(a.upperBound, b.upperBound)] {
      if pair.1 < b.upperBound { map[pair.1] = pair.0...pair.0 }
      let subA = (lastA + 1)..<pair.0, subB = (lastB + 1)..<pair.1
      if !subB.isEmpty, !subA.isEmpty {
        if subA.count == subB.count {
          for (offset, line) in subB.enumerated() { map[line] = (subA.lowerBound + offset)...(subA.lowerBound + offset) }
        } else {
          for line in subB { map[line] = subA.lowerBound...(subA.upperBound - 1) }
        }
      }
      lastA = pair.0; lastB = pair.1
    }
  }
}
