import RemoteHostContracts
import Foundation
import XCTest
@testable import ReaderKit

/// The reader retries a refused call by the reason RelayBar gives, not by the words of its message (Task 115). Each
/// test words the refusal differently from RelayBar's sentence and expects the same retry; a refusal in RelayBar's
/// own words but without the reason is not retried.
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

  // MARK: Delete after a stale listing

  func testADeleteRefusedAsStaleIsResentAfterRelistingWhateverTheWords() async throws {
    let host = RefusingHost(refusal: HostError("The folder moved on; list it again.", reason: .staleDelete))
    let client = client(host)
    let photos = try await client.list(source: source, path: "/photos").photos
    let failures = await client.delete(photos, root: "/photos")
    XCTAssertTrue(failures.isEmpty, "\(failures.map(\.reason))")
    let (lists, deletes) = await (host.lists, host.deletes)
    XCTAssertEqual(lists, 2, "The folder is listed again once")
    XCTAssertEqual(deletes.count, 2, "The delete is sent again after the listing")
    guard deletes.count == 2 else { return }
    XCTAssertEqual(Set(deletes[1].map(\.path)), ["/photos/a.jpg", "/photos/b.jpg"])
    XCTAssertNotEqual(deletes[0].first?.listingID, deletes[1].first?.listingID, "The resent delete names the new listing")
    await client.shutdown()
  }

  func testADeleteRefusalInRelayBarsWordsButWithoutTheReasonIsNotResent() async throws {
    let host = RefusingHost(refusal: HostError("Refresh this remote folder before deleting."))
    let client = client(host)
    let photos = try await client.list(source: source, path: "/photos").photos
    let failures = await client.delete(photos, root: "/photos")
    XCTAssertEqual(Set(failures.map(\.reason)), ["Refresh this remote folder before deleting."])
    let (lists, deletes) = await (host.lists, host.deletes)
    XCTAssertEqual(lists, 1)
    XCTAssertEqual(deletes.count, 1, "Without the reason the delete fails closed")
    await client.shutdown()
  }

  /// The resend goes only when every entry and every companion is as the person saw it.
  func testADeleteAfterAStaleListingIsResentOnlyWhenEveryEntryAndCompanionIsUnchanged() async throws {
    for change in [RefusingHost.Change.entry, .companion, .companionAdded, .gone] {
      let host = RefusingHost(refusal: HostError("Stale.", reason: .staleDelete), change: change)
      let client = client(host)
      let photos = try await client.list(source: source, path: "/photos").photos
      let failures = await client.delete(photos, root: "/photos")
      XCTAssertEqual(failures.count, 2, "\(change)")
      XCTAssertTrue(failures.allSatisfy { $0.reason == "The remote asset changed. Refresh before deleting." }, "\(change)")
      let deletes = await host.deletes
      XCTAssertEqual(deletes.count, 1, "Nothing is resent when \(change) changed")
      await client.shutdown()
    }
  }

  // MARK: Fetch and preview

  func testAFetchRefusedAsStaleIsMadeAgainAfterRelistingWhateverTheWords() async throws {
    let host = RefusingHost(refusal: HostError("Listing forgotten.", reason: .staleDownload))
    let client = client(host)
    let photo = try await client.list(source: source, path: "/photos").photos.first { $0.name == "a.jpg" }!
    let resolved = try await client.resolve(photo)
    XCTAssertEqual(try Data(contentsOf: resolved.url), Data("image-bytes!".utf8))
    let (lists, fetches) = await (host.lists, host.fetches)
    XCTAssertEqual(lists, 2)
    XCTAssertEqual(fetches, 2)
    await client.shutdown()
  }

  func testAPreviewRefusedAsStaleIsMadeAgainAfterRelistingWhateverTheWords() async throws {
    let host = RefusingHost(refusal: HostError("Listing forgotten.", reason: .staleDownload))
    let client = client(host)
    let photo = try await client.list(source: source, path: "/photos").photos.first { $0.name == "a.jpg" }!
    let preview = try await client.preview(photo, pixels: 512)
    XCTAssertEqual(preview.fingerprint, "preview")
    let (lists, previews) = await (host.lists, host.previews)
    XCTAssertEqual(lists, 2)
    XCTAssertEqual(previews, 2)
    await client.shutdown()
  }

  func testAFetchRefusalInRelayBarsWordsButWithoutTheReasonIsNotMadeAgain() async throws {
    let host = RefusingHost(refusal: HostError("Refresh this remote folder before downloading."))
    let client = client(host)
    let photo = try await client.list(source: source, path: "/photos").photos.first { $0.name == "a.jpg" }!
    do { _ = try await client.resolve(photo); XCTFail("A refusal without the reason is not retried") }
    catch { XCTAssertEqual(error.localizedDescription, "Refresh this remote folder before downloading.") }
    let (lists, fetches) = await (host.lists, host.fetches)
    XCTAssertEqual(lists, 1)
    XCTAssertEqual(fetches, 1)
    await client.shutdown()
  }

  // MARK: Archive

  func testAnArchiveRefusedAsStaleIsMadeAgainAfterRelistingWhateverTheWords() async throws {
    let host = RefusingHost(refusal: HostError("Listing forgotten.", reason: .staleDownload))
    let client = client(host)
    let photo = try await client.list(source: source, path: "/photos").photos.first { $0.name == "a.jpg" }!
    _ = try await client.mutate(photo, .archive, root: "/photos")
    let (lists, changes) = await (host.lists, host.changes)
    XCTAssertEqual(lists, 2)
    XCTAssertEqual(changes, 2)
    await client.shutdown()
  }

  func testAnArchiveRefusalWithoutTheReasonAndARestoreWithItAreNotMadeAgain() async throws {
    for (refusal, change) in [(HostError("Refresh this remote folder before downloading."), HostChange.archive),
                              (HostError("Listing forgotten.", reason: .staleDownload), .restore)] {
      let host = RefusingHost(refusal: refusal)
      let client = client(host)
      let photo = try await client.list(source: source, path: "/photos").photos.first { $0.name == "a.jpg" }!
      do { _ = try await client.mutate(photo, change, root: "/photos"); XCTFail("\(change) is not retried") }
      catch { XCTAssertEqual(error.localizedDescription, refusal.message) }
      let (lists, changes) = await (host.lists, host.changes)
      XCTAssertEqual(lists, 1, "\(change)")
      XCTAssertEqual(changes, 1, "\(change)")
      await client.shutdown()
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
