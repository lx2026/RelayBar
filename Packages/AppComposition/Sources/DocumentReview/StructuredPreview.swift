import Composition
import Foundation
import MarkdownRendering

/// A notebook's cells and saved output, and a CSV or TSV file as a table, as pages of HTML under the shared reading
/// design. Both apps render the two kinds with these, each in its own page viewer.
///
/// Each table cell, and each notebook cell, output and line of code or output, carries the file lines it came from
/// (`data-sourcepos="line:1-line:1"`), as rendered Markdown's blocks do, so a comment made on the page records its
/// line. The positions count lines of the file's own text: an app reads the page as `.markdown(positioned:)` with the
/// file's text as the positioned source. The attributes hold only numbers the renderer computed; they change neither
/// how the page looks nor its text.
public enum StructuredPreview {
  /// The largest notebook or table rendered; a larger one is refused, or on the Mac read as text.
  public static let limit = 2 << 20
  private static func bounded(_ data: Data) throws {
    guard data.count <= limit else { throw CompositionError("This preview exceeds 2 MiB.") }
  }

  /// One cell of a table: its text and the 1-based file lines it covers.
  struct TableCell {
    var text: String
    var lines: ClosedRange<Int>
    var header: Bool
  }

  /// The table's cells row by row, as `table` draws them.
  static func tableRows(_ data: Data, delimiter: Character) throws -> [[TableCell]] {
    try bounded(data)
    guard var text = String(data: data, encoding: .utf8) else {
      throw CompositionError("Expected UTF-8 text.")
    }
    if text.first == "\u{feff}" { text.removeFirst() }
    var rows: [[TableCell]] = []
    var field = ""
    var row: [TableCell] = []
    var quoted = false
    var afterQuote = false
    var header = true
    var cells = 0
    // Lines are counted as the comment line mapper counts them: "\r\n", "\r" and "\n" each end one.
    var line = 1
    var fieldStart: Int?
    func finishField() throws {
      cells += 1
      guard cells <= 100_000 else { throw CompositionError("This table exceeds 100,000 cells.") }
      row.append(TableCell(text: field, lines: (fieldStart ?? line)...line, header: header))
      field = ""
      fieldStart = nil
      afterQuote = false
    }
    func finishRow() throws {
      try finishField()
      rows.append(row)
      row = []
      header = false
    }
    for ch in text {
      if fieldStart == nil, !(ch.isNewline && !quoted), quoted || ch != delimiter { fieldStart = line }
      if quoted {
        if ch == "\"" {
          quoted = false
          afterQuote = true
        } else {
          field.append(ch)
        }
      } else if ch == delimiter {
        try finishField()
      } else if ch.isNewline {
        try finishRow()
      } else if ch == "\"", field.isEmpty || afterQuote {
        if afterQuote { field.append(ch) }
        afterQuote = false
        quoted = true
      } else {
        guard !afterQuote else { throw CompositionError("Invalid quoted table cell.") }
        field.append(ch)
      }
      if ch == "\n" || ch == "\r\n" || ch == "\r" { line += 1 }
    }
    guard !quoted else { throw CompositionError("Unclosed quoted table cell.") }
    if !row.isEmpty || !field.isEmpty || afterQuote { try finishRow() }
    return rows
  }

  public static func table(_ data: Data, delimiter: Character) throws -> String {
    let rows = try tableRows(data, delimiter: delimiter)
    var body = ""
    for row in rows {
      body += "<tr>"
      for cell in row {
        let tag = cell.header ? "th" : "td"
        body += "<\(tag) \(mark(cell.lines))>\(MarkdownRenderer.escaped(cell.text))</\(tag)>"
      }
      body += "</tr>"
    }
    return "<style>" + MarkdownRenderer.stylesheet
      + "td,th{white-space:pre}th{position:sticky;top:0;background:var(--md-bg)}</style><article class='markdown'><div style='overflow:auto'><table>"
      + body + "</table></div></article>"
  }

  /// The attribute that marks an element with the file lines it came from.
  static func mark(_ lines: ClosedRange<Int>) -> String {
    "data-sourcepos=\"\(lines.lowerBound):1-\(lines.upperBound):1\""
  }

