import RemoteHostContracts
import AppKit
import SwiftData
import XCTest
@testable import ReaderKit

final class DeleteAndNavigationTests: XCTestCase {
  /// The id of the action the window's own key handling takes for a key, on a real library in Files mode (`viewing`)
  /// or on its contact sheet, as `MediaKeyboardShortcuts` asks it.
  @MainActor private func windowKeys() async throws -> (LibraryStore, (UInt16, NSEvent.ModifierFlags, Bool, Bool) -> String?, Any) {
    let root = try makeSearchLibrary(self, ["a.png": "", "b.png": "", "c.md": "# C"])
    let (store, catalog) = try await openSearchStore(self, root)
    let image = try XCTUnwrap(store.files(in: "").first { $0.name == "a.png" })
    let take: (UInt16, NSEvent.ModifierFlags, Bool, Bool) -> String? = { code, modifiers, viewing, editing in
      store.showFile(image)
      if !viewing {
        store.viewMode = .contactSheet
        store.updateGridSelection([image.id], currentID: image.id)
      }
      return LibraryActionHost(store: store).windowKey(keyCode: code, modifiers: modifiers, editingText: editing)?.action.id
    }
    return (store, take, catalog)
  }

  @MainActor func testFavoriteShortcutWorksInGridAndViewerWithoutInterceptingText() async throws {
    let (_, key, catalog) = try await windowKeys()
    defer { withExtendedLifetime(catalog) {} }
    for viewing in [false, true] {
      XCTAssertEqual(key(3, [], viewing, false), "pin-and-next")
      XCTAssertNil(key(3, [], viewing, true))
      XCTAssertNil(key(3, .command, viewing, false))
    }
  }
  func testKeysMeantForATextControlThatLostTheFocusAreSwallowed() {
    var typing = TypingGuard()
    XCTAssertEqual(typing.key(code: 0, focused: .search, wouldAct: false), .pass)
    // The field lost the focus on its own: Backspace, F and Space were still meant for it.
    for key: UInt16 in [51, 3, 49] {
      XCTAssertEqual(typing.key(code: key, focused: nil, wouldAct: true), .swallow(refocusSearch: true))
    }
    XCTAssertEqual(typing.key(code: 12, focused: nil, wouldAct: false), .pass, "A key that runs no shortcut is left alone")
    XCTAssertEqual(typing.key(code: 51, focused: nil, wouldAct: true), .swallow(refocusSearch: true), "and does not release the guard")
    typing.pointerDown()
    XCTAssertEqual(typing.key(code: 51, focused: nil, wouldAct: true), .pass, "A click chose where the focus went")

    // Editing commands (the A of Command-A, the V of Command-V) and Return, Enter or Escape in the search
    // field keep the guard on, because the field keeps the focus.
    for key: UInt16 in [0, 9, 36, 76, 53] {
      XCTAssertEqual(typing.key(code: key, focused: .search, wouldAct: false), .pass)
      XCTAssertEqual(typing.key(code: 51, focused: nil, wouldAct: true), .swallow(refocusSearch: true), "after key \(key)")
    }

    // Tab leaves a field on purpose.
    XCTAssertEqual(typing.key(code: 0, focused: .search, wouldAct: false), .pass)
    XCTAssertEqual(typing.key(code: 48, focused: .search, wouldAct: false), .pass)
    XCTAssertEqual(typing.key(code: 51, focused: nil, wouldAct: true), .pass)

    // In any other field, Return, Enter and Escape end the editing too.
    XCTAssertEqual(typing.key(code: 0, focused: .other, wouldAct: false), .pass)
    XCTAssertEqual(typing.key(code: 3, focused: nil, wouldAct: true), .swallow(refocusSearch: false))
    for key: UInt16 in [36, 76, 53] {
      XCTAssertEqual(typing.key(code: 0, focused: .other, wouldAct: false), .pass)
      XCTAssertEqual(typing.key(code: key, focused: .other, wouldAct: false), .pass)
      XCTAssertEqual(typing.key(code: 51, focused: nil, wouldAct: true), .pass, "after key \(key)")
    }

    var fresh = TypingGuard()
    for key: UInt16 in [51, 3, 49] {
      XCTAssertEqual(fresh.key(code: key, focused: nil, wouldAct: true), .pass, "Without earlier typing nothing changes")
    }
  }
  @MainActor func testCommandBackspaceDeletesTheSelectionSoTheGuardCoversIt() async throws {
    let (_, key, catalog) = try await windowKeys()
    defer { withExtendedLifetime(catalog) {} }
    XCTAssertEqual(key(51, .command, false, false), "delete")
  }
  @MainActor func testTextControlsBeingEditedAreRecognized() {
    let search = EditedSearchField()
    search.identifier = TypingGuard.searchFieldIdentifier
    let editor = NSTextView()
    editor.isFieldEditor = true
    editor.delegate = search
    XCTAssertEqual(TypingGuard.field(for: editor), .search, "A field editor stands for the field it edits")
    XCTAssertEqual(TypingGuard.field(for: search), .search)
    XCTAssertEqual(TypingGuard.field(for: NSTextField()), .other)
    let notes = NSTextView()
    XCTAssertEqual(TypingGuard.field(for: notes), .other)
    notes.isEditable = false
    XCTAssertNil(TypingGuard.field(for: notes))
    XCTAssertFalse(TypingGuard.isEditingText(notes))
    XCTAssertFalse(TypingGuard.isEditingText(NSView()))
    XCTAssertNil(TypingGuard.field(for: nil))
    // The library search's results list takes every key typed in it, though it is not a text control.
    let results = NSTableView()
    results.identifier = TypingGuard.searchResultsIdentifier
    XCTAssertEqual(TypingGuard.field(for: results), .results)
    XCTAssertFalse(TypingGuard.isEditingText(results))
    XCTAssertNil(TypingGuard.field(for: NSTableView()), "Any other table is not")
  }
  @MainActor func testDeleteAndViewerArrowsIgnoreHardwareFlagsButNotTextEditing() async throws {
    let (_, take, catalog) = try await windowKeys()
    defer { withExtendedLifetime(catalog) {} }
    for key: UInt16 in [51, 117] {
      for viewing in [false, true] {
        XCTAssertEqual(take(key, [], viewing, false), "delete")
        XCTAssertEqual(take(key, .command, viewing, false), "delete")
        XCTAssertNil(take(key, [], viewing, true))
        XCTAssertNil(take(key, .option, viewing, false))
      }
    }
    for (key, action): (UInt16, String) in [(123, "previous"), (124, "next")] {
      XCTAssertEqual(take(key, [.numericPad, .function], true, false), action)
      XCTAssertNil(take(key, [], false, false))
      XCTAssertNil(take(key, [], true, true))
      XCTAssertNil(take(key, .shift, true, false))
    }
  }

