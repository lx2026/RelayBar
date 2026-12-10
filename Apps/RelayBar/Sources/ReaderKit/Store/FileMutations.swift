import AppKit
import AssetGrouping
import Combine
import Composition
import DocumentReview
import Foundation
import ReaderCore
import RemoteHostContracts

/// Move to Trash, Delete with its wait and Undo, Archive and Restore, and Undo of the last Trash: the progress strip
/// of the operation on show and its failures. It holds the busy state every other command waits on (`FileWork`) while
/// an operation runs. What it needs of the window it asks through `FileMutationsContext`, and what an operation
/// removed it reports there; it writes no state of the window's. A call that arrives after the window has gone does
/// nothing.
@MainActor public final class FileMutations: ObservableObject {
  private weak var context: (any FileMutationsContext)?
  /// The busy state shared with the copies.
  private let work: FileWork
  private weak var exportState: (any ExportActivity)?
  private weak var scanState: (any ScanControl)?
  init(work: FileWork) { self.work = work }
  /// `exports`: an operation waits for an export to end. `scans`: an operation waits for the read on show, ends a
  /// running Subfolders scan before it changes files and starts it again after, and keeps or drops the opened times
  /// of the files it moves.
  func attach(_ context: any FileMutationsContext, exports: any ExportActivity, scans: any ScanControl) {
    self.context = context; exportState = exports; scanState = scans
  }
  private var isExporting: Bool { exportState?.isExporting == true }
  private var isScanning: Bool { scanState?.isScanning == true }
  private var isFileOperation: Bool { work.isFileOperation }

  public var undoCount: Int { context?.trashUndo?.undoCount ?? 0 }
  @Published public internal(set) var operationProgress = 0
  @Published public internal(set) var operationTotal = 0
  @Published public internal(set) var operationTitle = ""
  /// Whether the strip offers Cancel for the operation on show: not for Undo Trash, nor for a removal that cannot be
  /// put back, whose Undo was the wait before it ran.
  @Published public internal(set) var canCancelOperation = false

  @Published public var fileActionFailures: [FileActionFailure] = []
  @Published public var fileActionSummary = ""

  /// What removes and archives the library's files; absent with no library, or where it cannot.
  private var removal: (any FileRemoval)? { context?.folderIndex?.services.removal }
  private var archiving: (any FileArchiving)? { context?.folderIndex?.services.archiving }

  /// Items deleted but not yet removed: one set for one library, sent when its wait ends.
  struct PendingDeletion {
    var items: [PhotoItem]
    let index: any FolderIndex
    let root: String
    var timer: Task<Void, Never>?
    var noticeID: UUID?
  }
  private var pendingDeletion: PendingDeletion?
  /// The ids and member paths of the items waiting to be deleted; every list leaves them out.
  @Published public internal(set) var deletionHidden: Set<String> = [] { didSet { context?.scopeChanged() } }
  /// How long a final removal waits with Undo before it runs. Tests shorten it or replace the clock.
  var remoteDeletionDelay: Duration = .seconds(5)
  var deletionClock: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

