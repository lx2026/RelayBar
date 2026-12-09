import RemoteHostContracts
import Foundation
import XCTest
@testable import ReaderKit

final class RemoteBatchDeleteTests: XCTestCase {
  func testRecursiveBatchRenewsWithinRetainedListingLimit() async throws {
    let fixture = RetainedDeleteFixture()
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: fixture.host)
    let source = HostSource(id: String(repeating: "c", count: 64), name: "Fixture")
    var photos: [PhotoItem] = []
    for index in 0..<70 { photos += try await client.list(source: source, path: "/photos/\(index)").photos }
    let failures = await client.delete(photos, root: "/photos")
    XCTAssertTrue(failures.isEmpty)
    let invocations = await fixture.invocations
    XCTAssertEqual(invocations, 5, "Bounded groups of listings must not become per-file delete jobs")
  }
  func testHundredAssetsUseOneRequestAndReturnIndividualFailures() async throws {
    let fixture = BatchDeleteFixture()
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: fixture.host)
    let source = HostSource(id: String(repeating: "c", count: 64), name: "Fixture")
    let photos = try await client.list(source: source, path: "/photos").photos
    XCTAssertEqual(photos.count, 100)
    let failures = await client.delete(photos, root: "/photos")
    let deletes = await fixture.deletes, lists = await fixture.lists
    XCTAssertEqual(deletes, [100], "One call deletes all 100")
    XCTAssertEqual(lists, 1)
    XCTAssertEqual(failures.map { $0.photo.name }, ["40.jpg"])
  }
}

private actor RetainedDeleteFixture {
  var retained: [UUID] = [], invocations = 0
  nonisolated var host: RemoteHost {
    RemoteHost.doubles(browsing: BrowsingDouble(list: { _, path, _, _ in await self.list(path) }), mutations: MutationDouble(delete: { _, targets in try await self.delete(targets) }))
  }
  private func list(_ path: String) -> HostListing {
    let id = UUID(); retained.append(id)
    if retained.count > 32 { retained.removeFirst() }
    return HostListing(id: id, entries: [HostEntry(name: "a.png", path: path + "/a.png", directory: false, size: 12, modified: "same", fingerprint: "same")])
  }
  private func delete(_ targets: [HostDeleteTarget]) throws -> [HostDeleteOutcome] {
    guard targets.allSatisfy({ retained.contains($0.listingID) }) else { throw HostError("Refresh this remote folder before deleting.", reason: .staleDelete) }
    invocations += 1
    return targets.map { HostDeleteOutcome(path: $0.path) }
  }
}

private actor BatchDeleteFixture {
  var deletes: [Int] = [], lists = 0
  nonisolated var host: RemoteHost {
    RemoteHost.doubles(browsing: BrowsingDouble(list: { _, _, _, _ in await self.list() }), mutations: MutationDouble(delete: { _, targets in await self.delete(targets) }))
  }
  private func list() -> HostListing {
    lists += 1
    return HostListing(id: UUID(), entries: (0..<100).flatMap { index in
      ["\(index).jpg", "\(index).jpg.json"].map {
        HostEntry(name: $0, path: "/photos/" + $0, directory: false, size: 12, modified: "fixture", fingerprint: "fixture")
      }
    })
  }
  private func delete(_ targets: [HostDeleteTarget]) -> [HostDeleteOutcome] {
    deletes.append(targets.count)
    return targets.map { HostDeleteOutcome(path: $0.path, error: $0.path == "/photos/40.jpg" ? "Permission denied" : nil) }
  }
}