  @MainActor private func withRemoteStore(_ body: (LibraryStore, MutationFixture) async throws -> Void) async throws {
    let fixture = MutationFixture()
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: HostDoubleSet(browsing: BrowsingDouble(list: { _, _, _, _ in await fixture.list() })))
    let container = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let actions = FixtureRemoteActions(mutation: { photo, _, _ in XCTFail("Unexpected change of \(photo.name)"); return nil },
                                      deletion: { await fixture.delete($0, root: $1) })
    let store = makeRemoteStore(defaults: UserDefaults(suiteName: "ReaderDelete.\(UUID())")!,
      remoteFolderLoader: { try await client.list(source: $0, path: $1) }, actions: actions)
    addTeardownBlock { await store.shutdown(); await client.shutdown() }
    await store.start(modelContext: container.mainContext)
    await store.openRemote(fixture.source, path: "/photos")
    store.setFileTypeFilter(.images)
    store.setViewMode(.contactSheet)
    try await body(store, fixture)
  }

  /// A list written with a file a person removed after its listing was asked for is told to subscribers without it:
  /// the rule is applied before the list is published, not after (at 8e6d4d5 the first value published still held it).
  @MainActor func testAListIsReadThroughTheRemovalRuleBeforeItIsPublished() async throws {
    try await withRemoteStore { store, _ in
      let listed = store.photos
      let removed = try XCTUnwrap(listed.first)
      store.folderIndex?.filesRemoved([removed])
      var published: [[String]] = []
      let watch = store.$publishedPhotos.dropFirst().sink { published.append($0.map(\.id)) }
      defer { watch.cancel() }
      store.photos = listed
      XCTAssertEqual(published.count, 1, "one write, one value")
      XCTAssertFalse(published.contains { $0.contains(removed.id) }, "no value published holds the removed file")
      XCTAssertEqual(store.photos.map(\.id), published.last, "what is held is what was published")
      XCTAssertEqual(store.photos.count, listed.count - 1 - removed.companions.count, "the file and its companions left")
    }
  }

  @MainActor func testRemoteFilesLeavesAnActiveDeletionInPlace() async throws {
    try await withRemoteStore { store, fixture in
      let gate = KeyedGate(failure: "Deletion did not start", timeout: CancellationError())
      await fixture.holdDeletion(at: gate)
      store.mutations.deletionClock = { _ in }
      let photo = try XCTUnwrap(store.visiblePhotos.first)
      store.updateGridSelection([photo.id], currentID: photo.id)
      store.mutations.deleteSelected()
      try await gate.waitFor()
      XCTAssertTrue(store.fileWork.isFileOperation)
      store.showStartPage()
      XCTAssertEqual(store.remotePath, "/photos")
      XCTAssertTrue(store.fileWork.isFileOperation)
      await gate.releaseAll()
      try await waitUntil { !store.fileWork.isFileOperation }
    }
  }

  @MainActor func testRemoteDeleteWaitsWithUndoThenSendsTheBatchAndPairOnce() async throws {
    try await withRemoteStore { store, fixture in
      let clock = ManualDeletionClock()
      store.mutations.deletionClock = { try await clock.sleep($0) }
      let photos = store.visiblePhotos
      store.updateGridSelection(Set(photos.prefix(2).map(\.id)), currentID: photos[0].id)
      XCTAssertEqual(store.selectedMemberCount, 3)
      XCTAssertEqual(store.mutations.deleteTitle, "Delete")
      store.mutations.deleteSelected()
      // The items leave at once and the selection moves on; nothing reaches the host during the wait.
      XCTAssertEqual(store.visiblePhotos.map(\.name), ["c.jpg"])
      XCTAssertEqual(store.selectedPhoto?.name, "c.jpg")
      XCTAssertEqual(store.notice?.message, "Deleting 2 files…")
      XCTAssertEqual(store.notice?.actionTitle, "Undo")
      try await clock.waitForSleepers(1)
      let waited = await clock.requested
      XCTAssertEqual(waited, [.seconds(5)])
      var calls = await fixture.deleteCalls
      XCTAssertEqual(calls, 0)
      await clock.fire()
      for _ in 0..<400 {
        if await fixture.deleteCalls == 1, !store.fileWork.isFileOperation { break }
        try await Task.sleep(for: .milliseconds(5))
      }
      let actions = await fixture.actions, files = await fixture.files
      XCTAssertEqual(actions, ["delete:a.jpg", "delete:b.jpg"])
      XCTAssertEqual(files, ["c.jpg"])
      XCTAssertEqual(store.visiblePhotos.map(\.name), ["c.jpg"])
      store.clearFileFilters()
      XCTAssertEqual(store.visiblePhotos.map(\.name), ["c.jpg"], "Deleting a group also removes its visible companion row")
      XCTAssertFalse(store.mutations.canUndoTrash)
      XCTAssertNil(store.notice?.actionTitle)
      XCTAssertEqual(store.notice?.message, "2 deleted")
      XCTAssertTrue(store.mutations.fileActionFailures.isEmpty)
      XCTAssertTrue(store.mutations.deletionHidden.isEmpty)
      calls = await fixture.deleteCalls
      let lists = await fixture.listCalls
      XCTAssertEqual(calls, 1)
      XCTAssertEqual(lists, 1, "Deletion must not reopen or rescan the folder")
    }
  }

  @MainActor func testUndoDuringTheWaitRestoresEveryPendingItemAndDeletesNothing() async throws {
    try await withRemoteStore { store, fixture in
      let clock = ManualDeletionClock()
      store.mutations.deletionClock = { try await clock.sleep($0) }
      let photos = store.visiblePhotos
      store.updateGridSelection([photos[0].id], currentID: photos[0].id)
      store.mutations.deleteSelected()
      XCTAssertEqual(store.notice?.message, "Deleting a.jpg…")
      store.updateGridSelection([store.visiblePhotos[0].id], currentID: store.visiblePhotos[0].id)
      store.mutations.deleteSelected()
      XCTAssertEqual(store.visiblePhotos.map(\.name), ["c.jpg"])
      XCTAssertEqual(store.mutations.pendingDeletionItems.map(\.name), ["a.jpg", "b.jpg"])
      store.performNoticeAction()
      XCTAssertEqual(store.visiblePhotos.map(\.name), ["a.jpg", "b.jpg", "c.jpg"])
      XCTAssertTrue(store.mutations.pendingDeletionItems.isEmpty)
      XCTAssertNil(store.notice)
      await clock.fire()
      try await Task.sleep(for: .milliseconds(50))
      let calls = await fixture.deleteCalls, files = await fixture.files
      XCTAssertEqual(calls, 0)
      XCTAssertEqual(files, ["a.jpg", "a.jpg.json", "b.jpg", "c.jpg"])
    }
  }

  @MainActor func testSecondDeleteJoinsThePendingSetAndRestartsTheWait() async throws {
    try await withRemoteStore { store, fixture in
      let clock = ManualDeletionClock()
      store.mutations.deletionClock = { try await clock.sleep($0) }
      store.updateGridSelection([store.visiblePhotos[0].id], currentID: store.visiblePhotos[0].id)
      store.mutations.deleteSelected()
      try await clock.waitForSleepers(1)
      store.updateGridSelection([store.visiblePhotos[0].id], currentID: store.visiblePhotos[0].id)
      store.mutations.deleteSelected()
      // The first wait was abandoned and a full new one started.
      try await clock.waitForCancelled(1)
      try await clock.waitForSleepers(1)
      let waited = await clock.requested
      XCTAssertEqual(waited, [.seconds(5), .seconds(5)])
      XCTAssertEqual(store.notice?.message, "Deleting 2 files…")
      await clock.fire()
      for _ in 0..<400 {
        if await fixture.deleteCalls == 1, !store.fileWork.isFileOperation { break }
        try await Task.sleep(for: .milliseconds(5))
      }
      let calls = await fixture.deleteCalls, actions = await fixture.actions
      XCTAssertEqual(calls, 1, "The whole set goes in one batch")
      XCTAssertEqual(actions, ["delete:a.jpg", "delete:b.jpg"])
    }
  }

  @MainActor func testLeavingTheLibraryDuringTheWaitDeletesNothing() async throws {
    try await withRemoteStore { store, fixture in
      let clock = ManualDeletionClock()
      store.mutations.deletionClock = { try await clock.sleep($0) }
      store.updateGridSelection([store.visiblePhotos[0].id], currentID: store.visiblePhotos[0].id)
      store.mutations.deleteSelected()
      try await clock.waitForSleepers(1)
      store.showStartPage()
      XCTAssertTrue(store.mutations.pendingDeletionItems.isEmpty)
      XCTAssertTrue(store.mutations.deletionHidden.isEmpty)
      try await clock.waitForCancelled(1)
      await clock.fire()
      await store.openRemote(fixture.source, path: "/photos")
      store.setFileTypeFilter(.images)
      try await Task.sleep(for: .milliseconds(50))
      let calls = await fixture.deleteCalls
      XCTAssertEqual(calls, 0)
      XCTAssertEqual(store.visiblePhotos.map(\.name), ["a.jpg", "b.jpg", "c.jpg"])
    }
  }

  @MainActor func testClosingTheReaderDuringTheWaitDeletesNothing() async throws {
    try await withRemoteStore { store, fixture in
      let clock = ManualDeletionClock()
      store.mutations.deletionClock = { try await clock.sleep($0) }
      store.updateGridSelection([store.visiblePhotos[0].id], currentID: store.visiblePhotos[0].id)
      store.mutations.deleteSelected()
      try await clock.waitForSleepers(1)
      await store.shutdown()
      try await clock.waitForCancelled(1)
      await clock.fire()
      try await Task.sleep(for: .milliseconds(50))
      let calls = await fixture.deleteCalls
      XCTAssertEqual(calls, 0)
    }
  }

  @MainActor func testFullSizeArrowsNavigateFolderRatherThanOnlyBatchAndDeleteAdvances() async throws {
    try await withRemoteStore { store, fixture in
      let photos = store.visiblePhotos
      store.updateGridSelection([photos[0].id, photos[1].id], currentID: photos[1].id)
      store.openViewer()
      store.navigate(by: 1)
      XCTAssertEqual(store.selectedPhoto?.name, "c.jpg")
      store.navigate(by: 1)
      XCTAssertEqual(store.selectedPhoto?.name, "a.jpg")
      store.navigate(by: -1)
      XCTAssertEqual(store.selectedPhoto?.name, "c.jpg")
      store.navigate(by: -1)
      XCTAssertEqual(store.selectedPhoto?.name, "b.jpg")
      await store.mutations.deleteSelection()
      XCTAssertEqual(store.selectedPhoto?.name, "c.jpg")
      XCTAssertEqual(store.viewMode, .inspect)
      XCTAssertEqual(store.viewMode, .inspect)
      let actions = await fixture.actions
      XCTAssertEqual(actions, ["delete:b.jpg"])
      store.navigate(by: -1)
      XCTAssertEqual(store.selectedPhoto?.name, "a.jpg")
    }
  }

  @MainActor func testFailedDeleteStaysVisibleAndDoesNotOfferUndo() async throws {
    try await withRemoteStore { store, fixture in
      await fixture.failNextDelete()
      await store.mutations.deleteSelection()
      XCTAssertEqual(store.visiblePhotos.count, 3)
      XCTAssertEqual(store.mutations.fileActionFailures.count, 1)
      XCTAssertEqual(store.mutations.fileActionFailures.first?.reason, "Permission denied")
      XCTAssertFalse(store.mutations.canUndoTrash)
      XCTAssertNil(store.notice?.actionTitle)
    }
  }

  @MainActor func testDiscontiguousDeleteKeepsSurvivingPreviewAndCheckedSet() async throws {
    try await withRemoteStore { store, _ in
      let photos = store.visiblePhotos
      store.toggleSelectMode()
      store.toggleCurrentSelection() // a
      store.navigate(by: 1)
      XCTAssertEqual(store.batchSelection.ids, [photos[0].id])
      store.navigate(by: 1)
      store.toggleCurrentSelection() // c
      store.navigate(by: -1) // preview b; delete a and c
      XCTAssertEqual(store.selectedPhoto?.name, "b.jpg")
      XCTAssertEqual(store.actionPhotos.map(\.name), ["a.jpg", "c.jpg"])
      await store.mutations.deleteSelection()
      XCTAssertEqual(store.selectedPhoto?.name, "b.jpg")
      XCTAssertEqual(store.visiblePhotos.map(\.name), ["b.jpg"])
      XCTAssertTrue(store.batchSelection.ids.isEmpty)
      XCTAssertFalse(store.mutations.canDelete)
      XCTAssertTrue(store.canInspect)
      store.toggleCurrentSelection()
      store.inspect(photos[1])
      XCTAssertEqual(store.actionPhotos.count, 1)
    }
  }

  func testNextPreviewUsesPreviousVisibleOrderNotNewIndex() {
    let order = ["a", "b", "c", "d", "e"]
    XCTAssertEqual(MediaSelection.nextPreview(in: order, current: "c", removing: ["a", "c"]), "d")
    XCTAssertEqual(MediaSelection.nextPreview(in: order, current: "c", removing: ["a", "e"]), "c")
    XCTAssertEqual(MediaSelection.nextPreview(in: order, current: "e", removing: ["a", "e"]), "d")
    XCTAssertNil(MediaSelection.nextPreview(in: order, current: "e", removing: Set(order)))
  }
}

