import DocumentReview
import PreviewSupport
import Foundation
import WebKit

/// A reader page's handler for `relay-document`: the shared handler, answering from the page's `DocumentScheme`.
@MainActor package final class DocumentSchemeHandler: DocumentReview.DocumentSchemeHandler {
  package let scheme: DocumentScheme
  package var html: String
  package var files: (any RemoteFiles)?

  /// An HTML page (`folderOnly`) reads its own folder within the shared budget; a Markdown page reads under the host
  /// root.
  package init(path: String, html: String, files: (any RemoteFiles)?, folderOnly: Bool = false) {
    scheme = .init(path: path, folderOnly: folderOnly)
    self.html = html
    self.files = files
    super.init(policy: folderOnly ? MobileScheme.policy : MobileScheme.markdownPolicy)
  }

  override package var source: (any DocumentResourceSource)? { DocumentScheme.Source(scheme: scheme, files: files) }

  /// The page itself as given, or a file of its folder as its extension's type.
  override package func work(for url: URL, path: String, from source: any DocumentResourceSource) throws -> Work {
    if url == scheme.mainURL {
      let html = Data(html.utf8)
      return { [self] in serve(html, for: url, mimeType: "text/html") }
    }
    return { [self] in
      let bytes = try await read(path, limit: PreviewLimits.asset, from: source)
      return serve(bytes, for: url, mimeType: SchemePolicy.mimeType(forExtension: url.pathExtension))
    }
  }
}