  public static func notebook(_ data: Data) throws -> String {
    try bounded(data)
    guard let book = try JSONSerialization.jsonObject(with: data) as? [String: Any],
      let cells = book["cells"] as? [[String: Any]], cells.count <= 2048
    else { throw CompositionError("Expected a notebook with at most 2,048 cells.") }
    func string(_ value: Any?) -> String {
      value as? String ?? (value as? [String])?.joined() ?? ""
    }
    // Where each cell is in the file; nil when the file's shape cannot be matched to what was read with certainty, and
    // the page then carries no positions at all.
    let places = NotebookPlaces(data, cells: cells)
    let info = (book["metadata"] as? [String: Any])?["language_info"] as? [String: Any]
    let language = (info?["name"] as? String ?? "python").filter { $0.isLetter || $0.isNumber }
    var html =
      "<style>" + MarkdownRenderer.stylesheet
      + "article{padding-bottom:4px}figure a{display:none}</style>"
    for (index, cell) in cells.enumerated() {
      try Task.checkCancellation()
      let source = string(cell["source"])
      let place = places?.cells[index]
      let sourceLines = place?.source.flatMap(NotebookPlaces.textLines)
      if cell["cell_type"] as? String == "markdown" {
        html += markdownCell(source, lines: sourceLines, whole: place?.source?.whole)
      } else if cell["cell_type"] as? String == "code" {
        let fence = String(
          repeating: "`",
          count: 1 + max(2, source.split(whereSeparator: { $0 != "`" }).map(\.count).max() ?? 0))
        let code = MarkdownRenderer.page(fence + language + "\n" + source + "\n" + fence).html
        html += marked(lineCode(code, lines: sourceLines), place?.source?.whole)
        for (number, output) in (cell["outputs"] as? [[String: Any]] ?? []).enumerated() {
          let where_ = place?.outputs?[number]
          let mime = output["data"] as? [String: Any]
          if let type = ["image/png", "image/jpeg"].first(where: { mime?[$0] != nil }),
            let image = Data(base64Encoded: string(mime?[type]), options: .ignoreUnknownCharacters)
          {
            html +=
              "<article\(attribute(where_?.whole))><img alt='Cell output' src='data:\(type);base64,\(image.base64EncodedString())'></article>"
          } else {
            let text = string(output["text"] ?? mime?["text/plain"] ?? output["traceback"])
            html += "<article\(attribute(where_?.whole))><pre>"
              + linedText(text, lines: where_?.text.flatMap(NotebookPlaces.textLines)) + "</pre></article>"
          }
        }
      } else {
        html += "<article\(attribute(place?.source?.whole))><pre>" + linedText(source, lines: sourceLines) + "</pre></article>"
      }
    }
    return html
  }

  private static func attribute(_ lines: ClosedRange<Int>?) -> String { lines.map { " " + mark($0) } ?? "" }

  /// Puts the cell's lines on the `<article>` an inner page opens with.
  private static func marked(_ html: String, _ lines: ClosedRange<Int>?) -> String {
    guard let lines, html.hasPrefix("<article") else { return html }
    return "<article " + mark(lines) + html.dropFirst("<article".count)
  }

  /// A Markdown cell, each block marked with the file lines of the cell's own lines it came from.
  private static func markdownCell(_ source: String, lines: [ClosedRange<Int>]?, whole: ClosedRange<Int>?) -> String {
    guard let lines, let whole else { return MarkdownRenderer.page(source).html }
    let page = MarkdownRenderer.page(source, options: .init(sourcePositions: true))
    guard let positioned = page.positionedSource else { return marked(page.html, whole) }
    let own = MarkdownRenderer.normalizedLineEndings(source).split(separator: "\n", omittingEmptySubsequences: false)
    let alignment = LineAlignment.map(file: own, rendered: positioned.split(separator: "\n", omittingEmptySubsequences: false))
    func fileLines(_ line: Int) -> ClosedRange<Int>? {
      guard alignment.indices.contains(line - 1), let range = alignment[line - 1],
        lines.indices.contains(range.lowerBound), lines.indices.contains(range.upperBound) else { return nil }
      return lines[range.lowerBound].lowerBound...lines[range.upperBound].upperBound
    }
    // The renderer writes every `data-sourcepos` itself; a document's text cannot carry a raw quotation mark.
    var result = ""
    var rest = Substring(page.html)
    let key = "data-sourcepos=\""
    while let found = rest.range(of: key) {
      result += rest[..<found.lowerBound]
      guard let close = rest[found.upperBound...].firstIndex(of: "\"") else { rest = rest[found.lowerBound...]; break }
      let value = rest[found.upperBound..<close]
      let ends = value.split(separator: "-").map { $0.split(separator: ":").first.flatMap { Int($0) } }
      var range = whole
      if ends.count == 2, let first = ends[0], let last = ends[1], let start = fileLines(first), let end = fileLines(last) {
        range = start.lowerBound...max(start.lowerBound, end.upperBound)
      }
      result += mark(range)
      rest = rest[rest.index(after: close)...]
    }
    return marked(result + rest, whole)
  }

