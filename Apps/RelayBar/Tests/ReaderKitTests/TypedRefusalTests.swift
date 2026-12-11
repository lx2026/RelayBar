import RemoteHostContracts
import Foundation
import XCTest
@testable import ReaderKit

/// The reader decides retries by the typed reason RelayBar gives, not by the words of its message (Task 115).
/// With session-lifetime broker listings (Task 120), transfers (upload/download into an unlisted folder) relist once
/// on `.staleUpload`/`.staleDownload`, while fetch, preview, archive, and delete fail closed without hidden relisting.
final class TypedRefusalTests: XCTestCase {
  private let source = HostSource(id: String(repeating: "e", count: 64), name: "Typed")
  private var scratch: URL!

  override func setUp() async throws {
    scratch = FileManager.default.temporaryDirectory.appendingPathComponent("TypedRefusal.\(UUID())")
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    let scratch = scratch!
    addTeardownBlock { try? FileManager.default.removeItem(at: scratch) }
  }

  private func client(_ host: RefusingHost) -> RelayRemoteClient {
    RelayRemoteClient(kinds: BuiltInKinds.catalog, host: host.fixture, cacheRoot: scratch.appendingPathComponent("cache"))
  }

  // MARK: The seam's one error type

  /// RelayBar lets only its refusal across. A call it reports cancelled reaches the reader as the reader's own
  /// cancellation, which it never shows; any other refusal arrives as RelayBar gave it, reason and words.
  func testACancelledCallReachesTheReaderAsItsOwnCancellationAndARefusalKeepsItsReason() async throws {
    let cancelled = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: HostDoubleSet(browsing: BrowsingDouble(home: { _ in
      throw CancellationError()
    })), cacheRoot: scratch.appendingPathComponent("cancelled"))
    do { _ = try await cancelled.home(source); XCTFail("A cancelled call has no answer") }
    catch { XCTAssertTrue(error is CancellationError, "\(error)") }
    await cancelled.shutdown()

    let busy = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: HostDoubleSet(browsing: BrowsingDouble(home: { _ in
      throw HostError("Every lane is in use.", reason: .busy)
    })), cacheRoot: scratch.appendingPathComponent("busy"))
    do { _ = try await busy.home(source); XCTFail("A refused call has no answer") }
    catch {
      let refusal = try XCTUnwrap(error as? HostError, "\(error)")
      XCTAssertEqual(refusal.reason, .busy)
      XCTAssertEqual(refusal.message, "Every lane is in use.")
    }
    await busy.shutdown()
  }

  // MARK: Delete, fetch, preview, archive fail closed without hidden relisting

  func testDeleteFetchPreviewAndArchiveRefusalsFailClosedWithoutRelisting() async throws {
    let deleteHost = RefusingHost(refusal: HostError("Refresh this remote folder before deleting.", reason: .staleDelete))
    let deleteClient = client(deleteHost)
    let photos = try await deleteClient.list(source: source, path: "/photos").photos
    let failures = await deleteClient.delete(photos, root: "/photos")
    XCTAssertEqual(Set(failures.map(\.reason)), ["Refresh this remote folder before deleting."])
    let (deleteLists, deletes) = await (deleteHost.lists, deleteHost.deletes)
    XCTAssertEqual(deleteLists, 1)
    XCTAssertEqual(deletes.count, 1)
    await deleteClient.shutdown()

    for refusal in [HostError("Refresh this remote folder before downloading."), HostError("Listing gone.", reason: .staleDownload)] {
      let host = RefusingHost(refusal: refusal)
      let client = client(host)
      let photo = try await client.list(source: source, path: "/photos").photos.first { $0.name == "a.jpg" }!
      do { _ = try await client.resolve(photo); XCTFail("Fetch is not retried") }
      catch { XCTAssertEqual(error.localizedDescription, refusal.message) }
      do { _ = try await client.preview(photo, pixels: 512); XCTFail("Preview is not retried") }
      catch { XCTAssertEqual(error.localizedDescription, refusal.message) }
      let (lists, fetches, previews) = await (host.lists, host.fetches, host.previews)
      XCTAssertEqual(lists, 1)
      XCTAssertEqual(fetches, 1)
      XCTAssertEqual(previews, 1)
      await client.shutdown()

      for change in [HostChange.archive, .restore] {
        let changeHost = RefusingHost(refusal: refusal)
        let changeClient = self.client(changeHost)
        let target = try await changeClient.list(source: source, path: "/photos").photos.first { $0.name == "a.jpg" }!
        do { _ = try await changeClient.mutate(target, change, root: "/photos"); XCTFail("\(change) is not retried") }
        catch { XCTAssertEqual(error.localizedDescription, refusal.message) }
        let (changeLists, changes) = await (changeHost.lists, changeHost.changes)
        XCTAssertEqual(changeLists, 1)
        XCTAssertEqual(changes, 1)
        await changeClient.shutdown()
      }
    }
  }

  // MARK: Upload and download

  func testAnUploadOrDownloadRefusedAsStaleIsMadeAgainAfterRelistingWhateverTheWords() async throws {
    let file = scratch.appendingPathComponent("up.txt")
    try Data("up".utf8).write(to: file)
    let upload = RefusingHost(refusal: HostError("Folder not listed.", reason: .staleUpload))
    var client = client(upload)
    try await client.upload(file, source: source, folder: "/photos", replacing: false) { _ in }
    var (lists, transfers) = await (upload.lists, upload.transfers)
    XCTAssertEqual(lists, 1, "The folder is listed before the upload is sent again")
    XCTAssertEqual(transfers, 2)
    await client.shutdown()

    let download = RefusingHost(refusal: HostError("Folder not listed.", reason: .staleDownload))
    client = self.client(download)
    try await client.download(source: source, path: "/photos/a.jpg", directory: false,
                              to: scratch.appendingPathComponent("down.jpg")) { _ in }
    (lists, transfers) = await (download.lists, download.transfers)
    XCTAssertEqual(lists, 1)
    XCTAssertEqual(transfers, 2)
    await client.shutdown()
  }

  func testATransferIsNotMadeAgainForAnotherReasonOrWithoutOne() async throws {
    let file = scratch.appendingPathComponent("up.txt")
    try Data("up".utf8).write(to: file)
    for refusal in [HostError("Refresh this remote folder before uploading."), HostError("Stale.", reason: .staleDownload)] {
      let host = RefusingHost(refusal: refusal)
      let client = client(host)
      do { try await client.upload(file, source: source, folder: "/photos", replacing: false) { _ in }; XCTFail() }
      catch { XCTAssertEqual(error.localizedDescription, refusal.message) }
      let (lists, transfers) = await (host.lists, host.transfers)
      XCTAssertEqual(lists, 0)
      XCTAssertEqual(transfers, 1)
      await client.shutdown()
    }
    for refusal in [HostError("Refresh this remote folder before downloading."), HostError("Stale.", reason: .staleUpload)] {
      let host = RefusingHost(refusal: refusal)
      let client = client(host)
      do {
        try await client.download(source: source, path: "/photos/a.jpg", directory: false,
                                  to: scratch.appendingPathComponent("down-\(UUID()).jpg")) { _ in }
        XCTFail()
      } catch { XCTAssertEqual(error.localizedDescription, refusal.message) }
      let (lists, transfers) = await (host.lists, host.transfers)
      XCTAssertEqual(lists, 0)
      XCTAssertEqual(transfers, 1)
      await client.shutdown()
    }
  }
}

