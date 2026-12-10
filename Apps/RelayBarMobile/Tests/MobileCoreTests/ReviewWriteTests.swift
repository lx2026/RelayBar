#if os(macOS)
import CompositionFixtures
import DocumentReview
import Foundation
import OpenSSHTestServer
import RelayTransport
import ReaderCore
import Testing
@testable import MobileCore

@MainActor func verifyReviewFiles(_ files: any RemoteFiles, url: URL) async throws {
  let path = try await files.resolve(url.path)
  let service = try #require(files.reviewFiles)
  let facts = CommentDocumentFacts(name: url.lastPathComponent)
  let parent = url.deletingLastPathComponent()
  let root = parent.appending(path: ".relaybar")
  let directory = root.appending(path: "comments")
  let target = directory.appending(path: facts.name + ".json")
  let fm = FileManager.default
  let comment = ReaderComment(id: "one", body: "First", quote: .init(exact: "Paragraph."))
  let first = try await service.apply(.add(comment), for: path, facts: facts, lines: [:])
  #expect(first.comments.map(\.id) == ["one"])
  #expect(try CommentsFile(data: Data(contentsOf: target)) == first)
  for folder in [root, directory] { #expect(try fm.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int == 0o700) }
  #expect(try fm.attributesOfItem(atPath: target.path)[.posixPermissions] as? Int == 0o600)
  try DocumentReviewFixture.json.write(to: target)
  let joined = try await service.apply(.add(comment), for: path, facts: facts, lines: [:])
  #expect(joined.comments.map(\.id) == ["quarter", "one"])
  let invalid = Data("{\"version\":2}".utf8)
  try invalid.write(to: target)
  await #expect(throws: CommentsError.unreadable) {
    try await service.apply(.delete(id: "one"), for: path, facts: facts, lines: [:])
  }
  #expect(try Data(contentsOf: target) == invalid)
  for bad in [path + "/../report.md", path + "/missing", directory.path + "/report.md.json"] {
    await #expect(throws: (any Error).self) { try await service.apply(.add(comment), for: bad, facts: facts, lines: [:]) }
  }
  #expect(try fm.contentsOfDirectory(atPath: directory.path) == [target.lastPathComponent])
  try fm.removeItem(at: root)
  let outside = parent.appending(path: "other")
  try fm.createDirectory(at: outside, withIntermediateDirectories: false)
  for link in [root, directory] {
    try fm.createSymbolicLink(at: link, withDestinationURL: outside)
    await #expect(throws: SFTPError.symbolicLink) {
      try await service.apply(.add(comment), for: path, facts: facts, lines: [:])
    }
    #expect(try fm.contentsOfDirectory(atPath: outside.path).isEmpty)
    try fm.removeItem(at: link)
    if link == root { try fm.createDirectory(at: root, withIntermediateDirectories: false) }
  }
}
#endif

#if os(macOS)
import WebKit
import os

private struct FixtureSigner: SSHSigner {
  let key: SigningKey
  func signingKey() async throws -> SigningKey { key }
}

/// Waits on the page's selection, not on the clock, so a busy machine cannot end the wait first.
@Test(.timeLimit(.minutes(1))) @MainActor func selectedPassageWritesSharedFormatAndConcurrentEditIsReapplied() async throws {
  let peer = try OpenSSHFixture(forwarding: false)
  defer { peer.cleanup() }
  try await peer.start()
  var configuration = SessionConfiguration(host: "127.0.0.1", port: peer.port, username: NSUserName()) { _ in true }
  configuration.signer = FixtureSigner(key: SigningKey(peer.signingKey))
  let session = SSHSession(configuration)
  _ = try await session.resume()
  let client = try await session.sftp()
  let url = peer.folder.appending(path: "report.html")
  let bytes = Data("<p>Revenue grew this quarter.</p>".utf8)
  try bytes.write(to: url)
  let path = try await client.realpath(url.path)
  let adapter = RemoteAdapter(session: session)
  let document = try await Format.html.render(path: path, file: .init(stamp: adapter.stat(path), data: bytes, date: Date()))
  let model = ReaderComments()
  let preview = try await HTMLPreview(path: path, html: document.source, files: adapter, scripts: false, internet: false, tools: PageTools(comments: model))
  let (attached, attaching) = AsyncStream.makeStream(of: Void.self)
  preview.onReady = { web in
    await model.attach(web, document: document, literal: false, files: adapter)
    attaching.yield()
  }
  try await preview.load()
  // Waits for the comments script to be attached, then for the page to report the selection; the limit only catches
  // a hang, since a loaded Mac can take WebKit several seconds.
  let guardTask = Task {
    try? await Task.sleep(for: .seconds(60))
    attaching.finish()
  }
  for await _ in attached { break }
  guardTask.cancel()
  while model.selection == nil {
    _ = try? await preview.web.callAsyncJavaScript("""
      const text = document.querySelector('p').firstChild;
      const r = document.createRange(); r.setStart(text, 0); r.setEnd(text, 12);
      getSelection().removeAllRanges(); getSelection().addRange(r);
      document.dispatchEvent(new Event('contextmenu'));
      """, in: nil, contentWorld: .defaultClient)
    try await Task.sleep(for: .milliseconds(80))
  }
  model.begin()
  #expect(await model.add("Check the table."))
  let review = try SFTPReview(client: client, document: path)
  let target = URL(fileURLWithPath: review.target)
  let saved = try CommentsFile(data: Data(contentsOf: target))
  let item = try #require(saved.comments.first)
  #expect(item.quote.exact == "Revenue grew")
  #expect(item.lines == CommentLineRange(start: 1, end: 1))
  let marks = try await preview.web.evaluateJavaScript("CSS.highlights.size", in: nil, contentWorld: .defaultClient)
  #expect((marks as? Int ?? 0) > 0)
  let second = ReaderComment(id: "two", body: "Another review", quote: .init(exact: "this quarter"))
  let attempts = OSAllocatedUnfairLock(initialState: 0)
  let result = try await review.apply(.edit(id: item.id, body: "Checked"), facts: .init(name: "report.html"), lines: [:]) { data, before in
    let attempt = attempts.withLock { $0 += 1; return $0 }
    if attempt == 1 {
      var other = saved
      try other.apply(.add(second))
      try other.encoded().write(to: target)
    }
    try await review.install(data, matching: before)
  }
  #expect(attempts.withLock { $0 } == 2)
  #expect(result.comments.map(\.body) == ["Checked", "Another review"])
  #expect(try CommentsFile(data: Data(contentsOf: target)) == result)
  #expect(try FileManager.default.contentsOfDirectory(atPath: review.folder) == ["report.html.json"])
  await session.suspend()
}

