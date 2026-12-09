import DocumentReview
import RemoteHostContracts
import XCTest
@testable import ReaderKit

/// The session's one record of remote listings: what each reader of it is served, and what it keeps.
@MainActor
final class RemoteListingsTests: XCTestCase {
  private nonisolated static func listing(_ folder: String, files: [String]) -> ScanResult {
    FolderOpeningTests.remoteListing(folder, files: files)
  }

  func testAListingIsServedOnlyWhenMadeAtOrAfterTheTimeAsked() {
    let listings = RemoteListings(), made = Date(timeIntervalSince1970: 1_000), tree = UUID()
    listings.show(Self.listing("/a", files: ["x.md"]), source: "s", path: "/a", askedAt: made, viewer: tree, at: made)
    XCTAssertNotNil(listings.listing(source: "s", path: "/a", notBefore: made))
    XCTAssertNil(listings.listing(source: "s", path: "/a", notBefore: made.addingTimeInterval(1)), "Older than asked: listed again")
    XCTAssertNil(listings.listing(source: "other", path: "/a", notBefore: .distantPast), "Another host's folder is another folder")
    XCTAssertEqual(listings.shownFolders(source: "s", viewer: tree, since: made), ["/a"])
    XCTAssertEqual(listings.shownFolders(source: "s", viewer: tree, since: made.addingTimeInterval(1)), [])
    XCTAssertEqual(listings.shownFolders(source: "s", viewer: UUID(), since: .distantPast), [], "Another tree loaded nothing")
  }

  func testFoldersAreKeyedByTheirBytes() {
    let listings = RemoteListings()
    listings.record(Self.listing("/caf\u{E9}", files: ["x.md"]), source: "s", path: "/caf\u{E9}", askedAt: .now)
    XCTAssertNotNil(listings.latest(source: "s", path: "/caf\u{E9}"))
    XCTAssertNil(listings.latest(source: "s", path: "/cafe\u{301}"), "Two spellings are two folders on the host")
  }

  func testASetAsideListingIsServedToNoReaderButStillChecksADownload() {
    let listings = RemoteListings(), tree = UUID(), start = Date(timeIntervalSince1970: 1_000)
    for (index, path) in ["/a", "/a/b", "/ab"].enumerated() {
      let at = start.addingTimeInterval(Double(index))
      listings.show(Self.listing(path, files: ["x.md"]), source: "s", path: path, askedAt: at, viewer: tree, at: at)
    }
    let refreshed = start.addingTimeInterval(10)
    listings.setAside(source: "s", under: "/a", viewer: tree, where: { RemoteFolderIndex.contains($0, in: $1) }, at: refreshed)
    XCTAssertNil(listings.listing(source: "s", path: "/a", notBefore: .distantPast))
    XCTAssertNil(listings.listing(source: "s", path: "/a/b", notBefore: .distantPast))
    XCTAssertNil(listings.shown(source: "s", path: "/a", viewer: tree))
    XCTAssertNotNil(listings.listing(source: "s", path: "/ab", notBefore: .distantPast), "A sibling sharing the prefix is kept")
    XCTAssertEqual(listings.latest(source: "s", path: "/a")?.files.map(\.name), ["x.md"])
    XCTAssertEqual(listings.shownFolders(source: "s", viewer: tree, since: .distantPast), ["/ab"])
    let early = refreshed.addingTimeInterval(-1)
    listings.record(Self.listing("/a", files: ["late.md"]), source: "s", path: "/a", askedAt: early, at: refreshed.addingTimeInterval(1))
    XCTAssertNil(listings.listing(source: "s", path: "/a", notBefore: .distantPast),
                 "A listing asked for before the refresh, arriving after it, is served to no reader")
    XCTAssertEqual(listings.latest(source: "s", path: "/a")?.files.map(\.name), ["late.md"], "but still checks a download")
    listings.record(Self.listing("/a", files: ["x.md"]), source: "s", path: "/a", askedAt: refreshed.addingTimeInterval(2))
    XCTAssertNotNil(listings.listing(source: "s", path: "/a", notBefore: .distantPast), "Listing it again serves it again")
  }