/// A folder of two photos, one with a companion, whose first call of each kind is refused with `refusal`; later calls
/// succeed. `change` says what is different in the folder when it is listed again.
private actor RefusingHost {
  enum Change { case none, entry, companion, companionAdded, gone }
  let refusal: HostError
  let change: Change
  var lists = 0, fetches = 0, previews = 0, changes = 0, transfers = 0
  var deletes: [[HostDeleteTarget]] = []
  init(refusal: HostError, change: Change = .none) { self.refusal = refusal; self.change = change }

  nonisolated var fixture: RemoteHost {
    HostDoubleSet(browsing: BrowsingDouble(list: { _, path, _, _ in await self.list(path) }), previews: PreviewDouble(preview: { _, _, _, _ in try await self.preview() }), mutations: MutationDouble(change: { _, _, _, _ in try await self.mutate() }, delete: { _, targets in try await self.delete(targets) }), transfers: TransferDouble(fetch: { _, name, _, directory, _ in try await self.fetch(name, into: directory) }, upload: { _, _, _ in try await self.transfer() }, download: { _, destination, _ in
        try await self.transfer()
        try Data("copy".utf8).write(to: destination)
      }))
  }

  private func list(_ path: String) -> HostListing {
    lists += 1
    let again = lists > 1
    var entries = [
      HostEntry(name: "a.jpg", path: "/photos/a.jpg", directory: false, size: 12,
                modified: again && change == .entry ? "later" : "first", fingerprint: "a"),
      HostEntry(name: "a.jpg.json", path: "/photos/a.jpg.json", directory: false, size: 2,
                modified: again && change == .companion ? "later" : "first", fingerprint: "j"),
      HostEntry(name: "b.jpg", path: "/photos/b.jpg", directory: false, size: 12, modified: "first", fingerprint: "b"),
    ]
    if again, change == .companionAdded {
      entries.append(HostEntry(name: "b.jpg.json", path: "/photos/b.jpg.json", directory: false, size: 2, modified: "first"))
    }
    if again, change == .gone { entries.removeAll { $0.name == "a.jpg" } }
    return HostListing(id: UUID(), entries: entries)
  }
  private func fetch(_ name: String, into directory: URL) throws -> URL {
    fetches += 1
    if fetches == 1 { throw refusal }
    let file = directory.appendingPathComponent(name)
    try Data("image-bytes!".utf8).write(to: file)
    return file
  }
  private func preview() throws -> HostPreview {
    previews += 1
    if previews == 1 { throw refusal }
    var result = HostPreview(); result.image = Data([1, 2, 3]); result.fingerprint = "preview"
    return result
  }
  private func mutate() throws -> UUID? {
    changes += 1
    if changes == 1 { throw refusal }
    return UUID()
  }
  private func delete(_ targets: [HostDeleteTarget]) throws -> [HostDeleteOutcome] {
    deletes.append(targets)
    if deletes.count == 1 { throw refusal }
    return targets.map { HostDeleteOutcome(path: $0.path) }
  }
  private func transfer() throws {
    transfers += 1
    if transfers == 1 { throw refusal }
  }
}