/// Only `.relaybar` is looked in over SFTP. Comments kept beside a document under any other folder name, such as one
/// an earlier build wrote, show nothing and are neither moved nor changed, also when a comment is added.
@Test @MainActor func commentsUnderAnotherFolderNameAreNeitherReadNorChangedOverSFTP() async throws {
  let peer = try OpenSSHFixture(forwarding: false)
  defer { peer.cleanup() }
  try await peer.start()
  var configuration = SessionConfiguration(host: "127.0.0.1", port: peer.port, username: NSUserName()) { _ in true }
  configuration.signer = FixtureSigner(key: SigningKey(peer.signingKey))
  let session = SSHSession(configuration)
  _ = try await session.resume()
  let client = try await session.sftp()
  let adapter = RemoteAdapter(session: session)
  let fm = FileManager.default
  let folder = peer.folder.appending(path: "other"), other = folder.appending(path: ".earlier/comments")
  try fm.createDirectory(at: other, withIntermediateDirectories: true)
  try Data("A passage".utf8).write(to: folder.appending(path: "report.md"))
  let kept = Data(#"{"format":"relaybar-comments","version":1,"comments":[{"id":"one","status":"open","body":"Kept","quote":{"exact":"passage"}}]}"#.utf8)
  try kept.write(to: other.appending(path: "report.md.json"))
  let path = try await client.realpath(folder.appending(path: "report.md").path)
  #expect(try await adapter.comments(for: path) == nil)
  let comment = ReaderComment(id: "two", body: "Added", quote: .init(exact: "passage"))
  _ = try await adapter.apply(.add(comment), for: path, facts: .init(name: "report.md"), lines: [:])
  #expect(try CommentsFile(data: Data(contentsOf: folder.appending(path: ".relaybar/comments/report.md.json"))).comments.map(\.body) == ["Added"])
  #expect(try fm.contentsOfDirectory(atPath: other.path) == ["report.md.json"])
  #expect(try Data(contentsOf: other.appending(path: "report.md.json")) == kept)
  await session.suspend()
}

/// A document whose name starts with a combining mark keeps its comments beside it, and a reserved folder followed by
/// such a name is still refused: the path is split on the byte "/".
@Test @MainActor func reviewPathsSplitOnTheSlashByte() async throws {
  let peer = try OpenSSHFixture(forwarding: false)
  defer { peer.cleanup() }
  try await peer.start()
  var configuration = SessionConfiguration(host: "127.0.0.1", port: peer.port, username: NSUserName()) { _ in true }
  configuration.signer = FixtureSigner(key: SigningKey(peer.signingKey))
  let session = SSHSession(configuration)
  _ = try await session.resume()
  let client = try await session.sftp()
  let mark = "\u{301}"
  let folder = try await client.realpath(peer.folder.path)
  let review = try SFTPReview(client: client, document: folder + "/\(mark)report.md")
  #expect(review.target == folder + "/.relaybar/comments/\(mark)report.md.json")
  #expect(review.folder == folder + "/.relaybar/comments")
  #expect(throws: SFTPError.invalidPath) { try SFTPReview(client: client, document: folder + "/.relaybar/\(mark)report.md") }
  await session.suspend()
}
#endif
