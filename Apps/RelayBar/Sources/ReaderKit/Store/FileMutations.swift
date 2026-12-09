import AppKit
import AssetGrouping
import Combine
import Composition
import DocumentReview
import Foundation
import RemoteHostContracts

/// Move to Trash, Delete with its wait and Undo, Archive and Restore, and Undo of the last Trash: the progress strip
/// of the operation on show, its failures, and the busy state every other command waits on. What it needs of the
/// window it asks through `FileMutationsContext`.
@MainActor public final class FileMutations: ObservableObject {
  private weak var context: (any FileMutationsContext)?
  private var host: any FileMutationsContext { context! }
  private weak var transferState: (any TransferActivity)?
  /// The copy that runs or failed: a file operation waits for an export and clears a failed transfer's strip.
  private var transfers: any TransferActivity { transferState! }
  private weak var searchState: (any SearchRemoval)?
  /// The library search: files an operation removed leave its results at once.
  private var search: any SearchRemoval { searchState! }
  private weak var scanState: (any ScanControl)?
  /// The scans: an operation waits for the read on show, ends a running Subfolders scan before it changes files and
  /// starts it again after, and keeps or drops the opened times of the files it moves.
  private var scans: any ScanControl { scanState! }
  init() {}
  func attach(_ context: any FileMutationsContext, transfers: any TransferActivity, search: any SearchRemoval,
              scans: any ScanControl) {
    self.context = context; transferState = transfers; searchState = search; scanState = scans
  }

  public var undoCount: Int { host.previews.files.undoCount }
  @Published public internal(set) var isFileOperation = false
  @Published public internal(set) var operationProgress = 0
  @Published public internal(set) var operationTotal = 0
  @Published public internal(set) var operationTitle = ""

  @Published public var fileActionFailures: [FileActionFailure] = []
  @Published public var fileActionSummary = ""

  /// Remote items deleted but not yet sent to the host: one set for one library, sent when its wait ends.
  struct PendingDeletion {
    var items: [PhotoItem]
    let source: HostSource
    let tree: RemoteFolderIndex?
    let root: String
    var timer: Task<Void, Never>?
    var noticeID: UUID?
  }
  var pendingDeletion: PendingDeletion?
  /// The ids and member paths of the items waiting to be deleted; every list leaves them out.
  @Published public internal(set) var deletionHidden: Set<String> = [] { didSet { host.scopeChanged() } }
  /// How long a remote Delete waits with Undo before it reaches the host. Tests shorten it or replace the clock.
  var remoteDeletionDelay: Duration = .seconds(5)
  var deletionClock: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

