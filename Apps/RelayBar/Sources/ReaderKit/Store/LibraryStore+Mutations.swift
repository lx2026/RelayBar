import AppKit
import AssetGrouping
import Composition
import DocumentReview
import Foundation
import ReaderCore
import RemoteHostContracts

extension LibraryStore {
  /// Items deleted but not yet removed: one set for one library, sent when its wait ends.
  struct PendingDeletion {
    var items: [PhotoItem]
    let index: any FolderIndex
    let root: String
    var timer: Task<Void, Never>?
    var noticeID: UUID?
  }

  private struct FileChange {
    enum Selection: Sendable { case next, first }
    var removed: [PhotoItem] = []
    var processed = 0
    var failures: [FileActionFailure] = []
    var relist: Set<String>?
    var keepsArchived = false
    var selection: Selection = .next
    var notice: String
    var noticeAction: String?
    var announcement: String?
    var failureSummary: String
  }

  public var undoCount: Int { previews.files.undoCount }
  public var undoTitle: String { previews.files.undoTitle }

  private var isRemovalFinal: Bool { remoteFolders != nil }
  private var isRemovalAvailable: Bool {
    remoteFolders != nil ? previews.files.canRemoteDelete : localFolders != nil && previews.files.canTrash
  }
  private var isArchivingAvailable: Bool {
    remoteFolders != nil ? previews.files.canRemoteArchive && remoteFolders?.limitedHost != true : localFolders != nil && previews.files.canArchive
  }

  /// Undo Trash: this Mac's Trash keeps the batches moved to it whatever library is open, as it always did; the
  /// command gives way while the open library's removal is final, whose Undo is the one during its wait.
  public var canUndoTrash: Bool {
    !isClosing && previews.files.canTrash && !isRemovalFinal && undoCount > 0 && !isFileOperation
  }

  private var canMutateSelection: Bool {
    !isClosing && libraryIsReachable && !showsOpenChooser && !actionPhotos.isEmpty
      && actionPhotos.allSatisfy { $0.companionOwnerID == nil && isAsset($0) }
      && !rootUnavailable && !isScanning && !isFileOperation && !isExporting
      && (viewMode == .contactSheet || !selectionMissing)
  }
  public var canDelete: Bool { canMutateSelection && isRemovalAvailable }
  public var canArchive: Bool { canMutateSelection && isArchivingAvailable }
  public var deleteTitle: String { isRemovalFinal ? "Delete" : "Move to Trash" }

  /// Whether Archive and Delete act on the file: its kind says so, as the place's catalog declares it with every
  /// kind addition, which is how archives and a host's listing group files.
  private func isAsset(_ photo: PhotoItem) -> Bool {
    previews.kinds.archivedWithCompanions(name: photo.name)
  }

  public var groupedActionHelp: String? {
    let kinds = previews.kinds.definitions
    if actionPhotos.contains(where: { $0.companionOwnerID != nil }) {
      let owners = kinds.filter { $0.archivedWithCompanions && $0.pairing == .media }.compactMap(\.assetNoun?.one)
      return "Companion files are managed with their \(owners.joined(separator: " or ")). Select the owner to manage the whole group."
    }
    if actionPhotos.contains(where: { !isAsset($0) }) {
      let names = kinds.filter(\.archivedWithCompanions).compactMap(\.assetNoun?.many)
      let listed = names.count > 1 ? names.dropLast().joined(separator: ", ") + " and " + names.last! : names.joined()
      return "Archive and delete are available for \(listed)."
    }
    return nil
  }

  public var deleteHelp: String {
    groupedActionHelp ?? (isRemovalFinal
      ? "Delete selected items and companion files permanently (⌫)"
      : "Move selected items and companion files to Trash (⌫)")
  }

  public func deleteSelected() {
    guard canDelete else {
      if !isClosing, !isFileOperation, let reason = groupedActionHelp { showNotice(reason) }
      return
    }
    if isRemovalFinal { scheduleDeletion(); return }
    _ = try? presentation.task { [self] in await deleteSelection() }
  }

  public func canDelete(_ photo: PhotoItem) -> Bool {
    canActOnRow && photo.companionOwnerID == nil && isAsset(photo) && isRemovalAvailable
  }
  /// Move to Trash or Delete on a row.
  public func deleteFile(_ photo: PhotoItem) {
    guard canDelete(photo) else { return }
    showFile(photo)
    deleteSelected()
  }

  // MARK: A final removal's wait, with Undo

