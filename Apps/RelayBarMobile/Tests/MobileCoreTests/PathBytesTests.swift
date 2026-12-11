import DocumentReview
import Foundation
import PreviewSupport
import Testing

@testable import MobileCore

/// Serves a few named files and records which were read.
private actor NamedFiles: RemoteFiles {
  let names: Set<String>
  var reads: [String] = []
  init(_ names: Set<String>) { self.names = names }
  func home() -> String { "/" }
  func resolve(_ path: String) -> String { path }
  func list(_ path: String) -> [FileRow] { [] }
  func stat(_ path: String) -> FileStamp { .init(size: 4, modified: 1, directory: false) }
  func read(_ path: String, limit: Int) throws -> Data {
    guard names.contains(path) else { throw CocoaError(.fileNoSuchFile) }
    reads.append(path)
    return Data("byte".utf8)
  }
}

/// A name may start with a combining mark (U+0301). Read as Swift characters, the "/" before it joins it and the path
/// loses a part; split on the byte "/" it keeps the same parts the Mac and the host see.
@Test @MainActor func pathsSplitOnTheSlashByteBeforeACombiningMark() async throws {
  let mark = "\u{301}"
  #expect(CommentsFile.path(for: "/notes/\(mark)report.md") == "notes/.relaybar/comments/\(mark)report.md.json")
  let files = NamedFiles(["/\(mark)notes/art.png", "/notes/\(mark)art.png"])
  #expect(
    try await AssetFolder(document: "/\(mark)notes/report.md", files: files).read(relative: "art.png")
      == Data("byte".utf8))
  let page = DocumentSchemeHandler(path: "/notes/report.html", html: "", files: files, folderOnly: true)
  let image = try #require(URL(string: "%CC%81art.png", relativeTo: page.scheme.mainURL)?.absoluteURL)
  #expect(image.path(percentEncoded: false) == "/notes/\(mark)art.png")
  let bytes = try #require(try await page.answer(URLRequest(url: image))).data
  #expect(bytes == Data("byte".utf8))
  #expect(await files.reads == ["/\(mark)notes/art.png", "/notes/\(mark)art.png"])
}
