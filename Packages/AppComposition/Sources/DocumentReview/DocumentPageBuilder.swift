import Foundation
import MarkdownRendering

/// The page both readers show for a text file: Markdown rendered, an HTML file as itself, JSON formatted and coloured,
/// a notebook or a table drawn, and anything else, or a file asked for as its own text, as that text. Each app reads
/// the bytes, refuses what it cannot show and passes the reader's palette; where the two apps differ, `Options` says
/// how.
public enum DocumentPageBuilder {
  /// What the file is read as.
  public enum Kind: Sendable, Equatable {
    case markdown, html, json, text, notebook
    case table(delimiter: Character)
  }

  /// How a notebook or a table is shown.
  public enum StructuredRule: Sendable {
    /// As its own text, as when no plugin renders it.
    case asText
    /// Drawn under the palette when it is within `StructuredPreview.limit` and the page takes it; otherwise as its own
    /// text (RelayBar).
    case drawnOrText
    /// Drawn as the shared page draws it, an error when the page refuses it (the mobile app, which lays its palette
    /// over the page in the viewer).
    case drawn
  }

  public struct Options: Sendable {
    /// Carried by a Markdown page's Copy links, so the reader tells them from links the document wrote.
    public var referenceToken: String
    /// The reader's colours over the shared reading design (`DocumentPaper.palette`).
    public var palette: String
    /// The file as its own text, whatever it is.
    public var asSource = false
    /// Marks each Markdown block with the lines it came from, for comments.
    public var sourcePositions = false
    public var structured = StructuredRule.asText
    /// Counts the file's bytes, rather than its text's, against `MarkdownRenderer.maximumEnrichedByteCount` (the
    /// mobile app); the two differ only by a byte order mark.
    public var enrichmentCountsFileBytes = false

    public init(referenceToken: String, palette: String, asSource: Bool = false, sourcePositions: Bool = false,
                structured: StructuredRule = .asText, enrichmentCountsFileBytes: Bool = false) {
      self.referenceToken = referenceToken; self.palette = palette; self.asSource = asSource
      self.sourcePositions = sourcePositions; self.structured = structured
      self.enrichmentCountsFileBytes = enrichmentCountsFileBytes
    }
  }

  /// A page made ready for the reader.
  public struct BuiltPage: Sendable {
    public var html: String
    /// True when the page is the file's own text (`textPage`), which the mobile app draws in its viewer.
    public var showsOwnText = false
    /// True when a Markdown page has two or more headings to outline.
    public var hasOutline = false
    /// Markdown's source as its block positions count lines, for comments; for a drawn notebook or table, the file's
    /// own text, whose lines its cells' positions count.
    public var positionedSource: String?
    /// A Markdown page's code blocks, for their Copy buttons.
    public var codeBlocks: [String] = []
    /// True when a JSON file shows formatted rather than as its own text.
    public var formattedJSON = false
    /// True when a notebook or a table shows drawn rather than as its own text.
    public var structured = false
    /// True when the file has a drawn form, shown here or behind Source.
    public var rendersStructured = false
  }

  /// Builds the page for `data`, whose text is `source`. Throws only when cancelled or, with `StructuredRule.drawn`,
  /// when the notebook or table page refuses the file.
  public static func build(_ data: Data, source: String, kind: Kind, options: Options) throws -> BuiltPage {
    if kind == .notebook || isTable(kind) {
      switch options.structured {
      case .asText: break
      case .drawn:
        if options.asSource { break }
        return BuiltPage(html: try structured(data, kind: kind), positionedSource: MarkdownRenderer.normalizedLineEndings(source),
                         structured: true, rendersStructured: true)
      case .drawnOrText:
        guard data.count <= StructuredPreview.limit, let drawn = try? structured(data, kind: kind) else { break }
        // Its cells carry the file lines they came from, counted in the file's own text, as Markdown's blocks do.
        guard !options.asSource else {
          var page = textBuilt(source, palette: options.palette)
          page.rendersStructured = true
          return page
        }
        return BuiltPage(html: drawn + "<style>\(options.palette)</style>",
                         positionedSource: MarkdownRenderer.normalizedLineEndings(source), structured: true,
                         rendersStructured: true)
      }
    }
    guard !options.asSource else { return textBuilt(source, palette: options.palette) }
    switch kind {
    case .markdown:
      let counted = options.enrichmentCountsFileBytes ? data.count : source.utf8.count
      let page = MarkdownRenderer.page(source, options: .init(
        referenceToken: options.referenceToken, images: .passthrough,
        enriched: counted <= MarkdownRenderer.maximumEnrichedByteCount, sourcePositions: options.sourcePositions))
      return BuiltPage(html: MarkdownRenderer.body(page, palette: options.palette), hasOutline: page.outlineHeadingCount >= 2,
                       positionedSource: page.positionedSource, codeBlocks: page.codeBlocks)
    case .html:
      return BuiltPage(html: source)
    case .json:
      if let pretty = MarkdownRenderer.prettyJSON(data) {
        try Task.checkCancellation()
        return BuiltPage(html: jsonPage(MarkdownRenderer.jsonDocument(pretty), palette: options.palette), formattedJSON: true)
      }
    default: break
    }
    return textBuilt(source, palette: options.palette)
  }

  /// A file's own text under the reader's palette.
  public static func textPage(_ source: String, palette: String) -> String {
    "<style>" + MarkdownRenderer.stylesheet + palette + "</style><article><pre>" + MarkdownRenderer.escaped(source)
      + "</pre></article>"
  }

  /// The shared JSON page body under the reader's palette.
  public static func jsonPage(_ body: String, palette: String) -> String {
    "<style>" + MarkdownRenderer.stylesheet + palette + "</style>" + body
  }

  /// A Markdown file's words, its first top-level heading and the start of its first line that is not a heading, for
  /// the mobile app's history.
  public static func summary(of source: String) -> (wordCount: Int, title: String?, excerpt: String) {
    let lines = source.split(whereSeparator: \.isNewline)
    return (source.split(whereSeparator: \.isWhitespace).count,
            lines.first(where: { $0.hasPrefix("# ") }).map { String($0.dropFirst(2)) },
            String((lines.first { !$0.hasPrefix("#") } ?? "").prefix(200)))
  }

  private static func textBuilt(_ source: String, palette: String) -> BuiltPage {
    BuiltPage(html: textPage(source, palette: palette), showsOwnText: true)
  }

  private static func isTable(_ kind: Kind) -> Bool {
    if case .table = kind { return true }
    return false
  }

  private static func structured(_ data: Data, kind: Kind) throws -> String {
    if case .table(let delimiter) = kind { return try StructuredPreview.table(data, delimiter: delimiter) }
    return try StructuredPreview.notebook(data)
  }
}