  func testRemovedFilesLeaveOnlyTheShownListingUntilTheFolderIsListedAgain() {
    let listings = RemoteListings(), tree = UUID(), start = Date(timeIntervalSince1970: 1_000)
    var listed = Self.listing("/a", files: ["x.md", "y.md"])
    listed.limitedHost = true
    listings.show(listed, source: "s", path: "/a", askedAt: start, viewer: tree)
    listings.remove(["/a/x.md".pathKey], source: "s", at: start.addingTimeInterval(1))
    let shown = listings.shown(source: "s", path: "/a", viewer: tree)
    XCTAssertEqual(shown?.files.map(\.name), ["y.md"])
    XCTAssertEqual(shown?.photos.map(\.name), ["y.md"])
    XCTAssertEqual(shown?.limitedHost, true)
    XCTAssertEqual(listings.listing(source: "s", path: "/a", notBefore: .distantPast)?.files.map(\.name), ["x.md", "y.md"],
                   "What the host listed is what a document's resources and a download are checked against")
    XCTAssertEqual(listings.latest(source: "s", path: "/a")?.files.count, 2)
    listings.remove(["/a/y.md".pathKey], source: "other", at: start.addingTimeInterval(1))
    XCTAssertEqual(listings.shown(source: "s", path: "/a", viewer: tree)?.files.map(\.name), ["y.md"])
    listings.show(Self.listing("/a", files: ["x.md", "y.md"]), source: "s", path: "/a", askedAt: start.addingTimeInterval(2), viewer: tree)
    XCTAssertEqual(listings.shown(source: "s", path: "/a", viewer: tree)?.files.count, 2,
                   "A file restored on the host shows once the folder is listed again")
  }

  func testTheLeastRecentlyUsedListingGoesFirstAndTheNewestIsAlwaysKept() {
    let listings = RemoteListings(), start = Date(timeIntervalSince1970: 1_000)
    for index in 0..<RemoteListings.maximumFolders {
      let at = start.addingTimeInterval(Double(index))
      listings.record(Self.listing("/f\(index)", files: []), source: "s", path: "/f\(index)", askedAt: at, at: at)
    }
    _ = listings.listing(source: "s", path: "/f0", notBefore: .distantPast)
    let late = start.addingTimeInterval(10_000)
    listings.record(Self.listing("/new", files: []), source: "s", path: "/new", askedAt: late, at: late)
    XCTAssertNotNil(listings.latest(source: "s", path: "/f0"), "Read since, so used more recently than /f1")
    XCTAssertNil(listings.latest(source: "s", path: "/f1"))
    XCTAssertNotNil(listings.latest(source: "s", path: "/new"))

    let big = RemoteListings()
    big.record(Self.listing("/small", files: ["a.md"]), source: "s", path: "/small", askedAt: .now)
    big.record(Self.listing("/huge", files: (0..<RemoteListings.maximumFiles).map { "\($0).md" }), source: "s", path: "/huge", askedAt: .now)
    XCTAssertNil(big.latest(source: "s", path: "/small"), "Past the file limit, older listings go")
    XCTAssertNotNil(big.latest(source: "s", path: "/huge"), "The listing just made is kept, whatever its size")
    big.clear()
    XCTAssertNil(big.latest(source: "s", path: "/huge"))
  }

  /// Trees share the session's listings, but a tree never shows a folder as loaded that it did not load itself.
  func testTreesShareTheSessionsListingsButEachLoadsItsOwnFolders() async throws {
    let listings = RemoteListings(), source = HostSource(id: String(repeating: "a", count: 64), name: "host")
    let counter = ListingCounter()
    let tree = RemoteFolderIndex(source: source, path: "/a", listings: listings) { _, path in
      await counter.add(path); return Self.listing(path, files: ["x.md"])
    }
    _ = try await tree.load("/a")
    XCTAssertNotNil(listings.listing(source: source.id, path: "/a", notBefore: Date(timeIntervalSinceNow: -5)))
    _ = try await tree.load("/a")
    let afterTree = await counter.paths
    XCTAssertEqual(afterTree, ["/a"], "Within the minute the tree is shown its folder again from the session's listing")

    let other = RemoteFolderIndex(source: source, path: "/a", listings: listings) { _, path in
      await counter.add(path); return Self.listing(path, files: ["x.md"])
    }
    XCTAssertNil(other.cachedFiles(at: "/a"), "A tree that did not load the folder has no node for it")
    _ = try await other.load("/a")
    XCTAssertEqual(other.nodes["/a"]?.isLoaded, true, "A second tree loads the folder into its own nodes")
    tree.invalidate("/a")
    XCTAssertNil(tree.cachedFiles(at: "/a"))
    XCTAssertNotNil(listings.latest(source: source.id, path: "/a"))
  }
}