  /// Text in a `pre`, each line in a span marked with its file lines. The text reads exactly as `escaped(text)` does:
  /// a first empty line is left to the HTML parser, which drops a newline right after `<pre>`.
  private static func linedText(_ text: String, lines: [ClosedRange<Int>]?) -> String {
    let own = MarkdownRenderer.normalizedLineEndings(text).split(separator: "\n", omittingEmptySubsequences: false)
    guard let lines, lines.count == own.count else { return MarkdownRenderer.escaped(text) }
    var parts: [String] = []
    for (index, line) in own.enumerated() {
      if index == 0, line.isEmpty, own.count > 1 { parts.append(""); continue }
      parts.append("<span \(mark(lines[index]))>" + MarkdownRenderer.escaped(String(line)) + "</span>")
    }
    return parts.joined(separator: "\n")
  }

  /// A code cell's page with each line of its code marked. The code is the highlighter's flat run of spans, or plain
  /// escaped text; anything else, or a count of lines that does not agree, is left as it was.
  private static func lineCode(_ html: String, lines: [ClosedRange<Int>]?) -> String {
    guard let lines else { return html }
    var result = ""
    var rest = Substring(html)
    while let open = rest.range(of: "<code>"), let close = rest[open.upperBound...].range(of: "</code>") {
      result += rest[..<open.upperBound]
      let code = rest[open.upperBound..<close.lowerBound]
      result += splitLines(code, lines: lines) ?? String(code)
      result += "</code>"
      rest = rest[close.upperBound...]
    }
    return result + rest
  }

  private static func splitLines(_ code: Substring, lines: [ClosedRange<Int>]) -> String? {
    guard code.filter({ $0 == "\n" }).count == lines.count - 1 else { return nil }
    var result = "<span \(mark(lines[0]))>"
    var style: Substring?
    var line = 0
    var index = code.startIndex
    while index < code.endIndex {
      let ch = code[index]
      if ch == "<" {
        guard let end = code[index...].firstIndex(of: ">") else { return nil }
        let tag = code[index...end]
        if tag == "</span>" { guard style != nil else { return nil }; style = nil }
        else if tag.hasPrefix("<span "), style == nil { style = tag }
        else { return nil }
        result += tag
        index = code.index(after: end)
        continue
      }
      if ch == "\n" {
        line += 1
        result += (style == nil ? "" : "</span>") + "</span>\n<span \(mark(lines[line]))>" + (style ?? "")
      } else {
        result.append(ch)
      }
      index = code.index(after: index)
    }
    return result + "</span>"
  }
}

/// Where a notebook's cells, their source and their outputs are in the file, read from its bytes alongside what
/// `JSONSerialization` read. Any doubt, such as a repeated key, a count that differs or an escaped key, gives nil.
struct NotebookPlaces {
  /// A string, or a list of strings, with the lines of each string.
  struct Text {
    var whole: ClosedRange<Int>
    var pieces: [(text: String, lines: ClosedRange<Int>)]
  }
  struct Output {
    var whole: ClosedRange<Int>
    var text: Text?
  }
  struct Cell {
    var source: Text?
    var outputs: [Output]?
  }
  var cells: [Cell]

  private indirect enum Node {
    case object([(key: String, value: Node)], Range<Int>)
    case array([Node], Range<Int>)
    case leaf(Range<Int>)
    var range: Range<Int> {
      switch self {
      case .object(_, let range), .array(_, let range), .leaf(let range): range
      }
    }
    /// The value of a key that occurs once; `.some(nil)` for a key that occurs more than once.
    func value(_ key: String) -> Node?? {
      guard case .object(let members, _) = self else { return nil }
      let found = members.filter { $0.key == key }
      if found.count > 1 { return .some(nil) }
      guard let member = found.first else { return nil }
      return .some(member.value)
    }
  }

