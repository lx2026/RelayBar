#if os(macOS)
import CompositionFixtures
import DocumentReview
import Foundation
import RelayTransport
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

@Test @MainActor func selectedPassageWritesSharedFormatAndConcurrentEditIsReapplied() async throws {
  let peer = try OpenSSHFixture()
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
  let preview = try await HTMLPreview(path: path, html: document.source, files: adapter, scripts: false, internet: false, comments: model)
  preview.onReady = { web in await model.attach(web, document: document, literal: false, files: adapter) }
  try await preview.load()
  let deadline = ContinuousClock.now + .seconds(6)
  while model.selection == nil {
    _ = try? await preview.web.callAsyncJavaScript("""
      const text = document.querySelector('p').firstChild;
      const r = document.createRange(); r.setStart(text, 0); r.setEnd(text, 12);
      getSelection().removeAllRanges(); getSelection().addRange(r);
      document.dispatchEvent(new Event('contextmenu'));
      """, in: nil, contentWorld: .defaultClient)
    guard .now < deadline else { throw URLError(.timedOut) }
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

/// What an earlier build left beside a document on a host, read and saved over SFTP: renamed in place, read where it
/// is when that fails, and the current name used when both are there.
@Test @MainActor func earlierCommentsAreRenamedInPlaceOverSFTP() async throws {
  let peer = try OpenSSHFixture()
  defer { peer.cleanup() }
  try await peer.start()
  var configuration = SessionConfiguration(host: "127.0.0.1", port: peer.port, username: NSUserName()) { _ in true }
  configuration.signer = FixtureSigner(key: SigningKey(peer.signingKey))
  let session = SSHSession(configuration)
  _ = try await session.resume()
  let client = try await session.sftp()
  let adapter = RemoteAdapter(session: session)
  let fm = FileManager.default
  func earlier(_ body: String) -> Data {
    Data(#"{"format":"frame-comments","version":1,"comments":[{"id":"one","status":"open","body":"\#(body)","quote":{"exact":"passage"}}]}"#.utf8)
  }
  func contents(_ folder: URL) -> [String: Data] {
    let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
    return Dictionary(uniqueKeysWithValues: names.map { ($0, (try? Data(contentsOf: folder.appending(path: $0))) ?? Data()) })
  }
  func folder(_ name: String, documents: [String: Data]) throws -> URL {
    let folder = peer.folder.appending(path: name)
    let comments = folder.appending(path: ".frame/comments")
    try fm.createDirectory(at: comments, withIntermediateDirectories: true)
    for (document, data) in documents {
      try Data("A passage".utf8).write(to: folder.appending(path: document))
      try data.write(to: comments.appending(path: document + ".json"))
    }
    return folder
  }
  func document(_ url: URL) async throws -> String { try await client.realpath(url.path) }

  // A read-only folder: read where it is, nothing changes.
  let locked = try folder("locked", documents: ["report.md": earlier("Kept")])
  let lockedFiles = contents(locked.appending(path: ".frame/comments"))
  for url in [locked.appending(path: ".frame/comments"), locked.appending(path: ".frame"), locked] {
    try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: url.path)
  }
  defer {
    for url in [locked, locked.appending(path: ".frame"), locked.appending(path: ".frame/comments")] {
      try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }
  }
  #expect(try await adapter.comments(for: document(locked.appending(path: "report.md")))?.comments.map(\.body) == ["Kept"])
  #expect(contents(locked.appending(path: ".frame/comments")) == lockedFiles)
  #expect(!fm.fileExists(atPath: locked.appending(path: ".relaybar").path))

  // Both folders: the current file is used and the earlier one left alone; a file only in the earlier one moves across.
  let both = try folder("both", documents: ["report.md": earlier("Earlier"), "plan.md": earlier("Plan")])
  try Data("A passage".utf8).write(to: both.appending(path: "plan.md"))
  let current = both.appending(path: ".relaybar/comments")
  try fm.createDirectory(at: current, withIntermediateDirectories: true)
  var now = CommentsFile(document: .init(name: "report.md"))
  try now.apply(.add(ReaderComment(id: "current", body: "Current", quote: .init(exact: "passage"))))
  try now.encoded().write(to: current.appending(path: "report.md.json"))
  #expect(try await adapter.comments(for: document(both.appending(path: "report.md")))?.comments.map(\.id) == ["current"])
  #expect(contents(both.appending(path: ".frame/comments")).keys.sorted() == ["plan.md.json", "report.md.json"])
  #expect(try await adapter.comments(for: document(both.appending(path: "plan.md")))?.comments.map(\.body) == ["Plan"])
  #expect(contents(current)["plan.md.json"] == earlier("Plan"), "moved across, byte for byte")
  #expect(contents(both.appending(path: ".frame/comments")) == ["report.md.json": earlier("Earlier")])

  // Only the earlier folder: renamed when read, the same files byte for byte, and a save writes the current format.
  let renamed = try folder("renamed", documents: ["report.md": earlier("Report"), "other.md": earlier("Other")])
  let files = contents(renamed.appending(path: ".frame/comments"))
  let path = try await document(renamed.appending(path: "report.md"))
  #expect(try await adapter.comments(for: path)?.comments.map(\.body) == ["Report"])
  #expect(!fm.fileExists(atPath: renamed.appending(path: ".frame").path))
  #expect(contents(renamed.appending(path: ".relaybar/comments")) == files)
  let comment = ReaderComment(id: "two", body: "Added", quote: .init(exact: "passage"))
  _ = try await adapter.apply(.add(comment), for: path, facts: .init(name: "report.md"), lines: [:])
  let saved = try Data(contentsOf: renamed.appending(path: ".relaybar/comments/report.md.json"))
  let json = try #require(try JSONSerialization.jsonObject(with: saved) as? [String: Any])
  #expect(json["format"] as? String == "relaybar-comments")
  await session.suspend()
}
#endif
