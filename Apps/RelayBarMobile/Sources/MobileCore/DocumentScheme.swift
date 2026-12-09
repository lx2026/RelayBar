import DocumentReview
import PreviewSupport
import Foundation
import UniformTypeIdentifiers

/// The mobile reader's scheme: a page's policy travels in the page itself (`HTMLPreview`), and the folder's files a
/// page asks for come within the shared budget.
package enum MobileScheme {
  package static let policy = SchemePolicy(
    scheme: "relay-document", headers: nil, metaPolicy: nil, budget: (PreviewLimits.requests, PreviewLimits.page))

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
  private var requested: Set<String> = []
  private var assets: [String: Data] = [:]
  private var totalBytes = 0
  nonisolated let folderOnly: Bool
  package init(path: String, folderOnly: Bool = false) {
    self.folderOnly = folderOnly
    var components = URLComponents()
    components.scheme = MobileScheme.policy.scheme
    components.host = UUID().uuidString.lowercased()
    components.path = path.hasPathPrefix("/") ? path : "/" + path
    mainURL = components.url!
  }
  package func response(for url: URL, html: String, files: (any RemoteFiles)?) async throws -> (
    URLResponse, Data
  ) {
    guard url.scheme == mainURL.scheme, url.host == mainURL.host, url.user == nil, url.port == nil
    else { throw URLError(.badURL) }
    let bytes: Data
    let type: String
    if url == mainURL {
      bytes = Data(html.utf8)
      type = "text/html"
    } else {
      guard let files else { throw URLError(.notConnectedToInternet) }
      let source = Source(scheme: self, files: files)
      bytes = try await source.data(at: url.path(percentEncoded: false), limit: PreviewLimits.asset)
      type = SchemePolicy.mimeType(forExtension: url.pathExtension)
    }
    return (MobileScheme.policy.response(for: url, mimeType: type, length: bytes.count), bytes)
  }

  /// The page's folder on the host: below the page's own folder for an HTML file, below the host root for Markdown.
  package struct Source: DocumentResourceSource {
    let scheme: DocumentScheme
    let files: any RemoteFiles
    package var host: String { scheme.mainURL.host ?? "" }
    package func data(at path: String, limit: Int) async throws -> Data {
      if scheme.folderOnly { return try await scheme.asset(at: path, files: files, limit: limit) }
      return try await AssetFolder(document: "/page", files: files).read(relative: String(path.dropFirst()))
    }
  }

  fileprivate func asset(at path: String, files: any RemoteFiles, limit asset: Int) async throws -> Data {
    if let data = assets[path] { return data }
    let directory = (mainURL.path(percentEncoded: false) as NSString).deletingLastPathComponent
    guard !path.pathParts().contains(".."), !path.containsPathByte("\\"),
      path.hasPathPrefix(directory == "/" ? "/" : directory + "/")
    else { throw URLError(.noPermissionsToReadFile) }
    guard requested.contains(path) || requested.count < MobileScheme.policy.budget.requests
    else { throw URLError(.dataLengthExceedsMaximum) }
    requested.insert(path)
    let root = try await files.resolve(directory)
    let target = try await files.resolve(path)
    guard !ReaderReservedNames.isReserved(path: path), !ReaderReservedNames.isReserved(path: target), target.hasPathPrefix(root == "/" ? "/" : root + "/") else { throw URLError(.noPermissionsToReadFile) }
    let limit = min(asset, MobileScheme.policy.budget.bytes - totalBytes)
    let data = try await files.read(target, limit: limit)
    // Another request for this path may have finished during the read.
    if let cached = assets[path] { return cached }
    guard data.count <= limit, data.count <= MobileScheme.policy.budget.bytes - totalBytes
    else { throw URLError(.dataLengthExceedsMaximum) }
    assets[path] = data
    totalBytes += data.count
    return data
  }
}
