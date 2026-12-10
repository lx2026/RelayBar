import DocumentReview
import AppKit
import RemoteHostContracts
import SwiftUI
import XCTest
import WebKit
@testable import ReaderViews
@testable import ReaderKit

@MainActor final class RemoteReviewTests: XCTestCase {
  func testHostNamesCacheOpeningRefreshAndIncompleteNotice() async throws {
    let root = try makeSearchLibrary(self, [:])
    let peer = ReviewPeer(root, names: true)
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: peer.host, cacheRoot: root)
    let composition = ReaderComposition(preferencesURL: root.appendingPathComponent("prefs.json"), remoteSession: SessionDoubles(client))
    let (store, catalog) = try await openSearchStore(self, root, composition: composition)
    defer { withExtendedLifetime(catalog) {} }
    await store.refreshRemoteLocations()
    let choices = try await store.searchState.quickOpenRows("")
    let location = try XCTUnwrap(choices.first { $0.id == "remote:" + UUID.named("docs").uuidString })
    store.openQuickRow(location)
    try await waitUntil { store.remoteFolders?.reviewLibrary != nil && !store.scans.isScanning }

    let now = Date()
    await store.searchState.prepareQuickOpen(now: now)
    XCTAssertEqual(store.searchState.quickOpenStatus, "Folder limit reached.")
    await store.searchState.prepareQuickOpen(now: now.addingTimeInterval(299))
    let first = await peer.namesCount
    XCTAssertEqual(first, 1)
    await store.searchState.prepareQuickOpen(now: now.addingTimeInterval(300))
    let second = await peer.namesCount
    XCTAssertEqual(second, 2)
    store.refresh()
    try await waitUntil { !store.scans.isScanning }
    await store.searchState.prepareQuickOpen()
    let third = await peer.namesCount
    XCTAssertEqual(third, 3)
    let start = ContinuousClock.now
    let rows = try await store.searchState.quickOpenRows("plmd")
    print("096 host palette", start.duration(to: .now))
    XCTAssertLessThan(start.duration(to: .now), .milliseconds(100))
    let file = try XCTUnwrap(rows.first)
    XCTAssertEqual(file.title, "plan.md")
    XCTAssertNil(store.remoteFolders?.cachedFiles(at: "/docs/one/two/three"))
    store.openQuickRow(file)
    try await waitUntil { store.selectedPhoto?.relativePath == "/docs/one/two/three/plan.md" }
    store.noteDisplayed(try XCTUnwrap(store.selectedPhoto))
    let empty = try await store.searchState.quickOpenRows("")
    XCTAssertEqual(empty.first?.title, "plan.md")
  }
}

private actor ReviewPeer {
  let root: URL
  let grant = UUID()
  let doc = "# Plan\n\nThe harbor keeper."
  var file: CommentsFile?
  var revision = 0
  var stamp: String { String(repeating: "0", count: 64 - String(revision).count) + String(revision) }
  var saves = 0, searches = 0
  let names: Bool
  var namesCount = 0
  init(_ root: URL, names: Bool = false) { self.root = root; self.names = names }

  var pending = false, cancelled = false
  var statCount = 0, readCount = 0
  func externalReply() throws {
    let id = try XCTUnwrap(file?.comments.first?.id)
    try file?.apply(.edit(id: id, body: "Updated externally"))
    revision += 1
  }

  nonisolated var host: RemoteHost {
    RemoteHost.doubles(catalog: CatalogDouble(catalog: {
      .fixture([RemoteSearchTests.source], locations: [HostLocation(id: "docs", source: RemoteSearchTests.source, path: "/docs")])
    }), browsing: BrowsingDouble(list: { _, path, openLibrary, _ in await self.list(path, openLibrary) }, stats: { _, paths in await self.stats(paths) }), transfers: TransferDouble(fetch: { _, name, _, directory, _ in
      let file = directory.appendingPathComponent(name)
      try Data(self.doc.utf8).write(to: file)
      return file
    }), review: ReviewDouble(names: { try await self.names($0) }, search: { try await self.search($0, $1) }, comments: { try await self.comments($0, $1, $2, $3) }))
  }
  private var entry: HostEntry {
    HostEntry(name: "plan.md", path: names ? "/docs/one/two/three/plan.md" : "/docs/nested/plan.md", directory: false,
                size: Int64(doc.utf8.count), modified: "2026-11-24T12:00:00Z", fingerprint: "fixture")
  }
  private func list(_ path: String, _ openLibrary: Bool) -> HostListing {
    guard path == "/docs" else { return HostListing(id: UUID(), entries: [entry]) }
    return HostListing(id: UUID(), entries: [HostEntry(name: "nested", path: "/docs/nested", directory: true, size: 0, modified: ""),
                                              HostEntry(name: "a7.txt", path: "/docs/a7.txt", directory: false, size: 0, modified: "")],
                         libraryID: openLibrary ? grant : nil)
  }
  private func names(_ library: UUID) throws -> HostNames {
    XCTAssertEqual(library, grant)
    namesCount += 1
    let files = ["one/two/three/plan.md"] + (1..<20_000).map { "docs/item-" + String($0) + ".txt" }
    let json: [String: Any] = ["files": files, "modified": Array(repeating: 1, count: files.count),
                               "folders": ["one", "one/two", "one/two/three"], "notice": "Folder limit reached."]
    return try JSONDecoder().decode(HostNames.self, from: JSONSerialization.data(withJSONObject: json))
  }
  private func search(_ library: UUID, _ query: String) async throws -> HostSearchResult {
    searches += 1
    if query == "superseded" {
      pending = true
      do { try await Task.sleep(for: .seconds(60)) } catch { cancelled = true; throw error }
    }
    XCTAssertEqual(library, grant)
    let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(entry))
    let hit: [String: Any] = ["entry": encoded, "rank": 4, "snippet": "The harbor keeper.", "line": 3]
    let response: [String: Any] = ["hits": [hit], "files": 2, "folders": 2, "matched": 1, "notice": "Folder limit reached."]
    return try JSONDecoder().decode(HostSearchResult.self, from: JSONSerialization.data(withJSONObject: response))
  }
  private func comments(_ library: UUID, _ document: String, _ text: String?, _ expected: String?) throws -> HostComments {
    XCTAssertEqual(library, grant)
    XCTAssertEqual(document, entry.path)
    var comments = HostComments()
    guard let text else {
      readCount += 1
      if let file {
        comments.text = String(decoding: try file.encoded(), as: UTF8.self)
        comments.fingerprint = stamp
      }
      return comments
    }
    saves += 1
    if saves == 1 {
      var external = CommentsFile(document: CommentDocumentFacts(name: entry.name))
      try external.apply(.add(ReaderComment(body: "External note", quote: CommentQuote(exact: "keeper"))))
      file = external; revision += 1
      comments.conflict = true
    } else {
      XCTAssertEqual(expected, stamp)
      file = try CommentsFile(data: Data(text.utf8))
      revision += 1; comments.fingerprint = stamp
    }
    return comments
  }
  private func stats(_ paths: [String]) -> [HostEntry] {
    statCount += 1
    var entries = [entry]
    let path = "/docs/nested/.relaybar/comments/plan.md.json"
    if paths.contains(path), file != nil {
      entries.append(HostEntry(name: "plan.md.json", path: path, directory: false, size: 100, modified: entry.modified, fingerprint: stamp))
    }
    return entries
  }
}
