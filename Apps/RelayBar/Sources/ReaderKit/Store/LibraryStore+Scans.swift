import PreviewSupport
import RemoteHostContracts
import Foundation

extension LibraryStore {

  func appendScanFiles(_ added: [PhotoItem], scopeStable: Bool) {
    let stage = ReaderStage.start()
    defer { ReaderStage.end("append", stage) }
    guard !added.isEmpty else {
      if !scopeStable { scopeChanged(); searchState.search.filesChanged() }
      return
    }
    var indexes = photoIndexCache
    photoIndexCache = nil
    let previous = listedCache.map { scopeStable ? $0 : listed($0, alreadySorted: true) }
    let retainsScope = previous?.count == listedCache?.count
    let oldCounts = retainsScope ? kindCountsCache : nil
    let oldFileCount = retainsScope ? folderFileCountCache : nil
    let start = photos.count
    photos.append(contentsOf: added)
    if indexes != nil {
      for (i, photo) in added.enumerated() {
        if indexes!.byID[photo.id] == nil { indexes!.byID[photo.id] = start + i }
        indexes!.byFolder[photo.folderRelativePath, default: []].append(start + i)
      }
      photoIndexCache = indexes
    }
    guard let previous else { return }
    let delta = listed(added)
    if let oldFileCount {
      folderFileCountCache = oldFileCount + PhotoQuery.visiblePhotos(in: delta, folderRelativePath: selectedFolderPath,
        filter: filter == .archive ? .archive : .all, favorites: [], includeSubfolders: scans.includesSubfolders,
        includeCompanions: showsSidecarFiles, onThisMac: !isRemote).count
    }
    if var counts = oldCounts {
      let additions = PhotoQuery.visiblePhotos(in: delta, folderRelativePath: selectedFolderPath, filter: filter,
        favorites: favorites, includeSubfolders: scans.includesSubfolders, includeCompanions: showsSidecarFiles, onThisMac: !isRemote)
      for photo in additions {
        FileTypeFilter.count(photo.facts, into: &counts)
      }
      kindCountsCache = counts
    }
    if delta.isEmpty { listedCache = previous; return }
    if filter == .archive { listedCache = previous + delta; return }
    var merged: [PhotoItem] = []
    merged.reserveCapacity(previous.count + delta.count)
    var i = 0, j = 0
    while i < previous.count && j < delta.count {
      if FileScanner.newestFirst(delta[j], previous[i]) {
        merged.append(delta[j]); j += 1
      } else {
        merged.append(previous[i]); i += 1
      }
    }
    merged.append(contentsOf: previous[i...])
    merged.append(contentsOf: delta[j...])
    listedCache = merged
  }

  /// Cancel, once "Reading folder…" has lasted a while: back to the library and folder shown before, or to the
  /// Quick Open palette when there is none.
  public func cancelReading() {
    guard !isClosing, !mutations.isFileOperation, isReadingFolder else { return }
    returnToShownBefore()
  }
  /// The recent remote folder that failed to open, for Remove from Recents beside Retry (Task 109).
  public var failedRecentLocation: HostLocation? {
    guard remoteError != nil, let source = remoteSource else { return nil }
    let root = RemoteFolderIndex.normalize(remoteFolders?.rootPath ?? remotePath)
    return remoteLocations.first { $0.source == source && RemoteFolderIndex.normalize($0.path) == root }
  }
  /// Remove from Recents on a remote folder that failed to open: RelayBar's history loses it and the error goes.
  public func removeFailedFromRecents() async {
    guard let location = failedRecentLocation else { return }
    await removeRemoteRecent(location)
    dismissFolderError()
  }
  /// Dismiss, beside Retry on a folder that failed to open: back to the folder shown before, or to the start page.
  public func dismissFolderError() {
    guard !isClosing, !mutations.isFileOperation, remoteError != nil else { return }
    returnToShownBefore()
  }
  /// Remove from Recents on a recent folder of this Mac that is unavailable: it leaves the list and the start page
  /// shows.
  public func removeUnavailableFromRecents() {
    guard !isClosing, !mutations.isFileOperation, rootUnavailable, let id = activeRootID else { return }
    removeRecent(id)
    closeLibrary()
    presentOpenChooser()
  }

}