private actor MutationFixture {
  let source = HostSource(id: String(repeating: "b", count: 64), name: "Delete test")
  var files = ["a.jpg", "a.jpg.json", "b.jpg", "c.jpg"]
  var actions: [String] = []
  var fails = false
  var deleteCalls = 0
  var listCalls = 0
  func failNextDelete() { fails = true }
  func list() -> HostListing {
    listCalls += 1
    return HostListing(id: UUID(), entries: files.map { HostEntry(name: $0, path: "/photos/" + $0, directory: false, size: 12, modified: "fixture") })
  }
  private var deletionGate: KeyedGate?
  func holdDeletion(at gate: KeyedGate) { deletionGate = gate }
  func delete(_ photos: [PhotoItem], root: String) async -> [FileActionFailure] {
    await deletionGate?.wait()
    deleteCalls += 1
    return photos.compactMap { photo in
      do { try delete(photo, root: root); return nil }
      catch { return FileActionFailure(photo: photo, reason: error.localizedDescription) }
    }
  }
  private func delete(_ photo: PhotoItem, root: String) throws {
    XCTAssertEqual(root, "/photos")
    if fails { throw HostError("Permission denied") }
    actions.append("delete:" + photo.name)
    files.removeAll { $0 == photo.name || $0 == photo.remote?.sidecar?.name }
  }
}

