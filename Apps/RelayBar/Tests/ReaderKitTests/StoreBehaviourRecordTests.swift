import AppKit
import Combine
import Foundation
import RemoteHostContracts
import SwiftData
import XCTest
@testable import ReaderKit

/// What a person sees after Move to Trash, Delete, Archive, Restore and Undo Trash, recorded by commit 8e6d4d5's own
/// code into `Golden/store-behaviour.txt` and held here: the rows in their order before and after, the file selected
/// after, the notice and its button, the strip's title while the operation ran and the failures line. On this Mac
/// and on a host; the first, a middle and the last row; with Subfolders off and on; and a second window over the
/// same folder on this Mac. Set `RECORD_STORE_BEHAVIOUR=1` to write the file instead of comparing.
@MainActor
final class StoreBehaviourRecordTests: XCTestCase {
  private var catalogs: [ModelContainer] = []

  func testWhatAPersonSeesAfterEachFileOperationIsAsRecordedAt8e6d4d5() async throws {
    var trace: [String] = []
    for row in [0, 1, 3] { trace += try await localTrash(row: row, subfolders: false) }
    trace += try await localTrash(row: 2, subfolders: true)
    trace += try await localTrash(row: 5, subfolders: true)
    trace += try await localArchiveAndRestore()
    trace += try await localUndoTrash()
    trace += try await localTwoWindows()
    for row in [0, 1, 3] { trace += try await hostDelete(row: row, subfolders: false) }
    trace += try await hostDelete(row: 2, subfolders: true)
    trace += try await hostDelete(row: 5, subfolders: true)
    trace += try await hostArchive(row: 1)
    let text = trace.joined(separator: "\n") + "\n"
    let golden = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Golden/store-behaviour.txt")
    if ProcessInfo.processInfo.environment["RECORD_STORE_BEHAVIOUR"] == "1" {
      try text.write(to: golden, atomically: true, encoding: .utf8)
      return
    }
    let recorded = try String(contentsOf: golden, encoding: .utf8)
    let expected = recorded.split(separator: "\n", omittingEmptySubsequences: false)
    let actual = text.split(separator: "\n", omittingEmptySubsequences: false)
    for (index, pair) in zip(expected, actual).enumerated() where pair.0 != pair.1 {
      XCTFail("line \(index + 1): recorded “\(pair.0)”, now “\(pair.1)”")
    }
    XCTAssertEqual(expected.count, actual.count)
  }

  // MARK: This Mac

  private func localTrash(row: Int, subfolders: Bool) async throws -> [String] {
    let (store, _, _) = try await localStore(subfolders: subfolders)
    var lines = ["local trash row \(row)\(subfolders ? " subfolders" : "")"]
    let before = store.visiblePhotos
    lines.append("before: " + names(before))
    pick(store, before[row], grid: subfolders)
    let titles = TitleWatch(store)
    await store.op_deleteSelection()
    try await settle(store) { store.visiblePhotos.count < before.count }
    lines += state(store, titles: titles)
    await store.shutdown()
    return lines
  }

  private func localArchiveAndRestore() async throws -> [String] {
    let (store, _, _) = try await localStore(subfolders: false)
    var lines = ["local archive row 1"]
    let before = store.visiblePhotos
    lines.append("before: " + names(before))
    pick(store, before[1], grid: false)
    var titles = TitleWatch(store)
    await store.op_archiveSelection()
    try await settle(store) { store.visiblePhotos.count < before.count }
    lines += state(store, titles: titles)
    lines.append("local restore")
    store.setFilter(.archive)
    try await settle(store) { store.visiblePhotos.count == 1 }
    lines.append("archive: " + names(store.visiblePhotos))
    pick(store, store.visiblePhotos[0], grid: false)
    titles = TitleWatch(store)
    await store.op_archiveSelection()
    try await settle(store) { store.visiblePhotos.isEmpty }
    lines += state(store, titles: titles)
    store.setFilter(.all)
    try await settle(store) { store.visiblePhotos.count == before.count }
    lines.append("all: " + names(store.visiblePhotos) + " · selected: " + (store.selectedPhoto?.relativePath ?? "none"))
    await store.shutdown()
    return lines
  }

  private func localUndoTrash() async throws -> [String] {
    let (store, _, _) = try await localStore(subfolders: false)
    var lines = ["local undo trash"]
    let before = store.visiblePhotos
    pick(store, before[2], grid: false)
    await store.op_deleteSelection()
    try await settle(store) { store.visiblePhotos.count < before.count }
    lines.append("undo title: " + store.op_undoTitle)
    let titles = TitleWatch(store)
    await store.op_restoreLastTrash()
    try await settle(store) { store.visiblePhotos.count == before.count }
    lines += state(store, titles: titles)
    await store.shutdown()
    return lines
  }

