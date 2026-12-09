import Combine
import Composition
import DocumentReview
import Foundation
import ReaderCore
import RemoteHostContracts

/// The library search behind the column's field: its query and results after the kind and pinned filters, the text
/// it has read, the focus requests of the field and the results list, the result being opened, and the names Quick
/// Open finds on a host, and the rows Quick Open offers. What it needs of the window it asks through
/// `LibrarySearchContext`. A call that arrives after the window has gone does nothing.
@MainActor public final class LibrarySearchState: ObservableObject {
  private(set) weak var context: (any LibrarySearchContext)?
  /// The file operations' busy state: a search waits while one runs.
  private let work: FileWork
  private weak var deletionState: (any DeletionVisibility)?
  private(set) weak var scanState: (any SearchScans)?
  init(work: FileWork) { self.work = work }
  /// `deletions`: a search leaves out what a remote Delete is waiting to send. `scans`: a search on this Mac needs the
  /// whole-library scan, reads what its index found, and says how far it got.
  func attach(_ context: any LibrarySearchContext, deletions: any DeletionVisibility, scans: any SearchScans) {
    self.context = context; deletionState = deletions; scanState = scans
    search.onChange = { [weak self] in self?.searchChanged() }
    scanFinished = scans.finishedLibraryScans.sink { [weak self] in self?.prepareForSearch() }
  }
  private var scanFinished: AnyCancellable?
  /// Whether the scans were last told a search is active.
  private var toldScansActive = false
  /// Whether a query is typed; the window asks it.
  var isSearchActive: Bool { search.isActive }
  /// Whether the library's files and text are read through its host.
  var readsThroughHost: Bool { context?.folderIndex?.capabilities.readsThroughHost == true }
  /// Whether the library's whole scan runs on this Mac; a window with no library counts as one on this Mac.
  var scansHere: Bool { context?.folderIndex?.capabilities.scansOnThisMac ?? true }
  /// The library's files changed: the search takes the change in.
  func filesChanged() { search.filesChanged() }
  /// The library on show was listed again: the query runs again over it.
  func searchAgain() {
    guard search.isActive else { return }
    search.setQuery(search.query, provider: currentSearchProvider())
  }
  /// What the host can tell changed: the search reads the library again.
  func restartSearch() { search.restart() }
  /// The window closes: the search ends.
  func endSearch() { search.clear() }
  /// While a search is active, every file it found, before the filters.
  var foundFiles: [PhotoItem] {
    guard search.isActive else { return [] }
    let progress = search.state.progress
    return (progress.nameHits + progress.textHits).map(\.photo)
  }
  /// The whole-library scan finished: the reading a search needs is made ready, unless a search runs.
  func prepareForSearch() {
    guard !search.isActive else { return }
    (currentSearchProvider() as? FileListSearch)?.prepare()
  }
  /// The filters, the pinned files or the library changed: the results are filtered again when next asked for.
  func invalidateResults() { searchResultsCache = nil }
  /// A file is being opened from a result, Quick Open or a link: the result on show, and the token that ends opening
  /// any earlier one.
  func beginOpening(_ id: PhotoItem.ID) -> UUID {
    let token = UUID()
    resultToken = token
    openedSearchResult = id
    return token
  }
  /// Whether the file opened with `token` is still the one being opened.
  func isOpening(_ token: UUID) -> Bool { resultToken == token }
  /// Waits for the reading the search started ahead of a query, as the window closes.
  func finishPreparation() async { await (searchProvider?.provider as? FileListSearch)?.finishPreparation() }

  /// The library search behind the column's field. Core: every library has it, whatever plugins are on.
  public let search = LibrarySearch()
  /// The names a host's index gave Quick Open, with when they were asked for (`asked`) and the time their freshness is
  /// counted from (`time`).
  private(set) var hostNames: (grant: UUID, time: Date, asked: Date, index: HostNames, files: [QuickName], folders: [QuickName], paths: Set<String>)?
  @Published public internal(set) var namesRevision = 0
  @Published public internal(set) var namesIssue: String?
  @Published public internal(set) var fetchingNames = false
  @Published public internal(set) var namesRefresh = 0
  var namesRequest = UUID()