  /// Edit ▸ Undo, ⌘Z, takes back a final removal while its notice with Undo is up (Task 109).
  public var canUndoPendingDeletion: Bool {
    !isClosing && offersUndo(on: notice?.id)
  }
  /// Whether the notice with this id is the one a final removal shows with Undo while it waits.
  func offersUndo(on noticeID: UUID?) -> Bool {
    guard let noticeID, let pending = pendingDeletion?.noticeID else { return false }
    return pending == noticeID
  }
  public var undoPendingDeletionTitle: String { "Undo Delete \(pendingDeletion?.items.count ?? 0) Assets" }
  /// The items a final removal is waiting to send, in the order they were deleted.
  public var pendingDeletionItems: [PhotoItem] { pendingDeletion?.items ?? [] }
  func isHiddenForDeletion(_ photo: PhotoItem) -> Bool {
    deletionHidden.contains(photo.id) || deletionHidden.contains(photo.relativePath)
  }
  private static func deletionKeys(_ items: [PhotoItem]) -> [String] {
    items.flatMap { [$0.id, $0.relativePath] + $0.fileMembers.map(\.relativePath) }
  }

  /// A final removal: the items leave the listing at once and the selection moves on as after a deletion. The notice
  /// offers Undo; only when `remoteDeletionDelay` passes without Undo does the removal run. Deleting more during the
  /// wait adds to the same set and starts the wait again.
  func scheduleDeletion() {
    guard canDelete, let index = remoteFolders else { return }
    let targets = actionPhotos, oldOrder = visiblePhotos.map(\.id), oldCurrent = selectionID
    let archived = targets.first?.archiveID != nil
    if let pending = pendingDeletion, pending.index !== index || (pending.items.first?.archiveID != nil) != archived {
      // One batch has one root: a set from another library is sent now, as its wait would have.
      pending.timer?.cancel(); pendingDeletion?.timer = nil
      sendPendingDeletion()
    }
    var pending = pendingDeletion ?? PendingDeletion(items: [], index: index, root: folderOnShow)
    pending.timer?.cancel()
    let known = Set(pending.items.map(\.id))
    pending.items += targets.filter { !known.contains($0.id) }
    if targets.contains(where: { $0.id == selectionID }) { previews.clearPlayback() }
    deletionHidden.formUnion(Self.deletionKeys(targets))
    reconcileRemoval(oldOrder: oldOrder, oldCurrent: oldCurrent)
    let items = pending.items
    showNotice(items.count == 1 ? "Deleting \(items[0].name)…" : "Deleting \(items.count) files…", action: "Undo")
    pending.noticeID = notice?.id
    let delay = remoteDeletionDelay, clock = deletionClock
    pending.timer = try? presentation.task { [weak self] in
      do { try await clock(delay) } catch { return }
      guard !Task.isCancelled else { return }
      self?.sendPendingDeletion()
    }
    pendingDeletion = pending
  }

  /// The wait is over: the removal runs once for the whole set, after any file operation in progress.
  private func sendPendingDeletion() {
    guard let pending = pendingDeletion else { return }
    pendingDeletion = nil
    _ = try? presentation.task { [self] in
      while isFileOperation || isExporting {
        try? await Task.sleep(for: .milliseconds(100))
        guard !Task.isCancelled, !isClosing else { break }
      }
      guard !Task.isCancelled, !isClosing, folderIndex === pending.index else {
        deletionHidden.subtract(Self.deletionKeys(pending.items))
        return
      }
      if let id = pending.noticeID, notice?.id == id { dismissNotice() }
      await remove(pending.items, root: pending.root)
      deletionHidden.subtract(Self.deletionKeys(pending.items))
    }
  }

  /// Undo: every item waiting to be deleted comes back, and nothing is sent.
  public func undoPendingDeletion() {
    guard let pending = pendingDeletion else { return }
    cancelPendingDeletion()
    announce("Deletion undone. No files were deleted.")
    if let first = pending.items.first(where: { item in visiblePhotos.contains { $0.id == item.id } }) {
      if viewMode == .inspect, !isSelecting { preview(first) }
    }
  }

  /// Leaving the library, closing the reader or quitting during the wait: nothing is deleted.
  func cancelPendingDeletion() {
    guard let pending = pendingDeletion else { return }
    pending.timer?.cancel()
    pendingDeletion = nil
    deletionHidden.subtract(Self.deletionKeys(pending.items))
    if let id = pending.noticeID, notice?.id == id { dismissNotice() }
  }

  // MARK: Removing, archiving and restoring: one path