  /// Two windows over one folder: A moves its middle row to the Trash, and B, which showed the same row, follows.
  private func localTwoWindows() async throws -> [String] {
    let (a, root, model) = try await localStore(subfolders: false)
    let b = try await openStore(root: root, model: model, subfolders: false)
    var lines = ["local two windows"]
    let before = a.visiblePhotos
    pick(b, b.visiblePhotos[1], grid: false)
    pick(a, before[1], grid: false)
    await a.op_deleteSelection()
    try await settle(a) { a.visiblePhotos.count < before.count }
    try await waitUntil(seconds: 120, failing: "the second window did not learn of the removal") {
      b.visiblePhotos.count < before.count
    }
    lines.append("A: " + names(a.visiblePhotos) + " · selected: " + (a.selectedPhoto?.relativePath ?? "none"))
    lines.append("B: " + names(b.visiblePhotos) + " · selected: " + (b.selectedPhoto?.relativePath ?? "none"))
    await a.shutdown(); await b.shutdown()
    return lines
  }

  private func localStore(subfolders: Bool) async throws -> (LibraryStore, URL, ModelContainer) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("StoreBehaviour-\(UUID())")
    try FileManager.default.createDirectory(at: root.appendingPathComponent("sub"), withIntermediateDirectories: true)
    for name in ["a.md", "b.md", "c.md", "d.md", "sub/e.md", "sub/f.md"] {
      try Data("# \(name)".utf8).write(to: root.appendingPathComponent(name))
    }
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    catalogs.append(model)
    return (try await openStore(root: root, model: model, subfolders: subfolders), root, model)
  }

  private func openStore(root: URL, model: ModelContainer, subfolders: Bool) async throws -> LibraryStore {
    let trash = FileManager.default.temporaryDirectory.appendingPathComponent("StoreBehaviourTrash-\(UUID())")
    try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: trash) }
    // Move to Trash moves into a folder of the test's own.
    var operations = ReaderLocalFileOperations()
    operations.trash = { photos, progress in
      await BatchTrash.move(photos, operation: { source in
        let destination = trash.appendingPathComponent(UUID().uuidString + "-" + source.lastPathComponent)
        try FileManager.default.moveItem(at: source, to: destination)
        return destination
      }, progress: progress)
    }
    let suite = "StoreBehaviour.\(UUID())", defaults = UserDefaults(suiteName: suite)!
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let store = LibraryStore(defaults: defaults, previews: ReaderComposition(fileFeatures: ReaderFileFeatures(operations: operations))
      .startingWith(subfolders: subfolders))
    await store.start(modelContext: model.mainContext)
    await store.openRoot(root)
    if subfolders { store.setViewMode(.contactSheet) }
    try await settle(store) { store.visiblePhotos.count == (subfolders ? 6 : 4) && !store.op_isScanningSubfolders }
    return store
  }

  // MARK: A host

  private func hostDelete(row: Int, subfolders: Bool) async throws -> [String] {
    let (store, host) = try await hostStore()
    var lines = ["host delete row \(row)\(subfolders ? " subfolders" : "")"]
    if subfolders {
      store.setViewMode(.contactSheet)
      await store.op_setIncludesSubfolders(true)
      try await settle(store) { store.visiblePhotos.count == 6 && !store.op_isScanningSubfolders }
    }
    let before = store.visiblePhotos
    lines.append("before: " + names(before))
    pick(store, before[row], grid: subfolders)
    store.op_deletionClockFiresAtOnce()
    let titles = TitleWatch(store)
    store.op_deleteSelected()
    lines.append("waiting: " + names(store.visiblePhotos) + " · selected: " + (store.selectedPhoto?.relativePath ?? "none")
      + " · notice: " + (store.notice?.message ?? "none") + " | " + (store.notice?.actionTitle ?? "no button"))
    try await settle(store) { await host.deleted.count == 1 && store.notice?.message.hasSuffix("deleted") == true }
    lines += state(store, titles: titles)
    await store.shutdown()
    return lines
  }

  private func hostArchive(row: Int) async throws -> [String] {
    let (store, host) = try await hostStore()
    var lines = ["host archive row \(row)"]
    let before = store.visiblePhotos
    lines.append("before: " + names(before))
    pick(store, before[row], grid: false)
    let titles = TitleWatch(store)
    await store.op_archiveSelection()
    try await settle(store) { await host.archived.count == 1 }
    lines += state(store, titles: titles)
    await store.shutdown()
    return lines
  }

  private func hostStore() async throws -> (LibraryStore, BehaviourHost) {
    let host = BehaviourHost()
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost.doubles(browsing: BrowsingDouble(list: { _, path, _, _ in
      await host.list(path)
    })))
    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    catalogs.append(model)
    let actions = FixtureRemoteActions(mutation: { photo, change, _ in await host.change(photo, change); return UUID() },
                                       deletion: { photos, _ in await host.delete(photos); return [] })
    let store = makeRemoteStore(defaults: UserDefaults(suiteName: "StoreBehaviourHost.\(UUID())")!,
                                remoteFolderLoader: { try await client.list(source: $0, path: $1) }, actions: actions)
    addTeardownBlock { await client.shutdown() }
    await store.start(modelContext: model.mainContext)
    await store.openRemote(host.source, path: "/docs")
    try await settle(store) { store.visiblePhotos.count == 4 }
    return (store, host)
  }

  // MARK: Reading what a person sees

  private func pick(_ store: LibraryStore, _ photo: PhotoItem, grid: Bool) {
    if grid { store.updateGridSelection([photo.id], currentID: photo.id) } else { store.select(photo) }
  }
  private func names(_ photos: [PhotoItem]) -> String { photos.map(\.relativePath).joined(separator: " ") }
  private func state(_ store: LibraryStore, titles: TitleWatch) -> [String] {
    ["after: " + (store.visiblePhotos.isEmpty ? "none" : names(store.visiblePhotos)),
     "selected: " + (store.selectedPhoto?.relativePath ?? "none"),
     "notice: " + (store.notice?.message ?? "none") + " | " + (store.notice?.actionTitle ?? "no button"),
     "strip: " + titles.seen.joined(separator: ", "),
     "failures: " + (store.op_failureSummary.isEmpty ? "none" : store.op_failureSummary)]
  }
  private func settle(_ store: LibraryStore, _ condition: () async -> Bool) async throws {
    try await waitUntil(seconds: 120, failing: "the store did not settle") {
      await condition() && !store.op_isFileOperation && !store.op_isScanning
    }
  }
}

