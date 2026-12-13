import Foundation

/// What the reader does with a tapped link (Task 117), as RelayBar's reader does: Copy on a code block, a jump within
/// the page, HTTP, HTTPS and email links handed to the system, a file beside the page opened in the reader, and a
/// short notice for every other link.
public enum ReaderLink: Equatable, Sendable {
  case copy(Int)
  case anchor(String)
  case external(URL)
  case file(String)
  case refused(String)

  /// Brings the element a jump within the page names into view, or the top of the page for an empty name.
  public static let scrollScript = """
    const target = fragment === '' ? document.body : (document.getElementById(fragment) ?? document.getElementsByName(fragment)[0]);
    target?.scrollIntoView();
    """

  /// `page` is the page's own address, whose path is the document's path on the host.
  public static func classify(_ url: URL, page: URL, token: String) -> Self {
    if !token.isEmpty, let index = MarkdownRenderer.copiedBlockIndex(from: url, referenceToken: token) {
      return .copy(index)
    }
    if url.scheme == page.scheme {
      guard url.host == page.host, url.user == nil, url.password == nil, url.port == nil else {
        return .refused(ReaderLinkNotice.refused(url))
      }
      let path = url.path(percentEncoded: false)
      return path.utf8.elementsEqual(page.path(percentEncoded: false).utf8) ? .anchor(url.fragment(percentEncoded: false) ?? "") : .file(path)
    }
    if ReaderLinkNotice.externalSchemes.contains(url.scheme?.lowercased() ?? "") { return .external(url) }
    return .refused(ReaderLinkNotice.refused(url))
  }
}
