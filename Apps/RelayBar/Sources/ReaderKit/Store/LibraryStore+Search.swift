import Combine
import Composition
import DocumentReview
import Foundation
import ReaderCore
import RemoteHostContracts

extension LibraryStore {
  /// The most rows the results list shows; a line under them says when more exist.
  public static let searchResultLimit = 200

  // MARK: Feature readiness callbacks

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
    localTreeSubscription = tree.objectWillChange.sink { [weak self] _ in self?.localTreeRevision &+= 1 }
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

  // MARK: Library search

  /// What was typed in the library column's field. Empty while no search is active.
  public var searchQuery: String {
    _ = searchStateRevision
    return search.query
  }
  /// True while a library is on show, so there is something to search.
  public var isSearchAvailable: Bool { !isClosing && activeRootID != nil && !rootUnavailable }
  public var searchRevealRequest: UUID? {
    openedSearchResult != nil && openedSearchResult == selectionID ? resultToken : nil
  }

  /// While a search is active, every file it found, before the filters.
  var foundFiles: [PhotoItem] {
    guard isSearching else { return [] }
    _ = searchResultsRevision
    let progress = search.state.progress
    return (progress.nameHits + progress.textHits).map(\.photo)
  }

  /// The library on show was listed again: the query runs again over it.
  func searchAgain() {
    guard search.isActive else { return }
    search.setQuery(search.query, provider: currentSearchProvider())
  }

  /// The whole-library scan finished: the reading a search needs is made ready, unless a search runs.
  func prepareForSearch() {
    guard !search.isActive else { return }
    (currentSearchProvider() as? FileListSearch)?.prepare()
  }

  /// A file is being opened from a result, Quick Open or a link: the result on show, and the token that ends opening
  /// any earlier one.
  func beginOpening(_ id: PhotoItem.ID) -> UUID {
    let token = UUID()
    resultToken = token
    openedSearchResult = id
    return token
  }
  func isOpening(_ token: UUID) -> Bool { resultToken == token }
  func finishSearchPreparation() async { await (searchProvider?.provider as? FileListSearch)?.finishPreparation() }

  /// The search's results after the kind and pinned filters, best first, at most `searchResultLimit` of them.
  public var searchResults: [SearchHit] { searchResultSet.hits }
  /// How many results there are after the kind and pinned filters.
  public var searchResultCount: Int { searchResultSet.count }
  var searchResultSet: (hits: [SearchHit], count: Int, kinds: [FileTypeFilter: Int]) {
    _ = scopeRevision
    _ = searchResultsRevision
    if let searchResultsCache { return searchResultsCache }
    let stage = ReaderStage.start()
    defer { ReaderStage.end("filteredCounts", stage) }
    let progress = search.state.progress, limit = Self.searchResultLimit
    var hits: [SearchHit] = [], count = 0, kinds: [FileTypeFilter: Int] = [:]
    let pinned = filter == .favorites ? true : filter == .notFavorited ? false : nil
    let totals = pinned == nil ? progress.formatCounts : nil
    if let totals {
      for (facts, total) in totals {
        let shown = previews.kinds.resolve(facts, additionIsOn: activeAdditions.contains)
        FileTypeFilter.count(shown, by: total, into: &kinds)
      }
      count = kinds[fileTypeFilter, default: 0]
    }
    // Read through the folder index's one rule, as every list of the library's files is.
    let index = folderIndex
    lists: for list in [progress.nameHits, progress.textHits].map({ index?.leavingOutRemovals($0) { $0.photo } ?? $0 }) {
      for found in list {
        if !deletionHidden.isEmpty, isHiddenForDeletion(found.photo) { continue }
        let photo = displayed(found.photo)
        if let pinned, favorites.contains(photo.favoriteID) != pinned { continue }
        if totals == nil { FileTypeFilter.count(photo.facts, into: &kinds) }
        guard fileTypeFilter.includes(photo) else { continue }
        if totals == nil { count += 1 }
        if hits.count < limit { hits.append(photo.facts == found.photo.facts ? found : found.showing(photo)) }
        if totals != nil && hits.count == limit { break lists }
      }
    }
    searchResultsCache = (hits, count, kinds)
    return (hits, count, kinds)
  }

  /// Searches the whole library for `query`: 200 ms locally or 400 ms remotely after the last change, superseding any earlier search, with the
  /// previous results kept until the new ones arrive. Typing never changes the file on show. An empty query ends the
  /// search. The first search of a library on this Mac starts the whole-library scan if it has not run.
  public func setSearchQuery(_ query: String) {
    guard !isClosing, !isFileOperation, query != searchQuery, isSearchAvailable else { return }
    guard !query.isEmpty else { clearSearch(); return }
    openedSearchResult = nil
    resultToken = UUID()
    let starting = !search.isActive
    search.setQuery(query, provider: currentSearchProvider(), remote: remoteFolders != nil)
    if starting, localFolders != nil { requestLibraryScan() }
  }

