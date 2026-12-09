import Foundation

extension LibraryStore {

  // MARK: Library search

  /// The search's query or results changed: the list is recomputed. Neither the file on show nor the checked files
  /// change here; the actions reach only the checked files the results show.
  func searchChanged() {
    if shownResultRevision != search.resultRevision {
      shownResultRevision = search.resultRevision
      visibleCache = nil
      searchResultsCache = nil
    }
    objectWillChange.send()
  }
  /// Reuse the provider until the library or its host grant changes.
  func currentSearchProvider() -> any LibrarySearchProvider {
    let locationKey = "\(isRemote ? "remote" : "local")|\(activeRootID?.uuidString ?? "")"
    let library = remoteFolders?.reviewLibrary
    let key = locationKey + (library?.id.uuidString ?? "")
    if let searchProvider, searchProvider.key == key { return searchProvider.provider }
    let listed = FileListSearch(cache: searchText, readPriority: previews.searchReadPriority, files: { [weak self] in self?.searchFiles() ?? .init(lists: []) },
                                  sources: { [weak self] in self?.searchSources() ?? [] })
    let provider: any LibrarySearchProvider
    if let library, let feature = previews.remoteLibrary.feature {
      provider = HostLibrarySearch(library: library, feature: feature, listed: listed)
    } else { provider = listed }
    searchProvider = (key, provider)
    return provider
  }
  /// Every file of the library the store knows: on this Mac what the tree listed and the whole-library scan found;
  /// remotely the folder on show, a Subfolders scan's files and every folder listing still cached.
  func searchFiles() -> FileListSearch.Files {
    if let remoteFolders {
      return .init(lists: [photos] + remoteFolders.cachedListings, root: remoteFolders.rootPath, rootID: activeRootID)
    }
    return .init(lists: [photos], rootID: activeRootID, skipped: scanIndex.rootID == activeRootID ? scanIndex.skipped : [])
  }
  /// The text search reads besides names: Markdown and plain text, and with Prompt Search on an image's companions
  /// and PNG text. A capable host reads its own documents during the walk.
  private func searchSources() -> [any LibrarySearchTextSource] {
    searchSources(remote: isRemote, reviewLibrary: remoteFolders?.reviewLibrary != nil)
  }
  /// The sources for a library on this Mac, or on a host, which reads text only when it can review its files.
  func searchSources(remote: Bool, reviewLibrary: Bool) -> [any LibrarySearchTextSource] {
    if remote {
      guard reviewLibrary,
            let images = previews.runtime.service(ReaderServices.PromptSearch.self, realm: previews.remoteRealm) else { return [] }
      return [images]
    }
    let documents: (any LibrarySearchTextSource)? = previews.runtime.service(ReaderServices.DocumentText.self)
    let pdfs: (any LibrarySearchTextSource)? = previews.runtime.service(ReaderServices.PDFText.self)
    let images: (any LibrarySearchTextSource)? = previews.runtime.service(ReaderServices.PromptSearch.self)
    return [documents, pdfs, images].compactMap { $0 }
  }
  /// A text source came, went or was replaced. Text from a source that has gone is dropped from memory.
  func searchSourcesChanged() {
    guard !isClosing else { return }
    if previews.runtime.service(ReaderServices.PromptSearch.self) == nil { searchText.removeAll(from: "prompt-search") }
    if previews.runtime.service(ReaderServices.DocumentText.self) == nil { searchText.removeAll(from: "documents") }
    if previews.runtime.service(ReaderServices.PDFText.self) == nil { searchText.removeAll(from: "pdf") }
    search.restart()
  }
  /// A different library, or none: its search ends with it.
  func endSearchForNewLibrary() {
    invalidateQuickNames()
    resultToken = UUID()
    openedSearchResult = nil
    if search.isActive { documentRenderer.find.clearLibraryMarks() }
    search.clear()
    searchProvider = nil
  }
  /// Files the reader removed are dropped from the results at once, before the search takes the change in.
  func dropFromSearch(_ ids: Set<PhotoItem.ID>) {
    if isRemote && !ids.isEmpty { invalidateQuickNames() }
    guard search.isActive, !ids.isEmpty else { return }
    search.drop(ids)
    if search.provider is HostLibrarySearch { search.restart() }
  }
  func catalogBecameAvailable() {
    guard !isClosing else { return }
    reloadRecents()
  }
  func favoritesBecameAvailable() {
    guard !isClosing, let activeRootID else { return }
    loadFavorites(rootID: activeRootID)
    if !rootUnavailable { loadChangeState(rootID: activeRootID) }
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
      scanIfNeeded(force: true)
    } catch { errorMessage = error.localizedDescription }
  }
  func installLocalTree(_ tree: LocalFolderIndex) {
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
      self.scanFoldersChanged(paths, all: all)
    }
  }
}