  /// VoiceOver hears what a delete did, as it did in the Remote Files window. Tests replace it.
  public var announce: @MainActor (String) -> Void = { message in
    guard let window = NSApp?.mainWindow ?? NSApp?.keyWindow else { return }
    NSAccessibility.post(element: window, notification: .announcementRequested,
                         userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue])
  }

  public var canUndoTrash: Bool { !host.isClosing && host.previews.files.canTrash && !host.isRemote && undoCount > 0 && !isFileOperation }
  public var undoTitle: String { host.previews.files.undoTitle }

  private var canMutateSelection: Bool {
    !host.isClosing && (!host.isRemote || host.hasRemoteAuthority) && !host.showsOpenChooser && !host.actionPhotos.isEmpty && host.actionPhotos.allSatisfy { $0.companionOwnerID == nil && AssetCompanionNames.isPrimary($0.name) } && !host.rootUnavailable && !scans.isScanning && !isFileOperation && !transfers.isExporting
      && (host.viewMode == .contactSheet || !host.selectionMissing)
  }
  public var canDelete: Bool { canMutateSelection && (host.isRemote ? host.previews.files.canRemoteDelete : host.previews.files.canTrash) }
  public var canArchive: Bool { canMutateSelection && (host.isRemote ? host.previews.files.canRemoteArchive && !host.isLimitedHost : host.previews.files.canArchive) }
  public var deleteTitle: String { host.isRemote ? "Delete" : "Move to Trash" }
  public var groupedActionHelp: String? {
    if host.actionPhotos.contains(where: { $0.companionOwnerID != nil }) {
      return "Companion files are managed with their image or video. Select the owner to manage the whole group."
    }
    if host.actionPhotos.contains(where: { !AssetCompanionNames.isPrimary($0.name) }) {
      return "Archive and delete are available for images, videos, Markdown and HTML."
    }
    return nil
  }
  public var deleteHelp: String { groupedActionHelp ?? (host.isRemote ? "Delete selected items and companion files permanently (⌫)" : "Move selected items and companion files to Trash (⌫)") }

  public func deleteSelected() {
    guard canDelete else {
      if !host.isClosing, !isFileOperation, let reason = groupedActionHelp { host.showNotice(reason) }
      return
    }
    if host.isRemote { scheduleRemoteDeletion(); return }
    // The task holds the window, as it did when the store ran it.
    _ = try? host.presentation.task { [self, host] in _ = host; await deleteSelection() }
  }


  func remoteAction(_ action: String) async {
    guard host.isRemote, action == "delete" ? canDelete : canArchive else { return }
    await remoteAction(action, targets: host.actionPhotos, root: host.remotePath)
  }

  func remoteAction(_ action: String, targets: [PhotoItem], root path: String) async {
    let source = host.remoteSource, tree = host.remoteFolders
    let oldOrder = host.visiblePhotos.map(\.id), oldCurrent = host.selectionID
    scans.cancelRemoteScan()
    // Only Archive can be undone (by Restore); a remote Delete is permanent.
    if action == "archive" { scans.holdOpened(targets) }
    beginFileOperation(action == "delete" ? "Deleting" : action == "restore" ? "Restoring" : "Archiving", total: targets.count, stopsPlayback: true)
    let result: RemoteMutationResult
    do {
      if action == "delete" {
        guard let feature = host.previews.files.remoteDelete else { isFileOperation = false; return }
        result = try await feature.delete(targets, root: path)
      } else {
        guard let feature = host.previews.files.remoteArchive else { isFileOperation = false; return }
        result = try await feature.apply(targets, root: path, restoring: action == "restore") { [weak self] in self?.setOperationProgress($0) }
      }
    } catch { isFileOperation = false; if !host.isClosing { host.errorMessage = error.localizedDescription }; return }
    isFileOperation = false
    let removedTargets = targets.filter { result.removed.contains($0.id) }
    if action == "delete" { scans.forgetOpened(removedTargets) }
    guard !host.isClosing, host.remoteSource == source, host.remoteFolders === tree else { return }
    operationProgress = result.processed
    let removedPaths = Set(removedTargets.flatMap { $0.fileMembers.map(\.relativePath) })
    host.photos.removeAll { result.removed.contains($0.id) || removedPaths.contains($0.relativePath) }
    search.dropFromSearch(result.removed)
    tree?.remove(removedTargets)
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
    host.canActOnRow && photo.companionOwnerID == nil && AssetCompanionNames.isPrimary(photo.name)
      && (host.isRemote ? host.previews.files.canRemoteDelete : host.previews.files.canTrash)
  }
  /// Move to Trash or Delete on a row.
  public func deleteFile(_ photo: PhotoItem) {
    guard canDelete(photo) else { return }
    host.showFile(photo)
    deleteSelected()
  }

  // MARK: Remote Delete with Undo

  /// Edit ▸ Undo, ⌘Z, takes back a remote Delete while its notice with Undo is up (Task 109).
  public var canUndoPendingDeletion: Bool {
    guard !host.isClosing, let pending = pendingDeletion, let id = pending.noticeID else { return false }
    return host.notice?.id == id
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
    guard host.isRemote, canDelete, let source = host.remoteSource else { return }
    let targets = host.actionPhotos, oldOrder = host.visiblePhotos.map(\.id), oldCurrent = host.selectionID
    let archived = targets.first?.archiveID != nil
    if let pending = pendingDeletion,
       pending.source != source || pending.tree !== host.remoteFolders || (pending.items.first?.archiveID != nil) != archived {
      // One batch has one root: a set from another place is sent now, as its wait would have.
      pending.timer?.cancel(); pendingDeletion?.timer = nil
      sendPendingDeletion()
    }
    var pending = pendingDeletion ?? PendingDeletion(items: [], source: source, tree: host.remoteFolders, root: host.remotePath)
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
    guard let pending = pendingDeletion else { return }
    pendingDeletion = nil
    _ = try? host.presentation.task { [self, host] in
      while isFileOperation || transfers.isExporting {
        try? await Task.sleep(for: .milliseconds(100))
        guard !Task.isCancelled, !host.isClosing else { break }
      }
      guard !Task.isCancelled, !host.isClosing, host.remoteSource == pending.source, host.remoteFolders === pending.tree else {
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
    guard let pending = pendingDeletion else { return }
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
    if let id = pending.noticeID, host.notice?.id == id { host.dismissNotice() }
  }

  public func deleteSelection() async {
    if host.isRemote { await remoteAction("delete"); return }
    guard canDelete, let rootURL = host.rootURL, let activeRootID = host.activeRootID, let feature = host.previews.files.trash else { return }
    let targets = host.actionPhotos
    let oldItems = host.visiblePhotos
    let oldCurrent = host.selectionID
    let wasScanning = scans.endScanForFileChange()
    scans.holdOpened(targets)
    beginFileOperation("Moving to Trash", total: targets.count, stopsPlayback: true)
    let result: TrashBatchResult
    do { result = try await feature.move(targets, root: rootURL, rootID: activeRootID) { [weak self] in self?.setOperationProgress($0) } }
    catch { isFileOperation = false; if !host.isClosing { host.errorMessage = error.localizedDescription }; return }
    guard !host.isClosing else { isFileOperation = false; return }
    let removed = Set(result.successes.map { $0.photo.id })
    let removedPaths = Set(result.successes.flatMap { $0.photo.fileMembers.map(\.relativePath) })
    host.photos.removeAll { removed.contains($0.id) || removedPaths.contains($0.relativePath) }
    search.dropFromSearch(removed)
    host.rootFolder = FolderTreeBuilder.build(rootURL: rootURL, photos: host.photos)
    isFileOperation = false
    if !result.partialRecoveries.isEmpty {
      await host.reloadAfterFileChange(Set(result.partialRecoveries.map(\.photo.folderRelativePath)), rootURL: rootURL,
                                  rootID: activeRootID, rescan: wasScanning)
    } else if wasScanning { scans.scanIfNeeded(force: true) }
    host.reconcileRemoval(oldOrder: oldItems.map(\.id), oldCurrent: oldCurrent)
    let message = "Moved \(result.successes.count) to Trash"
      + (result.unprocessed.isEmpty ? "" : " · \(result.unprocessed.count) not processed")
    host.showNotice(message, action: result.successes.isEmpty ? nil : "Undo")
    if !result.successes.isEmpty { announce(message) }
    reportFailures(result.failures, "\(result.successes.count) moved; \(result.failures.count) could not be moved.")
  }

  public func cancelFileOperation() { host.previews.files.cancel() }
  public func archiveSelected() {
    guard canArchive else { return }
    _ = try? host.presentation.task { [self, host] in _ = host; await archiveSelection() }
  }
  public func archiveSelection() async {
    if host.isRemote { await remoteAction(host.filter == .archive ? "restore" : "archive"); return }
    guard canArchive, let rootURL = host.rootURL, let activeRootID = host.activeRootID, let feature = host.previews.files.archive else { return }
    let targets = host.actionPhotos
    let restoring = host.filter == .archive
    let wasScanning = scans.endScanForFileChange()
    if !restoring { scans.holdOpened(targets) }
    beginFileOperation(restoring ? "Restoring Archive" : "Archiving", total: targets.count, stopsPlayback: true)
    let result: ArchiveBatchResult
    do { result = try await feature.apply(targets, root: rootURL, restoring: restoring) { [weak self] in self?.setOperationProgress($0) } }
    catch { isFileOperation = false; if !host.isClosing { host.errorMessage = error.localizedDescription }; return }
    isFileOperation = false
    guard !host.isClosing else { return }
    let failures = result.failures
    operationProgress = result.processed
    // What was archived leaves the folders it was in at once, listed or not; restored files return with the listings.
    let failed = Set(failures.map(\.photo.id)), moved = targets.prefix(result.processed).filter { !failed.contains($0.id) }
    if !restoring {
      let ids = Set(moved.map(\.id)), paths = Set(moved.flatMap { $0.fileMembers.map(\.relativePath) })
      host.photos.removeAll { $0.archiveID == nil && (ids.contains($0.id) || paths.contains($0.relativePath)) }
      search.dropFromSearch(ids)
    }
    // An archived file keeps the folder it came from as its folder.
    await host.reloadAfterFileChange(Set(moved.map(\.folderRelativePath)), rootURL: rootURL, rootID: activeRootID,
                                rescan: wasScanning)
    host.selectionID = nil
    host.ensureValidSelection(reload: true)
    let completed = operationProgress - failures.count
    host.showNotice("\(restoring ? "Restored" : "Archived") \(completed)"
      + (operationProgress < targets.count ? " · \(targets.count - operationProgress) not processed" : ""))
    reportFailures(failures, "\(failures.count) could not be \(restoring ? "restored" : "archived").")
  }
  func setOperationProgress(_ count: Int) { operationProgress = count }
  func beginFileOperation(_ title: String, total: Int, stopsPlayback: Bool) {
    transfers.dismissTransfer()
    isFileOperation = true
    operationTitle = title
    operationTotal = total
    operationProgress = 0
    if stopsPlayback { host.previews.clearPlayback() }
  }
  func reportFailures(_ failures: [FileActionFailure], _ summary: String) {
    guard !failures.isEmpty else { return }
    fileActionSummary = summary
    fileActionFailures = failures
  }
  public func undoTrash() { _ = try? host.presentation.task { [self, host] in _ = host; await restoreLastTrash() } }
  public func restoreLastTrash() async {
    guard canUndoTrash, let feature = host.previews.files.trash else { return }
    let wasScanning = scans.endScanForFileChange()
    beginFileOperation("Restoring from Trash", total: host.previews.files.undoAssetCount, stopsPlayback: false)
    let result: TrashRestoreResult
    do {
      guard let restored = try await feature.restoreLast() else { isFileOperation = false; return }
      result = restored
    } catch { isFileOperation = false; if !host.isClosing { host.errorMessage = error.localizedDescription }; return }
    isFileOperation = false
    guard !host.isClosing else { return }
    let group = result.group
    operationTotal = group.files.count
    if host.activeRootID == group.rootID, let rootURL = host.rootURL {
      await host.reloadAfterFileChange(Set(result.restored.map(\.folderRelativePath)), rootURL: rootURL, rootID: group.rootID,
                                  rescan: wasScanning)
      host.selectionID = result.restored.first?.id
      host.ensureValidSelection(reload: true)
      let restoredIDs = Set(result.restored.map(\.id)).intersection(host.visiblePhotos.map(\.id))
      if !restoredIDs.isEmpty { host.updateGridSelection(restoredIDs, currentID: result.restored.first?.id) }
    }
    host.showNotice("Restored \(result.restored.count)")
    reportFailures(result.errors, "\(result.restored.count) restored; \(result.errors.count) could not be restored. No files were replaced.")
  }

}

/// What `FileMutations` needs of the window: whether it may act and on which files, where the library is, to take
/// removed files out of its lists and search and move the selection on, to stop and restart scans around a change,
/// and to show a notice or an error.
@MainActor protocol FileMutationsContext: AnyObject {
  var isClosing: Bool { get }
  var previews: ReaderComposition { get }
  var presentation: EffectScope { get }
  var errorMessage: String? { get set }
  var notice: ReaderNotice? { get }
  var showsOpenChooser: Bool { get }
  var rootUnavailable: Bool { get }
  var selectionMissing: Bool { get }
  var canActOnRow: Bool { get }
  var isRemote: Bool { get }
  var isLimitedHost: Bool { get }
  var hasRemoteAuthority: Bool { get }
  var remoteSource: HostSource? { get }
  var remoteFolders: RemoteFolderIndex? { get }
  var remotePath: String { get }
  var rootURL: URL? { get }
  var activeRootID: UUID? { get }
  var filter: PhotoFilter { get }
  var viewMode: ReaderViewMode { get }
  var isSelecting: Bool { get }
  var actionPhotos: [PhotoItem] { get }
  var visiblePhotos: [PhotoItem] { get }
  var selectionID: PhotoItem.ID? { get set }
  var photos: [PhotoItem] { get set }
  var rootFolder: FolderNode? { get set }
  func scopeChanged()
  func showFile(_ photo: PhotoItem, keepingSelection: Bool)
  func preview(_ photo: PhotoItem)
  func updateGridSelection(_ ids: Set<String>, currentID: String?)
  func ensureValidSelection(reload: Bool)
  func reconcileRemoval(oldOrder: [String], oldCurrent: String?)
  func showNotice(_ message: String, action: String?, reveal: URL?)
  func dismissNotice()
  func reloadAfterFileChange(_ folders: Set<String>, rootURL: URL, rootID: UUID, rescan: Bool) async
}

extension FileMutationsContext {
  func showFile(_ photo: PhotoItem) { showFile(photo, keepingSelection: false) }
  func showNotice(_ message: String, action: String? = nil) { showNotice(message, action: action, reveal: nil) }
}

/// What a file operation needs of the copy that runs: it waits for an export to end, and a new operation clears the
/// strip of a failed transfer.
@MainActor protocol TransferActivity: AnyObject {
  var isExporting: Bool { get }
  func dismissTransfer()
}

/// What a file operation needs of the library search: what it removed leaves the results at once.
@MainActor protocol SearchRemoval: AnyObject {
  func dropFromSearch(_ ids: Set<PhotoItem.ID>)
}

/// What a transfer needs of the file operations: it holds the busy state they share while it runs.
@MainActor protocol FileOperationState: AnyObject {
  var isFileOperation: Bool { get set }
}

extension Transfers: TransferActivity {}
extension FileMutations: FileOperationState {}