  /// Move to Trash or Delete on the files acted on, at once; a final removal runs only after its wait
  /// (`deleteSelected`).
  public func deleteSelection() async {
    guard canDelete else { return }
    await remove(actionPhotos, root: folderOnShow)
  }

  private func remove(_ targets: [PhotoItem], root: String) async {
    if let index = remoteFolders {
      await applyFileChange(targets, index: index, title: "Deleting", keepsOpened: false, forgetsOpened: true, cancellable: false) { _ in
        guard let feature = self.previews.files.remoteDelete else { return nil }
        let result = try await feature.delete(targets, root: root)
        let completed = result.removed.count
        return FileChange(
          removed: targets.filter { result.removed.contains($0.id) },
          processed: result.processed,
          failures: result.failures,
          notice: "\(completed) deleted" + (result.processed < targets.count ? " · \(targets.count - result.processed) not processed" : ""),
          announcement: completed > 0 ? (completed == 1 && targets.count == 1 ? "Deleted \(targets[0].name)." : "Deleted \(completed) files.") : nil,
          failureSummary: "\(completed) deleted; \(result.failures.count) failed."
        )
      } stop: { self.previews.files.remoteDelete?.cancel() }
    } else if let index = localFolders {
      await applyFileChange(targets, index: index, title: "Moving to Trash", keepsOpened: true, forgetsOpened: false, cancellable: true) { progress in
        guard let feature = self.previews.files.trash else { return nil }
        let result = try await feature.move(targets, root: index.root, rootID: index.rootID, progress: progress)
        let moved = result.successes.count
        let notice = "Moved \(moved) to Trash" + (result.unprocessed.isEmpty ? "" : " · \(result.unprocessed.count) not processed")
        return FileChange(
          removed: result.successes.map(\.photo),
          processed: targets.count - result.unprocessed.count,
          failures: result.failures,
          relist: result.partialRecoveries.isEmpty ? nil : Set(result.partialRecoveries.map(\.photo.folderRelativePath)),
          notice: notice,
          noticeAction: result.successes.isEmpty ? nil : "Undo",
          announcement: result.successes.isEmpty ? nil : notice,
          failureSummary: "\(moved) moved; \(result.failures.count) could not be moved."
        )
      } stop: { self.previews.files.trash?.cancel() }
    }
  }

  public func archiveSelected() {
    guard canArchive else { return }
    _ = try? presentation.task { [self] in await archiveSelection() }
  }

  /// Archive, or Restore while the Archive is on show.
  public func archiveSelection() async {
    guard canArchive else { return }
    let targets = actionPhotos, restoring = filter == .archive, root = folderOnShow
    if let index = remoteFolders {
      await applyFileChange(targets, index: index, title: restoring ? "Restoring" : "Archiving",
                            keepsOpened: !restoring, forgetsOpened: false, cancellable: true) { progress in
        guard let feature = self.previews.files.remoteArchive else { return nil }
        let result = try await feature.apply(targets, root: root, restoring: restoring, progress: progress)
        let completed = result.removed.count
        return FileChange(
          removed: targets.filter { result.removed.contains($0.id) },
          processed: result.processed,
          failures: result.failures,
          notice: "\(completed) \(restoring ? "restored" : "archived")"
            + (result.processed < targets.count ? " · \(targets.count - result.processed) not processed" : ""),
          failureSummary: "\(completed) processed; \(result.failures.count) failed."
        )
      } stop: { self.previews.files.remoteArchive?.cancel() }
    } else if let index = localFolders {
      await applyFileChange(targets, index: index, title: restoring ? "Restoring Archive" : "Archiving",
                            keepsOpened: !restoring, forgetsOpened: false, cancellable: true) { progress in
        guard let feature = self.previews.files.archive else { return nil }
        let result = try await feature.apply(targets, root: index.root, restoring: restoring, progress: progress)
        let failed = Set(result.failures.map(\.photo.id))
        let moved = targets.prefix(result.processed).filter { !failed.contains($0.id) }
        return FileChange(
          removed: restoring ? [] : Array(moved),
          processed: result.processed,
          failures: result.failures,
          relist: Set(moved.map(\.folderRelativePath)),
          keepsArchived: !restoring,
          selection: .first,
          notice: "\(restoring ? "Restored" : "Archived") \(result.processed - result.failures.count)"
            + (result.processed < targets.count ? " · \(targets.count - result.processed) not processed" : ""),
          failureSummary: "\(result.failures.count) could not be \(restoring ? "restored" : "archived")."
        )
      } stop: { self.previews.files.archive?.cancel() }
    }
  }