/// A search field that AppKit would make its field editor's delegate; Swift needs the conformance spelled out.
private final class EditedSearchField: NSSearchField, NSTextViewDelegate {}

/// The remote Delete's wait, run by hand: each wait is recorded and ends only when the test fires it or it is cancelled.
private actor ManualDeletionClock {
  private(set) var requested: [Duration] = []
  private(set) var cancelled = 0
  private var sleepers: [UUID: CheckedContinuation<Void, any Error>] = [:]
  private var cancelledEarly: Set<UUID> = []
  func sleep(_ duration: Duration) async throws {
    requested.append(duration)
    let id = UUID()
    try await withTaskCancellationHandler(operation: { try await self.suspend(id) },
                                          onCancel: { Task { await self.cancel(id) } })
  }
  private func suspend(_ id: UUID) async throws {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
      if cancelledEarly.remove(id) != nil { cancelled += 1; continuation.resume(throwing: CancellationError()) }
      else { sleepers[id] = continuation }
    }
  }
  private func cancel(_ id: UUID) {
    guard let continuation = sleepers.removeValue(forKey: id) else { cancelledEarly.insert(id); return }
    cancelled += 1
    continuation.resume(throwing: CancellationError())
  }
  func fire() {
    let waiting = sleepers; sleepers = [:]
    for continuation in waiting.values { continuation.resume() }
  }
  func waitForSleepers(_ count: Int) async throws {
    for _ in 0..<6_000 where sleepers.count < count { try await Task.sleep(for: .milliseconds(5)) }  // only catches a hang
    XCTAssertEqual(sleepers.count, count)
  }
  func waitForCancelled(_ count: Int) async throws {
    for _ in 0..<6_000 where cancelled < count { try await Task.sleep(for: .milliseconds(5)) }  // only catches a hang
    XCTAssertEqual(cancelled, count)
  }
}
