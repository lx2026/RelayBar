import DocumentReview
import AppKit
import BridgeProtocol
import SwiftUI
import XCTest
import WebKit
@testable import Frame
@testable import FrameKit

@MainActor final class RemoteReviewTests: XCTestCase {
  func testHostNamesCacheOpeningRefreshAndIncompleteNotice() async throws {
    let root = try makeSearchLibrary(self, [:])
    let peer = ReviewPeer(root, names: true)
    let client = RelayRemoteClient(transport: { try await peer.send($0) }, cacheRoot: root, sharedRoot: { root })
    let composition = FrameComposition(preferencesURL: root.appendingPathComponent("prefs.json"), remoteSession: FixedRemoteSession(client))
    let (store, catalog) = try await openSearchStore(self, root, composition: composition)
    defer { withExtendedLifetime(catalog) {} }
    await store.refreshRemoteLocations()
    let choices = try await store.quickOpenRows("")
    let location = try XCTUnwrap(choices.first { $0.id == "remote:docs" })
    store.openQuickRow(location)
    try await waitUntil { store.remoteFolders?.reviewLibrary != nil && !store.isScanning }

    let now = Date()
    await store.prepareQuickOpen(now: now)
    XCTAssertEqual(store.quickOpenStatus, "Folder limit reached.")
    await store.prepareQuickOpen(now: now.addingTimeInterval(299))
    let first = await peer.namesCount
    XCTAssertEqual(first, 1)
    await store.prepareQuickOpen(now: now.addingTimeInterval(300))
    let second = await peer.namesCount
    XCTAssertEqual(second, 2)
    store.refresh()
    try await waitUntil { !store.isScanning }
    await store.prepareQuickOpen()
    let third = await peer.namesCount
    XCTAssertEqual(third, 3)
    let start = ContinuousClock.now
    let rows = try await store.quickOpenRows("plmd")
    print("096 host palette", start.duration(to: .now))
    XCTAssertLessThan(start.duration(to: .now), .milliseconds(100))
    let file = try XCTUnwrap(rows.first)
    XCTAssertEqual(file.title, "plan.md")
    XCTAssertNil(store.remoteFolders?.cachedFiles(at: "/docs/one/two/three"))
    store.openQuickRow(file)
    try await waitUntil { store.selectedPhoto?.relativePath == "/docs/one/two/three/plan.md" }
    store.noteDisplayed(try XCTUnwrap(store.selectedPhoto))
    let empty = try await store.quickOpenRows("")
    XCTAssertEqual(empty.first?.title, "plan.md")
  }

