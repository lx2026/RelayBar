import BridgeProtocol
import Foundation
import XCTest
@testable import FrameKit

final class RemoteTests: XCTestCase {
  private let source = BridgeSource(id: String(repeating: "a", count: 64), name: "Fixture")
  private func entry(_ name: String, size: Int64 = 12, directory: Bool = false) -> BridgeEntry {
    BridgeEntry(name: name, path: "/photos/" + name, directory: directory, size: size, modified: "fixture time")
  }
  private func client(_ entries: [BridgeEntry]) -> RelayRemoteClient {
    RelayRemoteClient(host: HostFixture.listing(entries))
  }
  func testPathAndSourceValidation() {
    for path in ["relative", "/a/../secret", "/a/./b", "/a\nb", "/a\0b"] { XCTAssertFalse(FrameBridgeEnvironment.validPath(path)) }
    XCTAssertTrue(FrameBridgeEnvironment.validPath("/space here/照片"))
    XCTAssertFalse(FrameBridgeEnvironment.validName("../a"))
    XCTAssertFalse(FrameBridgeEnvironment.validSource(BridgeSource(id: "bad/host", name: "Fixture")))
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
    let wrong = BridgeEntry(name: "a.jpg", path: "/secret/a.jpg", directory: false, size: 10, modified: "")
    for values in [[wrong], [entry("a.jpg"), entry("a.jpg")]] {
      do { _ = try await client(values).list(source: source, path: "/photos"); XCTFail("Accepted invalid listing") }
      catch {}
    }
  }
  func testRepeatedOrUnrequestedEntriesInRepliesAreRejected() async throws {
    func stats(_ entries: [BridgeEntry]) -> RelayRemoteClient {
      RelayRemoteClient(host: HostFixture(stats: { _, _ in entries }))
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

    func archive(_ records: [BridgeStoredAsset]) -> RelayRemoteClient {
      RelayRemoteClient(host: HostFixture(archived: { _ in BridgeArchive(listingID: UUID(), records: records) }))
    }
    let id = UUID()
    func record(_ id: UUID, folder: String) -> BridgeStoredAsset {
      BridgeStoredAsset(id: id, members: [BridgeEntry(name: "a.jpg", path: "/photos/Archive/\(folder)/a.jpg", directory: false, size: 4, modified: "")],
                        originals: ["/photos/a.jpg"])
    }
    for records in [[record(id, folder: "one"), record(id, folder: "two")], [record(id, folder: "one"), record(UUID(), folder: "one")]] {
      do { _ = try await archive(records).archivedAssets(source: source, root: "/photos"); XCTFail("Accepted a repeated record") }
      catch { XCTAssertEqual(error.localizedDescription, "Invalid archive response.") }
    }
    let archived = try await archive([record(id, folder: "one"), record(UUID(), folder: "two")]).archivedAssets(source: source, root: "/photos")
    XCTAssertEqual(archived.count, 2, "The same original archived twice is two records")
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
    let result = await BatchTrash.move(scan.photos) { _ in XCTFail("Called local mutation"); throw BridgeError("bad") }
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
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("FrameRemoteTest-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let data = Data("image-bytes!".utf8)
    let transfer = FixtureHost(entries: [entry("a.jpg")], data: data)
    let client = RelayRemoteClient(host: transfer.host, cacheRoot: root.appendingPathComponent("private"))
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
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("FrameRemoteTest-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    // The mark fuses with the slash before it into one Swift character, but the name is ordinary to the file system.
    let name = "\u{301}accent.png"
    let transfer = FixtureHost(entries: [entry(name)], data: Data("accent-bytes".utf8))
    let client = RelayRemoteClient(host: transfer.host, cacheRoot: root.appendingPathComponent("private"))
    let listed = try await client.list(source: source, path: "/photos").photos
    let photo = try XCTUnwrap(listed.first)
    let local: PhotoItem
    do { local = try await client.resolve(photo) } catch { XCTFail("Download failed: \(error)"); return }
    XCTAssertEqual(try Data(contentsOf: local.url), Data("accent-bytes".utf8))
    await client.clear()
  }
  func testCancellingAPendingListCancelsTheCallAndWaitsForIt() async throws {
    let pending = PendingHost()
    let client = RelayRemoteClient(host: pending.host)
    let source = source
    let task = Task { try await client.list(source: source, path: "/photos") }
    try await Task.sleep(for: .milliseconds(40)); task.cancel()
    do { _ = try await task.value; XCTFail("Expected cancellation") } catch {}
    let cancelled = await pending.cancelled
    XCTAssertTrue(cancelled, "The call had ended, cancelled, before the caller returned")
  }
  func testOnlyAFailureMarkedUnavailableEndsTheSession() async throws {
    let told = Told()
    for (failure, ends) in [(BridgeError("File missing."), false), (BridgeError("Closing.", sessionFailure: .unavailable), true)] {
      let client = RelayRemoteClient(host: HostFixture(list: { _, _, _, _ in throw failure }), sessionFailure: { await told.add($0) })
      do { _ = try await client.list(source: source, path: "/photos"); XCTFail("Expected \(failure.message)") }
      catch { XCTAssertEqual(error.localizedDescription, failure.message) }
      let count = await told.errors.count
      XCTAssertEqual(count, ends ? 1 : 0, failure.message)
    }
  }
  func testACallThatNeverEndsFailsAtTheDeadlineAndATransferHasNone() async throws {
    let pending = PendingHost()
    let client = RelayRemoteClient(host: pending.host, deadline: .milliseconds(100))
    do { _ = try await client.list(source: source, path: "/photos"); XCTFail("Expected the deadline") }
    catch { XCTAssertEqual(error.localizedDescription, "Remote request timed out. Retry when the host is available.") }
    XCTAssertEqual(RelayRemoteClient.defaultDeadline, .seconds(180))
    let local = FileManager.default.temporaryDirectory.appendingPathComponent("FrameUpload-\(UUID()).txt")
    let upload = Task { try await client.upload(local, source: source, folder: "/photos", replacing: false) { _ in } }
    try await Task.sleep(for: .milliseconds(300))
    let uploads = await pending.uploads
    XCTAssertEqual(uploads, 1, "The upload is still running after the deadline")
    upload.cancel()
    do { try await upload.value; XCTFail("Expected cancellation") } catch {}
    await client.shutdown()
  }
  @MainActor func testSelectedRemoteVideoDownloadsOnceAndPlaysNativelyWithoutHostPreviewTools() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("FrameVideoTest-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let sourceFile = Bundle.module.resourceURL!.appendingPathComponent("Fixtures/landscape.mp4")
    let data = try Data(contentsOf: sourceFile)
    let transport = FixtureHost(entries: [entry("a.mp4", size: Int64(data.count))], data: data)
    let client = RelayRemoteClient(host: transport.host, cacheRoot: root.appendingPathComponent("private"))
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
      let client = RelayRemoteClient(host: transport.host)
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
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("FrameRenewal-\(UUID())")
    let transport = ExpiringListingHost(changed: changed)
    defer { try? FileManager.default.removeItem(at: root) }
    let client = RelayRemoteClient(host: transport.host, cacheRoot: root.appendingPathComponent("private"))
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
  nonisolated var host: HostFixture {
    HostFixture(list: { _, path, _, _ in await self.list(path) }, fetch: { id, name, _, directory, _ in
      try await self.use(id)
      let file = directory.appendingPathComponent(name)
      try Data("image-bytes!".utf8).write(to: file)
      return file
    }, change: { _, id, _, _ in try await self.use(id); return UUID() })
  }
  private func list(_ path: String) -> BridgeListing {
    let id = UUID(); listings.append(id)
    if listings.count > 32 { listings.removeFirst() }
    guard path == "/photos" else { return BridgeListing(id: id, entries: []) }
    targetLists += 1
    return BridgeListing(id: id, entries: [BridgeEntry(name: "a.jpg", path: "/photos/a.jpg", directory: false, size: 12,
      modified: changed && targetLists > 1 ? "changed" : "unchanged")])
  }
  private func use(_ id: UUID) throws {
    guard listings.contains(id) else { throw BridgeError("Refresh this remote folder before downloading.") }
    downloads += 1
  }
}

/// Lists `entries` and fetches `data` under the name asked for; refuses previews, as a host without preview tools does.
private actor FixtureHost {
  let entries: [BridgeEntry]; let data: Data
  var fetches = 0
  var previewRequests = 0
  init(entries: [BridgeEntry], data: Data) { self.entries = entries; self.data = data }
  nonisolated var host: HostFixture {
    HostFixture(list: { _, _, _, _ in BridgeListing(id: UUID(), entries: self.entries) }, fetch: { _, name, _, directory, _ in
      try await self.fetch(name, into: directory)
    }, preview: { _, _, _, _ in try await self.refusePreview() })
  }
  private func fetch(_ name: String, into directory: URL) async throws -> URL {
    fetches += 1; try await Task.sleep(for: .milliseconds(30))
    let file = directory.appendingPathComponent(name)
    try data.write(to: file)
    return file
  }
  private func refusePreview() throws -> BridgeAssetResult { previewRequests += 1; throw BridgeError("ffmpeg not installed") }
}

/// Holds every listing and upload until cancelled.
private actor PendingHost {
  var cancelled = false
  var uploads = 0
  nonisolated var host: HostFixture {
    HostFixture(list: { _, _, _, _ in try await self.hold() }, upload: { _, _, _ in await self.upload(); _ = try await self.hold() })
  }
  private func upload() { uploads += 1 }
  private func hold() async throws -> BridgeListing {
    do { try await Task.sleep(for: .seconds(60)) } catch { cancelled = true; throw error }
    throw BridgeError("Not reached.")
  }
}

private actor Told {
  var errors: [BridgeError] = []
  func add(_ error: BridgeError) { errors.append(error) }
}
