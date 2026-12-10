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
