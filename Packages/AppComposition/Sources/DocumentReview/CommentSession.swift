import Foundation
import PreviewSupport

/// One displayed page. Only quotes and numeric keys cross the script boundary.
public struct CommentSession: Sendable {
  public let id: UUID
  public let shown: CommentView
  public var facts: CommentDocumentFacts
  private let mapper: CommentLineMapper

  public init(id: UUID, path: String, data: Data, source: String? = nil, kind: CommentPageKind,
              shown: CommentView, modified: Date? = nil) async {
    self.id = id
    self.shown = shown
    (mapper, facts) = await Task.detached {
      (CommentLineMapper(text: source ?? String(decoding: data, as: UTF8.self), kind: kind),
       CommentDocumentFacts(name: (path as NSString).lastPathComponent,
                            sha256: ContentDigest.sha256Hex(data), modified: modified))
    }.value
  }

  public func comment(_ body: String, quote: CommentQuote, place: PagePlace, position: CommentPosition?) -> ReaderComment {
    ReaderComment(body: body, quote: quote, lines: mapper.lines(for: place, quote: quote.exact),
                  view: shown, position: position)
  }

  @MainActor public func locate(_ comments: [ReaderComment], chosen: String?,
      evaluate: @MainActor (String, [String: Any]) async -> Any?) async
      -> (canMark: Bool, changed: Set<String>, located: [String: CommentLineRange])? {
    let anchors = CommentPageReport.anchors(for: comments, shown: shown, mapper: mapper)
    let active = chosen.flatMap { id in comments.firstIndex { $0.id == id } }
    let reply = await evaluate("""
      if (!window.readerComments) return null;
      return { canMark: window.readerComments.canMark, results: window.readerComments.locate(anchors, active ?? undefined) };
      """, ["anchors": anchors, "active": active.map { $0 as Any } ?? NSNull()])
    guard let reply = reply as? [String: Any], let results = reply["results"] as? [[String: Any]] else { return nil }
    let parsed = CommentPageReport.locateResults(results, comments: comments, mapper: mapper)
    return (reply["canMark"] as? Bool ?? false, Set(comments.map(\.id)).subtracting(parsed.found), parsed.located)
  }
}
