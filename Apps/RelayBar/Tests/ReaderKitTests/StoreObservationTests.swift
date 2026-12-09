import Combine
import RemoteHostContracts
import SwiftData
import XCTest
@testable import ReaderKit

/// The views observe the store. With the store in parts, each part's change still reaches them, exactly as often as
/// before: for each representative action this counts the change notifications the views receive, and the counts are
/// the ones the single store gave before it was split (recorded at the commit before the split, by this same test).
@MainActor
final class StoreObservationTests: XCTestCase {
  private static let source = HostSource(id: String(repeating: "c", count: 64), name: "Observation host")

  private actor Host {
    var uploadFails = true
    func list(_ path: String) -> HostListing {
      HostListing(id: UUID(), entries: ["a.jpg", "b.jpg", "c.jpg", "d.md"].map {
        HostEntry(name: $0, path: path + "/" + $0, directory: false, size: 12, modified: "2026-11-24T10:00:00Z")
      })
    }
  }

  private func store() async throws -> (LibraryStore, ModelContainer) {
    let host = Host()
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog,
                                   host: RemoteHost.doubles(browsing: BrowsingDouble(list: { _, path, _, _ in await host.list(path) })))
    let container = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let transfers = FixtureRemoteTransfers(uploading: { _, _, _, _, _ in throw HostError("Fixture upload refused.") })
    let actions = FixtureRemoteActions(deletion: { _, _ in [] })
    let store = makeRemoteStore(defaults: UserDefaults(suiteName: "Observation.\(UUID())")!,
                                remoteFolderLoader: { try await client.list(source: $0, path: $1) },
                                actions: actions, transfers: transfers)
    let upload = FileManager.default.temporaryDirectory.appendingPathComponent("observation-\(UUID()).png")
    try Data(repeating: 1, count: 64).write(to: upload)
    addTeardownBlock { try? FileManager.default.removeItem(at: upload) }
    store.transfers.panels = ReaderPanels(chooseUploadFile: { upload }, confirmUploadReplacement: { _ in true },
                                          chooseFolderDownload: { _ in nil }, chooseExportFile: { _ in nil },
                                          chooseExportFolder: { _ in nil }, confirmExportReplacement: { _ in false })
    store.mutations.deletionClock = { _ in try await Task.sleep(for: .seconds(3_600)) }
    addTeardownBlock { await store.shutdown(); await client.shutdown() }
    await store.start(modelContext: container.mainContext)
    await store.openRemote(Self.source, path: "/photos")
    store.setViewMode(.contactSheet)
    return (store, container)
  }

  /// How many times the views are told of a change while `action` runs, and until `settled` holds after it.
  private func count(_ store: LibraryStore, _ action: () -> Void, settled: (() -> Bool)? = nil) async throws -> Int {
    var told = 0
    let watch = store.objectWillChange.sink { told += 1 }
    defer { watch.cancel() }
    action()
    if let settled { try await waitUntil(seconds: 10, failing: "the action did not settle") { settled() } }
    return told
  }

  func testEachActionTellsTheViewsAsOftenAsTheSingleStoreDid() async throws {
    let (store, container) = try await store()
    defer { withExtendedLifetime(container) {} }
    let photos = store.visiblePhotos
    XCTAssertEqual(photos.count, 4)
    var counts: [String: Int] = [:]
    counts["select"] = try await count(store) { store.updateGridSelection([photos[0].id], currentID: photos[0].id) }
    counts["fileType"] = try await count(store) { store.setFileTypeFilter(.images) }
    counts["clearFilters"] = try await count(store) { store.clearFileFilters() }
    counts["selectMode"] = try await count(store) { store.toggleSelectMode(); store.toggleSelectMode() }
    counts["search"] = try await count(store) { store.searchState.setSearchQuery("a.jpg") }
    counts["focusSearch"] = try await count(store) { store.searchState.focusSearch() }
    counts["clearSearch"] = try await count(store) { store.searchState.clearSearch() }
    counts["subfolders"] = try await count(store, { Task { await store.scans.setIncludesSubfolders(true) } },
                                           settled: { store.scans.remoteIncludesSubfolders && !store.scans.isScanningSubfolders })
    counts["stopSubfolders"] = try await count(store, { Task { await store.scans.setIncludesSubfolders(false) } },
                                               settled: { !store.scans.remoteIncludesSubfolders })
    store.updateGridSelection([photos[1].id], currentID: photos[1].id)
    counts["delete"] = try await count(store) { store.mutations.deleteSelected() }
    counts["undo"] = try await count(store) { store.mutations.undoPendingDeletion() }
    counts["upload"] = try await count(store, { store.transfers.uploadFile() },
                                       settled: { store.transfers.transfer?.failure != nil })
    counts["dismissTransfer"] = try await count(store) { store.transfers.dismissTransfer() }
    XCTAssertEqual(counts, Self.before, "\(counts.sorted { $0.key < $1.key })")
  }

  /// Recorded with the single store, before the split.
  private static let before: [String: Int] = [
    "clearFilters": 7, "clearSearch": 6, "delete": 9, "dismissTransfer": 1, "fileType": 6, "focusSearch": 1, "search": 2,
    "select": 4, "selectMode": 4, "stopSubfolders": 9, "subfolders": 20, "undo": 2, "upload": 5,
  ]
}