  /// What was typed in the library column's field. Empty while no search is active.
  public var searchQuery: String { search.query }
  /// True while a query is typed: the results list replaces the tree.
  public var isSearching: Bool { search.isActive }
  /// True while a library is on show, so there is something to search.
  public var isSearchAvailable: Bool {
    guard let host = context else { return false }
    return !host.isClosing && host.activeRootID != nil && !host.rootUnavailable
  }
  /// Increases each time the search field is asked to take the keyboard focus.
  @Published public private(set) var searchFocusRequests = 0
  /// Increases each time the results list is asked to take the keyboard focus, as Down Arrow in the field does.
  @Published public private(set) var searchResultsFocusRequests = 0
  /// The most rows the results list shows; a line under them says when more exist.
  public static let searchResultLimit = 200
  /// The text search has read, kept in memory for the life of the store.
  let searchText = SearchTextCache()
  var searchProvider: (key: String, provider: any LibrarySearchProvider)?
  /// The results after the kind and pinned filters: the first `searchResultLimit`, how many there are, and how
  /// many of each kind before the kind filter. Rebuilt the first time it is needed after a change.
  var searchResultsCache: (hits: [SearchHit], count: Int, kinds: [FileTypeFilter: Int])?
  /// Ends opening a result whose folder is still being listed when another is chosen.
  var resultToken = UUID()
  @Published var openedSearchResult: PhotoItem.ID?
  public var searchRevealRequest: UUID? {
    openedSearchResult != nil && openedSearchResult == context?.selectionID ? resultToken : nil
  }

  /// The ids of the text sources library search last read from; text from one that has gone leaves memory.
  var searchTextSources: Set<String> = []

