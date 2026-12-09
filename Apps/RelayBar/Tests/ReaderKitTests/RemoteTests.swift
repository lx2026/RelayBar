import RemoteHostContracts
import Foundation
import XCTest
@testable import ReaderKit

final class RemoteTests: XCTestCase {
  private let source = HostSource(id: String(repeating: "a", count: 64), name: "Fixture")
  private func entry(_ name: String, size: Int64 = 12, directory: Bool = false) -> HostEntry {
    HostEntry(name: name, path: "/photos/" + name, directory: directory, size: size, modified: "fixture time")
  }
  private func client(_ entries: [HostEntry]) -> RelayRemoteClient {
    RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost.doubles(browsing: .listing(entries)))
  }
  func testPathAndSourceValidation() {
    for path in ["relative", "/a/../secret", "/a/./b", "/a\nb", "/a\0b"] { XCTAssertFalse(RemoteFileRules.validPath(path)) }
    XCTAssertTrue(RemoteFileRules.validPath("/space here/照片"))
    XCTAssertFalse(RemoteFileRules.validName("../a"))
    XCTAssertFalse(RemoteFileRules.validSource(HostSource(id: "bad/host", name: "Fixture")))
  }
  func testListingPairsJSONWithoutFetchingAndKeepsFavoritesStable() async throws {
    let client = client([entry("one.png"), entry("one.png.json"), entry("two.jpg"), entry("two.png"), entry("two.json"), entry("nested", directory: true)])
    let first = try await client.list(source: source, path: "/photos")
    let second = try await client.list(source: source, path: "/photos")
    XCTAssertEqual(first.photos.count, 3)
    XCTAssertEqual(first.rootFolder.children.first?.relativePath, "/photos/nested")
    XCTAssertEqual(first.photos.first?.sidecar?.url.lastPathComponent, "one.png.json")
    XCTAssertNil(first.photos.last?.sidecar)
    XCTAssertEqual(first.photos.map(\.favoriteID), second.photos.map(\.favoriteID))
    XCTAssertNotEqual(first.photos.first?.contentID, second.photos.first?.contentID)
    XCTAssertTrue(first.photos.allSatisfy { $0.remote != nil && !$0.url.isFileURL })
  }
  func testInvalidAndDuplicateListingPathsAreRejected() async {
    let wrong = HostEntry(name: "a.jpg", path: "/secret/a.jpg", directory: false, size: 10, modified: "")
    for values in [[wrong], [entry("a.jpg"), entry("a.jpg")]] {
      do { _ = try await client(values).list(source: source, path: "/photos"); XCTFail("Accepted invalid listing") }
      catch {}
    }
  }
  func testRepeatedOrUnrequestedEntriesInRepliesAreRejected() async throws {
    func stats(_ entries: [HostEntry]) -> RelayRemoteClient {
      RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost.doubles(browsing: BrowsingDouble(stats: { _, _ in entries })))
    }
    let page = entry("page.html"), style = entry("style.css")
    for reply in [[page, page], [page, entry("other.css")], [page, entry("style.css", directory: true)]] {
      do {
        _ = try await stats(reply).documentStats(source: source, root: "/photos", paths: [page.path, style.path])
        XCTFail("Accepted \(reply.map(\.path))")
      } catch { XCTAssertEqual(error.localizedDescription, "Invalid resource response.") }
    }
    let accepted = try await stats([style]).documentStats(source: source, root: "/photos", paths: [page.path, style.path])
    XCTAssertEqual(accepted, [style], "A missing file is simply absent")
    // The document view refreshes through this reply; a repeated path is an error there, not a crash.
    let resources = DocumentResources(location: .remote(source, "/photos"), client: stats([page, page]))
    do { _ = try await resources.data(at: "page.html") } catch {}
    do { _ = try await resources.refresh(); XCTFail("Accepted a repeated path") }
    catch { XCTAssertEqual(error.localizedDescription, "Invalid resource response.") }

    func archive(_ records: [HostStoredAsset]) -> RelayRemoteClient {
      RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost.doubles(mutations: MutationDouble(archived: { _ in HostArchive(listingID: UUID(), records: records) })))
    }
    let id = UUID()
    func record(_ id: UUID, folder: String) -> HostStoredAsset {
      HostStoredAsset(id: id, members: [HostEntry(name: "a.jpg", path: "/photos/Archive/\(folder)/a.jpg", directory: false, size: 4, modified: "")],
                        originals: ["/photos/a.jpg"])
    }
    for records in [[record(id, folder: "one"), record(id, folder: "two")], [record(id, folder: "one"), record(UUID(), folder: "one")]] {
      do { _ = try await archive(records).archivedAssets(source: source, root: "/photos"); XCTFail("Accepted a repeated record") }
      catch { XCTAssertEqual(error.localizedDescription, "Invalid archive response.") }
    }
    let archived = try await archive([record(id, folder: "one"), record(UUID(), folder: "two")]).archivedAssets(source: source, root: "/photos")
    XCTAssertEqual(archived.count, 2, "The same original archived twice is two records")
  }
  /// A page that loads `x.png` and a file whose name is a combining mark and then `x.png`: the statistics reply holds both,
  /// each under its own name. Cut by character, both became `x.png` and the reply trapped the app on a repeated key.
  func testStatisticsKeepAFileWhoseNameStartsWithACombiningMarkApart() async throws {
    let marked = "\u{0301}x.png"
    let stats = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost.doubles(browsing: BrowsingDouble(stats: { _, paths in
      paths.map { HostEntry(name: String($0.split(separator: "/").last ?? ""), path: $0, directory: false, size: 4, modified: "1", fingerprint: "f") }
    })))
    let resources = DocumentResources(location: .remote(source, "/photos"), client: stats)
    for name in ["x.png", marked] { do { _ = try await resources.data(at: name) } catch {} }
    _ = try await resources.refresh()
    XCTAssertEqual(LibraryStore.documentPath(remote: "/photos/\(marked)", root: "/photos").unicodeScalars.map(\.value), marked.unicodeScalars.map(\.value))
    XCTAssertEqual(LibraryStore.documentPath(remote: "/\(marked)", root: "/").unicodeScalars.map(\.value), marked.unicodeScalars.map(\.value))
    XCTAssertEqual(LibraryStore.documentPath(remote: "/photos/a/b.md", root: "/photos"), "a/b.md")
    // A reply in the other Unicode spelling of what was asked is not the file asked about.
    let spelled = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost.doubles(browsing: BrowsingDouble(stats: { _, _ in
      [HostEntry(name: "cafe\u{0301}.md", path: "/photos/cafe\u{0301}.md", directory: false, size: 4, modified: "1")]
    })))
    do { _ = try await spelled.documentStats(source: source, root: "/photos", paths: ["/photos/caf\u{00E9}.md"]); XCTFail("Accepted another spelling") }
    catch { XCTAssertEqual(error.localizedDescription, "Invalid resource response.") }
  }
  func testListingGroupsArbitraryCompanionsWithoutDownloads() async throws {
    let client = client(["name1.png", "name1.prompt.json", "name1.xyz.json", "name1.qqq.txt", "name10.txt"].map { entry($0) })
    let photo = try await client.list(source: source, path: "/photos").photos[0]
    XCTAssertEqual(photo.companions.map { $0.url.lastPathComponent }, ["name1.prompt.json", "name1.xyz.json", "name1.qqq.txt"])
    XCTAssertEqual(photo.remote?.companions.map(\.name), photo.companions.map { $0.url.lastPathComponent })
    XCTAssertEqual(photo.exportMembers.count, 4)
  }
  func testRemoteCannotEnterTrashOrArchive() async throws {
    let scan = try await client([entry("a.jpg")]).list(source: source, path: "/photos")
    let result = await BatchTrash.move(scan.photos) { _ in XCTFail("Called local mutation"); throw HostError("bad") }
    XCTAssertEqual(result.failures.count, 1)
    XCTAssertThrowsError(try ArchiveService.archive(scan.photos[0], root: URL(fileURLWithPath: "/private/tmp")))
  }
  func testRemoteVideoAndOversizedImageDoNotFetchImplicitly() async throws {
    let client = client([entry("a.mp4"), entry("big.jpg", size: 101 * 1_024 * 1_024)])
    let photos = try await client.list(source: source, path: "/photos").photos
    for photo in photos {
      do { _ = try await client.resolve(photo); XCTFail("Expected bounded refusal") }
      catch { XCTAssertFalse(error.localizedDescription.contains("No fetch expected.")) }
    }
  }
  func testDownloadIsExactDeduplicatedAndCacheIsPrivate() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderRemoteTest-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let data = Data("image-bytes!".utf8)
    let transfer = FixtureHost(entries: [entry("a.jpg")], data: data)
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: transfer.host, cacheRoot: root.appendingPathComponent("private"))
    let photo = try await client.list(source: source, path: "/photos").photos[0]
    async let first = client.resolve(photo)
    async let second = client.resolve(photo)
    let (a, b) = try await (first, second)
    XCTAssertEqual(a.url, b.url)
    XCTAssertTrue(a.url.path.hasPrefix(root.appendingPathComponent("private").path))
    XCTAssertNil(a.remote)
    XCTAssertEqual(try Data(contentsOf: a.url), data)
    let count = await transfer.fetches
    XCTAssertEqual(count, 1)
    await client.clear()
    XCTAssertFalse(FileManager.default.fileExists(atPath: a.url.path))
  }
  func testFileWhoseNameStartsWithACombiningMarkDownloads() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderRemoteTest-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    // The mark fuses with the slash before it into one Swift character, but the name is ordinary to the file system.
    let name = "\u{301}accent.png"
    let transfer = FixtureHost(entries: [entry(name)], data: Data("accent-bytes".utf8))
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: transfer.host, cacheRoot: root.appendingPathComponent("private"))
    let listed = try await client.list(source: source, path: "/photos").photos
    let photo = try XCTUnwrap(listed.first)
    let local: PhotoItem
    do { local = try await client.resolve(photo) } catch { XCTFail("Download failed: \(error)"); return }
    XCTAssertEqual(try Data(contentsOf: local.url), Data("accent-bytes".utf8))
    await client.clear()
  }
  func testCancellingAPendingListCancelsTheCallAndWaitsForIt() async throws {
    let pending = PendingHost()
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: pending.host)
    let source = source
    let task = Task { try await client.list(source: source, path: "/photos") }
    try await Task.sleep(for: .milliseconds(40)); task.cancel()
    do { _ = try await task.value; XCTFail("Expected cancellation") } catch {}
    let cancelled = await pending.cancelled
    XCTAssertTrue(cancelled, "The call had ended, cancelled, before the caller returned")
  }
  /// A call's failure reaches the caller as RelayBar gave it, with its reason. The session itself ends only when
  /// RelayBar withdraws its contracts, which the composition tests cover.
  func testAFailureReachesTheCallerWithItsMessageAndReason() async throws {
    for failure in [HostError("File missing."), HostError("Closing.", reason: .ended)] {
      let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost.doubles(browsing: BrowsingDouble(list: { _, _, _, _ in throw failure })))
      do { _ = try await client.list(source: source, path: "/photos"); XCTFail("Expected \(failure.message)") }
      catch {
        XCTAssertEqual(error.localizedDescription, failure.message)
        XCTAssertEqual((error as? HostError)?.reason, failure.reason, failure.message)
      }
    }
  }
  /// A listing waiting for the one listing lane is not timed while it waits: the deadline bounds RelayBar's answer, so
  /// a person waits the same 75 seconds for a host however many folders were asked for before it.
  func testTimeQueuedInALaneDoesNotCountTowardTheDeadline() async throws {
    XCTAssertEqual(RelayRemoteClient.defaultListingDeadline, .seconds(75))
    let calls = ListingCalls()
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost.doubles(browsing: BrowsingDouble(list: { _, path, _, _ in
      // The first two each take most of the deadline, so the third waits longer than the deadline before its turn.
      if await calls.next() <= 2 { try await Task.sleep(for: .milliseconds(150)) }
      return HostListing(id: UUID(), entries: [])
    })), deadline: .seconds(30), listingDeadline: .milliseconds(200))
    let first = Task { try await client.list(source: source, path: "/one") }
    let second = Task { try await client.list(source: source, path: "/two") }
    let third = Task { try await client.list(source: source, path: "/three") }
    _ = try await first.value
    _ = try await second.value
    _ = try await third.value
    let count = await calls.count
    XCTAssertEqual(count, 3, "Each listing waited its turn and none timed out")
  }

  func testACallThatNeverEndsFailsAtTheDeadlineAndATransferHasNone() async throws {
    let pending = PendingHost()
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: pending.host, deadline: .milliseconds(100))
    do { _ = try await client.list(source: source, path: "/photos"); XCTFail("Expected the deadline") }
    catch { XCTAssertEqual(error.localizedDescription, "Remote request timed out. Retry when the host is available.") }
    XCTAssertEqual(RelayRemoteClient.defaultDeadline, .seconds(180))
    let local = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderUpload-\(UUID()).txt")
    let upload = Task { try await client.upload(local, source: source, folder: "/photos", replacing: false) { _ in } }
    try await Task.sleep(for: .milliseconds(300))
    let uploads = await pending.uploads
    XCTAssertEqual(uploads, 1, "The upload is still running after the deadline")
    upload.cancel()
    do { try await upload.value; XCTFail("Expected cancellation") } catch {}
    await client.shutdown()
  }
  @MainActor func testSelectedRemoteVideoDownloadsOnceAndPlaysNativelyWithoutHostPreviewTools() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderVideoTest-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let sourceFile = Bundle.module.resourceURL!.appendingPathComponent("Fixtures/landscape.mp4")
    let data = try Data(contentsOf: sourceFile)
    let transport = FixtureHost(entries: [entry("a.mp4", size: Int64(data.count))], data: data)
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: transport.host, cacheRoot: root.appendingPathComponent("private"))
    let photo = try await client.list(source: source, path: "/photos").photos[0]
    let player = PlaybackController()
    let metadata = VideoMetadataReader()
    player.prepare(photo, downloadOriginal: true) { photo in
      let local = try await client.resolve(photo, allowVideo: true)
      let info = await metadata.info(for: local)
      return (local, info)
    }
    for _ in 0..<200 where player.isPreparing { try await Task.sleep(for: .milliseconds(10)) }
    XCTAssertNotNil(player.player)
    XCTAssertNil(player.failure)
    let fetches = await transport.fetches, previewRequests = await transport.previewRequests
    XCTAssertEqual(fetches, 1)
    XCTAssertEqual(previewRequests, 0)
    player.clear()
    await client.clear()
  }
  func testEvictedListingRenewsAndFetchesOldThumbnail() async throws {
    try await checkRenewal(changed: false)
  }
  func testRenewalRefusesChangedSameSizedFile() async throws {
    try await checkRenewal(changed: true)
  }
  func testBatchMutationRenewsExpiredListingButRefusesChangedAsset() async throws {
    for changed in [false, true] {
      let transport = ExpiringListingHost(changed: changed)
      let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: transport.host)
      let photo = try await client.list(source: source, path: "/photos").photos[0]
      for n in 0..<40 { _ = try await client.list(source: source, path: "/other\(n)") }
      do {
        let id = try await client.mutate(photo, .archive, root: "/photos")
        XCTAssertFalse(changed); XCTAssertNotNil(id)
      } catch {
        XCTAssertTrue(changed)
        XCTAssertEqual(error.localizedDescription, "The remote asset changed. Refresh before changing it.")
      }
      let counts = await transport.counts
      XCTAssertEqual(counts.0, 2)
      XCTAssertEqual(counts.1, changed ? 0 : 1)
    }
  }
  private func checkRenewal(changed: Bool) async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderRenewal-\(UUID())")
    let transport = ExpiringListingHost(changed: changed)
    defer { try? FileManager.default.removeItem(at: root) }
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: transport.host, cacheRoot: root.appendingPathComponent("private"))
    let photo = try await client.list(source: source, path: "/photos").photos[0]
    for n in 0..<40 { _ = try await client.list(source: source, path: "/other\(n)") }
    do {
      let result = try await client.resolve(photo)
      XCTAssertFalse(changed)
      XCTAssertEqual(try Data(contentsOf: result.url), Data("image-bytes!".utf8))
    } catch {
      XCTAssertTrue(changed)
      XCTAssertEqual(error.localizedDescription, "The remote file changed. Refresh the folder before downloading.")
    }
    let counts = await transport.counts
    XCTAssertEqual(counts.0, 2)
    XCTAssertEqual(counts.1, changed ? 0 : 1)
    await client.clear()
  }
}

