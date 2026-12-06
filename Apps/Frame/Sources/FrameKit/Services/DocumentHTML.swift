import PreviewSupport
import BridgeProtocol
import Foundation
import HouseStyle
import MarkdownRendering

actor DocumentParser {
  /// `paper` is read on the main actor by the caller; the standard form resolves system colours.
  func page(_ data: Data, extension ext: String, referenceToken: String, source: Bool = false, paper: DocumentPaper,
            positions: Bool = false) throws -> DocumentHTML.Page {
    try Task.checkCancellation()
    let page = try DocumentHTML.preparedPage(data, extension: ext, referenceToken: referenceToken, source: source, paper: paper,
                                             positions: positions)
    // A cancelled render returns an empty page, which must not be shown as the document.
    try Task.checkCancellation()
    return page
  }
}

public typealias DocumentPaper = HouseStyle.DocumentPaper

public enum DocumentHTML {
  /// A document made ready for the renderer.
  struct Page {
    var html: String
    var hasOutline = false
    /// Markdown's source as its block positions count lines, for comments.
    var positioned: String? = nil
    /// True when a JSON file shows pretty-printed rather than as its own text.
    var formattedJSON = false
  }
  /// A JSON file up to this size shows pretty-printed, keys sorted, with syntax colour; above it, as plain text.
  public static let jsonLimit = 2 * 1_024 * 1_024
  /// `referenceToken` is carried by the page's Copy links so the renderer can tell them from links a document wrote.
  public static func markdown(_ source: String, referenceToken: String, paper: DocumentPaper) -> String {
    renderedMarkdown(source, referenceToken: referenceToken, paper: paper).html
  }
  /// `positions` marks each block with the lines it came from, for comments.
  private static func renderedMarkdown(_ source: String, referenceToken: String, paper: DocumentPaper,
                                       positions: Bool = false) -> Page {
    let enriched = source.utf8.count <= MarkdownRenderer.maximumEnrichedByteCount
    let page = MarkdownRenderer.page(source, options: .init(referenceToken: referenceToken, images: .passthrough, enriched: enriched,
                                                            sourcePositions: positions))
    return Page(html: MarkdownRenderer.body(page, palette: palette(paper)), hasOutline: page.outlineHeadingCount >= 2,
                positioned: page.positionedSource)
  }
  @MainActor public static func markdown(_ source: String, referenceToken: String) -> String {
    markdown(source, referenceToken: referenceToken, paper: .current)
  }
  /// `asSource` shows Markdown and HTML as their own text, through the same path as any other text file.
  public static func page(_ data: Data, extension ext: String, referenceToken: String, source asSource: Bool = false,
                          paper: DocumentPaper) throws -> String {
    try preparedPage(data, extension: ext, referenceToken: referenceToken, source: asSource, paper: paper).html
  }
  fileprivate static func preparedPage(_ data: Data, extension ext: String, referenceToken: String, source asSource: Bool,
                                       paper: DocumentPaper, positions: Bool = false) throws -> Page {
    guard data.count <= DocumentResources.documentLimit else { throw BridgeError("Document exceeds 10 MiB.") }
    guard !data.contains(0), let source = String(data: data, encoding: .utf8) else { throw BridgeError("No text preview.") }
    if !asSource, PreviewFileTypes.markdown.contains(ext.lowercased()) {
      return renderedMarkdown(source, referenceToken: referenceToken, paper: paper, positions: positions)
    }
    if !asSource, PreviewFileTypes.html.contains(ext.lowercased()) { return Page(html: source) }
    if !asSource, PreviewFileTypes.json.contains(ext.lowercased()), let pretty = prettyJSON(data) {
      try Task.checkCancellation()
      return Page(html: "<style>\(theme(paper))</style>" + MarkdownRenderer.jsonDocument(pretty),
                  formattedJSON: true)
    }
    return Page(html: "<style>\(theme(paper))</style><article><pre>\(MarkdownRenderer.escaped(source))</pre></article>")
  }
  /// The JSON in `data` indented, keys sorted, when it is no larger than `jsonLimit` and parses; nil otherwise.
  public static func prettyJSON(_ data: Data) -> String? {
    guard data.count <= jsonLimit,
          let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
          let pretty = try? JSONSerialization.data(withJSONObject: value,
                                                   options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed])
    else { return nil }
    return String(data: pretty, encoding: .utf8)
  }
  @MainActor public static func page(_ data: Data, extension ext: String, referenceToken: String, source asSource: Bool = false) throws -> String {
    try page(data, extension: ext, referenceToken: referenceToken, source: asSource, paper: .current)
  }
  /// Frame's green-accented colours over the shared reading design, on the reader column's paper.
  /// `--frame-page` marks the pages whose paper follows a later change of form.
  public static func palette(_ paper: DocumentPaper) -> String {
    paper.palette
  }
  @MainActor public static var palette: String { palette(.current) }
  public static func theme(_ paper: DocumentPaper) -> String { MarkdownRenderer.stylesheet + palette(paper) }
  @MainActor public static var theme: String { theme(.current) }

  /// The page colour alone, laid over a page already on show when the form changes or after a page has loaded.
  public static func paperStyle(_ paper: DocumentPaper) -> String {
    ":root{--md-bg:\(paper.light)}@media(prefers-color-scheme:dark){:root{--md-bg:\(paper.dark)}}"
  }
}