  /// The search's results after the kind and pinned filters, best first, at most `searchResultLimit` of them.
  public var searchResults: [SearchHit] { searchResultSet.hits }
  /// How many results there are after the kind and pinned filters.
  public var searchResultCount: Int { searchResultSet.count }
  var searchResultSet: (hits: [SearchHit], count: Int, kinds: [FileTypeFilter: Int]) {
    if let searchResultsCache { return searchResultsCache }
    guard let host = context else { return ([], 0, [:]) }
    let stage = ReaderStage.start()
    defer { ReaderStage.end("filteredCounts", stage) }
    let progress = search.state.progress, limit = Self.searchResultLimit
    var hits: [SearchHit] = [], count = 0, kinds: [FileTypeFilter: Int] = [:]
    let pinned = host.filter == .favorites ? true : host.filter == .notFavorited ? false : nil
    let totals = pinned == nil ? progress.formatCounts : nil
    if let totals {
      for (facts, total) in totals {
        let shown = host.previews.kinds.resolve(facts, additionIsOn: host.activeAdditions.contains)
        FileTypeFilter.count(shown, by: total, into: &kinds)
      }
      count = kinds[host.fileTypeFilter, default: 0]
    }
    // Read through the folder index's one rule, as every list of the library's files is.
    let index = host.folderIndex
    lists: for list in [progress.nameHits, progress.textHits].map({ index?.leavingOutRemovals($0) { $0.photo } ?? $0 }) {
      for found in list {
        if let deletions = deletionState, !deletions.deletionHidden.isEmpty, deletions.isHiddenForDeletion(found.photo) { continue }
        let photo = host.displayed(found.photo)
        if let pinned, host.favorites.contains(photo.favoriteID) != pinned { continue }
        if totals == nil {
          FileTypeFilter.count(photo.facts, into: &kinds)
        }
        guard host.fileTypeFilter.includes(photo) else { continue }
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
    guard let host = context, !host.isClosing, !work.isFileOperation, query != searchQuery, isSearchAvailable else { return }
    guard !query.isEmpty else { clearSearch(); return }
    openedSearchResult = nil
    resultToken = UUID()
    let starting = !search.isActive
    search.setQuery(query, provider: currentSearchProvider(), remote: readsThroughHost)
    if starting, scansHere { scanState?.requestLibraryScan() }
  }
  /// Ends the search: the results list gives way to the tree, which marks the file on show.
  public func clearSearch() {
    guard search.isActive else { return }
    resultToken = UUID()
    openedSearchResult = nil
    search.clear()
    context?.ensureValidSelection(reload: false)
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
    context?.openSearchFile(id: hit.id, folder: hit.photo.folderRelativePath, fallback: hit.photo, missing: nil)
  }


  /// The line above the results: their count, "Searching…" with the files covered while the scan or the reading is
  /// still running, or "No results"; then any notice about what was not searched; and, when more results exist than
  /// the list shows, the line under it.
  public var searchSummary: SearchSummary {
    let state = search.state, count = searchResultCount
    guard let host = context, let scans = scanState else { return SearchSummary(line: "", notices: [], more: nil) }
    let results = count == 1 ? "1 result" : "\(count.formatted()) results"
    let growing = scansHere ? scans.libraryScan.isScanning && scans.libraryScan.rootID == host.activeRootID : scans.isScanningSubfolders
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
    if !scansHere {
      if host.folderIndex?.reviewLibrary != nil, let notice = state.progress.notice { notices.append(notice) }
    } else if scans.libraryScan.rootID == host.activeRootID {
      switch scans.libraryScan.limit {
      case .folders(let limit)?: notices.append("Searched the first \(limit.formatted()) folders.")
      case .files(let limit)?: notices.append("Searched the first \(limit.formatted()) files.")
      case nil: break
      }
      if !scans.libraryScan.skipped.isEmpty {
        let names = Set(scans.libraryScan.skipped.map { ($0 as NSString).lastPathComponent }).sorted()
        let shown = names.prefix(3).joined(separator: ", ") + (names.count > 3 ? "…" : "")
        let folders = scans.libraryScan.skipped.count == 1 ? "1 folder" : "\(scans.libraryScan.skipped.count) folders"
        notices.append("Not searched: \(folders) (\(shown)).")
      }
      if scans.libraryScan.unreadable > 0 {
        notices.append("\(scans.libraryScan.unreadable) \(scans.libraryScan.unreadable == 1 ? "folder" : "folders") could not be read.")
      }
      if scans.libraryScan.phase == .stopped { notices.append("Stopped. Results cover the folders read so far.") }
    }
    let more = count > Self.searchResultLimit
      ? "Showing the first \(Self.searchResultLimit) of \(count.formatted()). Type more to narrow the search." : nil
    return SearchSummary(line: line, notices: notices, more: more)
  }
  /// What a result at the library's top level shows for its folder: the library's name, as the tree's root row does.
  public var searchRootLabel: String {
    guard let host = context else { return "" }
    return host.folderIndex?.rootLabel ?? host.rootName
  }
  /// While a search is active and the file on show is one of its text matches: the query's words and the line of
  /// the file's first match, for the document view to mark and scroll to. Nil otherwise.
  public var searchMarks: SearchMarks? {
    guard search.isActive, let id = context?.selectionID, let hit = search.textHit(id), case .text(_, let line) = hit.match else { return nil }
    return SearchMarks(words: search.query.split(whereSeparator: \.isWhitespace).map(String.init), line: line)
  }

  var shownResultRevision = 0

  // MARK: Library search

  /// The search's query or results changed: the list is recomputed. Neither the file on show nor the checked files
  /// change here; the actions reach only the checked files the results show.
  func searchChanged() {
    if search.isActive != toldScansActive {
      toldScansActive = search.isActive
      scanState?.searchActivityChanged(toldScansActive)
    }
    if shownResultRevision != search.resultRevision {
      shownResultRevision = search.resultRevision
      context?.searchResultsChanged()
      searchResultsCache = nil
    }
    objectWillChange.send()
  }
  /// Reuse the provider until the library or its host grant changes.
  func currentSearchProvider() -> any LibrarySearchProvider {
    guard let host = context else { return FileListSearch(cache: searchText, files: { .init(lists: []) }, sources: { SearchSources() }) }
    let locationKey = "\(readsThroughHost ? "remote" : "local")|\(host.activeRootID?.uuidString ?? "")"
    let library = host.folderIndex?.reviewLibrary
    let key = locationKey + (library?.id.uuidString ?? "")
    if let searchProvider, searchProvider.key == key { return searchProvider.provider }
    let listed = FileListSearch(cache: searchText, readPriority: host.previews.searchReadPriority, files: { [weak self] in self?.searchFiles() ?? .init(lists: []) },
                                  sources: { [weak self] in self?.searchSources() ?? SearchSources() })
    let provider: any LibrarySearchProvider
    if let library, let feature = host.previews.remoteLibrary.feature {
      provider = HostLibrarySearch(library: library, feature: feature, listed: listed)
    } else { provider = listed }
    searchProvider = (key, provider)
    return provider
  }
  /// Every file of the library the store knows: on this Mac what the tree listed and the whole-library scan found;
  /// remotely the folder on show, a Subfolders scan's files and every folder listing still cached.
  func searchFiles() -> FileListSearch.Files {
    guard let host = context else { return .init(lists: []) }
    let index = host.folderIndex, scan = scanState?.scanIndex
    let skipped = scansHere && scan?.rootID == host.activeRootID ? scan?.skipped ?? [] : []
    return .init(lists: [host.photos] + (index?.searchListings ?? []), root: index?.rootFolder ?? "", rootID: host.activeRootID,
                 skipped: skipped)
  }
  /// The text search reads besides names: Markdown and plain text, and with Prompt Search on an image's companions
  /// and PNG text. A capable host reads its own documents during the walk.
  private func searchSources() -> SearchSources {
    guard let host = context else { return SearchSources() }
    return searchSources(remote: readsThroughHost, reviewLibrary: host.folderIndex?.reviewLibrary != nil)
  }
  /// The sources for a library on this Mac, or on a host, which reads text only when it can review its files.
  func searchSources(remote: Bool, reviewLibrary: Bool) -> SearchSources {
    guard let host = context else { return SearchSources() }
    if remote {
      guard reviewLibrary else { return SearchSources() }
      return host.previews.runtime.service(ReaderServices.Search.self, realm: host.previews.remoteRealm)?.current ?? SearchSources()
    }
    return host.previews.runtime.service(ReaderServices.Search.self)?.current ?? SearchSources()
  }
  /// A text source came, went or was replaced. Text from a source that has gone is dropped from memory.
  func searchSourcesChanged(_ ids: [String]) {
    guard let host = context, !host.isClosing else { return }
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
    if search.isActive { context?.documentRenderer.find.clearLibraryMarks() }
    search.clear()
    searchProvider = nil
  }
  /// Files the reader removed are dropped from the results at once, before the search takes the change in.
  func dropFromSearch(_ ids: Set<PhotoItem.ID>) {
    if readsThroughHost && !ids.isEmpty { invalidateQuickNames() }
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
    guard let host = context else { return }
    guard readsThroughHost else { scanState?.requestLibraryScan(); return }
    guard let grant = host.folderIndex?.reviewLibrary,
          let feature = host.previews.remoteLibrary.feature else { return }
    if let cache = hostNames, cache.grant == grant.id, now.timeIntervalSince(cache.time) < 300 { return }
    let token = UUID()
    namesRequest = token
    fetchingNames = true
    namesIssue = nil
    defer { if namesRequest == token { fetchingNames = false } }
    let asked = Date()
    do {
      let index = try await feature.names(grant)
      let names = try await FileListSearch.offMain { (index.files.map(QuickName.init), index.folders.map(QuickName.init), Set(index.files)) }
      guard !Task.isCancelled, namesRequest == token, host.folderIndex?.reviewLibrary == grant else { return }
      hostNames = (grant.id, now, asked, index, names.0, names.1, names.2)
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
            cache.grant == context?.folderIndex?.reviewLibrary?.id else { return }
      let remaining = max(0, cache.time.addingTimeInterval(300).timeIntervalSinceNow)
      do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
    } while context?.showsOpenChooser == true
  }


}

/// What `LibrarySearchState` needs of the window: whether a library is on show and where, its files and filters to
/// search and filter the results by, to open a result's file, to tell the window its list changed, and the places
/// Quick Open offers besides the library's files.
@MainActor protocol LibrarySearchContext: AnyObject {
  var isClosing: Bool { get }
  var previews: ReaderComposition { get }
  var documentRenderer: DocumentRenderer { get }
  var activeRootID: UUID? { get }
  var rootName: String { get }
  var rootUnavailable: Bool { get }
  var folderIndex: (any FolderIndex)? { get }
  var showsOpenChooser: Bool { get }
  var photos: [PhotoItem] { get }
  var selectionID: PhotoItem.ID? { get }
  var filter: PhotoFilter { get }
  var fileTypeFilter: FileTypeFilter { get }
  var favorites: Set<PhotoItem.ID> { get }
  var activeAdditions: Set<String> { get }
  func displayed(_ value: PhotoItem) -> PhotoItem
  func ensureValidSelection(reload: Bool)
  func openSearchFile(id: PhotoItem.ID, folder: String, fallback: PhotoItem?, missing: PhotoItem?)
  /// The search's results changed: the list the views show is built again when next asked for.
  func searchResultsChanged()
  /// What Quick Open offers that is not the library's files: the window's recent files and libraries.
  func quickOpenPlaces() -> QuickOpenPlaces
}

/// What a search needs of the file operations: it leaves out what a remote Delete is waiting to send.
@MainActor protocol DeletionVisibility: AnyObject {
  var deletionHidden: Set<String> { get }
  func isHiddenForDeletion(_ photo: PhotoItem) -> Bool
}

extension FileMutations: DeletionVisibility {}