  init?(_ data: Data, cells read: [[String: Any]]) {
    let bytes = [UInt8](data)
    let reader = Reader(bytes: bytes)
    guard let top = reader.document(), case .some(.some(let list)) = top.value("cells"),
      case .array(let nodes, _) = list, nodes.count == read.count else { return nil }
    var cells: [Cell] = []
    for (node, cell) in zip(nodes, read) {
      guard case .object = node else { return nil }
      var place = Cell()
      switch node.value("source") {
      case .some(nil): return nil
      case .some(.some(let source)): place.source = reader.text(source, cell["source"])
      case nil: break
      }
      switch node.value("outputs") {
      case .some(nil): return nil
      case .some(.some(.array(let outputs, _))):
        let values = cell["outputs"] as? [[String: Any]] ?? []
        if outputs.count == values.count {
          var list: [Output] = []
          for (output, value) in zip(outputs, values) {
            guard case .object = output else { return nil }
            // The text the page shows: `text`, else `data`'s `text/plain`, else `traceback`.
            var text: Text?
            if value["text"] != nil {
              guard case .some(.some(let node)) = output.value("text") else { return nil }
              text = reader.text(node, value["text"])
            } else if let mime = value["data"] as? [String: Any], mime["text/plain"] != nil {
              guard case .some(.some(let data)) = output.value("data"), case .some(.some(let node)) = data.value("text/plain")
              else { return nil }
              text = reader.text(node, mime["text/plain"])
            } else if value["traceback"] != nil {
              guard case .some(.some(let node)) = output.value("traceback") else { return nil }
              text = reader.text(node, value["traceback"])
            }
            list.append(Output(whole: reader.lines(output.range), text: text))
          }
          place.outputs = list
        }
      default: break
      }
      cells.append(place)
    }
    self.cells = cells
  }

  /// The file lines of each line of a text made of pieces, as `normalizedLineEndings` splits it: a line that runs
  /// over several pieces has the lines of all of them. Nil when a line ending is split between two pieces.
  static func textLines(_ text: Text) -> [ClosedRange<Int>]? {
    var result: [ClosedRange<Int>] = []
    var current: ClosedRange<Int>?
    var last = text.whole
    var pendingCR = false
    for piece in text.pieces {
      last = piece.lines
      let units = Array(piece.text.utf8)
      if pendingCR, units.first == UInt8(ascii: "\n") { return nil }
      pendingCR = false
      var index = 0
      while index < units.count {
        current = current.map { min($0.lowerBound, piece.lines.lowerBound)...max($0.upperBound, piece.lines.upperBound) } ?? piece.lines
        let unit = units[index]
        if unit == UInt8(ascii: "\n") || unit == UInt8(ascii: "\r") {
          if unit == UInt8(ascii: "\r") {
            if index + 1 < units.count, units[index + 1] == UInt8(ascii: "\n") { index += 1 }
            else if index + 1 == units.count { pendingCR = true }
          }
          result.append(current!)
          current = nil
        }
        index += 1
      }
    }
    result.append(current ?? last)
    return result
  }

  /// Reads a JSON text's structure to the depth a notebook needs, with the byte range of every value.
  private struct Reader {
    let bytes: [UInt8]
    /// The offset each line starts at; "\r\n", "\r" and "\n" each end a line.
    let starts: [Int]
    init(bytes: [UInt8]) {
      self.bytes = bytes
      var starts = [0]
      var index = 0
      while index < bytes.count {
        if bytes[index] == UInt8(ascii: "\n") { starts.append(index + 1) }
        else if bytes[index] == UInt8(ascii: "\r") {
          if index + 1 < bytes.count, bytes[index + 1] == UInt8(ascii: "\n") { index += 1 }
          starts.append(index + 1)
        }
        index += 1
      }
      self.starts = starts
    }

    /// The 1-based lines a byte range covers.
    func lines(_ range: Range<Int>) -> ClosedRange<Int> {
      func line(_ offset: Int) -> Int {
        var low = 0, high = starts.count
        while low < high { let middle = (low + high) / 2; if starts[middle] <= offset { low = middle + 1 } else { high = middle } }
        return low
      }
      let first = line(range.lowerBound)
      return first...max(first, line(max(range.lowerBound, range.upperBound - 1)))
    }

