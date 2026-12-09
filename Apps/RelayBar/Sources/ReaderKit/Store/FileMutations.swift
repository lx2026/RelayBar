import AppKit
import AssetGrouping
import Combine
import Composition
import DocumentReview
import Foundation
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

  public var undoCount: Int { context?.previews.files.undoCount ?? 0 }
  @Published public internal(set) var operationProgress = 0
  @Published public internal(set) var operationTotal = 0
  @Published public internal(set) var operationTitle = ""

  @Published public var fileActionFailures: [FileActionFailure] = []
  @Published public var fileActionSummary = ""

  /// What the library's place offers; a window with no library offers what one on this Mac does.
  private var capabilities: FolderIndexCapabilities { context?.folderIndex?.capabilities ?? .local }
  /// Whether a delete waits with Undo and then removes the files for good, rather than moving them to the Trash.
  private var deletesAfterDelay: Bool { capabilities.deletion == .permanentAfterDelay }

  /// Items deleted but not yet sent to the host: one set for one library, sent when its wait ends.
  struct PendingDeletion {
    var items: [PhotoItem]
    let source: HostSource
    let index: (any FolderIndex)?
    let root: String
    var timer: Task<Void, Never>?
    var noticeID: UUID?
  }
  private var pendingDeletion: PendingDeletion?
  /// The ids and member paths of the items waiting to be deleted; every list leaves them out.
  @Published public internal(set) var deletionHidden: Set<String> = [] { didSet { context?.scopeChanged() } }
  /// How long a remote Delete waits with Undo before it reaches the host. Tests shorten it or replace the clock.
  var remoteDeletionDelay: Duration = .seconds(5)
  var deletionClock: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

  /// VoiceOver hears what a delete did, as it did in the Remote Files window. Tests replace it.
  public var announce: @MainActor (String) -> Void = { message in
    guard let window = NSApp?.mainWindow ?? NSApp?.keyWindow else { return }
    NSAccessibility.post(element: window, notification: .announcementRequested,
                         userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue])
  }

  public var canUndoTrash: Bool {
    guard let host = context else { return false }
    return !host.isClosing && host.previews.files.canTrash && capabilities.deletion == .trash && undoCount > 0 && !isFileOperation
  }
  public var undoTitle: String { context?.previews.files.undoTitle ?? "" }

  private var canMutateSelection: Bool {
    guard let host = context else { return false }
    return !host.isClosing && host.libraryIsReachable && !host.showsOpenChooser && !host.actionPhotos.isEmpty && host.actionPhotos.allSatisfy { $0.companionOwnerID == nil && isAsset($0) } && !host.rootUnavailable && !isScanning && !isFileOperation && !isExporting
      && (host.viewMode == .contactSheet || !host.selectionMissing)
  }
  public var canDelete: Bool {
    guard let host = context else { return false }
    return canMutateSelection && (deletesAfterDelay ? host.previews.files.canRemoteDelete : host.previews.files.canTrash)
  }
  public var canArchive: Bool {
    guard let host = context else { return false }
    return canMutateSelection && (capabilities.changesThroughHost
      ? host.previews.files.canRemoteArchive && host.folderIndex?.limitedHost != true : host.previews.files.canArchive)
  }
  public var deleteTitle: String { deletesAfterDelay ? "Delete" : "Move to Trash" }
  /// Whether Archive and Delete act on the file: its kind says so, as the place's catalog declares it with every
  /// kind addition, which is how archives and a host's listing group files.
  private func isAsset(_ photo: PhotoItem) -> Bool {
    context?.previews.kinds.facts(forName: photo.name).definition.assetNoun != nil
  }
  public var groupedActionHelp: String? {
    guard let host = context else { return nil }
    let kinds = host.previews.kinds.definitions
    if host.actionPhotos.contains(where: { $0.companionOwnerID != nil }) {
      let owners = kinds.filter { $0.pairing == .media }.compactMap(\.assetNoun?.one)
      return "Companion files are managed with their \(owners.joined(separator: " or ")). Select the owner to manage the whole group."
    }
    if host.actionPhotos.contains(where: { !isAsset($0) }) {
      let names = kinds.compactMap(\.assetNoun?.many)
      let listed = names.count > 1 ? names.dropLast().joined(separator: ", ") + " and " + names.last! : names.joined()
      return "Archive and delete are available for \(listed)."
    }
    return nil
  }
  public var deleteHelp: String { groupedActionHelp ?? (deletesAfterDelay ? "Delete selected items and companion files permanently (⌫)" : "Move selected items and companion files to Trash (⌫)") }

  public func deleteSelected() {
    guard let host = context else { return }
    guard canDelete else {
      if !host.isClosing, !isFileOperation, let reason = groupedActionHelp { host.showNotice(reason) }
      return
    }
    if deletesAfterDelay { scheduleRemoteDeletion(); return }
    // The task holds the window, as it did when the store ran it.
    _ = try? host.presentation.task { [self, host] in _ = host; await deleteSelection() }
  }


  func remoteAction(_ action: String) async {
    guard let host = context, capabilities.changesThroughHost, action == "delete" ? canDelete : canArchive else { return }
    await remoteAction(action, targets: host.actionPhotos, root: host.folderOnShow)
  }

  func remoteAction(_ action: String, targets: [PhotoItem], root path: String) async {
    guard let host = context else { return }
    let index = host.folderIndex, source = index?.place.source
    let oldOrder = host.visiblePhotos.map(\.id), oldCurrent = host.selectionID
    scanState?.cancelRemoteScan()
    // Only Archive can be undone (by Restore); a remote Delete is permanent.
    if action == "archive" { scanState?.holdOpened(targets) }
    beginFileOperation(action == "delete" ? "Deleting" : action == "restore" ? "Restoring" : "Archiving", total: targets.count, stopsPlayback: true)
    let result: RemoteMutationResult
    do {
      if action == "delete" {
        guard let feature = host.previews.files.remoteDelete else { work.end(); return }
        result = try await feature.delete(targets, root: path)
      } else {
        guard let feature = host.previews.files.remoteArchive else { work.end(); return }
        result = try await feature.apply(targets, root: path, restoring: action == "restore") { [weak self] in self?.setOperationProgress($0) }
      }
    } catch { work.end(); if !host.isClosing { host.showError(error.localizedDescription) }; return }
    work.end()
    let removedTargets = targets.filter { result.removed.contains($0.id) }
    if action == "delete" { scanState?.forgetOpened(removedTargets) }
    guard !host.isClosing, host.folderIndex === index, host.folderIndex?.place.source == source else { return }
    operationProgress = result.processed
    let removedPaths = Set(removedTargets.flatMap { $0.fileMembers.map(\.relativePath) })
    host.filesRemoved(RemovedFiles(ids: result.removed, paths: removedPaths, items: removedTargets))
    host.reconcileRemoval(oldOrder: oldOrder, oldCurrent: oldCurrent)
    let completed = result.removed.count
    host.showNotice("\(completed) \(action == "delete" ? "deleted" : action == "restore" ? "restored" : "archived")"
      + (operationProgress < targets.count ? " · \(targets.count - operationProgress) not processed" : ""))
    if action == "delete", completed > 0 {
      announce(completed == 1 && targets.count == 1 ? "Deleted \(targets[0].name)." : "Deleted \(completed) files.")
    }
    reportFailures(result.failures, "\(completed) \(action == "delete" ? "deleted" : "processed"); \(result.failures.count) failed.")
  }


  public func canDelete(_ photo: PhotoItem) -> Bool {
    guard let host = context else { return false }
    return host.canActOnRow && photo.companionOwnerID == nil && isAsset(photo)
      && (deletesAfterDelay ? host.previews.files.canRemoteDelete : host.previews.files.canTrash)
  }
  /// Move to Trash or Delete on a row.
  public func deleteFile(_ photo: PhotoItem) {
    guard let host = context, canDelete(photo) else { return }
    host.showFile(photo)
    deleteSelected()
  }

  // MARK: Remote Delete with Undo

  /// Edit ▸ Undo, ⌘Z, takes back a remote Delete while its notice with Undo is up (Task 109).
  public var canUndoPendingDeletion: Bool {
    guard let host = context, !host.isClosing else { return false }
    return offersUndo(on: host.notice?.id)
  }
  /// Whether the notice with this id is the one a remote Delete shows with Undo while it waits.
  func offersUndo(on noticeID: UUID?) -> Bool {
    guard let noticeID, let pending = pendingDeletion?.noticeID else { return false }
    return pending == noticeID
  }
  public var undoPendingDeletionTitle: String { "Undo Delete \(pendingDeletion?.items.count ?? 0) Assets" }
  /// The items a remote Delete is waiting to send, in the order they were deleted.
  public var pendingDeletionItems: [PhotoItem] { pendingDeletion?.items ?? [] }
  func isHiddenForDeletion(_ photo: PhotoItem) -> Bool {
    deletionHidden.contains(photo.id) || deletionHidden.contains(photo.relativePath)
  }
  private static func deletionKeys(_ items: [PhotoItem]) -> [String] {
    items.flatMap { [$0.id, $0.relativePath] + $0.fileMembers.map(\.relativePath) }
  }

  /// Remote Delete: the items leave the listing at once and the selection moves on as after a deletion. The notice
  /// offers Undo; only when `remoteDeletionDelay` passes without Undo does the batch delete run. Deleting more during
  /// the wait adds to the same set and starts the wait again.
  func scheduleRemoteDeletion() {
    guard let host = context, deletesAfterDelay, canDelete, let index = host.folderIndex, let source = index.place.source else { return }
    let targets = host.actionPhotos, oldOrder = host.visiblePhotos.map(\.id), oldCurrent = host.selectionID
    let archived = targets.first?.archiveID != nil
    if let pending = pendingDeletion,
       pending.source != source || pending.index !== index || (pending.items.first?.archiveID != nil) != archived {
      // One batch has one root: a set from another place is sent now, as its wait would have.
      pending.timer?.cancel(); pendingDeletion?.timer = nil
      sendPendingDeletion()
    }
    var pending = pendingDeletion ?? PendingDeletion(items: [], source: source, index: index, root: host.folderOnShow)
    pending.timer?.cancel()
    let known = Set(pending.items.map(\.id))
    pending.items += targets.filter { !known.contains($0.id) }
    if targets.contains(where: { $0.id == host.selectionID }) { host.previews.clearPlayback() }
    deletionHidden.formUnion(Self.deletionKeys(targets))
    host.reconcileRemoval(oldOrder: oldOrder, oldCurrent: oldCurrent)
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

  /// The wait is over: the batch delete runs once for the whole set, after any file operation in progress.
  private func sendPendingDeletion() {
    guard let host = context, let pending = pendingDeletion else { return }
    pendingDeletion = nil
    _ = try? host.presentation.task { [self, host] in
      while isFileOperation || isExporting {
        try? await Task.sleep(for: .milliseconds(100))
        guard !Task.isCancelled, !host.isClosing else { break }
      }
      guard !Task.isCancelled, !host.isClosing, host.folderIndex === pending.index,
            host.folderIndex?.place.source == pending.source else {
        deletionHidden.subtract(Self.deletionKeys(pending.items))
        return
      }
      if let id = pending.noticeID, host.notice?.id == id { host.dismissNotice() }
      await remoteAction("delete", targets: pending.items, root: pending.root)
      deletionHidden.subtract(Self.deletionKeys(pending.items))
    }
  }

  /// Undo: every item waiting to be deleted comes back, and nothing is sent.
  public func undoPendingDeletion() {
    guard let host = context, let pending = pendingDeletion else { return }
    cancelPendingDeletion()
    announce("Deletion undone. No files were deleted.")
    if let first = pending.items.first(where: { item in host.visiblePhotos.contains { $0.id == item.id } }),
       host.viewMode == .inspect, !host.isSelecting {
      host.preview(first)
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

  public func deleteSelection() async {
    guard let host = context else { return }
    if capabilities.changesThroughHost { await remoteAction("delete"); return }
    guard canDelete, let rootURL = host.rootURL, let activeRootID = host.activeRootID, let feature = host.previews.files.trash else { return }
    let targets = host.actionPhotos
    let oldItems = host.visiblePhotos
    let oldCurrent = host.selectionID
    let wasScanning = scanState?.endScanForFileChange() == true
    scanState?.holdOpened(targets)
    beginFileOperation("Moving to Trash", total: targets.count, stopsPlayback: true)
    let result: TrashBatchResult
    do { result = try await feature.move(targets, root: rootURL, rootID: activeRootID) { [weak self] in self?.setOperationProgress($0) } }
    catch { work.end(); if !host.isClosing { host.showError(error.localizedDescription) }; return }
    guard !host.isClosing else { work.end(); return }
    let removed = Set(result.successes.map { $0.photo.id })
    let removedPaths = Set(result.successes.flatMap { $0.photo.fileMembers.map(\.relativePath) })
    host.filesRemoved(RemovedFiles(ids: removed, paths: removedPaths, items: result.successes.map(\.photo), rebuildsTree: true))
    work.end()
    if !result.partialRecoveries.isEmpty {
      await host.reloadAfterFileChange(Set(result.partialRecoveries.map(\.photo.folderRelativePath)), rootURL: rootURL,
                                  rootID: activeRootID, rescan: wasScanning)
    } else if wasScanning { scanState?.scanIfNeeded(force: true) }
    host.reconcileRemoval(oldOrder: oldItems.map(\.id), oldCurrent: oldCurrent)
    let message = "Moved \(result.successes.count) to Trash"
      + (result.unprocessed.isEmpty ? "" : " · \(result.unprocessed.count) not processed")
    host.showNotice(message, action: result.successes.isEmpty ? nil : "Undo")
    if !result.successes.isEmpty { announce(message) }
    reportFailures(result.failures, "\(result.successes.count) moved; \(result.failures.count) could not be moved.")
  }

  public func cancelFileOperation() { context?.previews.files.cancel() }
  public func archiveSelected() {
    guard let host = context, canArchive else { return }
    _ = try? host.presentation.task { [self, host] in _ = host; await archiveSelection() }
  }
  public func archiveSelection() async {
    guard let host = context else { return }
    if capabilities.changesThroughHost { await remoteAction(host.filter == .archive ? "restore" : "archive"); return }
    guard canArchive, let rootURL = host.rootURL, let activeRootID = host.activeRootID, let feature = host.previews.files.archive else { return }
    let targets = host.actionPhotos
    let restoring = host.filter == .archive
    let wasScanning = scanState?.endScanForFileChange() == true
    if !restoring { scanState?.holdOpened(targets) }
    beginFileOperation(restoring ? "Restoring Archive" : "Archiving", total: targets.count, stopsPlayback: true)
    let result: ArchiveBatchResult
    do { result = try await feature.apply(targets, root: rootURL, restoring: restoring) { [weak self] in self?.setOperationProgress($0) } }
    catch { work.end(); if !host.isClosing { host.showError(error.localizedDescription) }; return }
    work.end()
    guard !host.isClosing else { return }
    let failures = result.failures
    operationProgress = result.processed
    // What was archived leaves the folders it was in at once, listed or not; restored files return with the listings.
    let failed = Set(failures.map(\.photo.id)), moved = targets.prefix(result.processed).filter { !failed.contains($0.id) }
    if !restoring {
      let ids = Set(moved.map(\.id)), paths = Set(moved.flatMap { $0.fileMembers.map(\.relativePath) })
      host.filesRemoved(RemovedFiles(ids: ids, paths: paths, items: Array(moved), keepsArchived: true))
    }
    // An archived file keeps the folder it came from as its folder.
    await host.reloadAfterFileChange(Set(moved.map(\.folderRelativePath)), rootURL: rootURL, rootID: activeRootID,
                                rescan: wasScanning)
    host.selectAfterChange(nil)
    let completed = operationProgress - failures.count
    host.showNotice("\(restoring ? "Restored" : "Archived") \(completed)"
      + (operationProgress < targets.count ? " · \(targets.count - operationProgress) not processed" : ""))
    reportFailures(failures, "\(failures.count) could not be \(restoring ? "restored" : "archived").")
  }
  func setOperationProgress(_ count: Int) { operationProgress = count }
  func beginFileOperation(_ title: String, total: Int, stopsPlayback: Bool) {
    work.beginOperation()
    operationTitle = title
    operationTotal = total
    operationProgress = 0
    if stopsPlayback { context?.previews.clearPlayback() }
  }
  func reportFailures(_ failures: [FileActionFailure], _ summary: String) {
    guard !failures.isEmpty else { return }
    fileActionSummary = summary
    fileActionFailures = failures
  }
  public func undoTrash() {
    guard let host = context else { return }
    _ = try? host.presentation.task { [self, host] in _ = host; await restoreLastTrash() }
  }
  public func restoreLastTrash() async {
    guard let host = context, canUndoTrash, let feature = host.previews.files.trash else { return }
    let wasScanning = scanState?.endScanForFileChange() == true
    beginFileOperation("Restoring from Trash", total: host.previews.files.undoAssetCount, stopsPlayback: false)
    let result: TrashRestoreResult
    do {
      guard let restored = try await feature.restoreLast() else { work.end(); return }
      result = restored
    } catch { work.end(); if !host.isClosing { host.showError(error.localizedDescription) }; return }
    work.end()
    guard !host.isClosing else { return }
    let group = result.group
    operationTotal = group.files.count
    if host.activeRootID == group.rootID, let rootURL = host.rootURL {
      await host.reloadAfterFileChange(Set(result.restored.map(\.folderRelativePath)), rootURL: rootURL, rootID: group.rootID,
                                  rescan: wasScanning)
      host.selectAfterChange(result.restored.first?.id)
      let restoredIDs = Set(result.restored.map(\.id)).intersection(host.visiblePhotos.map(\.id))
      if !restoredIDs.isEmpty { host.updateGridSelection(restoredIDs, currentID: result.restored.first?.id) }
    }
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

/// What `FileMutations` needs of the window: whether it may act and on which files, where the library is, to be told
/// what an operation removed and to move the selection on, to have the changed folders listed again, and to show a
/// notice or an error.
@MainActor protocol FileMutationsContext: AnyObject {
  var isClosing: Bool { get }
  var previews: ReaderComposition { get }
  var presentation: EffectScope { get }
  var notice: ReaderNotice? { get }
  var showsOpenChooser: Bool { get }
  var rootUnavailable: Bool { get }
  var selectionMissing: Bool { get }
  var canActOnRow: Bool { get }
  var folderIndex: (any FolderIndex)? { get }
  /// The library can be acted on: on this Mac always, on a host while RelayBar offers it.
  var libraryIsReachable: Bool { get }
  /// The folder on show, in the index's form of path.
  var folderOnShow: String { get }
  var rootURL: URL? { get }
  var activeRootID: UUID? { get }
  var filter: PhotoFilter { get }
  var viewMode: ReaderViewMode { get }
  var isSelecting: Bool { get }
  var actionPhotos: [PhotoItem] { get }
  var visiblePhotos: [PhotoItem] { get }
  var selectionID: PhotoItem.ID? { get }
  /// The files the deletion wait hides changed: the lists are built again.
  func scopeChanged()
  /// An operation removed these files: they leave the window's list, its search and its folder index.
  func filesRemoved(_ removed: RemovedFiles)
  /// After an operation changed the files: the file with this id is shown, or the first valid one.
  func selectAfterChange(_ id: PhotoItem.ID?)
  func showFile(_ photo: PhotoItem, keepingSelection: Bool)
  func preview(_ photo: PhotoItem)
  func updateGridSelection(_ ids: Set<String>, currentID: String?)
  func reconcileRemoval(oldOrder: [String], oldCurrent: String?)
  func showNotice(_ message: String, action: String?, reveal: URL?)
  func dismissNotice()
  func showError(_ message: String)
  func reloadAfterFileChange(_ folders: Set<String>, rootURL: URL, rootID: UUID, rescan: Bool) async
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
