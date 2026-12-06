import Foundation

public enum CommentPageReport {
  /// What the person has selected on the page.
  public struct Selection: Equatable {
    public let quote: CommentQuote
    public let place: PagePlace
    /// In the web view's coordinates, top-left origin.
    public let rect: CGRect
    /// More than 2,000 characters: it cannot be commented.
    public let tooLong: Bool
  }

  public static func selection(_ body: [String: Any]) -> Selection? {
    guard let rect = body["rect"] as? [NSNumber], rect.count == 4 else { return nil }
    let frame = CGRect(x: rect[0].doubleValue, y: rect[1].doubleValue, width: rect[2].doubleValue, height: rect[3].doubleValue)
    guard frame.minX.isFinite, frame.minY.isFinite, frame.width.isFinite, frame.height.isFinite else { return nil }
    if (body["tooLong"] as? Bool) == true {
      return Selection(quote: CommentQuote(exact: ""), place: PagePlace(), rect: frame, tooLong: true)
    }
    guard let exact = body["exact"] as? String, !exact.isEmpty, exact.utf16.count <= CommentsScript.reportLimit else { return nil }
    let prefix = String(((body["prefix"] as? String) ?? "").suffix(CommentsFile.maximumContext))
    let suffix = String(((body["suffix"] as? String) ?? "").prefix(CommentsFile.maximumContext))
    let tooLong = exact.count > CommentsFile.maximumQuote
    return Selection(quote: CommentQuote(exact: tooLong ? "" : exact, prefix: prefix, suffix: suffix), place: place(body),
                     rect: frame, tooLong: tooLong)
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
        where_ = lines.start == lines.end ? "Line \(lines.start)" : "Lines \(lines.start)–\(lines.end)"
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