    /// A string or a list of strings, paired with the value that was read; nil when they do not agree.
    func text(_ node: Node, _ value: Any?) -> Text? {
      if let string = value as? String, case .leaf = node { return Text(whole: lines(node.range), pieces: [(string, lines(node.range))]) }
      if let strings = value as? [String], case .array(let items, _) = node, items.count == strings.count {
        return Text(whole: lines(node.range), pieces: zip(strings, items).map { ($0, lines($1.range)) })
      }
      return nil
    }

    func document() -> Node? {
      var index = 0
      if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { index = 3 }
      return value(&index, depth: 0)
    }

    private func space(_ index: inout Int) {
      while index < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[index]) { index += 1 }
    }

    /// The offset just after the string starting at `index`.
    private func stringEnd(_ index: Int) -> Int? {
      var end = index + 1
      while end < bytes.count, bytes[end] != UInt8(ascii: "\"") { end += bytes[end] == UInt8(ascii: "\\") ? 2 : 1 }
      return end < bytes.count ? end + 1 : nil
    }

    private func value(_ index: inout Int, depth: Int) -> Node? {
      space(&index)
      guard index < bytes.count else { return nil }
      let start = index
      switch bytes[index] {
      case UInt8(ascii: "{") where depth < 6:
        index += 1
        var members: [(String, Node)] = []
        space(&index)
        if index < bytes.count, bytes[index] == UInt8(ascii: "}") { index += 1; return .object([], start..<index) }
        while true {
          space(&index)
          guard index < bytes.count, bytes[index] == UInt8(ascii: "\""), let end = stringEnd(index) else { return nil }
          let raw = Array(bytes[(index + 1)..<(end - 1)])
          // An escaped key is read as JSON reads it.
          let key: String
          if raw.contains(UInt8(ascii: "\\")) {
            guard let decoded = try? JSONSerialization.jsonObject(with: Data(bytes[index..<end]), options: .fragmentsAllowed) as? String
            else { return nil }
            key = decoded
          } else {
            key = String(decoding: raw, as: UTF8.self)
          }
          index = end
          space(&index)
          guard index < bytes.count, bytes[index] == UInt8(ascii: ":") else { return nil }
          index += 1
          guard let member = value(&index, depth: depth + 1) else { return nil }
          members.append((key, member))
          space(&index)
          guard index < bytes.count else { return nil }
          if bytes[index] == UInt8(ascii: ",") { index += 1; continue }
          guard bytes[index] == UInt8(ascii: "}") else { return nil }
          index += 1
          return .object(members, start..<index)
        }
      case UInt8(ascii: "[") where depth < 6:
        index += 1
        var items: [Node] = []
        space(&index)
        if index < bytes.count, bytes[index] == UInt8(ascii: "]") { index += 1; return .array([], start..<index) }
        while true {
          guard let item = value(&index, depth: depth + 1) else { return nil }
          items.append(item)
          space(&index)
          guard index < bytes.count else { return nil }
          if bytes[index] == UInt8(ascii: ",") { index += 1; continue }
          guard bytes[index] == UInt8(ascii: "]") else { return nil }
          index += 1
          return .array(items, start..<index)
        }
      case UInt8(ascii: "\""):
        guard let end = stringEnd(index) else { return nil }
        index = end
        return .leaf(start..<end)
      case UInt8(ascii: "{"), UInt8(ascii: "["):
        // Deeper than a notebook's text: skipped, counting brackets outside strings.
        var depth = 0
        repeat {
          guard index < bytes.count else { return nil }
          switch bytes[index] {
          case UInt8(ascii: "\""): guard let end = stringEnd(index) else { return nil }; index = end
          case UInt8(ascii: "{"), UInt8(ascii: "["): depth += 1; index += 1
          case UInt8(ascii: "}"), UInt8(ascii: "]"): depth -= 1; index += 1
          default: index += 1
          }
        } while depth > 0
        return .leaf(start..<index)
      default:
        while index < bytes.count, ![UInt8(ascii: ","), UInt8(ascii: "]"), UInt8(ascii: "}"), 0x20, 0x09, 0x0A, 0x0D].contains(bytes[index]) {
          index += 1
        }
        return index > start ? .leaf(start..<index) : nil
      }
    }
  }
}
