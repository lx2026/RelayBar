import RemoteHostContracts
import Foundation
import XCTest
@testable import ReaderKit

final class RemotePreviewTests: XCTestCase {
  let source = HostSource(id: String(repeating: "a", count: 64), name: "Fixture")
  private func cache() throws -> RemotePreviewCache {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderPreviewTests-\(UUID())")
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    return RemotePreviewCache(root: root, limit: 20_000)
  }
  func testPreviewAndMetadataReuseWithinTheSameSessionWithoutFetchingOriginal() async throws {
    let fixture = PreviewFixture(), cache = try cache()
    let first = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: fixture.host, previewCache: cache)
    let listed = try await first.list(source: source, path: "/photos")
    let photo = try XCTUnwrap(listed.photos.first)
    let preview = try await first.preview(photo, pixels: 400)
    XCTAssertEqual(preview.metadata?["Dimensions"], "3000 × 2000")
    XCTAssertEqual(preview.sidecar, "{\"prompt\":\"fixture\"}")
    _ = try await first.preview(photo, pixels: 400)
    let firstCounts = await fixture.counts
    XCTAssertEqual(firstCounts["preview"], 1)
    let second = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: fixture.host, previewCache: cache)
    let secondList = try await second.list(source: source, path: "/photos")
    let secondPhoto = try XCTUnwrap(secondList.photos.first)
    let reused = try await second.preview(secondPhoto, pixels: 400)
    XCTAssertEqual(reused.image, preview.image)
    let counts = await fixture.counts, transfers = await fixture.imageTransfers
    XCTAssertNil(counts["fetch"])
    XCTAssertEqual(transfers, 1, "New client validates a cached fingerprint without transferring image again")
  }
  func testPreviewFileKeepsPictureBytesOutsideTheJSONAndRoundTrips() throws {
    let picture = Data((0..<4_096).map { UInt8($0 % 251) })
    let preview = HostPreview(fingerprint: "f1", image: picture, metadata: ["Dimensions": "3000 × 2000"],
                              text: ["ocr": "caption"], sidecar: "{\"prompt\":\"fixture\"}")
    let data = try RemotePreviewCache.encode(preview)
    XCTAssertEqual(data.suffix(picture.count), picture, "The picture is stored as its own bytes")
    XCTAssertNil(data.range(of: picture.base64EncodedData()), "No base64 copy of the picture")
    let read = try XCTUnwrap(RemotePreviewCache.decode(data))
    XCTAssertEqual(read.fingerprint, "f1")
    XCTAssertEqual(read.image, picture)
    XCTAssertEqual(read.metadata, ["Dimensions": "3000 × 2000"])
    XCTAssertEqual(read.text, ["ocr": "caption"])
    XCTAssertEqual(read.sidecar, "{\"prompt\":\"fixture\"}")
    let empty = try XCTUnwrap(RemotePreviewCache.decode(try RemotePreviewCache.encode(HostPreview(fingerprint: "f2"))))
    XCTAssertNil(empty.image)
  }

  func testPreviewFileWrittenByBuild44IsIgnoredSoThePreviewIsMadeAgain() throws {
    // The shape build 44 wrote: the helper's reply as JSON, the picture in base64.
    let old = Data(#"{"fingerprint":"f1","unchanged":false,"image":"iVBORw0KGgo=","metadata":{"Dimensions":"3000 × 2000"},"companions":[]}"#.utf8)
    XCTAssertNil(RemotePreviewCache.decode(old))
    XCTAssertNil(RemotePreviewCache.decode(Data()))
    XCTAssertNil(RemotePreviewCache.decode(Data([0, 0, 0, 200, 1, 2])))
  }

  func testNewCacheDoesNotReadPreviousSessionAndClearRemovesFiles() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderPreviewTests-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let first = RemotePreviewCache(root: root)
    var value = HostPreview(); value.fingerprint = "one"; value.image = Data([1, 2, 3])
    try await first.write(value, key: "photo")
    let hit = await first.read("photo")
    XCTAssertNotNil(hit)
    let nextSession = RemotePreviewCache(root: root)
    let miss = await nextSession.read("photo")
    XCTAssertNil(miss)
    await first.clear()
    XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
  }
  func testChangedRemoteFileInvalidatesDiskPreview() async throws {
    let fixture = PreviewFixture(), cache = try cache()
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: fixture.host, previewCache: cache)
    let firstList = try await client.list(source: source, path: "/photos")
    let a = try XCTUnwrap(firstList.photos.first)
    _ = try await client.preview(a, pixels: 2048)
    await fixture.change()
    let secondList = try await client.list(source: source, path: "/photos")
    let b = try XCTUnwrap(secondList.photos.first)
    let result = try await client.preview(b, pixels: 2048)
    XCTAssertEqual(result.fingerprint, "version-2")
    let transfers = await fixture.imageTransfers
    XCTAssertEqual(transfers, 2)
  }
  func testMissingPreviewDependencyDoesNotFallBackToOriginal() async throws {
    let fixture = PreviewFixture(failure: "Install Pillow on this host.")
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: fixture.host, previewCache: try cache())
    let listed = try await client.list(source: source, path: "/photos")
    let photo = try XCTUnwrap(listed.photos.first)
    do { _ = try await client.preview(photo, pixels: 512); XCTFail("Expected missing dependency") }
    catch { XCTAssertTrue(error.localizedDescription.contains("Pillow")) }
    let counts = await fixture.counts
    XCTAssertNil(counts["fetch"])
  }
  func testSimultaneousConsumersShareOnePreviewAndBoundedCacheEvicts() async throws {
    let fixture = PreviewFixture(), cache = try cache()
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: fixture.host, previewCache: cache)
    let listed = try await client.list(source: source, path: "/photos")
    let photo = try XCTUnwrap(listed.photos.first)
    async let a = client.preview(photo, pixels: 2048)
    async let b = client.preview(photo, pixels: 2048)
    _ = try await (a,b)
    let counts = await fixture.counts
    XCTAssertEqual(counts["preview"], 1)
    var result = HostPreview(); result.image = Data(repeating: 1, count: 10_000); result.fingerprint = "test"
    try await cache.write(result, key: "one")
    try await cache.write(result, key: "two")
    let evicted = await cache.read("one"), retained = await cache.read("two")
    XCTAssertNil(evicted); XCTAssertNotNil(retained)
  }
}