  /// Ends the search: the results list gives way to the tree, which marks the file on show.
  public func clearSearch() {
    guard search.isActive else { return }
    resultToken = UUID()
    openedSearchResult = nil
    search.clear()
    ensureValidSelection(reload: false)
  }

  /// Asks the search field to take the keyboard focus.
  public func focusSearch() {
    guard isSearchAvailable else { return }
    searchFocusRequests += 1
  }

  /// Asks the results list to take the keyboard focus, as Down Arrow in the field does. Nothing happens without results.
  public func focusSearchResults() {
    guard search.isActive, !searchResults.isEmpty else { return }
    searchResultsFocusRequests += 1
  }

  /// Shows a result in Files mode and keeps the query and the list. It opens through the same route as following a
  /// link between documents: its folder is listed in the tree first, which also works for a folder the tree has not
  /// listed yet, so the tree marks the file when the search ends.
  public func openSearchResult(_ hit: SearchHit) {
    openSearchFile(id: hit.id, folder: hit.photo.folderRelativePath, fallback: hit.photo, missing: nil)
  }

  /// The line above the results: their count, "Searching…" with the files covered while the scan or the reading is
  /// still running, or "No results"; then any notice about what was not searched; and, when more results exist than
  /// the list shows, the line under it.
  public var searchSummary: SearchSummary {
    _ = searchStateRevision
    let state = search.state, count = searchResultCount
    let walksWhole = localFolders != nil
    let results = count == 1 ? "1 result" : "\(count.formatted()) results"
    let growing = walksWhole ? libraryScan.isScanning && libraryScan.rootID == activeRootID : isScanningSubfolders
    let line: String
    if state.phase == .waiting {
      // The rows still on show, and what they covered, belong to the previous query.
      line = "Searching…"
    } else if state.phase == .searching || growing {
      let covered = state.progress.covered
      let searching = covered > 0 ? "Searching… \(covered.formatted()) \(covered == 1 ? "file" : "files")" : "Searching…"
      line = count > 0 ? results + " · " + searching : searching
    } else {
      line = count == 0 ? "No results" : results
    }
    var notices: [String] = []
    if !walksWhole {
      if remoteFolders?.reviewLibrary != nil, previews.remoteLibrary.feature != nil, let notice = state.progress.notice {
        notices.append(notice)
      }
    } else if libraryScan.rootID == activeRootID {
      switch libraryScan.limit {
      case .folders(let limit)?: notices.append("Searched the first \(limit.formatted()) folders.")
      case .files(let limit)?: notices.append("Searched the first \(limit.formatted()) files.")
      case nil: break
      }
      if !libraryScan.skipped.isEmpty {
        let names = Set(libraryScan.skipped.map { ($0 as NSString).lastPathComponent }).sorted()
        let shown = names.prefix(3).joined(separator: ", ") + (names.count > 3 ? "…" : "")
        let folders = libraryScan.skipped.count == 1 ? "1 folder" : "\(libraryScan.skipped.count) folders"
        notices.append("Not searched: \(folders) (\(shown)).")
      }
      if libraryScan.unreadable > 0 {
        notices.append("\(libraryScan.unreadable) \(libraryScan.unreadable == 1 ? "folder" : "folders") could not be read.")
      }
      if libraryScan.phase == .stopped { notices.append("Stopped. Results cover the folders read so far.") }
    }
    let more = count > Self.searchResultLimit
      ? "Showing the first \(Self.searchResultLimit) of \(count.formatted()). Type more to narrow the search." : nil
    return SearchSummary(line: line, notices: notices, more: more)
  }

  /// What a result at the library's top level shows for its folder: the library's name, as the tree's root row does.
  public var searchRootLabel: String { folderIndex?.rootLabel ?? rootName }

  /// While a search is active and the file on show is one of its text matches: the query's words and the line of
  /// the file's first match, for the document view to mark and scroll to. Nil otherwise.
  public var searchMarks: SearchMarks? {
    guard isSearching else { return nil }
    _ = searchResultsRevision
    guard let id = selectionID, let hit = search.textHit(id), case .text(_, let line) = hit.match else { return nil }
    return SearchMarks(words: search.query.split(whereSeparator: \.isWhitespace).map(String.init), line: line)
  }