/// RelayBar's listing cache, shortened: it forgets all but the 32 newest listings.
private actor ExpiringListingHost {
  let changed: Bool
  var listings: [UUID] = []
  var targetLists = 0, downloads = 0
  var counts: (Int, Int) { (targetLists, downloads) }
  init(changed: Bool) { self.changed = changed }
  nonisolated var host: RemoteHost {
    RemoteHost.doubles(browsing: BrowsingDouble(list: { _, path, _, _ in await self.list(path) }), mutations: MutationDouble(change: { _, id, _, _ in try await self.use(id); return UUID() }), transfers: TransferDouble(fetch: { id, name, _, directory, _ in
      try await self.use(id)
      let file = directory.appendingPathComponent(name)
      try Data("image-bytes!".utf8).write(to: file)
      return file
    }))
  }
  private func list(_ path: String) -> HostListing {
    let id = UUID(); listings.append(id)
    if listings.count > 32 { listings.removeFirst() }
    guard path == "/photos" else { return HostListing(id: id, entries: []) }
    targetLists += 1
    return HostListing(id: id, entries: [HostEntry(name: "a.jpg", path: "/photos/a.jpg", directory: false, size: 12,
      modified: changed && targetLists > 1 ? "changed" : "unchanged")])
  }
  private func use(_ id: UUID) throws {
    guard listings.contains(id) else { throw HostError("Refresh this remote folder before downloading.", reason: .staleDownload) }
    downloads += 1
  }
}