  func testHostHitOpensMarkedAndCommentSaveMergesAnExternalEdit() async throws {
    let root = try makeSearchLibrary(self, [:])
    let fixture = ReviewPeer(root)
    let client = RelayRemoteClient(transport: { try await fixture.send($0) }, cacheRoot: root.appendingPathComponent("cache"),
                                   sharedRoot: { root })
    let session = FixedRemoteSession(client)
    let composition = FrameComposition(preferencesURL: root.appendingPathComponent("prefs.json"), remoteSession: session)
    let (store, catalog) = try await openSearchStore(self, root, composition: composition)
    await store.openRemote(RemoteSearchTests.source, path: "/docs")
    let host = NSHostingView(rootView: FrameRootView(store: store, modelContainer: catalog))
    let window = QuietWindow(size: NSSize(width: 1000, height: 700), styleMask: [.titled])
    window.contentView = host; window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    XCTAssertNil(store.remoteFolders?.cachedFiles(at: "/docs/nested"))
    await store.prepareQuickOpen()
    XCTAssertEqual(store.quickOpenStatus, "Update RelayBar to find files in every folder")
    XCTAssertEqual(store.search.hostWait, .milliseconds(400))
    for typed in ["a", "7"] {
      try await searchAndSettle(store, typed)
      XCTAssertEqual(store.searchResults.map(\.photo.name), ["a7.txt"])
      XCTAssertTrue(store.searchSummary.notices.contains("Type another character to search the host"))
    }
    let shortQueryWalks = await fixture.searches
    XCTAssertEqual(shortQueryWalks, 0)
    for typed in ["海", "é"] { try await searchAndSettle(store, typed) }
    store.setSearchQuery("superseded")
    for _ in 0..<200 where !(await fixture.pending) { try await Task.sleep(for: .milliseconds(10)) }
    let pending = await fixture.pending
    XCTAssertTrue(pending)
    try await searchAndSettle(store, "harbor")
    let released = await fixture.released
    XCTAssertTrue(released)
    let hit = try XCTUnwrap(store.searchResults.first)
    XCTAssertEqual(hit.photo.name, "plan.md")
    XCTAssertEqual(hit.match, .text(snippet: "The harbor keeper.", line: 3))
    XCTAssertEqual(store.searchSummary.notices, ["Folder limit reached."])
    store.setViewMode(.contactSheet)
    store.updateGridSelection([hit.id], currentID: hit.id)
    store.inspect(try XCTUnwrap(store.selectedPhoto, "An unlisted host result is selectable in the grid"))
    let renderer = store.documentRenderer, comments = composition.comments
    try await waitUntil { renderer.displayedDocument?.path == "nested/plan.md" && comments.isAvailable }
    var painted = 0
    for _ in 0..<100 where painted == 0 {
      painted = try await renderer.webView.evaluateJavaScript("CSS.highlights.get('frame-library-hit')?.size ?? 0",
        in: nil, contentWorld: .defaultClient) as? Int ?? 0
      if painted == 0 { try await Task.sleep(for: .milliseconds(20)) }
    }
    XCTAssertEqual(painted, 1)
    _ = try await renderer.webView.evaluateJavaScript("""
      (() => { const r=document.createRange(); r.selectNodeContents(document.querySelector('article p'));
      getSelection().removeAllRanges(); getSelection().addRange(r); return true })()
      """)
    try await waitUntil { comments.canAdd }
    comments.beginAdding()
    let saved = await comments.saveDraft("Please verify this.")
    XCTAssertTrue(saved, comments.message ?? "")
    try await waitUntil { comments.entries.count == 2 }
    XCTAssertEqual(Set(comments.entries.map(\.comment.body)), ["External note", "Please verify this."])
    let attempts = await fixture.saves
    XCTAssertEqual(attempts, 2)
    let searches = await fixture.searches
    XCTAssertEqual(searches, 4, "Opening a listed hit must not repeat the host search")
    renderer.appIsActive = { false }
    let before = await fixture.statCount
    await renderer.pollWhileActive()
    let inactive = await fixture.statCount
    XCTAssertEqual(inactive, before)
    renderer.appIsActive = { true }
    let reads = await fixture.readCount
    await renderer.pollWhileActive()
    let unchanged = await fixture.readCount
    XCTAssertEqual(unchanged, reads)
    try await fixture.externalReply()
    await renderer.pollWhileActive()
    let changed = await fixture.readCount
    XCTAssertEqual(changed, reads + 1)
    XCTAssertEqual(comments.entries.first?.comment.body, "Updated externally")
    renderer.find.open()
    renderer.find.setQuery("keeper")
    session.withdraw()
    await composition.runtime.settled()
    try await waitUntil { !comments.isAvailable }
    XCTAssertEqual(store.searchQuery, "")
    XCTAssertTrue(store.searchResults.isEmpty)
    XCTAssertNil(store.searchMarks)
    XCTAssertTrue(renderer.find.isOpen)
    XCTAssertEqual(renderer.find.query, "keeper")
    let remaining = try await renderer.webView.evaluateJavaScript("CSS.highlights.has('frame-library-hit')",
      in: nil, contentWorld: .defaultClient)
    XCTAssertEqual(remaining as? Bool, false)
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
  var capabilities: [String] { names ? ["search", "comments", "names"] : ["search", "comments"] }
  init(_ root: URL, names: Bool = false) { self.root = root; self.names = names }

  let searchJob = UUID()
  var pending = false, released = false
  var statCount = 0, readCount = 0
  func externalReply() throws {
    let id = try XCTUnwrap(file?.comments.first?.id)
    try file?.apply(.edit(id: id, body: "Updated externally"))
    revision += 1
  }

  func send(_ request: BridgeRequest) async throws -> BridgeResponse {
    var reply = BridgeResponse(), result = BridgeAssetResult(), comments = BridgeComments()
    let entry = BridgeEntry(name: "plan.md", path: names ? "/docs/one/two/three/plan.md" : "/docs/nested/plan.md", directory: false,
                            size: Int64(doc.utf8.count), modified: "2026-11-24T12:00:00Z", fingerprint: "fixture")
    switch request.operation {
    case "catalog":
      reply.sources = [RemoteSearchTests.source]; reply.capabilities = capabilities
      reply.locations = [BridgeLocation(id: "docs", source: RemoteSearchTests.source, path: "/docs")]
    case "list":
      reply.listingID = UUID()
      if request.path == "/docs" {
        reply.entries = [BridgeEntry(name: "nested", path: "/docs/nested", directory: true, size: 0, modified: ""),
                         BridgeEntry(name: "a7.txt", path: "/docs/a7.txt", directory: false, size: 0, modified: "")]
        if request.openLibrary == true { reply.libraryID = grant; reply.capabilities = capabilities }
      } else { reply.entries = [entry] }
    case "names":
      XCTAssertTrue(names)
      XCTAssertEqual(request.libraryID, grant)
      namesCount += 1
      let files = ["one/two/three/plan.md"] + (1..<20_000).map { "docs/item-" + String($0) + ".txt" }
      let json: [String: Any] = ["files": files, "modified": Array(repeating: 1, count: files.count),
                                 "folders": ["one", "one/two", "one/two/three"], "notice": "Folder limit reached."]
      result.names = try JSONDecoder().decode(BridgeNames.self, from: JSONSerialization.data(withJSONObject: json))
      reply.asset = result
    case "search":
      searches += 1
      if request.query == "superseded" {
        pending = true; reply.status = "pending"; reply.jobID = searchJob
        return reply
      }
      XCTAssertEqual(request.libraryID, grant)
      let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(entry))
      let hit: [String: Any] = ["entry": encoded, "rank": 4, "snippet": "The harbor keeper.", "line": 3]
      let response: [String: Any] = ["hits": [hit], "files": 2, "folders": 2, "matched": 1, "notice": "Folder limit reached."]
      result.search = try JSONDecoder().decode(BridgeSearchResult.self, from: JSONSerialization.data(withJSONObject: response))
      reply.asset = result
    case "fetch":
      let job = UUID(), path = "FrameTransfers-fixture/\(job.uuidString)/plan.md"
      let url = root.appendingPathComponent(path)
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(doc.utf8).write(to: url)
      reply.cacheRelativePath = path; reply.jobID = job
    case "readComments":
      readCount += 1
      XCTAssertEqual(request.libraryID, grant)
      XCTAssertEqual(request.path, entry.path)
      if let file {
        comments.text = String(decoding: try file.encoded(), as: UTF8.self)
        comments.fingerprint = stamp
      }
      result.comments = comments; reply.asset = result
    case "saveComments":
      XCTAssertEqual(request.libraryID, grant)
      XCTAssertEqual(request.path, entry.path)
      saves += 1
      if saves == 1 {
        var external = CommentsFile(document: CommentDocumentFacts(name: entry.name))
        try external.apply(.add(FrameComment(body: "External note", quote: CommentQuote(exact: "keeper"))))
        file = external; revision += 1
        comments.conflict = true
      } else {
        XCTAssertEqual(request.fingerprint, stamp)
        file = try CommentsFile(data: Data(try XCTUnwrap(request.commentText).utf8))
        revision += 1; comments.fingerprint = stamp
      }
      result.comments = comments; reply.asset = result
    case "documentStat":
      statCount += 1
      var entries = [entry]
      let path = "/docs/nested/.frame/comments/plan.md.json"
      if request.paths?.contains(path) == true, file != nil {
        entries.append(BridgeEntry(name: "plan.md.json", path: path, directory: false, size: 100,
                                   modified: entry.modified, fingerprint: stamp))
      }
      result.entries = entries; reply.asset = result
    case "status":
      try await Task.sleep(for: .seconds(5))
      reply.status = "pending"; reply.jobID = searchJob
    case "release": if request.jobID == searchJob { released = true }
    case "rememberOpen": break
    default: throw BridgeError("Unexpected fixture operation " + request.operation)
    }
    return reply
  }
}
