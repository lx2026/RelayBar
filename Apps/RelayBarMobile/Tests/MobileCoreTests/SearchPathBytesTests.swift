import DocumentReview
import Foundation
import RelayTransport
import Testing

@testable import MobileCore
@testable import MobileUI

// File Search and the folder list compare host paths by byte, as RelayBar does (Task 113, item 9). A "/" followed by a
// combining mark is one Swift character, so a name that starts with a mark was cut off from its folder; and two Unicode
// spellings of one name compare equal as characters though the host holds them as two names, so a folder or link in
// the other spelling of a place was taken as inside it. No window, app or real host is involved here.

private let mark = "\u{301}"
/// The same folder name, precomposed (the pinned place) and decomposed (another folder on the host).
private let composed = "/caf\u{e9}", decomposed = "/cafe\u{301}"

private func same(_ a: [String], _ b: [String]) -> Bool {
  a.map { Array($0.utf8) } == b.map { Array($0.utf8) }
}

/// A host whose folders, links and files are found by their bytes, never by a `String` key, which would join two
/// spellings.
private actor ByteFiles: RemoteFiles {
  let folders: [(path: String, rows: [FileRow])]
  let links: [(from: String, to: String)]
  let bodies: [(path: String, text: String)]
  init(folders: [(String, [String])], links: [(String, String)] = [], bodies: [(String, String)] = []) {
    self.bodies = bodies
    self.links = links
    self.folders = folders.map { folder in
      (
        folder.0,
        folder.1.map { name in
          let text = bodies.first { $0.0.isSamePath(folder.0 + "/" + name) }?.1
          return FileRow(
            name: name.hasSuffix("/") ? String(name.dropLast()) : name,
            stamp: .init(size: text.map { UInt64($0.utf8.count) }, modified: text == nil ? nil : 1, directory: name.hasSuffix("/")))
        }
      )
    }
  }
  func home() -> String { "/home" }
  func resolve(_ path: String) -> String { links.first { $0.from.isSamePath(path) }?.to ?? path }
  func list(_ path: String) -> [FileRow] { folders.first { $0.path.isSamePath(path) }?.rows ?? [] }
  func stat(_ path: String) throws -> FileStamp {
    let found = bodies.first(where: { $0.path.isSamePath(path) })?.text
    let text = try #require(found)
    return .init(size: UInt64(text.utf8.count), modified: 1, directory: false)
  }
  func read(_ path: String, limit: Int) throws -> Data {
    let found = bodies.first(where: { $0.path.isSamePath(path) })?.text
    return Data(try #require(found).utf8)
  }
}

private func search(_ index: NameIndex, _ query: String) async throws -> [String] {
  let found = await index.results(query, visits: [], since: nil, waitForIndex: true)
  let result = try #require(found)
  return result.1.map(\.id)
}

private func file(_ name: String) -> FolderListing {
  .init(rows: [.init(name: name, stamp: .init(directory: false))], truncated: false)
}

@Test func aFolderOpenedInAPlaceIsTakenIntoItsSearchByItsBytes() async throws {
  let store = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: store) }
  let files = ByteFiles(folders: [("/home", []), ("/notes", []), (composed, [])])
  let index = NameIndex(
    files: files, directory: store, profile: Profile(host: "test.invalid", account: "reader"),
    fingerprint: "pin", home: "/home", pins: ["/notes", composed])
  await index.prepare(deferred: false)
  #expect(try await search(index, "md").isEmpty)

  // A folder whose name starts with a combining mark, directly in the place: searched.
  await index.observed(file("marked.md"), folder: "/notes/\(mark)sub")
  let found = try await search(index, "marked")

  #expect(same(found, ["/notes/\(mark)sub/marked.md"]))
  // The other spelling of a pinned place is another folder: its files are not searched as the place's.
  await index.observed(file("secret.md"), folder: decomposed + "/x")
  await index.observed(file("secret.md"), folder: decomposed)
  // Refused before and still: a ".." part, alone or with a mark after its "/", and the sibling that shares the prefix.
  await index.observed(file("secret.md"), folder: "/notes/../etc")
  await index.observed(file("secret.md"), folder: "/notes/../\(mark)x")
  await index.observed(file("secret.md"), folder: "/notesx")
  await index.observed(file("secret.md"), folder: "/notes/..\(mark)/x")
  #expect(try await search(index, "secret").isEmpty)
  await index.stop()
}

@Test func aPlaceOrADocumentThatResolvesToTheOtherSpellingIsNotRead() async throws {
  let store = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: store) }
  let files = ByteFiles(
    folders: [("/home", ["plain.md", "\u{e9}.md"]), (composed, ["pinned.md"])],
    links: [(composed, decomposed), ("/home/\u{e9}.md", "/home/e\(mark).md")],
    bodies: [("/home/plain.md", "plainword"), ("/home/\u{e9}.md", "linkedword")])
  let index = NameIndex(
    files: files, directory: store, profile: Profile(host: "test.invalid", account: "reader"),
    fingerprint: "pin", home: "/home", pins: [composed])
  await index.prepare(deferred: false)
  let found = try await search(index, "plainword")

  #expect(same(found, ["/home/plain.md"]), "the text of a document is searched")
  #expect(try await search(index, "linkedword").isEmpty, "a document that is a link to the other spelling is not read")
  #expect(try await search(index, "pinned").isEmpty, "a place that is a link to the other spelling is not listed")
  await index.stop()
}

