import PreviewSupport
import RemoteHostContracts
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
  typealias Page = DocumentPageBuilder.BuiltPage
  /// `referenceToken` is carried by the page's Copy links so the renderer can tell them from links a document wrote.
  public static func markdown(_ source: String, referenceToken: String, paper: DocumentPaper) -> String {
    let page = try? DocumentPageBuilder.build(Data(), source: source, kind: .markdown,
                                              options: .init(referenceToken: referenceToken, palette: palette(paper)))
    return page?.html ?? ""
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
    // The same pages as the mobile app's, under the reader's palette so the paper is the column's. A notebook or a
    // table the page refuses, or one over its limit, reads as text, exactly as before Task 116.
    return try DocumentPageBuilder.build(
      data, source: source, kind: .init(extension: ext),
      options: .init(referenceToken: referenceToken, palette: palette(paper), asSource: asSource, sourcePositions: positions,
                     structured: structured ? .drawnOrText : .asText))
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

extension DocumentPageBuilder.Kind {
  /// The kind a file name's extension gives, by the shared file types; `text` for any other.
  init(extension ext: String) {
    let ext = ext.lowercased()
    if PreviewFileTypes.markdown.contains(ext) { self = .markdown }
    else if PreviewFileTypes.html.contains(ext) { self = .html }
    else if PreviewFileTypes.json.contains(ext) { self = .json }
    else if PreviewFileTypes.notebook.contains(ext) { self = .notebook }
    else if PreviewFileTypes.table.contains(ext) { self = .table(delimiter: ext == "tsv" ? "\t" : ",") }
    else { self = .text }
  }
}