  /// VoiceOver hears what a delete did, as it did in the Remote Files window. Tests replace it.
  public var announce: @MainActor (String) -> Void = { message in
    guard let window = NSApp?.mainWindow ?? NSApp?.keyWindow else { return }
    NSAccessibility.post(element: window, notification: .announcementRequested,
                         userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue])
  }

  /// Undo Trash: this Mac's Trash keeps the batches moved to it whatever library is open, as it always did; the
  /// command gives way while the open library's removal is final, whose Undo is the one during its wait.
  public var canUndoTrash: Bool {
    guard let host = context, let trash = host.trashUndo else { return false }
    return !host.isClosing && trash.canTrash && removal?.isFinal != true && undoCount > 0 && !isFileOperation
  }
  public var undoTitle: String { context?.trashUndo?.undoTitle ?? "" }

  private var canMutateSelection: Bool {
    guard let host = context else { return false }
    return !host.isClosing && host.libraryIsReachable && !host.showsOpenChooser && !host.actionPhotos.isEmpty && host.actionPhotos.allSatisfy { $0.companionOwnerID == nil && isAsset($0) } && !host.rootUnavailable && !isScanning && !isFileOperation && !isExporting
      && (host.viewMode == .contactSheet || !host.selectionMissing)
  }
  public var canDelete: Bool { canMutateSelection && removal?.isAvailable == true }
  public var canArchive: Bool { canMutateSelection && archiving?.isAvailable == true }
  /// The command's title: the open library's removal's, and with none open this Mac's Trash, which the reader always
  /// has.
  public var deleteTitle: String { removal?.title ?? "Move to Trash" }
  /// Whether Archive and Delete act on the file: its kind says so, as the place's catalog declares it with every
  /// kind addition, which is how archives and a host's listing group files.
  private func isAsset(_ photo: PhotoItem) -> Bool {
    context?.kinds.archivedWithCompanions(name: photo.name) == true
  }
  public var groupedActionHelp: String? {
    guard let host = context else { return nil }
    let kinds = host.kinds.definitions
    if host.actionPhotos.contains(where: { $0.companionOwnerID != nil }) {
      let owners = kinds.filter { $0.archivedWithCompanions && $0.pairing == .media }.compactMap(\.assetNoun?.one)
      return "Companion files are managed with their \(owners.joined(separator: " or ")). Select the owner to manage the whole group."
    }
    if host.actionPhotos.contains(where: { !isAsset($0) }) {
      let names = kinds.filter(\.archivedWithCompanions).compactMap(\.assetNoun?.many)
      let listed = names.count > 1 ? names.dropLast().joined(separator: ", ") + " and " + names.last! : names.joined()
      return "Archive and delete are available for \(listed)."
    }
    return nil
  }
  public var deleteHelp: String { groupedActionHelp ?? removal?.help ?? "Move selected items and companion files to Trash (⌫)" }

  public func deleteSelected() {
    guard let host = context else { return }
    guard canDelete, let removal else {
      if !host.isClosing, !isFileOperation, let reason = groupedActionHelp { host.showNotice(reason) }
      return
    }
    if removal.isFinal { scheduleDeletion(); return }
    // The task holds the window, as it did when the store ran it.
    _ = try? host.presentation.task { [self, host] in _ = host; await deleteSelection() }
  }

  public func canDelete(_ photo: PhotoItem) -> Bool {
    guard let host = context else { return false }
    return host.canActOnRow && photo.companionOwnerID == nil && isAsset(photo) && removal?.isAvailable == true
  }
  /// Move to Trash or Delete on a row.
  public func deleteFile(_ photo: PhotoItem) {
    guard let host = context, canDelete(photo) else { return }
    host.showFile(photo)
    deleteSelected()
  }

  // MARK: A final removal's wait, with Undo

  /// Edit ▸ Undo, ⌘Z, takes back a final removal while its notice with Undo is up (Task 109).
  public var canUndoPendingDeletion: Bool {
    guard let host = context, !host.isClosing else { return false }
    return offersUndo(on: host.notice?.id)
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
    guard let host = context, canDelete, let index = host.folderIndex, index.services.removal?.isFinal == true else { return }
    let targets = host.actionPhotos, oldOrder = host.visiblePhotos.map(\.id), oldCurrent = host.selectionID
    let archived = targets.first?.archiveID != nil
    if let pending = pendingDeletion, pending.index !== index || (pending.items.first?.archiveID != nil) != archived {
      // One batch has one root: a set from another library is sent now, as its wait would have.
      pending.timer?.cancel(); pendingDeletion?.timer = nil
      sendPendingDeletion()
    }
    var pending = pendingDeletion ?? PendingDeletion(items: [], index: index, root: host.folderOnShow)
    pending.timer?.cancel()
    let known = Set(pending.items.map(\.id))
    pending.items += targets.filter { !known.contains($0.id) }
    if targets.contains(where: { $0.id == host.selectionID }) { host.playbackMustStop() }
    deletionHidden.formUnion(Self.deletionKeys(targets))
    host.removalShown(shownBefore: oldOrder, current: oldCurrent)
    let items = pending.items
    host.showNotice(items.count == 1 ? "Deleting \(items[0].name)…" : "Deleting \(items.count) files…", action: "Undo")
    pending.noticeID = host.notice?.id
    let delay = remoteDeletionDelay, clock = deletionClock
    pending.timer = try? host.presentation.task { [weak self] in
      do { try await clock(delay) } catch { return }
      guard !Task.isCancelled else { return }
      self?.sendPendingDeletion()
    }
    pendingDeletion = pending
  }

  /// The wait is over: the removal runs once for the whole set, after any file operation in progress.
  private func sendPendingDeletion() {
    guard let host = context, let pending = pendingDeletion else { return }
    pendingDeletion = nil
    _ = try? host.presentation.task { [self, host] in
      while isFileOperation || isExporting {
        try? await Task.sleep(for: .milliseconds(100))
        guard !Task.isCancelled, !host.isClosing else { break }
      }
      guard !Task.isCancelled, !host.isClosing, host.folderIndex === pending.index else {
        deletionHidden.subtract(Self.deletionKeys(pending.items))
        return
      }
      if let id = pending.noticeID, host.notice?.id == id { host.dismissNotice() }
      await remove(pending.items, root: pending.root)
      deletionHidden.subtract(Self.deletionKeys(pending.items))
    }
  }

  /// Undo: every item waiting to be deleted comes back, and nothing is sent.
  public func undoPendingDeletion() {
    guard let host = context, let pending = pendingDeletion else { return }
    cancelPendingDeletion()
    announce("Deletion undone. No files were deleted.")
    if let first = pending.items.first(where: { item in host.visiblePhotos.contains { $0.id == item.id } }) {
      host.deletionUndone(first)
    }
  }

  /// Leaving the library, closing the reader or quitting during the wait: nothing is deleted.
  func cancelPendingDeletion() {
    guard let pending = pendingDeletion else { return }
    pending.timer?.cancel()
    pendingDeletion = nil
    deletionHidden.subtract(Self.deletionKeys(pending.items))
    if let id = pending.noticeID, let host = context, host.notice?.id == id { host.dismissNotice() }
  }

  // MARK: Removing, archiving and restoring: one path

  /// Move to Trash or Delete on the files acted on, at once; a final removal runs only after its wait
  /// (`deleteSelected`).
  public func deleteSelection() async {
    guard let host = context, canDelete else { return }
    await remove(host.actionPhotos, root: host.folderOnShow)
  }

  /// Removes `targets` through the library's removal, and shows what it did.
  private func remove(_ targets: [PhotoItem], root: String) async {
    guard let host = context, let index = host.folderIndex, let removal = index.services.removal else { return }
    await change(targets, index: index, title: removal.progressTitle, keepsOpened: !removal.isFinal,
                 forgetsOpened: removal.isFinal, cancellable: !removal.isFinal) { progress in
      try await removal.remove(targets, in: root, progress: progress)
    } stop: { removal.cancel() }
  }

  public func archiveSelected() {
    guard let host = context, canArchive else { return }
    _ = try? host.presentation.task { [self, host] in _ = host; await archiveSelection() }
  }
  /// Archive, or Restore while the Archive is on show.
  public func archiveSelection() async {
    guard let host = context, canArchive, let index = host.folderIndex, let archiving = index.services.archiving else { return }
    let targets = host.actionPhotos, restoring = host.filter == .archive, root = host.folderOnShow
    await change(targets, index: index, title: archiving.progressTitle(restoring: restoring), keepsOpened: !restoring,
                 forgetsOpened: false, cancellable: true) { progress in
      try await archiving.apply(targets, restoring: restoring, in: root, progress: progress)
    } stop: { archiving.cancel() }
  }

  /// One file operation, whatever service runs it: a running Subfolders scan ends first, the opened times of what it
  /// moves are kept or dropped, the strip shows its progress, and then what left goes from the window's list, the
  /// folders it touched are listed again, the selection moves on and the notice and failures say what it did.
  private func change(_ targets: [PhotoItem], index: any FolderIndex, title: String, keepsOpened: Bool, forgetsOpened: Bool,
                      cancellable: Bool, run: (@escaping @MainActor (Int) -> Void) async throws -> FileChange?,
                      stop: @escaping @MainActor () -> Void) async {
    guard let host = context else { return }
    let oldOrder = host.visiblePhotos.map(\.id), oldCurrent = host.selectionID
    let restart = scanState?.endScanForFileChange() == true
    if keepsOpened { scanState?.holdOpened(targets) }
    beginFileOperation(title, total: targets.count, stopsPlayback: true, cancellable: cancellable)
    stopRunning = stop
    defer { stopRunning = nil }
    let made: FileChange?
    do { made = try await run { [weak self] in self?.setOperationProgress($0) } }
    catch { work.end(); if !host.isClosing { host.showError(error.localizedDescription) }; return }
    work.end()
    guard let change = made else { return }
    if forgetsOpened { scanState?.forgetOpened(change.removed) }
    guard !host.isClosing, host.folderIndex === index else { return }
    if operationProgress != change.processed { operationProgress = change.processed }
    if !change.removed.isEmpty || change.rebuildsTree {
      let ids = Set(change.removed.map(\.id)), paths = Set(change.removed.flatMap { $0.fileMembers.map(\.relativePath) })
      host.filesRemoved(RemovedFiles(ids: ids, paths: paths, items: change.removed, keepsArchived: change.keepsArchived,
                                     rebuildsTree: change.rebuildsTree))
    }
    if let folders = change.relist { await host.foldersChanged(folders, rescan: restart) }
    else if restart { scanState?.scanIfNeeded(force: true) }
    switch change.selection {
    case .next: host.removalShown(shownBefore: oldOrder, current: oldCurrent)
    case .first: host.selectAfterChange(nil)
    }
    host.showNotice(change.notice, action: change.noticeAction)
    if let announcement = change.announcement { announce(announcement) }
    reportFailures(change.failures, change.failureSummary)
  }

  /// Cancel, in the strip: the service running the operation on show stops between files.
  public func cancelFileOperation() { stopRunning?() }
  /// How to stop the operation that is running, while one is.
  private var stopRunning: (@MainActor () -> Void)?
  func setOperationProgress(_ count: Int) { operationProgress = count }
  func beginFileOperation(_ title: String, total: Int, stopsPlayback: Bool, cancellable: Bool) {
    work.beginOperation()
    operationTitle = title
    canCancelOperation = cancellable
    operationTotal = total
    operationProgress = 0
    if stopsPlayback { context?.playbackMustStop() }
  }
  func reportFailures(_ failures: [FileActionFailure], _ summary: String) {
    guard !failures.isEmpty else { return }
    fileActionSummary = summary
    fileActionFailures = failures
  }

  // MARK: Undo Trash

  public func undoTrash() {
    guard let host = context else { return }
    _ = try? host.presentation.task { [self, host] in _ = host; await restoreLastTrash() }
  }
  /// Puts back the last batch moved to this Mac's Trash, from whatever library it came.
  public func restoreLastTrash() async {
    guard let host = context, canUndoTrash, let trash = host.trashUndo else { return }
    let restart = scanState?.endScanForFileChange() == true
    beginFileOperation("Restoring from Trash", total: trash.undoAssetCount, stopsPlayback: false, cancellable: false)
    let result: TrashRestoreResult
    do {
      guard let restored = try await trash.restoreLast() else { work.end(); return }
      result = restored
    } catch { work.end(); if !host.isClosing { host.showError(error.localizedDescription) }; return }
    work.end()
    guard !host.isClosing else { return }
    operationTotal = result.group.files.count
    await host.trashRestored(result, rescan: restart)
    host.showNotice("Restored \(result.restored.count)")
    reportFailures(result.errors, "\(result.restored.count) restored; \(result.errors.count) could not be restored. No files were replaced.")
  }
}