extension RemoteListingsTests {
  /// What a document's resources ask for: the session's listing when made since the document began, otherwise the
  /// host's, which is kept for the next reader.
  func testADocumentIsServedAListingMadeSinceItBeganAndOtherwiseListsAndKeepsIt() async throws {
    let counter = ListingCounter(), source = HostSource(id: String(repeating: "a", count: 64), name: "host")
    var library = FixtureRemoteLibrary()
    library.loader = { _, path in await counter.add(path); return Self.listing(path, files: ["x.md"]) }
    let began = Date()
    library.listings.record(Self.listing("/a", files: ["kept.md"]), source: source.id, path: "/a", askedAt: began, at: began)
    let kept = try await library.listing(source: source, path: "/a", notBefore: began)
    XCTAssertEqual(kept.files.map(\.name), ["kept.md"])
    let fresh = try await library.listing(source: source, path: "/a", notBefore: began.addingTimeInterval(1))
    XCTAssertEqual(fresh.files.map(\.name), ["x.md"], "A listing older than the document's start is listed again")
    let asked = await counter.paths
    XCTAssertEqual(asked, ["/a"])
    XCTAssertEqual(library.listings.latest(source: source.id, path: "/a")?.files.map(\.name), ["x.md"])
  }
}

private actor ListingCounter {
  private(set) var paths: [String] = []
  func add(_ path: String) { paths.append(path) }
}

/// The session's listings have several writers: the tree, a download's renewal, a document's resources and a
/// transfer's relist. A listing the host made before a person removed a file never brings the file back, and what a
/// tree shows changes only when the tree loads.
extension RemoteListingsTests {
  private nonisolated static let source = HostSource(id: String(repeating: "a", count: 64), name: "host")

  /// The review's failing case: a listing asked for before the delete arrives after it.
  func testAListingAskedForBeforeADeleteDoesNotBringTheFileBackInTheGrid() async throws {
    let gate = ListingGate()
    var library = FixtureRemoteLibrary()
    library.loader = { _, path in await gate.wait(); return Self.listing(path, files: ["x.md", "y.md"]) }
    let tree = RemoteFolderIndex(source: Self.source, path: "/a", listings: library.listings) { _, path in
      Self.listing(path, files: ["x.md", "y.md"])
    }
    _ = try await tree.load("/a")
    let resources = Task { [library] in try await library.listing(source: Self.source, path: "/a", notBefore: .distantFuture) }
    await gate.arrived()
    tree.remove(tree.files(at: "/a").filter { $0.name == "x.md" })
    XCTAssertEqual(tree.files(at: "/a").map(\.name), ["y.md"])
    await gate.open()
    _ = try await resources.value
    XCTAssertEqual(tree.files(at: "/a").map(\.name), ["y.md"], "The deleted file stays out of the grid")
    XCTAssertEqual(tree.cachedListings.flatMap { $0.map(\.name) }, ["y.md"], "and out of search")
  }
}

/// Holds a listing until the test lets it finish.
actor ListingGate {
  private var waiting: CheckedContinuation<Void, Never>?
  private var arrival: CheckedContinuation<Void, Never>?
  private var isOpen = false
  private var hasArrived = false
  func wait() async {
    hasArrived = true; arrival?.resume(); arrival = nil
    if isOpen { return }
    await withCheckedContinuation { waiting = $0 }
  }
  func arrived() async {
    if hasArrived { return }
    await withCheckedContinuation { arrival = $0 }
  }
  func open() { isOpen = true; waiting?.resume(); waiting = nil }
}

/// The other writers: a download's renewal and a transfer's relist, each through the client, beside a tree over the
/// client's listings. Each asks the host before the person deletes a file and records after.
extension RemoteListingsTests {
  private nonisolated static let folder = "/lib"
  private nonisolated static func entries(_ names: [String]) -> [HostEntry] {
    names.map { HostEntry(name: $0, path: folder + "/" + $0, directory: false, size: 7, modified: "2026-11-24T10:00:00Z") }
  }

