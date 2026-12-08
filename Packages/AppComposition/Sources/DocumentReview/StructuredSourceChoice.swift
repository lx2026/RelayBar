import Foundation
import MarkdownRendering

extension StructuredPreview {
  /// True when a table or notebook that renders should open as its own text, in Source: one of its open comments is
  /// found in the file's text but its passage is not on the rendered page, so in Rendered it would read "Passage
  /// changed". A comment found in neither, a resolved one, or a file the page does not render changes nothing.
  ///
  /// The reader decides this before the page is drawn, from the file and its comments alone, by finding each passage as
  /// the reader's page script does (`CommentsScript`), in the text each page reads as. A table's rendered text is known
  /// exactly. A notebook's is taken as the text of its cells and outputs, which holds Markdown's marks the rendered
  /// page leaves out; a passage that relies on them opens rendered and reads "Passage changed" there, as in Markdown.
  ///
  /// `text` is the file's text as the app's text view shows it.
  public static func opensAsText(_ data: Data, extension ext: String, text: String, comments: [ReaderComment]) -> Bool {
    let open = comments.filter { $0.status == .open && !$0.quote.exact.isEmpty }
    guard !open.isEmpty else { return false }
    let kind = ext.lowercased()
    let rendered: PageText
    var table = false
    if kind == "csv" || kind == "tsv" {
      guard let rows = try? tableRows(data, delimiter: kind == "tsv" ? "\t" : ",") else { return false }
      rendered = PageText(blocks: rows.joined().map { ($0.text, .fixed($0.lines)) })
      table = true
    } else if kind == "ipynb" {
      guard (try? notebook(data)) != nil, let blocks = notebookText(data) else { return false }
      rendered = PageText(blocks: blocks.map { ($0, .none) })
    } else {
      return false
    }
    let normalized = MarkdownRenderer.normalizedLineEndings(text)
    let pre = normalized.hasPrefix("\n") ? String(normalized.dropFirst()) : normalized
    let source = PageText(blocks: [(pre, .counted)])
    let sourceLines = CommentLineMapper(text: text, kind: .text)
    let lineCount = normalized.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
    for comment in open {
      let inSource = source.find(Anchor(comment, shown: .source, hint: comment.lines.flatMap { sourceLines.pageLine(forFileLine: $0.start) }))
      guard inSource >= 0 else { continue }
      let found: Bool
      if table {
        let hint = comment.lines.map(\.start).flatMap { $0 <= lineCount ? $0 : nil }
        found = rendered.find(Anchor(comment, shown: .rendered, hint: hint)) >= 0
      } else {
        found = rendered.contains(comment.quote.exact)
      }
      if !found { return true }
    }
    return false
  }

  /// A notebook's text as blocks: each Markdown cell's source, each code cell's language and source, each output's
  /// text, each raw cell's source.
  private static func notebookText(_ data: Data) -> [String]? {
    guard let book = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let cells = book["cells"] as? [[String: Any]] else { return nil }
    func string(_ value: Any?) -> String { value as? String ?? (value as? [String])?.joined() ?? "" }
    let info = (book["metadata"] as? [String: Any])?["language_info"] as? [String: Any]
    let language = (info?["name"] as? String ?? "python").filter { $0.isLetter || $0.isNumber }
    var blocks: [String] = []
    for cell in cells {
      let source = string(cell["source"])
      if cell["cell_type"] as? String == "code" {
        blocks += [language.isEmpty ? "plain text" : language.lowercased(), source]
        for output in cell["outputs"] as? [[String: Any]] ?? [] {
          let mime = output["data"] as? [String: Any]
          if ["image/png", "image/jpeg"].contains(where: { mime?[$0] != nil }) { continue }
          blocks.append(string(output["text"] ?? mime?["text/plain"] ?? output["traceback"]))
        }
      } else {
        blocks.append(source)
      }
    }
    return blocks
  }

  /// What the page script is given to find a comment, as `CommentPageReport.anchor` builds it.
  struct Anchor {
    var exact: String
    var prefix: String
    var suffix: String
    var strict: Bool
    var at: [Int]?
    var hint: Int?
    init(_ comment: ReaderComment, shown: CommentView, hint: Int?) {
      exact = comment.quote.exact; prefix = comment.quote.prefix; suffix = comment.quote.suffix
      strict = comment.view == shown
      at = comment.view == shown ? comment.position?.values : nil
      self.hint = hint
    }
  }

  /// A page's text as the reader's page script reads it (`DocumentPageText`): every run of white space one space, a
  /// space between blocks, in UTF-16; with the lines each character's block reports.
  struct PageText {
    enum Lines {
      /// The block's file lines, from its `data-sourcepos`.
      case fixed(ClosedRange<Int>)
      /// A plain-text page's `pre`: the line of the `pre`'s text each character is on.
      case counted
      case none
    }
    private(set) var text: [UInt16] = []
    private(set) var owners: [ClosedRange<Int>?] = []
    /// True for a plain-text page, whose script reports a line number rather than a block's lines.
    private var plain = false

    static func white(_ unit: UInt16) -> Bool {
      unit == 32 || unit == 10 || unit == 9 || unit == 12 || unit == 13 || unit == 160
    }

