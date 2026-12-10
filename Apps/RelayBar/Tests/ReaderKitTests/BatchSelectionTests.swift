import Foundation
import os
import SwiftData
import XCTest
@testable import ReaderKit

final class BatchSelectionTests: XCTestCase {
  private func fixtures(_ count: Int) throws -> (URL, [PhotoItem]) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderBatch-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    for index in 0..<count {
      try Data(repeating: UInt8(index % 255), count: 20).write(to: root.appendingPathComponent("\(index).png"))
    }
    return (root, try FileScanner.scan(rootURL: root, rootID: UUID()).photos)
  }
  func testActivePreviewAlwaysBelongsToSelection() {
    var selection = MediaSelection()
    selection.update(ids: ["a", "b"], currentID: "c")
    XCTAssertEqual(selection.ids, ["a", "b"])
    XCTAssertEqual(selection.currentID, "a")
    selection.update(ids: [], currentID: "c")
    XCTAssertTrue(selection.ids.isEmpty)
    XCTAssertNil(selection.currentID)
    selection.replace(with: "d")
    XCTAssertEqual(selection.ids, ["d"])
    selection.reconcile(with: ["a", "b"])
    XCTAssertNil(selection.currentID)
    XCTAssertTrue(selection.ids.isEmpty)
    selection.preview("a")
    XCTAssertEqual(selection.ids, ["a"])
    XCTAssertEqual(selection.currentID, "a")
  }
  func testLargeSelectionDoesNotNeedMediaDecoding() {
    // Four times the files take about four times as long on whatever machine runs this; work per file that grew with
    // the selection would take sixteen times as long.
    func seconds(_ count: Int) -> Double {
      let ids = (0..<count).map { "file-\($0)" }
      return KindFactsBenchmarkTests.seconds {
        var selection = MediaSelection()
        selection.update(ids: Set(ids), currentID: ids[3])
        selection.reconcile(with: ids)
        XCTAssertEqual(selection.ids.count, count)
      }
    }
    let small = seconds(10_000), large = seconds(40_000)
    XCTAssertLessThan(large, 10 * small, "40,000 files took \(large) s and 10,000 took \(small) s")
  }
  func testPartialTrashFailureAndGroupedRestore() async throws {
    let (root, photos) = try fixtures(3)
    defer { try? FileManager.default.removeItem(at: root) }
    let trash = root.appendingPathComponent("TestTrash")
    try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
    let result = await BatchTrash.move(photos, operation: { source in
      if source.lastPathComponent == "1.png" { throw CocoaError(.fileWriteNoPermission) }
      let destination = trash.appendingPathComponent(source.lastPathComponent)
      try FileManager.default.moveItem(at: source, to: destination)
      return destination
    })
    XCTAssertEqual(result.successes.count, 2)
    XCTAssertEqual(result.failures.map { $0.photo.name }, ["1.png"])
    XCTAssertTrue(result.unprocessed.isEmpty)
    let restored = BatchTrash.restore(result.successes)
    XCTAssertEqual(restored.restored.count, 2)
    XCTAssertTrue(restored.errors.isEmpty)
    XCTAssertTrue(photos.allSatisfy { FileManager.default.fileExists(atPath: $0.url.path) })
  }
  func testTrashRefusesReplacedOrChangedSource() async throws {
    let (root, photos) = try fixtures(2)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.removeItem(at: photos[0].url)
    try Data("replacement".utf8).write(to: photos[0].url)
    try Data("modified content".utf8).write(to: photos[1].url)
    let result = await BatchTrash.move(photos, operation: { _ in
      XCTFail("A stale file identity must never reach Trash")
      throw CocoaError(.fileWriteUnknown)
    })
    XCTAssertEqual(result.failures.count, 2)
    XCTAssertTrue(result.successes.isEmpty)
  }
  func testCancelledTrashLeavesCompletedMovesUndoableAndReportsUnprocessed() async throws {
    let (root, photos) = try fixtures(100)
    defer { try? FileManager.default.removeItem(at: root) }
    let trash = root.appendingPathComponent("TestTrash")
    try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
    // The first report holds the batch until it is cancelled, so the cancel lands after the first move, however slow.
    let reported = OSAllocatedUnfairLock(initialState: false)
    let task = Task {
      await BatchTrash.move(photos, operation: { source in
        let destination = trash.appendingPathComponent(source.lastPathComponent)
        try FileManager.default.moveItem(at: source, to: destination)
        return destination
      }, progress: { count in
        guard count == 1 else { return }
        reported.withLock { $0 = true }
        while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
      })
    }
    try await waitUntil(failing: "the first move was never reported") { reported.withLock { $0 } }
    task.cancel()
    let result = await task.value
    XCTAssertGreaterThan(result.successes.count, 0)
    XCTAssertGreaterThan(result.unprocessed.count, 0)
    XCTAssertEqual(result.successes.count + result.unprocessed.count, 100)
    XCTAssertEqual(BatchTrash.restore(result.successes).restored.count, result.successes.count)
  }
  func testRestoreReportsOccupiedAndMissingTrashEntries() async throws {
    let (root, photos) = try fixtures(2)
    defer { try? FileManager.default.removeItem(at: root) }
    let trash = root.appendingPathComponent("TestTrash")
    try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
    let moved = await BatchTrash.move(photos, operation: { source in
      let destination = trash.appendingPathComponent(source.lastPathComponent)
      try FileManager.default.moveItem(at: source, to: destination)
      return destination
    })
    try Data("occupied".utf8).write(to: photos[0].url)
    try FileManager.default.removeItem(at: moved.successes[1].trashURL)
    let result = BatchTrash.restore(moved.successes)
    XCTAssertEqual(result.errors.count, 2)
    XCTAssertEqual(result.failed.count, 1, "Missing Trash entries must not shadow older Undo groups")
    XCTAssertTrue(result.restored.isEmpty)
    XCTAssertEqual(try Data(contentsOf: photos[0].url), Data("occupied".utf8))
  }
  @MainActor func testBrowseBatchAndInspectSingularActionsAndGroupedUndo() async throws {
    let (root, _) = try fixtures(4)
    defer { try? FileManager.default.removeItem(at: root) }
    let container = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let store = LibraryStore(defaults: UserDefaults(suiteName: "ReaderBatchTest.\(UUID())")!)
    await store.start(modelContext: container.mainContext)
    await store.openRoot(root)
    await store.scans.setIncludesSubfolders(false)
    store.setViewMode(.contactSheet)
    XCTAssertEqual(store.viewMode, .contactSheet)
    let photos = store.visiblePhotos
    let ids = Set(photos.prefix(3).map(\.id))
    store.updateGridSelection(ids, currentID: photos[1].id)
    XCTAssertEqual(store.actionPhotos.count, 3)
    XCTAssertFalse(store.transfers.canExport)
    store.inspect(photos[1])
    XCTAssertEqual(store.actionPhotos.count, 1)
    XCTAssertEqual(store.batchSelection.ids.count, 3)
    store.navigate(by: 1)
    XCTAssertEqual(store.selectionID, photos[2].id)
    store.escape()
    XCTAssertEqual(store.viewMode, .contactSheet)
    XCTAssertEqual(store.batchSelection.ids, ids)
    await store.mutations.deleteSelection()
    XCTAssertEqual(store.photos.count, 1)
    XCTAssertEqual(store.mutations.undoCount, 1)
    store.dismissNotice()
    await store.mutations.restoreLastTrash()
    XCTAssertEqual(store.photos.count, 4)
    XCTAssertEqual(store.batchSelection.ids, ids)
    XCTAssertEqual(store.mutations.undoCount, 0)
    store.setFilter(.favorites)
    XCTAssertTrue(store.batchSelection.ids.isEmpty)
    XCTAssertFalse(store.mutations.canDelete)
    XCTAssertFalse(store.transfers.canExport)
  }

  func testRangeAnchorPersistsAcrossRepeatedShiftAndResetsAfterReload() {
    var anchor = SelectionRangeAnchor()
    XCTAssertEqual(anchor.range(to: 2, current: 1, count: 10), 1...2)
    XCTAssertEqual(anchor.range(to: 3, current: 2, count: 10), 1...3)
    XCTAssertEqual(anchor.range(to: 0, current: 3, count: 10), 0...1)
    anchor.set(9)
    anchor.reset()
    XCTAssertEqual(anchor.range(to: 1, current: 0, count: 3), 0...1)
    anchor.set(90)
    XCTAssertEqual(anchor.range(to: 1, current: 0, count: 3), 1...2)
    XCTAssertNil(anchor.range(to: 0, current: nil, count: 0))
  }

  @MainActor func testScopeChangesSelectFirstVisibleAndClearRemovesPreview() async throws {
    let (root, _) = try fixtures(3)
    defer { try? FileManager.default.removeItem(at: root) }
    let container = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let store = LibraryStore(defaults: UserDefaults(suiteName: "ReaderScopeTest.\(UUID())")!)
    await store.start(modelContext: container.mainContext)
    await store.openRoot(root)
    XCTAssertNotNil(store.selectedPhoto)
    XCTAssertEqual(store.batchSelection.ids, [try XCTUnwrap(store.selectedPhoto?.id)])
    XCTAssertTrue(store.mutations.canDelete)
    XCTAssertTrue(store.canInspect)
    store.openViewer()
    XCTAssertEqual(store.viewMode, .inspect)
    store.escape()
    store.escape()
    store.select(try XCTUnwrap(store.selectedPhoto))
    store.toggleFavorite()
    store.setFilter(.favorites)
    XCTAssertEqual(store.visiblePhotos.count, 1)
    XCTAssertEqual(store.batchSelection.ids.count, 1)
    XCTAssertTrue(store.transfers.canExport)
    store.select(try XCTUnwrap(store.selectedPhoto))
    store.selectFolder("")
    XCTAssertEqual(store.batchSelection.ids.count, 1)
    XCTAssertTrue(store.mutations.canDelete)
    store.updateGridSelection([], currentID: store.selectionID)
    XCTAssertNil(store.selectedPhoto)
    XCTAssertNil(store.batchSelection.currentID)
    XCTAssertTrue(store.metadata.identity.isEmpty)
    XCTAssertFalse(store.canInspect)
    XCTAssertFalse(store.mutations.canDelete)
    XCTAssertFalse(store.transfers.canExport)
  }

  @MainActor func testInspectTrashPreservesSurvivingBatchAndLocksNavigation() async throws {
    let (root, _) = try fixtures(4)
    defer { try? FileManager.default.removeItem(at: root) }
    let container = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let store = LibraryStore(defaults: UserDefaults(suiteName: "ReaderInspectTest.\(UUID())")!)
    await store.start(modelContext: container.mainContext)
    await store.openRoot(root)
    let photos = store.visiblePhotos
    let ids = Set(photos.prefix(3).map(\.id))
    store.updateGridSelection(ids, currentID: photos[1].id)
    store.inspect(photos[1])
    let operation = Task { await store.mutations.deleteSelection() }
    await Task.yield()
    if store.fileWork.isFileOperation {
      let current = store.selectionID
      store.navigate(by: 1)
      XCTAssertEqual(store.selectionID, current)
    }
    await operation.value
    XCTAssertEqual(store.batchSelection.ids, ids.subtracting([photos[1].id]))
    store.escape()
    XCTAssertEqual(store.actionPhotos.count, 2)
    await store.mutations.restoreLastTrash()
    XCTAssertEqual(store.photos.count, 4)
  }

  func testRestoreRefusesForeignReplacementInTrash() async throws {
    let (root, photos) = try fixtures(1)
    defer { try? FileManager.default.removeItem(at: root) }
    let trash = root.appendingPathComponent("TrashCopy")
    let result = await BatchTrash.move(photos, operation: { source in
      try FileManager.default.moveItem(at: source, to: trash)
      return trash
    })
    let retained = root.appendingPathComponent("OriginalRetained")
    try FileManager.default.moveItem(at: trash, to: retained)
    try Data("foreign".utf8).write(to: trash)
    let restore = BatchTrash.restore(result.successes)
    XCTAssertTrue(restore.restored.isEmpty)
    XCTAssertTrue(restore.failed.isEmpty)
    XCTAssertEqual(restore.errors.count, 1)
    XCTAssertEqual(try Data(contentsOf: trash), Data("foreign".utf8))
  }
}