  /// A client whose second and later listings wait on `gate`, and a tree over its listings that has loaded the folder.
  private func clientAndTree(gate: ListingGate, transfers: TransferDouble = TransferDouble(),
                             cacheRoot: URL? = nil) async throws -> (RelayRemoteClient, RemoteFolderIndex) {
    let calls = Counter()
    let browsing = BrowsingDouble(list: { _, _, _, _ in
      if await calls.next() > 1 { await gate.wait() }
      return HostListing(id: UUID(), entries: Self.entries(["x.md", "y.md"]))
    })
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost.doubles(browsing: browsing, transfers: transfers),
                                   cacheRoot: cacheRoot)
    let tree = RemoteFolderIndex(source: Self.source, path: Self.folder, listings: client.listings) { source, path in
      try await client.list(source: source, path: path)
    }
    _ = try await tree.load(Self.folder)
    XCTAssertEqual(tree.files(at: Self.folder).map(\.name), ["x.md", "y.md"])
    return (client, tree)
  }

  func testARenewalAskedForBeforeADeleteDoesNotBringTheFileBack() async throws {
    let gate = ListingGate(), fetches = Counter()
    let cache = FileManager.default.temporaryDirectory.appendingPathComponent("listings-\(UUID())")
    defer { try? FileManager.default.removeItem(at: cache) }
    let transfers = TransferDouble(fetch: { _, _, _, _, _ in
      // RelayBar has forgotten the listing the first time, so the client lists the folder again.
      if await fetches.next() == 1 { throw HostError("Listing gone.", reason: .staleDownload) }
      throw HostError("Fetch ends here.")
    })
    let (client, tree) = try await clientAndTree(gate: gate, transfers: transfers, cacheRoot: cache)
    let x = try XCTUnwrap(tree.files(at: Self.folder).first { $0.name == "x.md" })
    let renewal = Task { try await client.resolve(x) }
    await gate.arrived()
    tree.remove([x])
    await gate.open()
    _ = try? await renewal.value
    let renewed = try XCTUnwrap(client.listings.latest(source: Self.source.id, path: Self.folder))
    XCTAssertEqual(renewed.files.map(\.name), ["x.md", "y.md"], "The renewal was recorded")
    XCTAssertEqual(tree.files(at: Self.folder).map(\.name), ["y.md"], "The deleted file stays out of the grid")
    XCTAssertEqual(tree.cachedListings.flatMap { $0.map(\.name) }, ["y.md"], "and out of search")
  }

  func testATransferRelistAskedForBeforeADeleteDoesNotBringTheFileBack() async throws {
    let gate = ListingGate(), downloads = Counter()
    let transfers = TransferDouble(download: { _, _, _ in
      if await downloads.next() == 1 { throw HostError("Listing gone.", reason: .staleDownload) }
    })
    let (client, tree) = try await clientAndTree(gate: gate, transfers: transfers)
    let destination = FileManager.default.temporaryDirectory.appendingPathComponent("listings-\(UUID())")
    let download = Task { try await client.download(source: Self.source, path: Self.folder + "/y.md", directory: false, to: destination) { _ in } }
    await gate.arrived()
    tree.remove(tree.files(at: Self.folder).filter { $0.name == "x.md" })
    await gate.open()
    try await download.value
    XCTAssertEqual(client.listings.latest(source: Self.source.id, path: Self.folder)?.files.count, 2, "The relist was recorded")
    XCTAssertEqual(tree.files(at: Self.folder).map(\.name), ["y.md"])
    XCTAssertEqual(tree.cachedListings.flatMap { $0.map(\.name) }, ["y.md"])
  }

  /// Another writer's listing, newer than the tree's, changes neither the grid nor search, and tells no view; the tree
  /// shows it once it loads the folder again.
  func testAnotherWritersListingChangesTheGridOnlyWhenTheTreeLoads() async throws {
    let listings = RemoteListings(), counter = ListingCounter()
    let tree = RemoteFolderIndex(source: Self.source, path: "/a", listings: listings) { _, path in
      await counter.add(path); return Self.listing(path, files: ["x.md", "y.md", "z.md"])
    }
    listings.record(Self.listing("/a", files: ["x.md"]), source: Self.source.id, path: "/a", askedAt: .now)
    _ = try await tree.load("/a")
    XCTAssertEqual(tree.files(at: "/a").map(\.name), ["x.md", "y.md", "z.md"])
    var told = 0
    let watch = tree.objectWillChange.sink { told += 1 }
    defer { watch.cancel() }
    listings.record(Self.listing("/a", files: ["new.md"]), source: Self.source.id, path: "/a", askedAt: .now)
    XCTAssertEqual(tree.files(at: "/a").map(\.name), ["x.md", "y.md", "z.md"])
    XCTAssertEqual(tree.cachedListings.flatMap { $0.map(\.name) }, ["x.md", "y.md", "z.md"])
    XCTAssertEqual(told, 0)
    let again = try await tree.load("/a")
    XCTAssertEqual(again.files.map(\.name), ["x.md", "y.md", "z.md"], "Within the minute the tree shows what it loaded")
    XCTAssertEqual(listings.listing(source: Self.source.id, path: "/a", notBefore: .distantPast)?.files.map(\.name), ["new.md"],
                   "A document is served the host's latest")
    tree.invalidate("/a")
    _ = try await tree.load("/a")
    let asked = await counter.paths
    XCTAssertEqual(asked, ["/a", "/a"], "Refresh lists the folder again")
  }

  /// A listing a tree loaded that was asked for before a delete, arriving after it, still leaves the file out.
  func testAShownListingAskedForBeforeARemovalLeavesTheFileOut() {
    let listings = RemoteListings(), tree = UUID(), start = Date(timeIntervalSince1970: 1_000)
    listings.remove(["/a/x.md".pathKey], source: "s", at: start.addingTimeInterval(1))
    listings.show(Self.listing("/a", files: ["x.md", "y.md"]), source: "s", path: "/a", askedAt: start, viewer: tree,
                  at: start.addingTimeInterval(2))
    XCTAssertEqual(listings.shown(source: "s", path: "/a", viewer: tree)?.files.map(\.name), ["y.md"])
    listings.show(Self.listing("/a", files: ["x.md", "y.md"]), source: "s", path: "/a", askedAt: start.addingTimeInterval(3),
                  viewer: tree, at: start.addingTimeInterval(3))
    XCTAssertEqual(listings.shown(source: "s", path: "/a", viewer: tree)?.files.map(\.name), ["x.md", "y.md"],
                   "Asked for after the delete, the host's word is final")
  }

  /// An older listing arriving after a newer one never replaces it.
  func testAListingAskedForEarlierNeverReplacesALaterOne() {
    let listings = RemoteListings(), start = Date(timeIntervalSince1970: 1_000)
    listings.record(Self.listing("/a", files: ["new.md"]), source: "s", path: "/a", askedAt: start.addingTimeInterval(2))
    listings.record(Self.listing("/a", files: ["old.md"]), source: "s", path: "/a", askedAt: start.addingTimeInterval(1))
    XCTAssertEqual(listings.latest(source: "s", path: "/a")?.files.map(\.name), ["new.md"])
  }
}