  /// One file operation, whatever service runs it: a running Subfolders scan ends first, the opened times of what it
  /// moves are kept or dropped, the strip shows its progress, and then what left goes from the window's list, the
  /// folders it touched are listed again, the selection moves on and the notice and failures say what it did.
  private func applyFileChange(_ targets: [PhotoItem], index: any FolderIndex, title: String, keepsOpened: Bool,
                               forgetsOpened: Bool, cancellable: Bool,
                               run: (@escaping @MainActor (Int) -> Void) async throws -> FileChange?,
                               stop: @escaping @MainActor () -> Void) async {
    let oldOrder = visiblePhotos.map(\.id), oldCurrent = selectionID
    let restart = endScanForFileChange()
    if keepsOpened { holdOpened(targets) }
    beginFileOperation(title, total: targets.count, stopsPlayback: true, cancellable: cancellable)
    stopRunningOperation = stop
    defer { stopRunningOperation = nil }
    let made: FileChange?
    do { made = try await run { [weak self] in self?.operationProgress = $0 } }
    catch { isFileOperation = false; if !isClosing { errorMessage = error.localizedDescription }; return }
    isFileOperation = false
    guard let change = made else { return }
    if forgetsOpened { forgetOpened(change.removed) }
    guard !isClosing, folderIndex === index else { return }
    if operationProgress != change.processed { operationProgress = change.processed }
    if !change.removed.isEmpty {
      let ids = Set(change.removed.map(\.id)), paths = Set(change.removed.flatMap { $0.fileMembers.map(\.relativePath) })
      photos.removeAll { (!change.keepsArchived || $0.archiveID == nil) && (ids.contains($0.id) || paths.contains($0.relativePath)) }
      dropFromSearch(ids)
      folderIndex?.filesRemoved(change.removed)
    }
    if let folders = change.relist, let rootURL, let activeRootID {
      await reloadAfterFileChange(folders, rootURL: rootURL, rootID: activeRootID, rescan: restart)
    } else if restart {
      scanIfNeeded(force: true)
    }
    switch change.selection {
    case .next: reconcileRemoval(oldOrder: oldOrder, oldCurrent: oldCurrent)
    case .first: selectionID = nil; ensureValidSelection(reload: true)
    }
    showNotice(change.notice, action: change.noticeAction)
    if let announcement = change.announcement { announce(announcement) }
    reportFailures(change.failures, change.failureSummary)
  }

  /// Cancel, in the strip: the service running the operation on show stops between files.
  public func cancelFileOperation() { stopRunningOperation?() }

  func beginFileOperation(_ title: String, total: Int, stopsPlayback: Bool, cancellable: Bool) {
    dismissTransfer()
    isFileOperation = true
    operationTitle = title
    canCancelOperation = cancellable
    operationTotal = total
    operationProgress = 0
    if stopsPlayback { previews.clearPlayback() }
  }

  func reportFailures(_ failures: [FileActionFailure], _ summary: String) {
    guard !failures.isEmpty else { return }
    fileActionSummary = summary
    fileActionFailures = failures
  }

  // MARK: Undo Trash

  public func undoTrash() {
    _ = try? presentation.task { [self] in await restoreLastTrash() }
  }

  /// Puts back the last batch moved to this Mac's Trash, from whatever library it came.
  public func restoreLastTrash() async {
    guard canUndoTrash, let trash = previews.files.trash else { return }
    let restart = endScanForFileChange()
    beginFileOperation("Restoring from Trash", total: previews.files.undoAssetCount, stopsPlayback: false, cancellable: false)
    let result: TrashRestoreResult
    do {
      guard let restored = try await trash.restoreLast() else { isFileOperation = false; return }
      result = restored
    } catch { isFileOperation = false; if !isClosing { errorMessage = error.localizedDescription }; return }
    isFileOperation = false
    guard !isClosing else { return }
    operationTotal = result.group.files.count
    let group = result.group
    if activeRootID == group.rootID, let rootURL {
      await reloadAfterFileChange(Set(result.restored.map(\.folderRelativePath)), rootURL: rootURL, rootID: group.rootID, rescan: restart)
      selectionID = result.restored.first?.id
      ensureValidSelection(reload: true)
      let restoredIDs = Set(result.restored.map(\.id)).intersection(visiblePhotos.map(\.id))
      if !restoredIDs.isEmpty { updateGridSelection(restoredIDs, currentID: result.restored.first?.id) }
    }
    showNotice("Restored \(result.restored.count)")
    reportFailures(result.errors, "\(result.restored.count) restored; \(result.errors.count) could not be restored. No files were replaced.")
  }
}
