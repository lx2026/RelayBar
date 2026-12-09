import Combine
import Foundation
import ReaderCore
import RemoteHostContracts

/// How the store holds its parts: each is told of the store through the narrow context it states, and reports there
/// what happened to state the store owns; the store changes that state. The parts' links to one another run one way:
/// `FileMutations` → `Transfers` (an export running) and `LibraryScans`; `Transfers` → `LibraryScans`;
/// `LibrarySearchState` → `FileMutations` (what a Delete hides) and `LibraryScans`; all four hold `FileWork`.
/// The store passes none of their change notices on: a view observes each part it reads (`observingParts`).
extension LibraryStore {
  func attachParts() {
    transfers.attach(self, scans: scans)
    mutations.attach(self, exports: transfers, scans: scans)
    searchState.attach(self, deletions: mutations, scans: scans)
    scans.attach(self)
  }
}

extension LibraryStore: TransfersContext {
  func folderRelisted(_ path: String, _ result: ScanResult) { installDirectory(path, result) }
}
extension LibraryStore: FileMutationsContext {
  var kinds: KindCatalog { previews.kinds }
  var trashUndo: (any TrashUndo)? { previews.files }
  func removalShown(shownBefore: [String], current: String?) { reconcileRemoval(oldOrder: shownBefore, oldCurrent: current) }
  /// Folders on this Mac changed: they are listed again from disk.
  func foldersChanged(_ folders: Set<String>, rescan: Bool) async {
    guard let rootURL, let activeRootID else { return }
    await reloadAfterFileChange(folders, rootURL: rootURL, rootID: activeRootID, rescan: rescan)
  }
  /// Undo Trash put files back: when they belong to the library on show it lists their folders again and selects
  /// them.
  func trashRestored(_ result: TrashRestoreResult, rescan: Bool) async {
    let group = result.group
    guard activeRootID == group.rootID, let rootURL else { return }
    await reloadAfterFileChange(Set(result.restored.map(\.folderRelativePath)), rootURL: rootURL, rootID: group.rootID,
                                rescan: rescan)
    selectAfterChange(result.restored.first?.id)
    let restoredIDs = Set(result.restored.map(\.id)).intersection(visiblePhotos.map(\.id))
    if !restoredIDs.isEmpty { updateGridSelection(restoredIDs, currentID: result.restored.first?.id) }
  }
  func deletionUndone(_ first: PhotoItem) {
    if viewMode == .inspect, !isSelecting { preview(first) }
  }
  func playbackMustStop() { previews.clearPlayback() }
  /// The files leave the list, the search and the folder index; after a Trash on this Mac the folder tree is built
  /// again from the files that stay.
  func filesRemoved(_ removed: RemovedFiles) {
    photos.removeAll { (!removed.keepsArchived || $0.archiveID == nil)
      && (removed.ids.contains($0.id) || removed.paths.contains($0.relativePath)) }
    searchState.dropFromSearch(removed.ids)
    folderIndex?.filesRemoved(removed.items)
    if removed.rebuildsTree, let rootURL { rootFolder = FolderTreeBuilder.build(rootURL: rootURL, photos: photos) }
  }
  func selectAfterChange(_ id: PhotoItem.ID?) {
    selectionID = id
    ensureValidSelection(reload: true)
  }
  func showError(_ message: String) { errorMessage = message }
}
extension LibraryStore: LibraryScansContext {
  var changeRecords: (any ChangeRecords)? { previews.library.favorites }
  func saveIncludesSubfolders(_ value: Bool) async throws {
    try await previews.updatePreferences { $0.localIncludesSubfolders = value }
  }
  func libraryUnreadable(rootID: UUID, at url: URL) -> Bool {
    guard let record = record(rootID) else { return false }
    makeUnavailable(record: record, url: url)
    return true
  }
  func scanListed(_ files: [PhotoItem]) { photos = files }
  func subfoldersTurnedOff() { photos = photos.filter { $0.folderRelativePath == remotePath } }
  /// Adds what a scan found. Only a batch that replaces nothing is appended in place; otherwise the list is built
  /// again: the replaced folders' files out, the archive swapped, the new files in, the recovered files out.
  func scanFound(_ found: ScannedFiles) {
    if found.replacedFolders.isEmpty && found.recovered.isEmpty
        && (found.archive == nil || found.archive?.isEmpty == true && !photos.contains(where: { $0.archiveID != nil })) {
      appendScanFiles(found.added, scopeStable: found.scopeStable)
      return
    }
    var next = photos
    if !found.replacedFolders.isEmpty { next.removeAll { $0.archiveID == nil && found.replacedFolders.contains($0.folderRelativePath) } }
    if let archive = found.archive { next.removeAll { $0.archiveID != nil }; next += archive }
    next += found.added
    if !found.recovered.isEmpty { next.removeAll { $0.archiveID == nil && found.recovered.contains($0.url) } }
    photos = next
  }
  func scanSkippedFolders() { scopeChanged(); searchState.filesChanged() }
  func scanBuiltTree(_ tree: FolderNode) { rootFolder = tree }
}
extension LibraryStore: LibrarySearchContext {
  /// The search's results changed: the list the views show is built again when next asked for.
  func searchResultsChanged() { visibleCache = nil }
  var searchReadPriority: SearchReadPriority { previews.searchReadPriority }
  func libraryMarksEnded() { documentRenderer.find.clearLibraryMarks() }
}
