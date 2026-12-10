import Combine
import RemoteHostContracts
import SwiftData
import XCTest
@testable import ReaderKit

/// A view observes the store and each part it reads; the store passes no part's notice on. For each representative
/// action this records which of them tell their observers of a change: the part that owns the state the action
/// changes does, and a part whose state it leaves alone does not. A view reading a part it does not observe would miss
/// the first kind of change (`ViewObservationTests`); a part that told everyone would redraw views for nothing.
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

  /// Which of the store and its parts tell their observers of a change while `action` runs, and until `settled`
  /// holds after it.
  private func told(_ store: LibraryStore, _ action: () -> Void, settled: (() -> Bool)? = nil) async throws -> Set<String> {
    var told: Set<String> = []
    let sources: [(String, ObservableObjectPublisher)] = [
      ("store", store.objectWillChange), ("fileWork", store.fileWork.objectWillChange), ("scans", store.scans.objectWillChange),
      ("searchState", store.searchState.objectWillChange), ("mutations", store.mutations.objectWillChange),
      ("transfers", store.transfers.objectWillChange),
    ]
    let watches = sources.map { name, publisher in publisher.sink { told.insert(name) } }
    defer { watches.forEach { $0.cancel() } }
    action()
    if let settled { try await waitUntil(seconds: 10, failing: "the action did not settle") { settled() } }
    return told
  }

  func testEachActionTellsTheObserversOfWhatItChangesAndNoOthers() async throws {
    let (store, container) = try await store()
    defer { withExtendedLifetime(container) {} }
    let photos = store.visiblePhotos
    XCTAssertEqual(photos.count, 4)
    var seen: [String: Set<String>] = [:]
    seen["select"] = try await told(store) { store.updateGridSelection([photos[0].id], currentID: photos[0].id) }
    seen["fileType"] = try await told(store) { store.setFileTypeFilter(.images) }
    seen["clearFilters"] = try await told(store) { store.clearFileFilters() }
    seen["selectMode"] = try await told(store) { store.toggleSelectMode(); store.toggleSelectMode() }
    seen["search"] = try await told(store) { store.searchState.setSearchQuery("a.jpg") }
    seen["focusSearch"] = try await told(store) { store.searchState.focusSearch() }
    seen["clearSearch"] = try await told(store) { store.searchState.clearSearch() }
    // The scan of the subfolders has ended when the part says so, not after any count of notices.
    seen["subfolders"] = try await told(store, { Task { await store.scans.setIncludesSubfolders(true) } },
                                        settled: { store.scans.remoteIncludesSubfolders && !store.scans.isScanningSubfolders })
    seen["stopSubfolders"] = try await told(store, { Task { await store.scans.setIncludesSubfolders(false) } },
                                            settled: { !store.scans.remoteIncludesSubfolders })
    store.updateGridSelection([photos[1].id], currentID: photos[1].id)
    seen["delete"] = try await told(store) { store.mutations.deleteSelected() }
    seen["undo"] = try await told(store) { store.mutations.undoPendingDeletion() }
    seen["upload"] = try await told(store, { store.transfers.uploadFile() }, settled: { store.transfers.transfer?.failure != nil })
    seen["dismissTransfer"] = try await told(store) { store.transfers.dismissTransfer() }
    for (action, (tells, quiet)) in Self.expected {
      let told = seen[action] ?? []
      XCTAssertTrue(told.isSuperset(of: tells), "\(action) told \(told.sorted()), not all of \(tells.sorted())")
      XCTAssertTrue(told.isDisjoint(with: quiet), "\(action) told \(told.intersection(quiet).sorted()), whose state it leaves alone")
    }
    XCTAssertEqual(Set(seen.keys), Set(Self.expected.keys))
  }

  /// For each action, who must tell their observers and who must not. Sets, not counts: how many notices a scan sends
  /// depends on how its listings arrive, and the test waits for the part's own word that the scan ended.
  private static let quietParts: Set<String> = ["fileWork", "scans", "searchState", "mutations", "transfers"]
  private static let expected: [String: (tells: Set<String>, quiet: Set<String>)] = [
    "select": (["store"], quietParts),
    "fileType": (["store"], quietParts),
    "clearFilters": (["store"], quietParts),
    "selectMode": (["store"], quietParts),
    "search": (["searchState"], ["fileWork", "scans", "mutations", "transfers"]),
    "focusSearch": (["searchState"], ["fileWork", "scans", "mutations", "transfers"]),
    "clearSearch": (["searchState"], ["fileWork", "scans", "mutations", "transfers"]),
    "subfolders": (["scans", "store"], ["fileWork", "mutations", "transfers"]),
    "stopSubfolders": (["scans", "store"], ["fileWork", "mutations", "transfers"]),
    "delete": (["mutations", "store"], ["fileWork", "scans", "transfers"]),
    "undo": (["mutations", "store"], ["fileWork", "scans", "transfers"]),
    "upload": (["fileWork", "transfers"], ["scans", "searchState", "mutations"]),
    // The strip empties: the shared busy state says no transfer is shown. No part passes its notice on to the store.
    "dismissTransfer": (["transfers", "fileWork"], ["store", "scans", "searchState", "mutations"]),
  ]
}
