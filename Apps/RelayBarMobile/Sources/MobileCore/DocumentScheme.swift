import DocumentReview
import PreviewSupport
import Foundation
import UniformTypeIdentifiers

/// The mobile reader's scheme: a page's policy travels in the page itself (`HTMLPreview`), and the folder's files an
/// HTML page asks for come within the shared budget.
package enum MobileScheme {
  package static let policy = SchemePolicy(
    scheme: "relay-document", headers: nil, metaPolicy: nil, budget: (PreviewLimits.requests, PreviewLimits.page))
  /// A Markdown page's pictures, from anywhere under the host root, have no budget beyond each one's limit, as before
  /// the budget was shared.
  package static let markdownPolicy = SchemePolicy(
    scheme: "relay-document", headers: nil, metaPolicy: nil, budget: (.max, .max))

  /// An HTML file's policy: its scripts, and the internet when the host allows it.
  package static func htmlPolicy(internet: Bool) -> SchemePolicy {
    let sources = internet ? "relay-document: https: http:" : "relay-document:"
    var policy = MobileScheme.policy
    policy.metaPolicy =
      "default-src 'none'; img-src data: \(sources); style-src 'unsafe-inline' \(sources); font-src data: \(sources); script-src 'unsafe-inline' \(sources); media-src \(sources); connect-src \(sources); frame-src 'none'; form-action 'none'; base-uri 'none'; worker-src 'none'; webrtc 'block'"
    return policy
  }
}

/// A unique origin per page. Keeping the document's real directory in its URL allows WebKit
/// to resolve stylesheet, font and image references (including parent segments) normally.
package actor DocumentScheme {
  package nonisolated let mainURL: URL
  private var assets: [String: Data] = [:]
  nonisolated let folderOnly: Bool
  package init(path: String, folderOnly: Bool = false) {
    self.folderOnly = folderOnly
    var components = URLComponents()
    components.scheme = MobileScheme.policy.scheme
    components.host = UUID().uuidString.lowercased()
    components.path = path.hasPathPrefix("/") ? path : "/" + path
    mainURL = components.url!
  }
  /// The page's folder on the host: below the page's own folder for an HTML file, below the host root for Markdown.
  package struct Source: DocumentResourceSource {
    let scheme: DocumentScheme
    let files: (any RemoteFiles)?
    package var host: String { scheme.mainURL.host ?? "" }
    /// An HTML page's file stays in the page's folder, by its spelling, before it counts against the budget; a
    /// Markdown page's picture is checked as it is read.
    package func path(of url: URL) throws -> String {
      let path = url.path(percentEncoded: false)
      guard scheme.folderOnly, url != scheme.mainURL else { return path }
      let directory = (scheme.mainURL.path(percentEncoded: false) as NSString).deletingLastPathComponent
      guard !path.pathParts().contains(".."), !path.containsPathByte("\\"),
        path.hasPathPrefix(directory == "/" ? "/" : directory + "/")
      else { throw URLError(.noPermissionsToReadFile) }
      return path
    }
    package func data(at path: String, limit: Int) async throws -> Data {
      guard let files else { throw URLError(.notConnectedToInternet) }
      if scheme.folderOnly { return try await scheme.asset(at: path, files: files, limit: limit) }
      return try await AssetFolder(document: "/page", files: files).read(relative: String(path.dropFirst()))
    }
  }

  fileprivate func asset(at path: String, files: any RemoteFiles, limit: Int) async throws -> Data {
    if let data = assets[path] { return data }
    let directory = (mainURL.path(percentEncoded: false) as NSString).deletingLastPathComponent
    let root = try await files.resolve(directory)
    let target = try await files.resolve(path)
    guard !ReaderReservedNames.isReserved(path: path), !ReaderReservedNames.isReserved(path: target), target.hasPathPrefix(root == "/" ? "/" : root + "/") else { throw URLError(.noPermissionsToReadFile) }
    // `limit` is the handler's: the file's own limit or what is left of the page's budget, whichever is less.
    let data = try await files.read(target, limit: limit)
    // Another request for this path may have finished during the read.
    if let cached = assets[path] { return cached }
    guard data.count <= limit else { throw URLError(.dataLengthExceedsMaximum) }
    assets[path] = data
    return data
  }
}