private actor PreviewFixture {
  var counts: [String: Int] = [:]
  var imageTransfers = 0
  var version = 1
  let failure: String?
  init(failure: String? = nil) { self.failure = failure }
  func change() { version += 1 }
  nonisolated var host: RemoteHost {
    RemoteHost.doubles(browsing: BrowsingDouble(list: { _, _, _, _ in await self.list() }), previews: PreviewDouble(preview: { _, _, _, fingerprint in try await self.preview(fingerprint) }))
  }
  private func list() -> HostListing {
    counts["list", default: 0] += 1
    return HostListing(id: UUID(), entries: [HostEntry(name: "a.png", path: "/photos/a.png", directory: false,
      size: 12, modified: String(version), fingerprint: "version-\(version)")])
  }
  private func preview(_ fingerprint: String?) async throws -> HostPreview {
    counts["preview", default: 0] += 1
    if let failure { throw HostError(failure) }
    try await Task.sleep(for: .milliseconds(10))
    var result = HostPreview(); result.fingerprint = "version-\(version)"
    if fingerprint == result.fingerprint { result.unchanged = true }
    else {
      imageTransfers += 1; result.image = Data([1,2,3])
      result.metadata = ["Dimensions": "3000 × 2000"]; result.sidecar = "{\"prompt\":\"fixture\"}"
    }
    return result
  }
}