/// Lists `entries` and fetches `data` under the name asked for; refuses previews, as a host without preview tools does.
private actor FixtureHost {
  let entries: [HostEntry]; let data: Data
  var fetches = 0
  var previewRequests = 0
  init(entries: [HostEntry], data: Data) { self.entries = entries; self.data = data }
  nonisolated var host: RemoteHost {
    RemoteHost.doubles(browsing: BrowsingDouble(list: { _, _, _, _ in HostListing(id: UUID(), entries: self.entries) }), previews: PreviewDouble(preview: { _, _, _, _ in try await self.refusePreview() }), transfers: TransferDouble(fetch: { _, name, _, directory, _ in
      try await self.fetch(name, into: directory)
    }))
  }
  private func fetch(_ name: String, into directory: URL) async throws -> URL {
    fetches += 1; try await Task.sleep(for: .milliseconds(30))
    let file = directory.appendingPathComponent(name)
    try data.write(to: file)
    return file
  }
  private func refusePreview() throws -> HostPreview { previewRequests += 1; throw HostError("ffmpeg not installed") }
}

/// Holds every listing and upload until cancelled.
private actor PendingHost {
  var cancelled = false
  var uploads = 0
  nonisolated var host: RemoteHost {
    RemoteHost.doubles(browsing: BrowsingDouble(list: { _, _, _, _ in try await self.hold() }), transfers: TransferDouble(upload: { _, _, _ in await self.upload(); _ = try await self.hold() }))
  }
  private func upload() { uploads += 1 }
  private func hold() async throws -> HostListing {
    do { try await Task.sleep(for: .seconds(60)) } catch { cancelled = true; throw error }
    throw HostError("Not reached.")
  }
}

private actor ListingCalls {
  private(set) var count = 0
  func next() -> Int { count += 1; return count }
}