private actor Counter {
  private var value = 0
  func next() -> Int { value += 1; return value }
}

extension RemoteListingsTests {
  /// The tree no longer checks a path's spelling itself: a path outside it is still refused, and a path the rules
  /// refuse is still never listed, since the client checks every listing it asks for.
  func testATreeRefusesAPathOutsideItAndTheClientRefusesAnInvalidOne() async throws {
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost.doubles(browsing: BrowsingDouble(list: { _, _, _, _ in
      XCTFail("An invalid path reached RelayBar"); return HostListing(id: UUID(), entries: [])
    })))
    let tree = RemoteFolderIndex(source: Self.source, path: "/a", listings: client.listings) { source, path in
      try await client.list(source: source, path: path)
    }
    do { _ = try await tree.load("/b"); XCTFail("Listed a folder outside the tree") }
    catch { XCTAssertEqual(error.localizedDescription, "Choose a folder within this tree.") }
    let refusals = ["/a/../etc": "Choose a folder within this tree.",
                    "/a/line\nbreak": "Choose a saved host and enter an absolute remote folder path."]
    for (invalid, message) in refusals {
      do { _ = try await tree.load(invalid); XCTFail("Listed \(invalid.debugDescription)") }
      catch { XCTAssertEqual(error.localizedDescription, message, invalid.debugDescription) }
    }
  }
}