  /// The search's query or results changed: the list is recomputed. Neither the file on show nor the checked files
  /// change here; the actions reach only the checked files the results show.
  func searchChanged() {
    if isSearching != search.isActive { isSearching = search.isActive }
    searchStateRevision &+= 1
    if shownResultRevision != search.resultRevision {
      shownResultRevision = search.resultRevision
      visibleCache = nil
      searchResultsCache = nil
      searchResultsRevision &+= 1
    }
  }

  /// Reuse the provider until the library or its host grant changes.
  func currentSearchProvider() -> any LibrarySearchProvider {
    let providerKey = remoteFolders != nil
      ? "remote|\(remoteFolders?.reviewLibrary?.id.uuidString ?? "")"
      : (localFolders != nil ? "local" : "")
    let key = "\(providerKey)|\(activeRootID?.uuidString ?? "")"
    if let searchProvider, searchProvider.key == key { return searchProvider.provider }
    let listed = FileListSearch(cache: searchText, readPriority: previews.searchReadPriority,
                                files: { [weak self] in self?.searchFiles() ?? .init(lists: []) },
                                sources: { [weak self] in self?.currentSearchSources() ?? SearchSources() })
    let provider: any LibrarySearchProvider
    if let library = remoteFolders?.reviewLibrary, let feature = previews.remoteLibrary.feature {
      provider = HostLibrarySearch(library: library, feature: feature, listed: listed)
    } else {
      provider = listed
    }
    searchProvider = (key, provider)
    return provider
  }

  private func currentSearchSources() -> SearchSources {
    if let remote = remoteFolders {
      return previews.searchSources(remote: true, reviewLibrary: remote.reviewLibrary != nil)
    }
    guard localFolders != nil else { return SearchSources() }
    return previews.searchSources(remote: false, reviewLibrary: false)
  }

  /// Every file of the library the store knows: on this Mac what the tree listed and the whole-library scan found;
  /// remotely the folder on show, a Subfolders scan's files and every folder listing still cached.
  func searchFiles() -> FileListSearch.Files {
    let index = folderIndex
    let skipped = localFolders != nil && scanIndex.rootID == activeRootID ? scanIndex.skipped : []
    return .init(lists: [photos] + (index?.searchListings ?? []), root: index?.rootFolder ?? "", rootID: activeRootID,
                 skipped: skipped)
  }

  /// A text source came, went or was replaced. Text from a source that has gone is dropped from memory.
  func searchSourcesChanged(_ ids: [String]) {
    guard !isClosing else { return }
    let current = Set(ids)
    for gone in searchTextSources.subtracting(current) { searchText.removeAll(from: gone) }
    searchTextSources = current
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
    if remoteFolders?.reviewLibrary != nil, previews.remoteLibrary.feature != nil, !ids.isEmpty { invalidateQuickNames() }
    guard search.isActive, !ids.isEmpty else { return }
    search.drop(ids)
    if search.provider is HostLibrarySearch { search.restart() }
  }

  func invalidateQuickNames() {
    namesRefresh += 1
    namesRequest = UUID()
    hostNames = nil
    namesIssue = nil
    fetchingNames = false
    namesRevision += 1
  }

  public func prepareQuickOpen(now: Date = Date()) async {
    guard let remote = remoteFolders else {
      if localFolders != nil { requestLibraryScan() }
      return
    }
    guard let library = remote.reviewLibrary, let feature = previews.remoteLibrary.feature else { return }
    if let cache = hostNames, cache.grant == library.id, now.timeIntervalSince(cache.time) < 300 { return }
    let token = UUID()
    namesRequest = token
    fetchingNames = true
    namesIssue = nil
    defer { if namesRequest == token { fetchingNames = false } }
    let asked = Date()
    do {
      let index = try await feature.names(library)
      let names = try await FileListSearch.offMain { (index.files.map(QuickName.init), index.folders.map(QuickName.init), Set(index.files)) }
      guard !Task.isCancelled, namesRequest == token, remoteFolders?.reviewLibrary?.id == library.id else { return }
      hostNames = (library.id, now, asked, index, names.0, names.1, names.2)
      namesRevision += 1
    } catch {
      if !Task.isCancelled, namesRequest == token { namesIssue = error.localizedDescription }
    }
  }

  /// The overlay owns this wait. Closing it releases the task and leaves the session cache available.
  public func maintainQuickIndex() async {
    repeat {
      await prepareQuickOpen()
      guard !Task.isCancelled, namesIssue == nil, let cache = hostNames,
            cache.grant == remoteFolders?.reviewLibrary?.id else { return }
      let remaining = max(0, cache.time.addingTimeInterval(300).timeIntervalSinceNow)
      do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
    } while showsOpenChooser
  }
}
