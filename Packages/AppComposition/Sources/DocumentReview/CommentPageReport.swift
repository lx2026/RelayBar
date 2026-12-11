import Foundation

public enum CommentPageReport {
  /// What the person has selected on the page.
  /// Where a passage is on screen, in the web view's coordinates with a top-left origin.
  public struct Geometry: Equatable, Sendable {
    /// All of it.
    public var rect: CGRect
    /// Its first and last lines.
    public var first: CGRect
    public var last: CGRect
    /// The right edge of the text column; nil when the page has none.
    public var edge: CGFloat?
    /// The page's width without its scroll bar.
    public var width: CGFloat?
    public init(rect: CGRect, first: CGRect? = nil, last: CGRect? = nil, edge: CGFloat? = nil, width: CGFloat? = nil) {
      self.rect = rect; self.first = first ?? rect; self.last = last ?? rect; self.edge = edge; self.width = width
    }
  }

  public struct Selection: Equatable {
    public let quote: CommentQuote
    public let place: PagePlace
    /// Where the passage is in the page's text, recorded with a comment made from it.
    public let position: CommentPosition?
    public let geometry: Geometry
    /// In the web view's coordinates, top-left origin.
    public var rect: CGRect { geometry.rect }
    /// More than 2,000 characters: it cannot be commented.
    public let tooLong: Bool
  }

  public static func geometry(_ body: [String: Any]) -> Geometry? {
    func rect(_ value: Any?) -> CGRect? {
      guard let numbers = value as? [NSNumber], numbers.count == 4 else { return nil }
      let frame = CGRect(x: numbers[0].doubleValue, y: numbers[1].doubleValue, width: numbers[2].doubleValue, height: numbers[3].doubleValue)
      guard frame.minX.isFinite, frame.minY.isFinite, frame.width.isFinite, frame.height.isFinite else { return nil }
      return frame
    }
    func number(_ value: Any?) -> CGFloat? {
      guard let value = (value as? NSNumber)?.doubleValue, value.isFinite else { return nil }
      return value
    }
    guard let frame = rect(body["rect"]) else { return nil }
    return Geometry(rect: frame, first: rect(body["first"]), last: rect(body["last"]), edge: number(body["edge"]), width: number(body["width"]))
  }

  public static func selection(_ body: [String: Any]) -> Selection? {
    guard let geometry = geometry(body) else { return nil }
    if (body["tooLong"] as? Bool) == true {
      return Selection(quote: CommentQuote(exact: ""), place: PagePlace(), position: nil, geometry: geometry, tooLong: true)
    }
    guard let exact = body["exact"] as? String, !exact.isEmpty, exact.utf16.count <= CommentsScript.reportLimit else { return nil }
    let prefix = String(((body["prefix"] as? String) ?? "").suffix(CommentsFile.maximumContext))
    let suffix = String(((body["suffix"] as? String) ?? "").prefix(CommentsFile.maximumContext))
    let tooLong = exact.count > CommentsFile.maximumQuote
    let position = (body["at"] as? [NSNumber]).flatMap { CommentPosition($0.map(\.intValue)) }
    return Selection(quote: CommentQuote(exact: tooLong ? "" : exact, prefix: prefix, suffix: suffix), place: place(body),
                     position: tooLong ? nil : position, geometry: geometry, tooLong: tooLong)
  }

  /// What the page's script is given to find a comment's passage: never its body. The position, and the rule that
  /// the text around the passage must still agree, apply only in the view the comment was made in, whose text they
  /// describe.
  public static func anchor(key: Int, quote: CommentQuote, position: CommentPosition?, made: CommentView, shown: CommentView,
                            hint: Int?, mark: Bool) -> [String: Any] {
    var anchor: [String: Any] = ["k": key, "exact": quote.exact, "prefix": quote.prefix, "suffix": quote.suffix, "mark": mark]
    if made == shown {
      anchor["strict"] = true
      if let position { anchor["at"] = position.values }
    }
    if let hint { anchor["hint"] = hint }
    return anchor
  }

  public static func anchor(key: Int, comment: ReaderComment, shown: CommentView, hint: Int?) -> [String: Any] {
    anchor(key: key, quote: comment.quote, position: comment.position, made: comment.view, shown: shown, hint: hint,
           mark: comment.status == .open)
  }