/// The titles the operation strip showed while the operation ran.
@MainActor
private final class TitleWatch {
  private(set) var seen: [String] = []
  private var watch: Any?
  init(_ store: LibraryStore) {
    watch = store.op_operationTitles { [weak self] title in
      guard let self, !title.isEmpty, seen.last != title else { return }
      seen.append(title)
    }
  }
}

private actor BehaviourHost {
  let source = HostSource(id: String(repeating: "c", count: 64), name: "Behaviour test")
  private var files = ["/docs/a.md", "/docs/b.md", "/docs/c.md", "/docs/d.md", "/docs/sub/e.md", "/docs/sub/f.md"]
  private(set) var deleted: [[String]] = []
  private(set) var archived: [String] = []
  func list(_ path: String) -> HostListing {
    let folder = path.hasSuffix("/") ? String(path.dropLast()) : path
    var entries = files.filter { ($0 as NSString).deletingLastPathComponent == folder }.map {
      HostEntry(name: ($0 as NSString).lastPathComponent, path: $0, directory: false, size: 12, modified: "fixture")
    }
    if folder == "/docs" { entries.append(HostEntry(name: "sub", path: "/docs/sub", directory: true, size: 0, modified: "fixture")) }
    return HostListing(id: UUID(), entries: entries)
  }
  func delete(_ photos: [PhotoItem]) {
    deleted.append(photos.map(\.relativePath))
    files.removeAll { path in photos.contains { $0.remote?.entry.path == path } }
  }
  func change(_ photo: PhotoItem, _ change: HostChange) {
    archived.append("\(change.rawValue):\(photo.relativePath)")
    files.removeAll { $0 == photo.remote?.entry.path }
  }
}

/// The operations the record reads and runs, spelled as each commit's store spells them.
@MainActor
extension LibraryStore {
  func op_deleteSelection() async { await mutations.deleteSelection() }
  func op_deleteSelected() { mutations.deleteSelected() }
  func op_archiveSelection() async { await mutations.archiveSelection() }
  func op_restoreLastTrash() async { await mutations.restoreLastTrash() }
  var op_undoTitle: String { mutations.undoTitle }
  var op_failureSummary: String { mutations.fileActionSummary }
  var op_isFileOperation: Bool { fileWork.isFileOperation }
  var op_isScanning: Bool { scans.isScanning }
  var op_isScanningSubfolders: Bool { scans.isScanningSubfolders }
  func op_setIncludesSubfolders(_ value: Bool) async { await scans.setIncludesSubfolders(value) }
  func op_deletionClockFiresAtOnce() { mutations.deletionClock = { _ in } }
  func op_operationTitles(_ seen: @escaping @MainActor (String) -> Void) -> Any {
    mutations.$operationTitle.dropFirst().sink { value in MainActor.assumeIsolated { seen(value) } }
  }
}