@Test func aFileSpelledAsAnotherFormOfACompanionStaysInTheList() throws {
  let stamp = FileStamp(directory: false)
  let rows = ["\u{e9}.jpg", "\u{e9}.jpg.json", "e\(mark).jpg.json", "\(mark)z.jpg", "\(mark)z.jpg.json"].map {
    FileRow(name: $0, stamp: stamp)
  }
  let grouped = groupedRows(rows)
  try #require(same(grouped.map(\.name), ["\u{e9}.jpg", "e\(mark).jpg.json", "\(mark)z.jpg"]))
  #expect(same(grouped[0].companions, ["\u{e9}.jpg.json"]))
  #expect(grouped[1].companions.isEmpty)
  #expect(same(grouped[2].companions, ["\(mark)z.jpg.json"]))
}

/// Two folders whose names differ only in Unicode spelling are two folders on the host (Task 113, item 10). The index
/// keyed them by character, so one folder's names and text stood for both and a hit could open the other folder.
@Test func twoFoldersSpelledDifferentlyAreIndexedSearchedAndSavedApart() async throws {
  let store = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: store) }
  let precomposed = "/home/caf\u{e9}", combining = "/home/cafe\u{301}"
  let files = ByteFiles(
    folders: [("/home", ["caf\u{e9}/", "cafe\u{301}/"]), (precomposed, ["a.md"]), (combining, ["a.md"])],
    bodies: [(precomposed + "/a.md", "composedword"), (combining + "/a.md", "combiningword")])
  let profile = Profile(host: "test.invalid", account: "reader")
  func index() -> NameIndex {
    NameIndex(files: files, directory: store, profile: profile, fingerprint: "pin", home: "/home", pins: [])
  }
  let first = index()
  await first.prepare(deferred: false)
  let both = [precomposed + "/a.md", combining + "/a.md"]
  #expect(Set(try await search(first, "a.md").map(PathKey.init)) == Set(both.map(PathKey.init)))
  let folders = Set(try await search(first, "cafe").map(PathKey.init))
  #expect(folders.isSuperset(of: [precomposed, combining].map(PathKey.init)), "each folder is its own hit")
  #expect(same(try await search(first, "composedword"), [precomposed + "/a.md"]), "each document's own text")
  #expect(same(try await search(first, "combiningword"), [combining + "/a.md"]), "each document's own text")
  await first.stop()

  // What was saved reads back with both folders and both texts, before any walk.
  let second = index()
  await second.prepare(deferred: true)
  let saved = await second.results("a.md", visits: [], since: nil)
  #expect(Set(try #require(saved).1.map(\.id).map(PathKey.init)) == Set(both.map(PathKey.init)))
  await second.stop()
}

@Test func aFolderShownUnderHomeKeepsANameThatStartsWithAMark() {
  #expect(displayPath("/home/\(mark)notes", home: "/home").isSamePath("~/\(mark)notes"))
  #expect(displayPath("/home", home: "/home").isSamePath("~"))
  #expect(displayPath("/homex/notes", home: "/home").isSamePath("/homex/notes"))
}

#if os(macOS)
  import OpenSSHTestServer

  private struct ByteSigner: SSHSigner {
    let key: SigningKey
    func signingKey() async throws -> SigningKey { key }
  }

  /// Against real OpenSSH on this Mac: a file whose name starts with a combining mark is listed, found by File Search,
  /// opened and deleted; a file in a sibling folder that shares the place's prefix is never found and stays on disk.
  @Test func aMarkNameIsListedSearchedOpenedAndDeletedAndAFileOutsideIsLeftOnDisk() async throws {
    let peer = try OpenSSHFixture(forwarding: false)
    defer { peer.cleanup() }
    try await peer.start()
    let fm = FileManager.default
    for (folder, name) in [("docs", "\(mark)marked.md"), ("docs/\(mark)sub", "inner.md"), ("docsx", "keep.md")] {
      try fm.createDirectory(at: peer.folder.appending(path: folder), withIntermediateDirectories: true)
      try Data("# Body".utf8).write(to: peer.folder.appending(path: folder).appending(path: name))
    }
    var configuration = SessionConfiguration(host: "127.0.0.1", port: peer.port, username: NSUserName()) { _ in true }
    configuration.signer = ByteSigner(key: SigningKey(peer.signingKey))
    let session = SSHSession(configuration)
    _ = try await session.resume()
    defer { Task { await session.suspend() } }
    let files = RemoteAdapter(session: session)
    let root = try await files.resolve(peer.folder.path)
    let docs = root + "/docs"

    let rows = try await files.list(docs)
    #expect(same(rows.map(\.name).sorted(), ["\(mark)marked.md", "\(mark)sub"].sorted()))

    let store = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? fm.removeItem(at: store) }
    let index = NameIndex(
      files: files, directory: store, profile: Profile(host: "test.invalid", account: "reader"),
      fingerprint: "pin", home: docs, pins: [])
    await index.prepare(deferred: false)
    let hits = try await search(index, "marked")
    #expect(same(hits, [docs + "/\(mark)marked.md"]))
    let found = try await search(index, "inner")

    #expect(same(found, [docs + "/\(mark)sub/inner.md"]))
    #expect(try await search(index, "keep").isEmpty)
    await index.stop()

    let opened = try await files.read(try #require(hits.first), limit: 1 << 20)
    #expect(opened == Data("# Body".utf8))
    let row = try #require(rows.first { $0.name.isSamePath("\(mark)marked.md") })
    let remove = try #require(row.remove)
    try await remove()
    #expect(!fm.fileExists(atPath: peer.folder.appending(path: "docs/\(mark)marked.md").path))
    #expect(fm.fileExists(atPath: peer.folder.appending(path: "docsx/keep.md").path))
    #expect(fm.fileExists(atPath: peer.folder.appending(path: "docs/\(mark)sub/inner.md").path))
  }
#endif
