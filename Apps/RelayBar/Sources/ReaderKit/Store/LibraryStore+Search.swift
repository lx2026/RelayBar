import Foundation

extension LibraryStore {

  func catalogBecameAvailable() {
    guard !isClosing else { return }
    reloadRecents()
  }
  func favoritesBecameAvailable() {
    guard !isClosing, let activeRootID else { return }
    loadFavorites(rootID: activeRootID)
    if !rootUnavailable { scans.loadChangeState(rootID: activeRootID) }
  }
  func scanningBecameAvailable() {
    guard !isClosing, !isRemote, !rootUnavailable, let rootURL, let activeRootID,
          let feature = previews.library.scanning else { return }
    do {
      try previews.library.catalog?.activate(rootURL, rootID: activeRootID)
      let tree = try feature.makeIndex(root: rootURL, rootID: activeRootID)
      let path = selectedFolderPath
      localFolders?.stop(); installLocalTree(tree); tree.reveal(path)
      _ = try? presentation.task { [weak self, weak tree] in
        guard let self, let tree else { return }
        do { _ = try await tree.load(path) }
        catch { if !isClosing, localFolders === tree, !tree.isStopped { errorMessage = error.localizedDescription } }
      }
      // The scan that ran under the feature just replaced ended with it.
      scans.scanIfNeeded(force: true)
    } catch { errorMessage = error.localizedDescription }
  }
  func installLocalTree(_ tree: LocalFolderIndex) {
    tree.services = previews.services(forLibraryAt: tree.root, rootID: tree.rootID)
    localFolders = tree
    localTreeSubscription = tree.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    tree.onChange = { [weak self, weak tree] path, result in
      guard let self, !isClosing, self.localFolders === tree else { return }
      self.installDirectory(path, result)
    }
    tree.onFilesChanged = { [weak self, weak tree] in
      guard let self, !isClosing, self.localFolders === tree else { return }
      self.documentRevision += 1
    }
    tree.onPathsChanged = { [weak self, weak tree] paths, all in
      guard let self, !isClosing, self.localFolders === tree else { return }
      scans.scanFoldersChanged(paths, all: all)
    }
  }
}
