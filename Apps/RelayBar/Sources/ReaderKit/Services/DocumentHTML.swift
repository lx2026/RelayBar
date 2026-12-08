import PreviewSupport
import RemoteFileProtocol
import Foundation
import HouseStyle
import DocumentReview
import MarkdownRendering

actor DocumentParser {
  /// `paper` is read on the main actor by the caller; the standard form resolves system colours.
  func page(_ data: Data, extension ext: String, referenceToken: String, source: Bool = false, paper: DocumentPaper,
            positions: Bool = false, structured: Bool = false) throws -> DocumentHTML.Page {
    try Task.checkCancellation()
    let page = try DocumentHTML.preparedPage(data, extension: ext, referenceToken: referenceToken, source: source, paper: paper,
                                             positions: positions, structured: structured)
    // A cancelled render returns an empty page, which must not be shown as the document.
    try Task.checkCancellation()
    return page
  }
}

extension DocumentParser {
  /// True when a table or notebook that renders opens in Source for one of `comments` (`StructuredPreview.opensAsText`).
  func opensAsText(_ data: Data, extension ext: String, comments: [ReaderComment]) -> Bool {
    StructuredPreview.opensAsText(data, extension: ext, text: String(decoding: data, as: UTF8.self), comments: comments)
  }
}

public typealias DocumentPaper = HouseStyle.DocumentPaper

public enum DocumentHTML {
  /// A document made ready for the renderer.
  struct Page {
    var html: String
    var hasOutline = false
    /// Markdown's source as its block positions count lines, for comments; for a rendered notebook or table, the file's
    /// own text, whose lines its cells' positions count.
    var positioned: String? = nil
    /// True when a JSON file shows pretty-printed rather than as its own text.
    var formattedJSON = false
    /// True when a notebook or a table shows rendered rather than as its own text.
    var structured = false
    /// True when the file has a rendered form, shown here or behind Source: a notebook or a table its plugin renders.
    var rendersStructured = false
  }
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
                                       paper: DocumentPaper, positions: Bool = false, structured: Bool = false) throws -> Page {
    guard data.count <= DocumentResources.documentLimit else { throw HostError("Document exceeds 10 MiB.") }
    guard !data.contains(0), let source = String(data: data, encoding: .utf8) else { throw HostError("No text preview.") }
    // The same pages as the mobile app's, under the reader's palette so the paper is the column's. A file the page
    // refuses, or one over its limit, reads as text below, exactly as before Task 116.
    if structured, let rendered = structuredPage(data, extension: ext.lowercased()) {
      // Its cells carry the file lines they came from, counted in the file's own text, as Markdown's blocks do.
      if !asSource {
        return Page(html: rendered + "<style>\(palette(paper))</style>", positioned: MarkdownRenderer.normalizedLineEndings(source),
                    structured: true, rendersStructured: true)
      }
      var page = try preparedPage(data, extension: ext, referenceToken: referenceToken, source: true, paper: paper)
      page.rendersStructured = true
      return page
    }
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
  /// A notebook or a table as the shared page draws it; nil for another file, one over `StructuredPreview.limit` or
  /// one the page refuses.
  static func structuredPage(_ data: Data, extension ext: String) -> String? {
    guard data.count <= StructuredPreview.limit else { return nil }
    if PreviewFileTypes.notebook.contains(ext) { return try? StructuredPreview.notebook(data) }
    if PreviewFileTypes.table.contains(ext) { return try? StructuredPreview.table(data, delimiter: ext == "tsv" ? "\t" : ",") }
    return nil
  }
  /// The JSON in `data` indented, keys sorted, by the rule every reader shares; nil when it is too large or does not parse.
  public static func prettyJSON(_ data: Data) -> String? { MarkdownRenderer.prettyJSON(data) }
  @MainActor public static func page(_ data: Data, extension ext: String, referenceToken: String, source asSource: Bool = false) throws -> String {
    try page(data, extension: ext, referenceToken: referenceToken, source: asSource, paper: .current)
  }
  /// The reader's green-accented colours over the shared reading design, on the reader column's paper.
  /// `--reader-page` marks the pages whose paper follows a later change of form.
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