/// Files an operation took out of the library, as `FileMutations` reports them to the window that owns the list.
struct RemovedFiles {
  /// The removed files' ids, and the paths of every file of theirs, companions included.
  let ids: Set<PhotoItem.ID>
  let paths: Set<String>
  /// The removed files themselves, for the folder index to record.
  let items: [PhotoItem]
  /// Archive on this Mac: an archived file with one of these ids or paths stays.
  var keepsArchived = false
  /// Move to Trash on this Mac: the folder tree is built again from the files that stay.
  var rebuildsTree = false
}

/// What `FileMutations` needs of the window: whether it may act and on which files, the library's folder index (whose
/// services do the work), the catalog of kinds, this Mac's Trash; and where it reports what an operation did, for the
/// window to change its own state: what left, that the selection should move on, the folders to list again, a file
/// that came back, playback to stop, a notice or an error.
@MainActor protocol FileMutationsContext: AnyObject {
  var isClosing: Bool { get }
  var presentation: EffectScope { get }
  /// The catalog of kinds the place's plugins declare.
  var kinds: KindCatalog { get }
  /// This Mac's Trash and its Undo.
  var trashUndo: (any TrashUndo)? { get }
  var notice: ReaderNotice? { get }
  var showsOpenChooser: Bool { get }
  var rootUnavailable: Bool { get }
  var selectionMissing: Bool { get }
  var canActOnRow: Bool { get }
  var folderIndex: (any FolderIndex)? { get }
  /// The library can be acted on: while it is offered (RelayBar's session for a host's).
  var libraryIsReachable: Bool { get }
  /// The folder on show, in the index's form of path.
  var folderOnShow: String { get }
  var filter: PhotoFilter { get }
  var viewMode: ReaderViewMode { get }
  var actionPhotos: [PhotoItem] { get }
  var visiblePhotos: [PhotoItem] { get }
  var selectionID: PhotoItem.ID? { get }
  /// The files the deletion wait hides changed: the lists are built again.
  func scopeChanged()
  /// An operation removed these files: they leave the window's list, its search and its folder index.
  func filesRemoved(_ removed: RemovedFiles)
  /// Files left what the window shows, which listed these ids in this order with `current` selected: the selection
  /// moves on to the next that stays.
  func removalShown(shownBefore: [String], current: String?)
  /// After an operation changed the files: the file with this id is shown, or the first valid one.
  func selectAfterChange(_ id: PhotoItem.ID?)
  /// An operation changed these folders: they are listed again, and the Subfolders scan runs again if `rescan`.
  func foldersChanged(_ folders: Set<String>, rescan: Bool) async
  /// Undo Trash put these files back.
  func trashRestored(_ result: TrashRestoreResult, rescan: Bool) async
  /// Undo of a final removal brought this file back into view.
  func deletionUndone(_ first: PhotoItem)
  /// The file on show is about to be moved or removed: its playback stops.
  func playbackMustStop()
  func showFile(_ photo: PhotoItem, keepingSelection: Bool)
  func showNotice(_ message: String, action: String?, reveal: URL?)
  func dismissNotice()
  func showError(_ message: String)
}

extension FileMutationsContext {
  func showFile(_ photo: PhotoItem) { showFile(photo, keepingSelection: false) }
  func showNotice(_ message: String, action: String? = nil) { showNotice(message, action: action, reveal: nil) }
}

/// What a file operation needs of the copies: it waits for an export to end.
@MainActor protocol ExportActivity: AnyObject {
  var isExporting: Bool { get }
}

extension Transfers: ExportActivity {}
