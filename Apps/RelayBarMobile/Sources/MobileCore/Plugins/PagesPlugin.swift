import Composition
import PreviewSupport
import DocumentReview
import ReaderCore

extension Plugin {
  /// The reader's built-in page kinds, Markdown, text, JSON and HTML, and their formats in each place.
  package static let pages = Plugin(
    builtIn: "page", parts: [BuiltInKinds.pageExtension, BuiltInFormats([.markdown, .text, .json, .html])])
}

extension BuiltInKinds {
  // The page kinds, their viewer and their reader part.
  static let markdown = page(
    "markdown", PreviewFileTypes.markdown, title: "Markdown", typeName: "Markdown", glyph: "doc.text", group: .documents)
  static let text = page("text", PreviewFileTypes.text, title: "Text", typeName: "Text", glyph: "doc.text", group: .documents)
  static let json = page("json", PreviewFileTypes.json, title: "Json", typeName: "JSON", glyph: "curlybraces", group: .documents)
  static let html = page(
    "html", PreviewFileTypes.html, title: "Html", typeName: "HTML", glyph: "chevron.left.forwardslash.chevron.right",
    group: .documents)
  /// Markdown, text, JSON, HTML, notebooks and tables in WebKit. JSON over the formatting limit still opens, as text.
  static let pageViewer = FileViewerDefinition(
    id: .page, kinds: ["markdown", "text", "json", "html", "notebook", "table"],
    capabilities: { kind in
      var capabilities: ViewerCapabilities = [.find, .comments]
      if kind == "markdown" { capabilities.insert(.outline) }
      return capabilities
    },
    presentation: .column, rail: .outline,
    limits: ViewerLimits(maximumBytes: [
      "markdown": Int64(PreviewLimits.document), "html": Int64(PreviewLimits.document),
      "text": Int64(PreviewLimits.document), "json": Int64(PreviewLimits.document),
      "notebook": Int64(StructuredPreview.limit), "table": Int64(StructuredPreview.limit),
    ]),
    remote: RemoteLoadPolicy(fetch: .wholeOriginal, cacheVersion: .content),
    // A folder's grid shows a Markdown or text file's excerpt, and any other page's glyph.
    tiles: { kind in
      let picture: TilePolicy.Picture = kind == "markdown" || kind == "text" ? .page : .glyph
      return TilePolicy(local: picture, remote: picture)
    },
    makeSession: { _ in throw ReaderCoreError("The page viewer is not on the stage yet.") })
  package static let pageExtension = ReaderExtension(id: "page", kinds: [markdown, text, json, html])
}