    init(blocks: [(String, Lines)]) {
      var lastSpace = true
      var lastBlock = -1
      for (index, block) in blocks.enumerated() where !block.0.isEmpty {
        var line = 1
        func owner() -> ClosedRange<Int>? {
          switch block.1 {
          case .fixed(let lines): return lines
          case .counted: return line...line
          case .none: return nil
          }
        }
        if case .counted = block.1 { plain = true }
        if index != lastBlock, !lastSpace { text.append(32); owners.append(owner()); lastSpace = true }
        lastBlock = index
        for unit in block.0.utf16 {
          if Self.white(unit) {
            if !lastSpace { text.append(32); owners.append(owner()); lastSpace = true }
          } else {
            text.append(unit); owners.append(owner()); lastSpace = false
          }
          if unit == 10 { line += 1 }
        }
      }
    }

    static func collapse(_ value: String) -> [UInt16] {
      var result = squeeze(value)
      if result.first == 32 { result.removeFirst() }
      if result.last == 32 { result.removeLast() }
      return result
    }

    static func squeeze(_ value: String) -> [UInt16] {
      var result: [UInt16] = []
      var space = false
      for unit in value.utf16 {
        if white(unit) { if !space { result.append(32) }; space = true } else { result.append(unit); space = false }
      }
      return result
    }

    func contains(_ quote: String) -> Bool {
      let wanted = Self.collapse(quote)
      return !wanted.isEmpty && CommentLineMapper.find(wanted, in: text) != nil
    }

    private static func isHigh(_ unit: UInt16) -> Bool { unit >= 0xD800 && unit <= 0xDBFF }
    private static func isLow(_ unit: UInt16) -> Bool { unit >= 0xDC00 && unit <= 0xDFFF }

    private func reach(_ s: Int, _ e: Int) -> (Int, Int) {
      var a = max(0, s - 64), b = min(text.count, e + 64)
      if a > 0, Self.isLow(text[a]) { a += 1 }
      if b < text.count, Self.isHigh(text[b - 1]) { b -= 1 }
      return (s - a, b - e)
    }

    private func sides(_ at: Int, _ length: Int, _ prefix: [UInt16], _ suffix: [UInt16]) -> (Int, Int, Bool, Bool) {
      var p = 0, q = 0
      while p < prefix.count, at - 1 - p >= 0, text[at - 1 - p] == prefix[prefix.count - 1 - p] { p += 1 }
      let end = at + length
      while q < suffix.count, end + q < text.count, text[end + q] == suffix[q] { q += 1 }
      let (before, after) = reach(at, end)
      return (p, q, p == prefix.count && before == p, q == suffix.count && after == q)
    }

    /// Where the script's `find` places the passage in this text, or -1 when it finds nothing.
    func find(_ anchor: Anchor) -> Int {
      let quote = Self.collapse(anchor.exact)
      guard !quote.isEmpty else { return -1 }
      let prefix = Self.squeeze(anchor.prefix), suffix = Self.squeeze(anchor.suffix)
      let n = quote.count
      let was = anchor.at.flatMap { $0.count == 4 ? $0 : nil }
      var pos = -1
      if let was, was[1] - was[0] == n, was[0] >= 0, was[0] + n <= text.count, Array(text[was[0]..<(was[0] + n)]) == quote {
        pos = was[0]
      }
      let matches = was?[2] ?? 1, match = was?[3] ?? 0
      func fits(_ at: Int) -> (Int, Bool, Bool) {
        let (p, q, before, after) = sides(at, n, prefix, suffix)
        return was != nil ? (p + q, before, after) : (p + q, !prefix.isEmpty && p == prefix.count, !suffix.isEmpty && q == suffix.count)
      }
      if pos >= 0, matches <= 1 {
        let (_, before, after) = fits(pos)
        if before && after { return pos }
      }
      let strict = anchor.strict && (was != nil || !prefix.isEmpty || !suffix.isEmpty)
      var best = -1, tied: [Int] = [], twins: [Int] = []
      var from = 0
      while let at = CommentLineMapper.find(quote, in: text, from: from) {
        from = at + 1
        let (score, before, after) = fits(at)
        if before && after { twins.append(at) }
        if strict, at != pos, !before, !after { continue }
        if score > best { best = score; tied = [at] } else if score == best { tied.append(at) }
      }
      if matches > 1 {
        if twins.count == matches, match >= 0, match < matches { return twins[match] }
        return pos >= 0 && twins.contains(pos) ? pos : -1
      }
      if tied.count <= 1 { return tied.first ?? -1 }
      if pos >= 0, tied.contains(pos) { return pos }
      if let hint = anchor.hint {
        var nearest = Int.max, found = -1, count = 0
        for candidate in tied {
          guard let line = owners[candidate] else { continue }
          let distance = plain ? abs(line.lowerBound - hint)
            : hint < line.lowerBound ? line.lowerBound - hint : hint > line.upperBound ? hint - line.upperBound : 0
          if distance < nearest { nearest = distance; found = candidate; count = 1 } else if distance == nearest { count += 1 }
        }
        if count == 1, nearest < Int.max { return found }
      }
      return -1
    }
  }
}
