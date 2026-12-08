/// Which viewer shows a file, in RelayBar's reader and in the mobile reader. Each app decides it in one place from
/// the file's format, and every place that acts differently by viewer switches over it with no `default`, so a new
/// viewer is a compile error wherever it has not been handled yet.
public enum ReaderViewer: String, CaseIterable, Sendable {
    /// A page in WebKit: Markdown, HTML, text, JSON, a notebook or a table, rendered or as its own text.
    case page
    /// A still image.
    case image
    /// A video in the player.
    case video
    /// A PDF in PDFKit's view: its pages, its outline and its own find.
    case pdf
}
