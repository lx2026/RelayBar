import Foundation

/// What a reader says when a clicked or tapped link is not opened, in RelayBar and the mobile app alike. The words are
/// those the Remote Files window's alerts used, with the link's own text where the page names it (Tasks 109 and 117).
public enum ReaderLinkNotice {
  /// The link schemes a reader hands to the system rather than refusing.
  public static let externalSchemes: Set<String> = ["https", "http", "mailto"]

  /// A wiki link, tag, footnote or a link with a scheme the reader does not open.
  public static func refused(_ url: URL) -> String {
    let value = url.pathComponents.count >= 3 ? decodedLinkValue(url.lastPathComponent) : nil
    switch url.scheme {
    case "relaybar-wiki": return "Wiki Link Not Opened" + (value.map { ": “\($0)”" } ?? "")
    case "relaybar-tag": return "Tag Not Opened" + (value.map { ": “#\($0)”" } ?? "")
    case "relaybar-footnote":
      return "Footnote" + (value.map { " \($0)" } ?? "") + ": The footnote is listed at the end of this document."
    default: return "Link Not Opened: RelayBar only opens absolute HTTP, HTTPS, and email links."
    }
  }

  /// A link to a file beside the document that is not there, or that the reader may not open.
  public static func missing(_ link: String) -> String { "Link Not Opened: “\(link)”" }

  /// The value an internal link carries, in URL-safe Base64 without padding.
  static func decodedLinkValue(_ token: String) -> String? {
    var text = token.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    while text.count % 4 != 0 { text += "=" }
    guard let data = Data(base64Encoded: text), let value = String(data: data, encoding: .utf8), !value.isEmpty,
      value.count <= 200
    else { return nil }
    return value
  }
}