  /// Every comment's anchor payload for the page script, keyed by index in `comments`.
  public static func anchors(for comments: [ReaderComment], shown: CommentView, mapper: CommentLineMapper) -> [[String: Any]] {
    comments.enumerated().map { key, comment in
      anchor(key: key, comment: comment, shown: shown, hint: comment.lines.flatMap { mapper.pageLine(forFileLine: $0.start) })
    }
  }

  /// Parses the page script's `locate` results against `comments`, returning the matched ids and their resolved lines.
  public static func locateResults(_ results: [[String: Any]], comments: [ReaderComment],
                                   mapper: CommentLineMapper) -> (found: Set<String>, located: [String: CommentLineRange]) {
    var found = Set<String>(), located: [String: CommentLineRange] = [:]
    for result in results.prefix(CommentsFile.maximumComments) {
      guard let k = (result["k"] as? NSNumber)?.intValue, comments.indices.contains(k),
            (result["found"] as? Bool) == true else { continue }
      let comment = comments[k]
      found.insert(comment.id)
      if let lines = mapper.lines(for: place(result), quote: comment.quote.exact) { located[comment.id] = lines }
    }
    return (found, located)
  }

  /// Human-readable line span ("Line 4" or "Lines 4–7").
  public static func lineLabel(_ lines: CommentLineRange) -> String {
    lines.start == lines.end ? "Line \(lines.start)" : "Lines \(lines.start)–\(lines.end)"
  }

  /// Metadata line for one comment ("2m ago · Edited · Lines 4–7").
  public static func metadata(for comment: ReaderComment, lines: CommentLineRange?,
                              formatDate: (Date) -> String) -> String {
    var parts: [String] = []
    if let created = comment.created { parts.append(formatDate(created)) }
    if comment.edited != nil { parts.append("Edited") }
    if let lines = lines ?? comment.lines { parts.append(lineLabel(lines)) }
    return parts.joined(separator: " · ")
  }

  /// Header line for one reply ("Author · 2m ago").
  public static func replyHeader(for reply: CommentReply, formatDate: (Date) -> String) -> String {
    [reply.author ?? "Reply", reply.created.map(formatDate)].compactMap { $0 }.joined(separator: " · ")
  }

  public static func place(_ body: [String: Any]) -> PagePlace {
    func block(_ value: Any?) -> CommentLineRange? {
      guard let text = value as? String, text.count <= 40 else { return nil }
      let ends = text.split(separator: "-")
      guard ends.count == 2, let start = ends[0].split(separator: ":").first.flatMap({ Int($0) }),
            let end = ends[1].split(separator: ":").first.flatMap({ Int($0) }), start >= 1, end >= start else { return nil }
      return CommentLineRange(start: start, end: end)
    }
    var place = PagePlace(startBlock: block(body["start"]), endBlock: block(body["end"]))
    if let lines = body["lines"] as? [NSNumber], lines.count == 2, lines[0].intValue >= 1, lines[1].intValue >= lines[0].intValue {
      place.textLines = CommentLineRange(start: lines[0].intValue, end: lines[1].intValue)
    }
    return place
  }

  public static func markdown(documentPath: String, comments: [ReaderComment], changed: Set<String>, located: [String: CommentLineRange]) -> String {
    var output = "`\(CommentsFile.path(for: documentPath))`\n\n\(CommentsFile.answerInstructions)\n\n## Comments on `\(documentPath)`\n"
    for comment in comments where comment.status == .open {
      let where_: String
      if changed.contains(comment.id) { where_ = "Passage changed" }
      else if let lines = located[comment.id] ?? comment.lines {
        where_ = lineLabel(lines)
      } else { where_ = "Line unknown" }
      output += "\n### \(where_) · `\(comment.id)`\n\n"
      output += comment.quote.exact.split(separator: "\n", omittingEmptySubsequences: false).map { "> " + $0 }.joined(separator: "\n")
      output += "\n\n" + comment.body + "\n"
      for reply in comment.replies {
        output += "\n- \(reply.author ?? "Reply"): " + reply.body.replacingOccurrences(of: "\n", with: " ") + "\n"
      }
    }
    return output
  }
}
