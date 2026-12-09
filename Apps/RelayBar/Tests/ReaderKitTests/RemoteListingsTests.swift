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
    let listings = RemoteListings(), made = Date(timeIntervalSince1970: 1_000)
    listings.record(Self.listing("/a", files: ["x.md"]), source: "s", path: "/a", at: made)
    XCTAssertNotNil(listings.listing(source: "s", path: "/a", notBefore: made))
    XCTAssertNil(listings.listing(source: "s", path: "/a", notBefore: made.addingTimeInterval(1)), "Older than asked: listed again")
    XCTAssertNil(listings.listing(source: "other", path: "/a", notBefore: .distantPast), "Another host's folder is another folder")
    XCTAssertEqual(listings.folders(source: "s", listedSince: made), ["/a"])
    XCTAssertEqual(listings.folders(source: "s", listedSince: made.addingTimeInterval(1)), [])
  }

  func testFoldersAreKeyedByTheirBytes() {
    let listings = RemoteListings()
    listings.record(Self.listing("/caf\u{E9}", files: ["x.md"]), source: "s", path: "/caf\u{E9}")
    XCTAssertNotNil(listings.latest(source: "s", path: "/caf\u{E9}"))
    XCTAssertNil(listings.latest(source: "s", path: "/cafe\u{301}"), "Two spellings are two folders on the host")
  }

  func testASetAsideListingIsServedToNoReaderButStillChecksADownload() {
    let listings = RemoteListings()
    listings.record(Self.listing("/a", files: ["x.md"]), source: "s", path: "/a")
    listings.record(Self.listing("/a/b", files: ["y.md"]), source: "s", path: "/a/b")
    listings.record(Self.listing("/ab", files: ["z.md"]), source: "s", path: "/ab")
    listings.setAside(source: "s", under: "/a", where: { RemoteFolderIndex.contains($0, in: $1) })
    XCTAssertNil(listings.listing(source: "s", path: "/a", notBefore: .distantPast))
    XCTAssertNil(listings.listing(source: "s", path: "/a/b", notBefore: .distantPast))
    XCTAssertNotNil(listings.listing(source: "s", path: "/ab", notBefore: .distantPast), "A sibling sharing the prefix is kept")
    XCTAssertEqual(listings.latest(source: "s", path: "/a")?.files.map(\.name), ["x.md"])
    XCTAssertEqual(listings.folders(source: "s", listedSince: .distantPast), ["/ab"])
    listings.record(Self.listing("/a", files: ["x.md"]), source: "s", path: "/a")
    XCTAssertNotNil(listings.listing(source: "s", path: "/a", notBefore: .distantPast), "Listing it again serves it again")
  }

  func testRemovedFilesLeaveOnlyTheShownListingUntilTheFolderIsListedAgain() {
    let listings = RemoteListings()
    var listed = Self.listing("/a", files: ["x.md", "y.md"])
    listed.limitedHost = true
    listings.record(listed, source: "s", path: "/a")
    listings.remove(["/a/x.md".pathKey], source: "s")
    let shown = listings.listing(source: "s", path: "/a", notBefore: .distantPast, shown: true)
    XCTAssertEqual(shown?.files.map(\.name), ["y.md"])
    XCTAssertEqual(shown?.photos.map(\.name), ["y.md"])
    XCTAssertEqual(shown?.limitedHost, true)
    XCTAssertEqual(listings.listing(source: "s", path: "/a", notBefore: .distantPast)?.files.map(\.name), ["x.md", "y.md"],
                   "What the host listed is what a document's resources and a download are checked against")
    XCTAssertEqual(listings.latest(source: "s", path: "/a")?.files.count, 2)
    listings.remove(["/a/y.md".pathKey], source: "other")
    XCTAssertEqual(listings.listing(source: "s", path: "/a", notBefore: .distantPast, shown: true)?.files.map(\.name), ["y.md"])
    listings.record(Self.listing("/a", files: ["x.md", "y.md"]), source: "s", path: "/a")
    XCTAssertEqual(listings.listing(source: "s", path: "/a", notBefore: .distantPast, shown: true)?.files.count, 2,
                   "A file restored on the host shows once the folder is listed again")
  }

  func testTheLeastRecentlyUsedListingGoesFirstAndTheNewestIsAlwaysKept() {
    let listings = RemoteListings(), start = Date(timeIntervalSince1970: 1_000)
    for index in 0..<RemoteListings.maximumFolders {
      listings.record(Self.listing("/f\(index)", files: []), source: "s", path: "/f\(index)", at: start.addingTimeInterval(Double(index)))
    }
    _ = listings.listing(source: "s", path: "/f0", notBefore: .distantPast)
    listings.record(Self.listing("/new", files: []), source: "s", path: "/new", at: start.addingTimeInterval(10_000))
    XCTAssertNotNil(listings.latest(source: "s", path: "/f0"), "Read since, so used more recently than /f1")
    XCTAssertNil(listings.latest(source: "s", path: "/f1"))
    XCTAssertNotNil(listings.latest(source: "s", path: "/new"))

    let big = RemoteListings()
    big.record(Self.listing("/small", files: ["a.md"]), source: "s", path: "/small")
    big.record(Self.listing("/huge", files: (0..<RemoteListings.maximumFiles).map { "\($0).md" }), source: "s", path: "/huge")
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
    library.listings.record(Self.listing("/a", files: ["kept.md"]), source: source.id, path: "/a", at: began)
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