/// Two windows over one session: a removal holds while any tree's load of its folder, asked before it, is in flight.
extension RemoteListingsTests {
  /// Window B's first load of a folder starts; window A deletes a file and loads the folder again; B's older listing
  /// arrives afterwards and must still leave the file out.
  func testADeletedFileStaysOutOfASecondWindowWhoseLoadWasInFlight() async throws {
    let listings = RemoteListings(), gate = ListingGate(), host = HostFiles(["x.md", "y.md"])
    let a = RemoteFolderIndex(source: Self.source, path: "/a", listings: listings) { _, path in
      Self.listing(path, files: await host.names)
    }
    let b = RemoteFolderIndex(source: Self.source, path: "/a", listings: listings) { _, path in
      let names = await host.names
      await gate.wait()
      return Self.listing(path, files: names)
    }
    let second = Task { try await b.load("/a") }
    await gate.arrived()
    _ = try await a.load("/a")
    a.remove(a.files(at: "/a").filter { $0.name == "x.md" })
    await host.delete("x.md")
    a.invalidate("/a")
    _ = try await a.load("/a")
    XCTAssertEqual(a.files(at: "/a").map(\.name), ["y.md"])
    await gate.open()
    _ = try await second.value
    XCTAssertEqual(b.files(at: "/a").map(\.name), ["y.md"], "The deleted file stays out of the second window's grid")
    XCTAssertEqual(b.cachedListings.flatMap { $0.map(\.name) }, ["y.md"], "and out of its search")
  }

  /// Refreshing a folder in one window leaves what another window loaded on show, as when each tree kept its own.
  func testRefreshingInOneWindowLeavesAnotherWindowsFolderShown() async throws {
    let listings = RemoteListings()
    let a = RemoteFolderIndex(source: Self.source, path: "/a", listings: listings) { _, path in Self.listing(path, files: ["x.md"]) }
    let b = RemoteFolderIndex(source: Self.source, path: "/a", listings: listings) { _, path in Self.listing(path, files: ["x.md"]) }
    _ = try await a.load("/a"); _ = try await b.load("/a")
    a.invalidate("/a")
    XCTAssertEqual(a.cachedFiles(at: "/a"), nil)
    XCTAssertEqual(b.files(at: "/a").map(\.name), ["x.md"])
    XCTAssertNil(listings.listing(source: Self.source.id, path: "/a", notBefore: .distantPast), "No document is served it")
  }

  /// The same, with the session's listings cleared while B's load is in flight, as when the session shuts down with
  /// its windows still open.
  func testARemovalHoldsAcrossClearingTheListingsWhileALoadIsInFlight() async throws {
    let listings = RemoteListings(), gate = ListingGate()
    let a = RemoteFolderIndex(source: Self.source, path: "/a", listings: listings) { _, path in
      Self.listing(path, files: ["x.md", "y.md"])
    }
    let b = RemoteFolderIndex(source: Self.source, path: "/a", listings: listings) { _, path in
      await gate.wait(); return Self.listing(path, files: ["x.md", "y.md"])
    }
    let second = Task { try await b.load("/a") }
    await gate.arrived()
    _ = try await a.load("/a")
    a.remove(a.files(at: "/a").filter { $0.name == "x.md" })
    listings.clear()
    await gate.open()
    _ = try await second.value
    XCTAssertEqual(b.files(at: "/a").map(\.name), ["y.md"])
  }

  /// Once no load asked before a removal is in flight and every kept listing was asked after it, the removal goes:
  /// a file of that name made on the host later shows.
  func testARemovalIsForgottenOnlyOnceNoOlderLoadIsInFlight() async throws {
    let listings = RemoteListings(), start = Date(timeIntervalSince1970: 1_000)
    let tree = UUID()
    let ask = listings.asking(source: "s", path: "/a", at: start)
    listings.remove(["/a/x.md".pathKey], source: "s", at: start.addingTimeInterval(1))
    listings.show(Self.listing("/a", files: ["y.md"]), source: "s", path: "/a", askedAt: start.addingTimeInterval(2), viewer: tree)
    XCTAssertTrue(listings.remembersRemoval(of: "/a/x.md", source: "s"), "An older load is still in flight")
    listings.settled(ask)
    XCTAssertFalse(listings.remembersRemoval(of: "/a/x.md", source: "s"))
  }
}

private actor HostFiles {
  private(set) var names: [String]
  init(_ names: [String]) { self.names = names }
  func delete(_ name: String) { names.removeAll { $0 == name } }
}
