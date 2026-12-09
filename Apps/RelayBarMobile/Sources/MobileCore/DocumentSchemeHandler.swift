import DocumentReview
import Foundation
import WebKit

/// A reader page's handler for `relay-document`: the shared handler, answering from the page's `DocumentScheme`.
@MainActor package final class DocumentSchemeHandler: DocumentReview.DocumentSchemeHandler {
  package let scheme: DocumentScheme
  package var html: String
  package var files: (any RemoteFiles)?

  package init(path: String, html: String, files: (any RemoteFiles)?, folderOnly: Bool = false) {
    scheme = .init(path: path, folderOnly: folderOnly)
    self.html = html
    self.files = files
    super.init()
  }

  override package func accept(_ request: URLRequest) throws -> Work {
    return { [self] in
      guard let url = request.url else { throw URLError(.badURL) }
      let (response, data) = try await scheme.response(for: url, html: html, files: files)
      return (response, data)
    }
  }
}
