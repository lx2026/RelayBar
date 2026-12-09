import DocumentReview
import PreviewSupport
import RemoteFileProtocol
import AssetGrouping
import AppKit
import Combine
import Composition
import Foundation
import MarkdownRendering
import SwiftData
import UniformTypeIdentifiers

public enum ReaderViewMode: String, Codable, Sendable { case inspect, contactSheet }

public struct ReaderNotice: Identifiable, Equatable, Sendable {
  public let id = UUID()
  public let message: String
  public let actionTitle: String?
  /// What Reveal in Finder shows, for a notice after an export or a download.
  public let reveal: URL?
  public init(message: String, actionTitle: String? = nil, reveal: URL? = nil) {
    self.message = message
    self.actionTitle = actionTitle
    self.reveal = reveal
  }
  public static let revealTitle = "Reveal in Finder"
}

public struct RecentFolder: Identifiable, Sendable {
  public let id: UUID
  public let name: String
  public let parentPath: String
  public let available: Bool
  /// The folder's own path, when its location resolves.
  public let path: String?
  /// When it was last opened.
  public let opened: Date?
  let searchName: SearchMatching.Candidate

  init(id: UUID, name: String, parentPath: String, available: Bool, path: String? = nil, opened: Date? = nil) {
    self.id = id
    self.name = name
    self.parentPath = parentPath
    self.available = available
    self.path = path
    self.opened = opened
    searchName = .init(name: name, path: name)
  }
}

@MainActor
public final class LibraryStore: ObservableObject {
  public typealias Scanner = ReaderLibraryFeatures.Scanner
  @Published public private(set) var photos: [PhotoItem] = [] { didSet { photoIndexCache = nil; scopeChanged(); search.filesChanged() } }
  @Published public private(set) var rootFolder: FolderNode? { didSet { folderNodeCache = nil } }
  @Published public private(set) var localFolders: LocalFolderIndex?
  @Published public private(set) var documentRevision = 0
  @Published public var showsDocumentInfo = false
  /// A Markdown file's details are its "On this page" outline, shown until Hide Details.
  @Published public var showsDocumentOutline = true
  @Published public private(set) var showsMediaInfo = true
  public var showsInfo: Bool {
    guard let photo = selectedPhoto else { return showsMediaInfo }
    if photo.format == .markdown { return showsDocumentOutline }
    switch photo.format.viewer {
    case .page: return showsDocumentInfo
    // A PDF's details stand with its outline in "On this page", shown until Hide Details as a Markdown file's are;
    // off, it is another file.
    case .pdf: return previews.showsPDF(photo) ? showsDocumentOutline : showsDocumentInfo
    case .image, .video: return showsMediaInfo
    }
  }
  public func toggleInfo() {
    if selectedPhoto?.format == .markdown { showsDocumentOutline.toggle(); return }
    switch selectedPhoto?.format.viewer {
    case .page: showsDocumentInfo.toggle()
    case .pdf:
      if let photo = selectedPhoto, previews.showsPDF(photo) { showsDocumentOutline.toggle() } else { showsDocumentInfo.toggle() }
    case .image, .video, nil: enqueuePreference { $0.showsMediaInfo.toggle() }
    }
  }
  /// Rendered or Source for Markdown and HTML. Starts as Rendered and holds while the app runs.
  public func setShowsDocumentSource(_ value: Bool) {
    guard !isClosing else { return }
    documentRenderer.setShowsSource(value)
  }
  /// Each listed folder's baseline by path, and the modification time each file had when it was last shown in
  /// Files mode, keyed like favourites.
  @Published public private(set) var folderBaselines: [String: Date] = [:]
  @Published public private(set) var openedTimes: [String: Date] = [:]
  /// True while the catalog can keep baselines and opened times.
  private var tracksChanges = false
  /// True for a file modified after its folder's baseline and after it was last shown in Files mode.
  public func isChanged(_ photo: PhotoItem) -> Bool {
    guard photo.archiveID == nil, photo.rootID == activeRootID else { return false }
    return ChangeTracking.isChanged(modified: ChangeTracking.modificationDate(of: photo),
      baseline: folderBaselines[photo.folderRelativePath], opened: openedTimes[photo.favoriteID])
  }
  /// The view that displays a file in Files mode reports it here; only that counts as opening it.
  public func noteDisplayed(_ photo: PhotoItem) {
    guard !isClosing, viewMode == .inspect, photo.id == selectionID, !selectionMissing, !rootUnavailable,
          activeRootID == photo.rootID, photo.archiveID == nil else { return }
    rememberQuickFile(photo)
    guard isChanged(photo), let modified = ChangeTracking.modificationDate(of: photo),
          let feature = previews.library.favorites, feature.isActive else { return }
    do { try feature.markOpened(rootID: photo.rootID, relativePath: photo.relativePath, at: modified) } catch { return }
    openedTimes[photo.favoriteID] = modified
  }
  /// "N selected" when the file actions will act on more, or other, than one file.
  public var selectionCountLabel: String? {
    let count = actionPhotos.count
    return isSelecting || count != 1 ? "\(count) selected" : nil
  }
  private var localTreeSubscription: AnyCancellable?
  private var missingPreview: PhotoItem?
  @Published public private(set) var rootURL: URL?
  @Published public private(set) var remoteSource: HostSource? { didSet { scopeChanged() } }
  @Published public private(set) var remotePath = ""
  @Published public private(set) var remoteError: String?
  @Published public var showsOpenChooser = false
  /// Add Path…'s sheet, over the start page or a folder on show (Task 109).
  @Published public var addPathRequest: AddPathRequest?
  @Published public private(set) var showsRemoteFolders: Bool
  @Published public private(set) var localIncludesSubfolders: Bool { didSet { scopeChanged() } }
  @Published public private(set) var remoteIncludesSubfolders = false { didSet { scopeChanged() } }
  @Published public private(set) var remoteFolders: RemoteFolderIndex?
  /// True while the Subfolders scan runs, for a local or a remote library. It never makes the folder "reading".
  @Published public private(set) var isScanningSubfolders = false
  @Published public private(set) var scannedFolderCount = 0
  /// The incomplete-scan notice: limits reached, folders skipped or not read, or a Stop.
  @Published public private(set) var subfolderScanIssue: String?
  /// How far the local whole-library scan behind Subfolders has got. With `scanIndex`, the API Task 091's
  /// library-wide search builds on.
  @Published public private(set) var libraryScan = LibraryScanStatus()
  /// The files the local whole-library scan found for the library on show, by folder.
  public let scanIndex = LibraryScanIndex()
  public var includesSubfolders: Bool { isRemote ? remoteIncludesSubfolders : localIncludesSubfolders }
  @Published public private(set) var remoteLocations: [HostLocation] = [] {
    didSet {
      quickLocations = remoteLocations.map {
        let name = ($0.path as NSString).lastPathComponent
        return ($0, name, SearchMatching.Candidate(name: name, path: name))
      }
    }
  }
  private(set) var quickLocations: [(HostLocation, String, SearchMatching.Candidate)] = []
  /// When RelayBar last opened each of `remoteLocations`, by its id.
  private(set) var remoteOpened: [String: Date] = [:]
  /// The hosts RelayBar's catalog lists, in its order.
  @Published public private(set) var remoteHosts: [HostSource] = []
  /// Each request puts the focus in the start page's field.
  @Published public private(set) var startFocusRequests = 0
  @Published public private(set) var remoteCatalogError: String?
  @Published public private(set) var isLoadingRemoteLocations = false
  public var isRemote: Bool { remoteSource != nil }
  /// The host on show has no Python 3. RelayBar lists, opens, copies and deletes its files over SFTP alone; search
  /// on the host, comments, archive and thumbnails need its helper and are off.
  public var isLimitedHost: Bool { isRemote && remoteFolders?.limitedHost == true }
  public static let limitedHostNotice = "This host has no Python 3. Search covers names in loaded folders only. Comments, archive and thumbnails are unavailable."
  /// Hosts whose notice has been shown in this reader session.
  private var noticedLimitedHosts: Set<String> = []
  /// Whether the Archive can be shown for the library on show.
  public var canShowArchive: Bool { isRemote ? previews.files.canRemoteArchive && !isLimitedHost : previews.files.canArchive }
  public var availableFilters: [PhotoFilter] { PhotoFilter.allCases }
  @Published public private(set) var originalPreview: PhotoItem?
  @Published public private(set) var isLoadingOriginal = false
  private var originalTask: Task<Void, Never>?
  @Published public private(set) var rootName = ""
  @Published public private(set) var activeRootID: UUID? {
    didSet { if oldValue != activeRootID { revealedFolder = nil; endSearchForNewLibrary() } }
  }
  @Published public private(set) var rootUnavailable = false
  @Published public private(set) var selectionMissing = false
  @Published public private(set) var recentFolders: [RecentFolder] = []
  @Published public private(set) var selectedFolderPath = "" {
    didSet {
      if oldValue != selectedFolderPath, revealedFolder != selectedFolderPath { revealedFolder = nil }
      scopeChanged()
    }
  }
  @Published public private(set) var revealedFolder: String? { didSet { scopeChanged() } }
  public func revealHidden(in path: String) {
    if selectedFolderPath != path { selectFolder(path) }
    revealedFolder = path
  }
  @Published public private(set) var filter: PhotoFilter = .all { didSet { scopeChanged() } }
  @Published public private(set) var fileTypeFilter: FileTypeFilter = .all { didSet { scopeChanged() } }
  /// Companion files are folded into the file they describe unless this is on.
  @Published public private(set) var showsSidecarFiles = false { didSet { scopeChanged() } }
  @Published public private(set) var folderIsSelected = false
  @Published public private(set) var selectionID: PhotoItem.ID?
  @Published public private(set) var batchSelection = MediaSelection()
  @Published public private(set) var isSelecting = false
  @Published public var showsFolderOutline: Bool?
  @Published public private(set) var thumbnailWidth: Double
  @Published public private(set) var favorites: Set<PhotoItem.ID> = [] { didSet { scopeChanged() } }
  /// The library search behind the column's field. Core: every library has it, whatever plugins are on.
  public let search = LibrarySearch()
  var hostNames: (grant: UUID, time: Date, index: HostNames, files: [QuickName], folders: [QuickName], paths: Set<String>)?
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
  public var isSearchAvailable: Bool { !isClosing && activeRootID != nil && !rootUnavailable }
  /// Increases each time the search field is asked to take the keyboard focus.
  @Published public private(set) var searchFocusRequests = 0
  /// Increases each time the results list is asked to take the keyboard focus, as Down Arrow in the field does.
  @Published public private(set) var searchResultsFocusRequests = 0
  /// The most rows the results list shows; a line under them says when more exist.
  public static let searchResultLimit = 200
  /// The text search has read, kept in memory for the life of the store.
  let searchText = SearchTextCache()
  private var searchProvider: (key: String, provider: any LibrarySearchProvider)?
  /// The results after the kind and pinned filters: the first `searchResultLimit`, how many there are, and how
  /// many of each kind before the kind filter. Rebuilt the first time it is needed after a change.
  private var searchResultsCache: (hits: [SearchHit], count: Int, kinds: [FileTypeFilter: Int])?
  /// Ends opening a result whose folder is still being listed when another is chosen.
  private var resultToken = UUID()
  @Published private var openedSearchResult: PhotoItem.ID?
  public var searchRevealRequest: UUID? {
    openedSearchResult != nil && openedSearchResult == selectionID ? resultToken : nil
  }
  @Published public private(set) var metadata = ImageMetadata()
  @Published public private(set) var isScanning = false
  @Published public private(set) var isExporting = false
  @Published public private(set) var viewMode: ReaderViewMode = .contactSheet
  @Published public private(set) var isFocusMode = false
  @Published public private(set) var notice: ReaderNotice?
  /// The start page is on show over a folder that is still open: Remote Files… after the window was closed. The
  /// folder keeps everything it had and comes back as it was left when the person opens it from the start page.
  @Published public internal(set) var startPageCoversLibrary = false {
    // A waiting notice belongs to the folder: it starts its seven seconds when the folder is on show again.
    didSet { if oldValue != startPageCoversLibrary { startPageCoversLibrary ? stopNoticeTimer() : startNoticeTimer() } }
  }
  /// Whether the reader's window is on show. While it is closed the reader keeps running and a notice waits for it.
  public internal(set) var isWindowShown = true
  /// How long a notice stays on show; tests shorten it.
  var noticeDuration: Duration = .seconds(7)
  @Published public var errorMessage: String?
  public var undoCount: Int { previews.files.undoCount }
  @Published public internal(set) var isFileOperation = false
  @Published public private(set) var operationProgress = 0
  @Published public private(set) var operationTotal = 0
  @Published public private(set) var operationTitle = ""
  /// An upload or a download: what the strip shows while it runs, and after it failed until Retry or Dismiss.
  @Published public internal(set) var transfer: FileTransfer?
  var transferID: UUID?
  var transferTask: Task<Void, Never>?
  /// Retry for the failed transfer on show, with the reason the host gave for the failure.
  var transferRetry: (@MainActor () -> Void)?
  /// The panels and alerts the reader's file commands show; tests answer them instead.
  public var panels = ReaderPanels.live
  /// Reveal in Finder, after an export or a download; replaceable so tests leave Finder alone.
  public var revealInFinder: @MainActor (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
  /// The catalog's hosts saved in RelayBar, which the start page offers to remove.
  @Published public private(set) var removableHosts: Set<String> = []
  @Published public var fileActionFailures: [FileActionFailure] = []
  @Published public var fileActionSummary = ""
  public let previews: ReaderComposition
  public var playback: PlaybackController { previews.playback }
  public var documentRenderer: DocumentRenderer { previews.documentRenderer }
  private var previewObservation: AnyCancellable?
  public var gridScrollPositions: [String: Double] = [:]
  public var gridScopeKey: String { "\(activeRootID?.uuidString ?? "")|\(selectedFolderPath)|\(filter.rawValue)|\(fileTypeFilter.rawValue)|\(includesSubfolders)|\(showsSidecarFiles)" }

  private var started = false
  /// Set once `start` has ended, whether or not the library came up.
  private var startEnded = false
  private var startWaiters: [CheckedContinuation<Void, Never>] = []
  private var featureObservations: Set<AnyCancellable> = []
  private var metadataGeneration: String?
  private var selectionCache: (ids: Set<String>, items: [PhotoItem])?
  private var visibleCache: [PhotoItem]? { didSet { selectionCache = nil } }
  private var metadataTask: Task<Void, Never>?
  private var noticeTask: Task<Void, Never>?
  private var localScanTask: Task<Void, Never>?
  private var localScanToken = UUID()
  private var localScanInbox: LibraryScanInbox?
  /// Folders whose files in `photos` came from an earlier scan of this library; a new scan's batch replaces them.
  private var staleScanFolders: Set<String> = []
  /// Folders with single entries added outside any listing (a file chosen by link); a scan's batch replaces them.
  private var looseFolders: Set<String> = []
  static let baselineChunkSize = 96
  var observedBaselineChunk: ((Int) -> Void)?
  private var scanStarted = ContinuousClock.now
  /// Main-actor time spent applying the running scan's batches, for the log and the tests.
  private(set) var scanApplyTime = Duration.zero
  /// Where the local scan stops; tests lower it.
  var scanLimits = LibraryScanLimits.standard
  /// The last library and folder whose listing was on show in full, for Cancel while reading.
  private var shownLocation: ShownLocation? {
    didSet {
      if shownLocation != nil { rememberShownLibrary() }
      recordBack(from: oldValue)
    }
  }
  /// The folders opened in this window before the one on show, within the library on show, for Back (Task 109).
  private var backHistory: [ShownLocation] = []
  private var backLibrary: String?
  /// The folder Back is going to; reaching it is not a new step.
  private var backTarget: ShownLocation?
  private enum ShownLocation: Equatable { case local(UUID, String), remote(HostSource, String) }
  /// Lookups over `photos`, rebuilt the first time they are needed after `photos` changes.
  private var photoIndexCache: (byID: [PhotoItem.ID: Int], byFolder: [String: [Int]])?
  private var folderNodeCache: [String: FolderNode]?
  private var catalogRead: Task<Void, Never>?
  private var remoteTask: Task<ScanResult, Error>?
  private var remoteScanTask: Task<Void, Never>?
  private var remoteScanGeneration = UUID()
  private var remoteTreeSubscription: AnyCancellable?
  private var scanGeneration = UUID()
  let presentation = EffectScope()
  @Published public private(set) var isClosing = false
  private var playbackReady: AnyCancellable?
  var hasRemoteAuthority: Bool { showsRemoteFolders && previews.remoteLibrary.isAvailable }
  private var extendedImages = true
  private var imageChoiceObservation: AnyCancellable?

  private func displayed(_ items: [PhotoItem]) -> [PhotoItem] {
    guard !extendedImages else { return items }
    return items.map(displayed)
  }

  private func displayed(_ value: PhotoItem) -> PhotoItem {
    guard !extendedImages, value.format == .additionalImage else { return value }
    var item = value
    item.format = .file
    return item
  }

  private var preferencesObservation: AnyCancellable?
  private var preferenceTask: Task<Void, Never>?

  /// `scanner` replaces the whole-library scan's own breadth-first walk with one finished result, as tests do.
  public init(defaults: UserDefaults = .standard, scanner: Scanner? = nil, previews: ReaderComposition) {
    self.previews = previews
    let preferences = previews.preferences.value
    showsMediaInfo = preferences.showsMediaInfo
    previews.library.configure(defaults: defaults, scanner: scanner)
    showsRemoteFolders = preferences.showsRemoteFolders
    localIncludesSubfolders = preferences.localIncludesSubfolders
    thumbnailWidth = preferences.thumbnailWidth
    previews.remoteDidWithdraw = { [weak self] in self?.remoteWasWithdrawn($0) }
    previews.errorHandler = { [weak self] in self?.errorMessage = $0.localizedDescription }
    previewObservation = previews.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    // Each port publishes when its feature is replaced by a new instance; the view state it feeds reloads then.
    let runtime = previews.runtime
    runtime.port(ReaderServices.Catalog.self).$value.sink { [weak self] in if $0 != nil { self?.catalogBecameAvailable() } }
      .store(in: &featureObservations)
    runtime.port(ReaderServices.Favorites.self).$value.sink { [weak self] in if $0 != nil { self?.favoritesBecameAvailable() } }
      .store(in: &featureObservations)
    runtime.port(ReaderServices.Scanning.self).$value.sink { [weak self] in if $0 != nil { self?.scanningBecameAvailable() } }
      .store(in: &featureObservations)
    for port in [runtime.port(ReaderServices.Metadata.self), runtime.port(ReaderServices.Metadata.self, realm: previews.remoteRealm),
                 runtime.port(ReaderServices.HelperMetadata.self)] {
      port.$generation.dropFirst().sink { [weak self] _ in self?.metadataReaderChanged() }.store(in: &featureObservations)
    }
    // A source of searchable text came, went or was replaced: an active search starts again with what there is now.
    runtime.port(ReaderServices.PromptSearch.self).$generation.dropFirst()
      .sink { [weak self] _ in self?.searchSourcesChanged() }.store(in: &featureObservations)
    runtime.port(ReaderServices.DocumentText.self).$generation.dropFirst()
      .sink { [weak self] _ in self?.searchSourcesChanged() }.store(in: &featureObservations)
    runtime.port(ReaderServices.PDFText.self).$generation.dropFirst()
      .sink { [weak self] _ in self?.searchSourcesChanged() }.store(in: &featureObservations)
    runtime.port(ReaderServices.RelaySession.self).$value.dropFirst().sink { [weak self] session in
      if session == nil, self?.isRemote == true { self?.endSearchForNewLibrary() }
    }.store(in: &featureObservations)
    search.onChange = { [weak self] in self?.searchChanged() }
    imageChoiceObservation = previews.settings.$plugins.map { $0.isEnabled(PreviewPlugins.moreImages) }
      .removeDuplicates().sink { [weak self] enabled in
        self?.extendedImages = enabled
        self?.scopeChanged()
        self?.objectWillChange.send()
      }
    preferencesObservation = previews.preferences.values.sink { [weak self] in self?.applyPreferences($0) }
    playbackReady = playback.$player.dropFirst().sink { [weak self] player in
      guard player != nil, let self, let photo = self.selectedPhoto, photo.remote != nil else { return }
      self.loadMetadata(for: photo)
    }
  }

  public func setThumbnailWidth(_ value: Double) async {
    let width = ContactSheetMetrics.normalizedWidth(value)
    guard !isClosing else { return }
    do { try await previews.updatePreferences { $0.thumbnailWidth = width } }
    catch { errorMessage = error.localizedDescription }
  }

  private func enqueuePreference(_ change: @escaping @MainActor (inout ReaderPreferenceValues) -> Void) {
    guard !isClosing else { return }
    let previous = preferenceTask
    preferenceTask = try? presentation.task { [weak self] in
      await previous?.value
      guard let self else { return }
      do { try await previews.updatePreferences(change) }
      catch { errorMessage = error.localizedDescription }
    }
  }

  func settlePreferences() async { await preferenceTask?.value }

  private func rememberLayout() {
    guard let id = activeRootID else { return }
    let mode = viewMode
    enqueuePreference { $0.layouts[id.uuidString] = mode }
  }

  private func applyPreferences(_ value: ReaderPreferenceValues) {
    guard !isClosing else { return }
    showsMediaInfo = value.showsMediaInfo
    thumbnailWidth = value.thumbnailWidth
    if localIncludesSubfolders != value.localIncludesSubfolders {
      localIncludesSubfolders = value.localIncludesSubfolders
      if !isRemote {
        if value.localIncludesSubfolders { scanIfNeeded(force: true) }
        // A search still needs the scan, whatever Subfolders shows.
        else { if !search.isActive { endLocalScan(.stopped) }; subfolderScanIssue = nil }
        ensureValidSelection(reload: false)
      }
    }
    guard showsRemoteFolders != value.showsRemoteFolders else { return }
    showsRemoteFolders = value.showsRemoteFolders
    if !showsRemoteFolders {
      remoteLocations = []; remoteHosts = []; remoteCatalogError = nil
      if isRemote {
        endScan(); resetRemoteSession()
        clearSelection(); photos = []; rootFolder = nil; rootURL = nil; activeRootID = nil
        rootName = ""; selectedFolderPath = ""; filter = .all; viewMode = .contactSheet; isFocusMode = false
      }
    }
  }

  deinit {
    metadataTask?.cancel()
    localScanTask?.cancel()
    remoteTask?.cancel()
    remoteScanTask?.cancel()
    noticeTask?.cancel()
  }

  public func shutdown(afterCancellation: () -> Void = {}, step: (String) -> Void = { _ in }) async {
    let began = ContinuousClock.now
    var previous = began
    var current = "cancel work"
    func next(_ label: String) {
      ReaderLog.library.info("Quit finished \(current, privacy: .public) in \(String(describing: previous.duration(to: .now)), privacy: .public)")
      previous = .now
      current = label
      step(label)
    }
    step(current)
    cancelPendingDeletion()
    isClosing = true
    endStartWait()
    search.clear()
    presentation.invalidate()
    let localScan = localScanTask
    endScan(); remoteScanGeneration = UUID()
    let local = localFolders
    local?.stop(); remoteFolders?.stop()
    localTreeSubscription = nil; remoteTreeSubscription = nil
    remoteTask?.cancel(); remoteScanTask?.cancel()
    metadataTask?.cancel(); originalTask?.cancel(); noticeTask?.cancel(); transferTask?.cancel()
    previews.files.cancel()
    afterCancellation()
    next("save preferences")
    await settlePreferences()
    next("stop preview features")
    await previews.stop()
    next("join local scan")
    await localScan?.value
    await (searchProvider?.provider as? FileListSearch)?.finishPreparation()
    next("join remote navigation")
    _ = try? await remoteTask?.value
    next("join remote scan")
    await remoteScanTask?.value
    next("join metadata")
    await metadataTask?.value
    next("join original preview")
    await originalTask?.value
    next("join notifications")
    await noticeTask?.value
    next("dispose presentation")
    await presentation.dispose()
    next("close local folders")
    await local?.shutdown()
    next("close library")
    previews.library.closeLocalRoot()
    next("finished")
    ReaderLog.library.info("Quit cleanup took \(String(describing: began.duration(to: .now)), privacy: .public)")
  }

  /// The files the list shows: the folder on show after its filters, or while a search is active its results in
  /// result order. The Icons grid, Previous and Next, and the actions all use this list.
  public var visiblePhotos: [PhotoItem] {
    if let visibleCache { return visibleCache }
    let stage = ReaderStage.start()
    defer { ReaderStage.end("visibleList", stage) }
    let result = search.isActive ? searchResults.map(\.photo) : folderPhotos
    visibleCache = result
    return result
  }
  /// The search's results after the kind and pinned filters, best first, at most `searchResultLimit` of them.
  public var searchResults: [SearchHit] { searchResultSet.hits }
  /// How many results there are after the kind and pinned filters.
  public var searchResultCount: Int { searchResultSet.count }
  private var searchResultSet: (hits: [SearchHit], count: Int, kinds: [FileTypeFilter: Int]) {
    if let searchResultsCache { return searchResultsCache }
    let stage = ReaderStage.start()
    defer { ReaderStage.end("filteredCounts", stage) }
    let progress = search.state.progress, limit = Self.searchResultLimit
    var hits: [SearchHit] = [], count = 0, kinds: [FileTypeFilter: Int] = [:]
    let pinned = filter == .favorites ? true : filter == .notFavorited ? false : nil
    let totals = pinned == nil ? progress.formatCounts : nil
    if let totals {
      for (format, total) in totals {
        let shown = !extendedImages && format == .additionalImage ? PhotoFormat.file : format
        for kind in FileTypeFilter.allCases where kind.includes(shown) { kinds[kind, default: 0] += total }
      }
      count = kinds[fileTypeFilter, default: 0]
    }
    lists: for list in [progress.nameHits, progress.textHits] {
      for found in list {
        if !deletionHidden.isEmpty, isHiddenForDeletion(found.photo) { continue }
        let photo = displayed(found.photo)
        if let pinned, favorites.contains(photo.favoriteID) != pinned { continue }
        if totals == nil {
          for kind in FileTypeFilter.allCases where kind.includes(photo.format) { kinds[kind, default: 0] += 1 }
        }
        guard fileTypeFilter.includes(photo.format) else { continue }
        if totals == nil { count += 1 }
        if hits.count < limit { hits.append(photo.format == found.photo.format ? found : found.showing(photo)) }
        if totals != nil && hits.count == limit { break lists }
      }
    }
    searchResultsCache = (hits, count, kinds)
    return (hits, count, kinds)
  }
  /// The current folder after its filters. Kept until the scope changes. Files outside the folder on show are left
  /// out before sorting, and each folder's path is judged once, not per file.
  private var listedPhotos: [PhotoItem] {
    if let listedCache { return listedCache }
    let result = listed(photos)
    listedCache = result
    return result
  }
  private func listed(_ files: [PhotoItem], alreadySorted: Bool = false) -> [PhotoItem] {
    let items = displayed(deletionHidden.isEmpty ? files : files.filter { !isHiddenForDeletion($0) })
    if filter == .archive { return items }
    let base = selectedFolderPath, prefix = base.isEmpty || base == "/" ? "" : base + "/"
    let recursive = includesSubfolders, local = !isRemote
    let depth = base.pathParts().count
    let revealed = revealedFolder == base
    let skipped = subfolderSkips(below: base)
    var folders: [PathKey: Bool] = [:]
    func folderShown(_ folder: String) -> Bool {
      if let known = folders[folder.pathKey] { return known }
      let value: Bool
      if folder.isSameFolder(base, onThisMac: local) { value = true }
      else if !recursive || !(prefix.isEmpty || folder.hasFolderPrefix(prefix, onThisMac: local)) { value = false }
      else {
        // Below the folder on show: no hidden part unless revealed one level down, and nothing the scan skipped.
        let parts = folder.pathParts().dropFirst(depth)
        var shown = !parts.enumerated().contains { index, name in name.hasPrefix(".") && !(index == 0 && revealed) }
        if shown, !skipped.isEmpty {
          var current = Substring(folder)
          while current.utf8.count > base.utf8.count {
            if skipped.contains(String(current)) { shown = false; break }
            guard let slash = current.utf8.lastIndex(of: UInt8(ascii: "/")) else { break }
            current = current[..<slash]
          }
        }
        value = shown
      }
      folders[folder.pathKey] = value
      return value
    }
    let result = items.filter { photo in
      guard folderShown(photo.folderRelativePath) else { return false }
      // A hidden file is shown only where its own folder's hidden items are revealed.
      return !photo.name.hasPrefix(".") || (revealed && photo.folderRelativePath.isSameFolder(base, onThisMac: local))
    }
    return alreadySorted ? result : Self.newestFirst(result)
  }
  private var listedCache: [PhotoItem]?
  /// With Subfolders on, files below a folder the scan did not enter (a skipped name, or a package) stay out of the
  /// list, even when the tree has listed that folder; choosing the folder itself shows them.
  private func subfolderSkips(below base: String) -> Set<String> {
    guard !isRemote, localIncludesSubfolders, scanIndex.rootID == activeRootID else { return [] }
    let prefix = base.isEmpty ? "" : base + "/"
    return scanIndex.skipped.filter { base.isEmpty || $0.hasFolderPrefix(prefix, onThisMac: true) }
  }
  /// `FileScanner.newestFirst`, with each file's time read once rather than per comparison.
  static func newestFirst(_ items: [PhotoItem]) -> [PhotoItem] {
    let times = items.map { $0.modifiedAt?.timeIntervalSince1970 ?? -.infinity }
    let names = items.map { $0.name as NSString }
    return items.indices.sorted { a, b in
      if times[a] != times[b] { return times[a] > times[b] }
      return names[a].localizedStandardCompare(items[b].name) == .orderedAscending
    }.map { items[$0] }
  }
  private var folderPhotos: [PhotoItem] {
    PhotoQuery.visiblePhotos(in: listedPhotos, folderRelativePath: selectedFolderPath,
                             filter: filter, favorites: favorites, includeSubfolders: includesSubfolders,
                             fileType: fileTypeFilter, includeCompanions: showsSidecarFiles, onThisMac: !isRemote)
  }
  public var selectedPhoto: PhotoItem? {
    guard let selectionID else { return nil }
    return photo(withID: selectionID).map(displayed)
      ?? (search.isActive ? searchResults.first { $0.id == selectionID }?.photo : nil)
      ?? (missingPreview?.id == selectionID ? missingPreview : nil)
  }
  /// `photos` by identifier and, for files that are not archived, by folder; built once per change to `photos`.
  private var photoIndex: (byID: [PhotoItem.ID: Int], byFolder: [String: [Int]]) {
    if let photoIndexCache { return photoIndexCache }
    var byID: [PhotoItem.ID: Int] = [:], byFolder: [String: [Int]] = [:]
    byID.reserveCapacity(photos.count)
    for (index, photo) in photos.enumerated() {
      if byID[photo.id] == nil { byID[photo.id] = index }
      if photo.archiveID == nil { byFolder[photo.folderRelativePath, default: []].append(index) }
    }
    photoIndexCache = (byID, byFolder)
    return (byID, byFolder)
  }
  private func photo(withID id: PhotoItem.ID) -> PhotoItem? { photoIndex.byID[id].map { photos[$0] } }
  public var hasAvailableSelection: Bool {
    !isClosing && selectedPhoto != nil && !selectionMissing && !rootUnavailable && !isScanning && !isFileOperation && !showsOpenChooser
  }
  public var canExport: Bool {
    previews.files.canExport && hasAvailableSelection && visibleSelectedPhoto != nil && (!isRemote || (hasRemoteAuthority && previews.files.canRemoteTransfer)) && selectedPhoto?.companionOwnerID == nil && !isExporting &&
      (viewMode == .inspect || (batchSelection.ids.count == 1 && batchSelection.ids.contains(selectionID ?? "")))
  }
  public var canFavorite: Bool { hasAvailableSelection && !favoritePhotos.isEmpty && previews.library.canFavorite }
  public var canOpenLocalFolder: Bool { !isClosing && !isFileOperation && previews.library.canUseCatalog && previews.library.canScan }
  /// Open Folder…: the folder panel needs no catalog, so it is offered from the moment the window opens. While the
  /// library is still starting, the folder chosen opens once it has started; a library that will not come up, a file
  /// operation or quitting keep it unavailable, as `canOpenLocalFolder` does.
  public var canChooseLocalFolder: Bool { canOpenLocalFolder || (!isClosing && !isFileOperation && !startEnded) }
  public var canInspect: Bool {
    hasAvailableSelection
  }
  public var canRefresh: Bool { !isClosing && (rootURL != nil || isRemote) && !isScanning && !isFileOperation && (isRemote || previews.library.canScan) }
  public var canUndoTrash: Bool { !isClosing && previews.files.canTrash && !isRemote && undoCount > 0 && !isFileOperation }
  public var undoTitle: String { previews.files.undoTitle }
  public var selectedGridPhotos: [PhotoItem] {
    let ids = batchSelection.ids
    guard !ids.isEmpty else { return [] }
    if let cache = selectionCache, cache.ids == ids { return cache.items }
    let items = visiblePhotos.filter { ids.contains($0.id) }
    selectionCache = (ids, items)
    return items
  }
  /// What delete, archive and restore act on. Only assets the list shows, in every layout.
  public var actionPhotos: [PhotoItem] { isSelecting || viewMode == .contactSheet ? selectedGridPhotos : visibleSelectedPhoto.map { [$0] } ?? [] }
  /// The selected asset while the list shows it, so nothing a search or filter hides can be acted on. While a
  /// search is active the file on show in Files mode is shown by the reader, so it stays actionable even when it
  /// is not a result.
  private var visibleSelectedPhoto: PhotoItem? {
    selectedPhoto.flatMap { photo in
      if search.isActive, viewMode == .inspect, !isSelecting { return photo }
      return visiblePhotos.contains { $0.id == photo.id } ? photo : nil
    }
  }
  private var canMutateSelection: Bool {
    !isClosing && (!isRemote || hasRemoteAuthority) && !showsOpenChooser && !actionPhotos.isEmpty && actionPhotos.allSatisfy { $0.companionOwnerID == nil && AssetCompanionNames.isPrimary($0.name) } && !rootUnavailable && !isScanning && !isFileOperation && !isExporting
      && (viewMode == .contactSheet || !selectionMissing)
  }
  public var canDelete: Bool { canMutateSelection && (isRemote ? previews.files.canRemoteDelete : previews.files.canTrash) }
  public var canArchive: Bool { canMutateSelection && (isRemote ? previews.files.canRemoteArchive && !isLimitedHost : previews.files.canArchive) }
  public var deleteTitle: String { isRemote ? "Delete" : "Move to Trash" }
  public var groupedActionHelp: String? {
    if actionPhotos.contains(where: { $0.companionOwnerID != nil }) {
      return "Companion files are managed with their image or video. Select the owner to manage the whole group."
    }
    if actionPhotos.contains(where: { !AssetCompanionNames.isPrimary($0.name) }) {
      return "Archive and delete are available for images, videos, Markdown and HTML."
    }
    return nil
  }
  public var deleteHelp: String { groupedActionHelp ?? (isRemote ? "Delete selected items and companion files permanently (⌫)" : "Move selected items and companion files to Trash (⌫)") }
  private var favoritePhotos: [PhotoItem] { viewMode == .inspect || isSelecting ? visibleSelectedPhoto.map { [$0] } ?? [] : actionPhotos }
  public var allActionPhotosFavorite: Bool { !favoritePhotos.isEmpty && favoritePhotos.allSatisfy(isFavorite) }
  public var exportHelp: String {
    selectedPhoto?.companionOwnerID == nil ? "Export (⇧⌘E)" : "Select the image or video to export it with its companion files."
  }
  public func companionDescription(_ photo: PhotoItem) -> String? {
    guard let id = photo.companionOwnerID else { return nil }
    let owner = self.photo(withID: id) ?? files(in: photo.folderRelativePath).first { $0.id == id }
    return owner.map { "Companion of \($0.name)" } ?? "Companion file"
  }
  public var canOpenSelectedInDefaultApp: Bool {
    hasAvailableSelection && (!isRemote || (hasRemoteAuthority && previews.media.canResolveOriginal))
  }
  /// Opens the selected file, downloading a remote one first, in the app macOS assigns to it.
  public func openSelectedInDefaultApp() {
    guard canOpenSelectedInDefaultApp, let photo = selectedPhoto else { return }
    _ = try? presentation.task { [self] in
      do {
        let file = photo.remote == nil ? photo : try await previews.media.resolveOriginal(photo)
        guard !isClosing else { return }
        NSWorkspace.shared.open(file.url)
      } catch { if !isClosing { errorMessage = error.localizedDescription } }
    }
  }
  public func fileListing(in path: String) -> (shown: [PhotoItem], hidden: Int) {
    let all = files(in: path)
    let rows = showsSidecarFiles ? all : all.filter { $0.companionOwnerID == nil }
    return FolderListing.split(rows.sorted(by: FileScanner.newestFirst), name: \.name, revealed: revealedFolder == path)
  }
  public func hiddenCount(in path: String) -> Int {
    fileListing(in: path).hidden + folderListing(in: path).hidden
  }
  /// An asset's companion files, in its own order, made from its own companion list so they do not depend on
  /// the folder still being cached. A listed item is used when there is one.
  public func companionItems(of photo: PhotoItem) -> [PhotoItem] {
    guard !photo.companions.isEmpty else { return [] }
    let listed = Dictionary(files(in: photo.folderRelativePath).map { ($0.relativePath, $0) }, uniquingKeysWith: { first, _ in first })
    return photo.companions.map { companion in
      if let item = listed[companion.relativePath] { return item }
      var item = FileScanner.item(companion, rootID: photo.rootID,
                                  format: .browsing(pathExtension: (companion.relativePath as NSString).pathExtension))
      item.companionOwnerID = photo.id
      if let remote = photo.remote, let entry = remote.companions.first(where: { $0.path == companion.relativePath }) {
        item.remote = RemoteAssetReference(source: remote.source, listingID: remote.listingID, entry: entry)
      }
      return item
    }
  }
  /// Shows a companion file in Files mode. Companions are listed again so it stays in reach of Previous and Next.
  public func openCompanion(_ item: PhotoItem) {
    guard !isClosing, !isFileOperation else { return }
    showFile(item)
  }
  public func setShowsSidecarFiles(_ value: Bool) {
    guard !isClosing, !isFileOperation, value != showsSidecarFiles else { return }
    let owner = value ? nil : selectedPhoto?.companionOwnerID.flatMap { id in photo(withID: id) }
    showsSidecarFiles = value
    // A sidecar on show gives way to the file it describes rather than to the folder's first file.
    if let owner, visiblePhotos.contains(where: { $0.id == owner.id }) {
      batchSelection.preview(owner.id, keepingSelection: isSelecting)
      preview(owner)
    }
    ensureValidSelection(reload: false)
  }
  /// The folder a selection in the tree shows: selecting a file opens it in Files mode.
  public func showFile(_ photo: PhotoItem, keepingSelection: Bool = false) {
    guard !isClosing, !isFileOperation else { return }
    if viewMode != .inspect {
      viewMode = .inspect
      rememberLayout()
      isFocusMode = false
    }
    selectFile(photo, keepingSelection: keepingSelection)
  }
  /// Subfolders of the folder on show, as Icons mode lists them before its files.
  public var subfolders: [FolderTile] {
    guard filter != .archive else { return [] }
    return folderListing(in: selectedFolderPath).shown
  }
  public func folderListing(in path: String) -> (shown: [FolderTile], hidden: Int) {
    let folders: [FolderTile]
    if let remoteFolders {
      folders = (remoteFolders.nodes[path]?.children ?? [])
        .map { FolderTile(path: $0, name: ($0 as NSString).lastPathComponent) }
    } else {
      folders = (localFolders?.results[path]?.rootFolder.children ?? rootFolderChildren(path))
        .map { FolderTile(path: $0.relativePath, name: $0.name) }
    }
    return FolderListing.split(folders, name: \.name, revealed: revealedFolder == path)
  }
  private func rootFolderChildren(_ path: String) -> [FolderNode] {
    if folderNodeCache == nil, let rootFolder {
      var nodes: [String: FolderNode] = [:], stack = [rootFolder]
      while let node = stack.popLast() { nodes[node.relativePath] = node; stack.append(contentsOf: node.children) }
      folderNodeCache = nodes
    }
    return folderNodeCache?[path]?.children ?? []
  }
  /// The folder tiles Icons mode shows first: only while Subfolders is off and nothing narrows the files.
  public var gridFolders: [FolderTile] {
    guard !includesSubfolders, !hasFileFilters, searchQuery.isEmpty else { return [] }
    return subfolders
  }
  /// How many files of each kind the folder holds after its favourite filter, before the kind filter; while a search
  /// is active, how many of its results.
  public var kindCounts: [FileTypeFilter: Int] {
    if search.isActive { return searchResultSet.kinds }
    if let kindCountsCache { return kindCountsCache }
    let scope = PhotoQuery.visiblePhotos(in: listedPhotos, folderRelativePath: selectedFolderPath, filter: filter,
      favorites: favorites, includeSubfolders: includesSubfolders, includeCompanions: showsSidecarFiles, onThisMac: !isRemote)
    var counts: [FileTypeFilter: Int] = [:]
    for photo in scope {
      for kind in FileTypeFilter.allCases where kind.includes(photo.format) { counts[kind, default: 0] += 1 }
    }
    kindCountsCache = counts
    return counts
  }
  /// The counts above and the folder's file count, kept until the folder, its filters or its files change.
  private var kindCountsCache: [FileTypeFilter: Int]?
  private var folderFileCountCache: Int?
  /// The name of the folder on show.
  /// The path of the folder on show, for the folder header, as the Remote Files window showed it (Task 109): the path
  /// on the host, or the folder on this Mac with the home folder as ~.
  public var shownFolderPath: String? {
    guard filter != .archive, activeRootID != nil, !rootUnavailable else { return nil }
    if isRemote { return selectedFolderPath.isEmpty ? remotePath : selectedFolderPath }
    guard let rootURL else { return nil }
    let url = selectedFolderPath.isEmpty ? rootURL : rootURL.appendingPathComponent(selectedFolderPath)
    return (url.path as NSString).abbreviatingWithTildeInPath
  }
  /// A file's modified date and size, beside its name in the tree when the column is wide enough, as the Remote Files
  /// window listed them (Task 109).
  public static func treeDetail(_ photo: PhotoItem) -> String {
    let size = ByteCountFormatter.string(fromByteCount: photo.fileSize, countStyle: .file)
    guard let modified = photo.modifiedAt else { return size }
    let date = modified.formatted(.dateTime.month(.abbreviated).day().year().hour().minute())
    return "\(date) · \(size)"
  }
  public var shownFolderName: String {
    if filter == .archive { return "Archive" }
    if isRemote {
      let root = remoteFolders?.rootPath ?? remotePath
      return selectedFolderPath == root && root == "/" ? rootName : (selectedFolderPath as NSString).lastPathComponent
    }
    return selectedFolderPath.isEmpty ? rootName : (selectedFolderPath as NSString).lastPathComponent
  }

  public func start(modelContext: ModelContext) async {
    guard !isClosing else { return }
    guard !started else { return }
    defer { endStart() }
    do { try await previews.bindLibrary(modelContext); started = true }
    catch { errorMessage = error.localizedDescription; return }
    reloadRecents()
  }

  private func endStart() {
    startEnded = true
    let waiters = startWaiters
    startWaiters = []
    for waiter in waiters { waiter.resume() }
  }

  /// Returns once `start` has ended, or after `limit`; a library that never starts never holds a chosen folder.
  func librarySettled(within limit: Duration = .seconds(10)) async {
    guard !startEnded else { return }
    let timeout = Task { [weak self] in
      try? await Task.sleep(for: limit)
      self?.endStartWait()
    }
    await withCheckedContinuation { startWaiters.append($0) }
    timeout.cancel()
  }

  private func endStartWait() {
    let waiters = startWaiters
    startWaiters = []
    for waiter in waiters { waiter.resume() }
  }

  var runFolderPanel: (NSOpenPanel) -> NSApplication.ModalResponse = { $0.runModal() }
  /// The folder the panel holds once it was confirmed; a test names its own.
  var chosenFolder: (NSOpenPanel) -> URL? = { $0.url }
  /// The reader's window. The app that hosts the reader names it, so a command chosen while another of the app's
  /// windows is key still acts on the reader; on its own the reader takes the key window.
  public var window: () -> NSWindow? = { NSApp?.keyWindow }
  public func presentOpenPanel() { presentFolderPanel(relocating: nil) }
  /// The Quick Open palette over a folder on show; with none, the start page's field takes the focus instead.
  public func presentOpenChooser() {
    guard !isFileOperation else { return }
    if showsStartPage { showsOpenChooser = false; startFocusRequests += 1 } else { showsOpenChooser = true }
  }
  public func setIncludesSubfolders(_ value: Bool) async {
    guard !isClosing, !isFileOperation, filter != .archive else { return }
    if isRemote {
      remoteIncludesSubfolders = value
      cancelRemoteScan()
      if value { startRemoteScan() }
      else {
        photos = photos.filter { $0.folderRelativePath == remotePath }
        ensureValidSelection(reload: false)
      }
    } else {
      do { try await previews.updatePreferences { $0.localIncludesSubfolders = value } }
      catch { errorMessage = error.localizedDescription }
    }
  }
  /// Only reads RelayBar's authorized catalog; never connects to saved hosts or persists a second history.
  public func refreshRemoteLocations() async {
    guard !isClosing, showsRemoteFolders else { return }
    // The palette can disappear while the start page is mounting. Both should receive the same catalog.
    if let catalogRead { await catalogRead.value; return }
    catalogRead = try? presentation.task { [self] in
      isLoadingRemoteLocations = true
      defer { isLoadingRemoteLocations = false; catalogRead = nil }
      do {
        let feature = try await previews.connectLibrary()
        let catalog = try await feature.catalog()
        guard !isClosing, !Task.isCancelled, showsRemoteFolders, feature.isActive else { return }
        remoteOpened = catalog.opened
        remoteLocations = catalog.locations
        remoteHosts = catalog.sources
        removableHosts = Set(catalog.removableSources)
        remoteCatalogError = nil
      } catch {
        guard !isClosing, !Task.isCancelled, showsRemoteFolders else { return }
        remoteLocations = []; remoteHosts = []; removableHosts = []
        remoteCatalogError = error.localizedDescription
      }
    }
    await catalogRead?.value
  }

  var canLeaveForStartPage: Bool {
    let comments = previews.comments
    return !isClosing && !isFileOperation && !isExporting && comments.draft == nil && !comments.editorHasFocus && !comments.saving
  }

  /// Remote Files…: the start page, with the focus in its field. While a file operation runs or a comment is being
  /// written, the folder on show stays and nothing changes.
  public func showStartPage() {
    guard canLeaveForStartPage else { return }
    if startPageCoversLibrary { presentOpenChooser(); return }
    leaveForStartPage()
  }
  /// Closes the folder on show, if any, so the start page shows, and puts the focus in its field.
  func leaveForStartPage() {
    endScan()
    closeLibrary()
    presentOpenChooser()
  }

  public func openRemote(_ source: HostSource, path: String, focus: [String] = [], preserveSelection: Bool = false,
                         browseFolder: Bool = false) async {
    await openRemote(source, path: path, focus: focus, preserveSelection: preserveSelection, browseFolder: browseFolder,
                     resolveSelectedFolder: !browseFolder && !preserveSelection)
  }

  /// Add Path…: the folder at an exact absolute path on a host from RelayBar's catalog, as a library.
  public func openRemotePath(_ source: HostSource, path: String) async {
    guard RemoteFileRules.validPath(path) else { return }
    await openQuickLibrary(HostLocation(id: "", source: source, path: path))
  }

  /// Add Path…'s Open, as the Remote Files window opened a typed path (Task 109). The host is asked first and nothing
  /// on show changes until it answers: a folder opens as a library; a path naming a file opens its folder with that
  /// file on show. When neither answers, the reason is returned for the sheet, which stays open with what was typed.
  /// The listing asked for here is the one the library shows, so the folder is not listed twice.
  public func addPath(_ source: HostSource, path: String) async -> String? {
    guard !isClosing, RemoteFileRules.validSource(source), RemoteFileRules.validPath(path) else { return nil }
    let path = RemoteFolderIndex.normalize(path)
    do {
      let feature = try await previews.connectLibrary()
      let folder = try feature.makeIndex(source: source, path: path)
      do {
        _ = try await folder.load(path)
        try Task.checkCancellation()
        return await openPrepared(HostLocation(id: "", source: source, path: path), tree: folder, file: nil)
      } catch let failure as HostError where failure.sessionFailure == nil && failure.resolvedFolder != nil {
        // A link to a folder: the library opens at the folder it names, as Open Recent does.
        folder.stop()
        await openQuickLibrary(HostLocation(id: "", source: source, path: path))
        return remoteError
      } catch let failure as HostError where failure.sessionFailure == nil && path != "/" {
        folder.stop()
        // Not a folder: perhaps a file in one.
        let parent = (path as NSString).deletingLastPathComponent
        let enclosing = try feature.makeIndex(source: source, path: parent)
        let listing: ScanResult
        do { listing = try await enclosing.load(enclosing.rootPath) } catch { enclosing.stop(); throw failure }
        let name = (path as NSString).lastPathComponent
        guard let file = listing.files.first(where: { $0.name == name }) else { enclosing.stop(); throw failure }
        try Task.checkCancellation()
        return await openPrepared(HostLocation(id: "", source: source, path: enclosing.rootPath), tree: enclosing,
                                  file: file.relativePath)
      } catch { folder.stop(); throw error }
    } catch is CancellationError {
      return nil
    } catch {
      return error.localizedDescription
    }
  }

  /// Opens a location whose listing the sheet has already had, then shows `file` in it.
  private func openPrepared(_ location: HostLocation, tree: RemoteFolderIndex, file: String?) async -> String? {
    guard !isClosing, !isFileOperation else { tree.stop(); return nil }
    await openRemote(location.source, path: location.path, focus: [], preserveSelection: false, browseFolder: false,
                     resolveSelectedFolder: true, newRoot: true, prepared: tree)
    if remoteFolders !== tree { tree.stop() }
    if let error = remoteError { return error }
    if let file { await openRecentFile(.remote(location), path: file, opening: false) }
    return nil
  }

  func openQuickLibrary(_ location: HostLocation) async {
    await openRemote(location.source, path: location.path, focus: [], preserveSelection: false,
                     browseFolder: false, resolveSelectedFolder: true, newRoot: true)
  }

  private func openRemote(_ source: HostSource, path: String, focus: [String], preserveSelection: Bool,
                          browseFolder: Bool, resolveSelectedFolder: Bool, newRoot: Bool = false,
                          prepared: RemoteFolderIndex? = nil) async {
    guard !isClosing, !isFileOperation, showsRemoteFolders, RemoteFileRules.validSource(source), RemoteFileRules.validPath(path) else { return }
    let feature: ReaderRemoteLibraryFeature
    do { feature = try await previews.connectLibrary() }
    catch { remoteError = error.localizedDescription; return }
    guard !isClosing, showsRemoteFolders else { return }
    showsOpenChooser = false
    startPageCoversLibrary = false
    let path = "/" + path.pathParts().joined(separator: "/")
    let previousID = preserveSelection ? selectionID : nil
    let previousBatch = preserveSelection ? batchSelection.ids : []
    let token = endScan()
    // The old tree retires in the background: a listing stuck in the file system must not hold this open.
    localFolders?.stop()
    await previews.retireSelection()
    guard scanGeneration == token, !isClosing, feature.isActive else { return }
    previews.library.closeLocalRoot()
    localFolders = nil; localTreeSubscription = nil
    if scanIndex.rootID != nil { scanIndex.reset(rootID: nil); libraryScan = LibraryScanStatus(); wholeScanRootID = nil }
    clearSelection()
    remoteSource = source; remotePath = path; remoteError = nil
    // A location opened anew, not a folder chosen in it, starts Back again, as the Remote Files window did.
    if newRoot { backLibrary = nil }
    if (newRoot && remoteFolders?.rootPath != path) || remoteFolders?.source != source || !(remoteFolders.map { feature.owns($0) && (RemoteFolderIndex.contains(path, in: $0.rootPath) || RemoteFolderIndex.contains($0.rootPath, in: path)) } ?? false) {
      cancelPendingDeletion()
      remoteFolders?.stop()
      let tree: RemoteFolderIndex
      if let prepared, prepared.source == source, prepared.rootPath == path { tree = prepared }
      else {
        do { tree = try feature.makeIndex(source: source, path: path) }
        catch { remoteError = error.localizedDescription; return }
      }
      endSearchForNewLibrary()
      remoteFolders = tree
      remoteTreeSubscription = tree.objectWillChange.sink { [weak self] _ in
        self?.objectWillChange.send()
        // A folder listed in the tree widens a search; the search reads the listings once the change has landed.
        self?.search.filesChanged()
        // Folders the tree lists as they are expanded get their baselines once the change has landed.
        DispatchQueue.main.async { self?.recordRemoteBaselines() }
      }
      remoteIncludesSubfolders = false
    }
    guard let tree = remoteFolders else { return }
    tree.reveal(path)
    tree.setExpanded(path, true)
    if preserveSelection { tree.invalidate(path) }
    rootURL = nil; rootName = source.name; rootUnavailable = false
    let rootID = RelayRemoteClient.rootID(source.id)
    activeRootID = rootID
    photos = []; rootFolder = nil; selectedFolderPath = path
    if !preserveSelection && !browseFolder { filter = .all; fileTypeFilter = .all }
    if browseFolder && filter == .archive { filter = .all }
    await settlePreferences()
    guard scanGeneration == token, !isClosing, feature.isActive else { return }
    // Choosing a folder keeps the current mode; opening a location uses the one remembered for it.
    viewMode = browseFolder ? viewMode : previews.preferences.value.layout(for: rootID)
    folderIsSelected = focus.isEmpty
    isFocusMode = false; isScanning = true
    loadFavorites(rootID: rootID)
    loadChangeState(rootID: rootID)
    let listed = ContinuousClock.now
    let task = Task { try await tree.load(path) }
    remoteTask = task
    do {
      let result = try await task.value
      guard scanGeneration == token, !Task.isCancelled else { return }
      if search.isActive { search.setQuery(search.query, provider: currentSearchProvider()) }
      photos = result.files; rootFolder = result.rootFolder; isScanning = false
      shownLocation = .remote(source, path)
      ReaderLog.library.notice("""
        Remote folder open: \(ReaderLog.milliseconds(listed.duration(to: .now)), privacy: .public) ms, \
        \(result.rootFolder.children.count, privacy: .public) folders, \(result.files.count, privacy: .public) files
        """)
      recordListing(folder: path, files: result.files)
      if isLimitedHost, noticedLimitedHosts.insert(source.id).inserted { showNotice(Self.limitedHostNotice) }
      // Opening a folder, not refreshing it or moving to another folder of the library, goes into RelayBar's one
      // history, once.
      if !preserveSelection, !browseFolder {
        _ = try? presentation.task { await feature.recordOpen(source: source, path: path) }
      }
      let focused = photos.filter { focus.contains($0.name) || $0.companions.contains { focus.contains($0.url.lastPathComponent) } }
      selectionID = focused.first?.id ?? previousID
      batchSelection.update(ids: focused.isEmpty ? previousBatch : Set(focused.map(\.id)), currentID: selectionID)
      ensureValidSelection(reload: true)
      if remoteIncludesSubfolders { startRemoteScan() }
    } catch {
      guard scanGeneration == token else { return }
      if resolveSelectedFolder, let failure = error as? HostError, failure.sessionFailure == nil,
         let target = failure.resolvedFolder, target != path, RemoteFileRules.validPath(target) {
        // Retry the chosen library once. All later reads and actions use the physical root.
        await openRemote(source, path: target, focus: focus, preserveSelection: false, browseFolder: false,
                         resolveSelectedFolder: false)
      } else {
        isScanning = false; remoteError = error.localizedDescription
      }
    }
  }

  public func remoteParent() {
    guard let source = remoteSource, remotePath != "/" else { return }
    let parent = (remotePath as NSString).deletingLastPathComponent
    _ = try? presentation.task { [self] in await openRemote(source, path: parent.isEmpty ? "/" : parent, browseFolder: true) }
  }
  public func setRemoteFolderExpanded(_ path: String, _ expand: Bool) {
    guard !isClosing, !isFileOperation, let tree = remoteFolders else { return }
    tree.setExpanded(path, expand)
    if expand { _ = try? presentation.task { _ = try? await tree.load(path) } }
  }
  /// Stop, or Escape in Icons mode: ends the Subfolders scan and keeps what it has found.
  public func stopSubfolderScan() {
    guard isScanningSubfolders else { return }
    if isRemote { cancelRemoteScan() } else { endLocalScan(.stopped) }
    subfolderScanIssue = "Stopped. Showing folders loaded so far."
  }
  private func cancelRemoteScan() {
    remoteScanTask?.cancel(); remoteScanTask = nil; remoteScanGeneration = UUID()
    isScanningSubfolders = false; subfolderScanIssue = nil; scannedFolderCount = 0
  }
  private func startRemoteScan() {
    guard !isClosing, let tree = remoteFolders, remoteIncludesSubfolders, !isScanning,
          let feature = previews.remoteLibrary.feature, feature.isActive else { return }
    cancelRemoteScan()
    let token = UUID(); remoteScanGeneration = token
    let path = remotePath
    isScanningSubfolders = true
    remoteScanTask = Task { [weak self] in
      do {
        try await feature.scan(tree, path: path) { [weak self] snapshot in
          guard let self, self.remoteScanGeneration == token else { return }
          let wasEmpty = self.photos.isEmpty
          self.photos = snapshot.files
          self.scannedFolderCount = snapshot.folders
          let issues = snapshot.issues + [Self.skippedNotice(snapshot.skipped)].compactMap { $0 }
          self.subfolderScanIssue = issues.isEmpty ? nil : issues.joined(separator: "\n")
          self.isScanningSubfolders = !snapshot.finished
          if wasEmpty && self.selectionID == nil { self.ensureValidSelection(reload: false) }
        }
      } catch {
        guard let self, self.remoteScanGeneration == token else { return }
        self.isScanningSubfolders = false
        if !(error is CancellationError) { self.subfolderScanIssue = error.localizedDescription }
      }
    }
  }
  private func remoteWasWithdrawn(_ message: String) {
    cancelPendingDeletion()
    remoteLocations = []; remoteHosts = []; remoteCatalogError = message
    guard isRemote else { return }
    endSearchForNewLibrary()
    endScan(); remoteFolders?.cancelAll()
    metadataTask?.cancel(); originalTask?.cancel(); originalPreview = nil; isLoadingOriginal = false
    remoteError = message
    // Keep the last listing and rendered document; new reads/actions require fresh capabilities.
  }

  private func resetRemoteSession() {
    cancelPendingDeletion()
    cancelRemoteScan(); remoteTask?.cancel(); remoteFolders?.stop()
    remoteTreeSubscription = nil; remoteFolders = nil
    remoteSource = nil; remotePath = ""; remoteError = nil; remoteIncludesSubfolders = false
  }
  public func locateRoot() { presentFolderPanel(relocating: activeRootID) }

  private func presentFolderPanel(relocating id: UUID?) {
    guard id == nil ? canChooseLocalFolder : canOpenLocalFolder else { return }
    let panel = NSOpenPanel()
    panel.title = id == nil ? "Choose a folder" : "Locate \(rootName)"
    panel.message = id == nil ? ""
      : "Choose this folder’s current location to keep its pins."
    panel.prompt = id == nil ? "Choose Folder" : "Use This Folder"
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.resolvesAliases = true
    panel.allowedContentTypes = [.folder]
    guard runFolderPanel(panel) == .OK, let url = chosenFolder(panel) else { return }
    _ = try? presentation.task { [self] in
      await librarySettled()
      guard canOpenLocalFolder else {
        if !isClosing { errorMessage = "Could not open the folder: the library is not available." }
        return
      }
      await openRoot(url, replacingRootID: id)
    }
  }

  public func openRoot(_ url: URL, replacingRootID: UUID? = nil) async {
    guard !isClosing, !isFileOperation, previews.library.canScan, let catalog = previews.library.catalog else { return }
    startPageCoversLibrary = false
    do {
      let location = try catalog.open(url, replacing: replacingRootID)
      reloadRecents()
      await activate(url: location.url, record: location.root)
    } catch { errorMessage = "Could not open the folder: \(error.localizedDescription)" }
  }

  public func openRecent(_ id: UUID) async {
    guard !isClosing, !isFileOperation, previews.library.canScan, let catalog = previews.library.catalog,
          let record = try? catalog.record(id) else { return }
    showsOpenChooser = false
    startPageCoversLibrary = false
    do {
      let location = try catalog.recent(id)
      await activate(url: location.url, record: location.root)
      reloadRecents()
    } catch { makeUnavailable(record: record) }
  }

  public func removeRecent(_ id: UUID) {
    guard !isClosing, let catalog = previews.library.catalog else { return }
    do { try catalog.hide(id); reloadRecents()
      try previews.preferences.store.update { $0.recentFiles[id.uuidString] = nil } }
    catch { errorMessage = error.localizedDescription }
  }

  public func selectFolder(_ relativePath: String) {
    guard !isClosing, !isFileOperation else { return }
    if let source = remoteSource {
      _ = try? presentation.task { [self] in await openRemote(source, path: relativePath, browseFolder: true) }
      return
    }
    if filter == .archive { filter = .all }
    showsOpenChooser = false
    selectedFolderPath = relativePath
    folderIsSelected = true
    isFocusMode = false
    batchSelection.replace(with: nil)
    selectionID = nil
    previews.clearPlayback()
    ensureValidSelection(reload: true)
    if let localFolders {
      if localFolders.results[relativePath] != nil, let id = activeRootID { shownLocation = .local(id, relativePath) }
      _ = try? presentation.task { [weak self] in
        guard let result = try? await localFolders.load(relativePath) else { return }
        guard let self, !isClosing, self.localFolders === localFolders,
              selectedFolderPath == relativePath else { return }
        installDirectory(relativePath, result)
        if let id = activeRootID { shownLocation = .local(id, relativePath) }
        if selectionID == nil { ensureValidSelection(reload: false) }
      }
    }
    // A folder no scan has listed, such as one the scan skipped, is scanned on its own when Subfolders needs it.
    scanIfNeeded()
  }
  public func files(in path: String) -> [PhotoItem] {
    if let remoteFolders {
      let files = remoteFolders.files(at: path)
      return displayed(deletionHidden.isEmpty ? files : files.filter { !isHiddenForDeletion($0) })
    }
    if let listed = localFolders?.results[path]?.files { return displayed(listed) }
    let photos = photos
    return displayed((photoIndex.byFolder[path] ?? []).map { photos[$0] })
  }
  public func selectFile(_ photo: PhotoItem, keepingSelection: Bool = false) {
    guard !isClosing, !isFileOperation else { return }
    folderIsSelected = false
    if filter == .archive && photo.archiveID == nil { filter = .all }
    if !fileTypeFilter.includes(photo.format) { fileTypeFilter = .all }
    if photo.companionOwnerID != nil, !showsSidecarFiles { showsSidecarFiles = true }
    if (filter == .favorites && !isFavorite(photo)) || (filter == .notFavorited && isFavorite(photo)) { filter = .all }
    selectedFolderPath = photo.folderRelativePath
    if isRemote { remotePath = photo.folderRelativePath }
    if self.photo(withID: photo.id) == nil {
      photos.append(photo)
      // A scan that lists this folder later replaces this one entry rather than adding the file twice.
      if !isRemote, localFolders?.results[photo.folderRelativePath] == nil { looseFolders.insert(photo.folderRelativePath) }
    }
    if keepingSelection { batchSelection.preview(photo.id, keepingSelection: true) }
    else { batchSelection.replace(with: photo.id) }
    preview(photo)
  }
  public func openDocumentLink(_ relative: String) {
    let generation = scanGeneration
    _ = try? presentation.task { [self] in
      do {
        let path = try DocumentResources.normalized(relative)
        let item: PhotoItem?
        if let tree = remoteFolders {
          let full = (tree.rootPath == "/" ? "" : tree.rootPath) + "/" + path
          let parent = (full as NSString).deletingLastPathComponent
          tree.reveal(parent); tree.setExpanded(parent, true)
          item = try await tree.load(parent).files.first { $0.relativePath == full }
        } else if let tree = localFolders {
          let parent = (path as NSString).deletingLastPathComponent
          tree.reveal(parent)
          item = try await tree.load(parent).files.first { $0.relativePath == path }
        } else { item = nil }
        guard !isClosing, scanGeneration == generation else { return }
        if let item { selectFile(item) } else { refuseLink(ReaderLinkNotice.missing(relative)) }
      } catch { if !isClosing, scanGeneration == generation { errorMessage = error.localizedDescription } }
    }
  }
  /// A link the reader will not open says so in a notice, as the Remote Files window's alert did (Task 109).
  public func refuseLink(_ message: String) { showNotice(message) }
  public var documentLocation: DocumentLocation? {
    if let photo = selectedPhoto, photo.archiveID != nil {
      if let remote = photo.remote { return .remote(remote.source, (remote.entry.path as NSString).deletingLastPathComponent) }
      return .local(photo.url.deletingLastPathComponent())
    }
    if let source = remoteSource { return .remote(source, remoteFolders?.rootPath ?? remotePath) }
    return rootURL.map { .local($0) }
  }
  public func documentPath(_ photo: PhotoItem) -> String {
    if photo.archiveID != nil { return photo.name }
    guard isRemote else { return photo.relativePath }
    return Self.documentPath(remote: photo.relativePath, root: remoteFolders?.rootPath ?? remotePath)
  }
  /// A remote file's path below `root`, cut by byte so a name that starts with a combining mark stays that name.
  nonisolated static func documentPath(remote path: String, root: String) -> String {
    path.droppingPathPrefix(root == "/" ? "/" : root + "/")
  }
  public func setViewMode(_ mode: ReaderViewMode) {
    guard !isFileOperation, mode != viewMode else { return }
    viewMode = mode; rememberLayout(); isFocusMode = false
    if let photo = selectedPhoto { prepareSelection(photo) }
    // Entering Icons mode with Subfolders on scans the library again, as before; it no longer holds the window.
    if mode == .contactSheet { scanIfNeeded(force: true) }
  }
  /// One folder's listing replaces that folder's entries; the rest of `photos` is neither searched again nor sorted.
  func installDirectory(_ path: String, _ result: ScanResult) {
    let stage = ReaderStage.start()
    defer { ReaderStage.end("directory", stage) }
    guard !isFileOperation else { return }
    let old = selectedPhoto
    var next = photos
    if photoIndex.byFolder[path]?.isEmpty == false { next.removeAll { $0.folderRelativePath == path && $0.archiveID == nil } }
    next += result.files
    photos = next
    staleScanFolders.remove(path); looseFolders.remove(path)
    if let old, old.folderRelativePath == path {
      if let updated = result.files.first(where: { $0.id == old.id }) {
        selectionMissing = false; missingPreview = nil
        if old.contentID != updated.contentID { prepareSelection(updated) }
      } else { missingPreview = old; selectionMissing = true }
    }
    recordListing(folder: path, files: result.files)
  }
  public func setFilter(_ newFilter: PhotoFilter) {
    guard !isClosing, !isFileOperation, availableFilters.contains(newFilter) else { return }
    if newFilter == .archive, !canShowArchive { return }
    let wasCollection = filter == .archive
    filter = newFilter
    if isRemote {
      if newFilter == .archive { _ = try? presentation.task { [self] in await loadRemoteArchive() }; return }
      if wasCollection, let source = remoteSource {
        let path = remotePath
        _ = try? presentation.task { [self] in
          await openRemote(source, path: path, focus: [], preserveSelection: false, browseFolder: false, resolveSelectedFolder: false)
          guard !isClosing, remoteSource == source, remotePath == path else { return }
          filter = newFilter; ensureValidSelection(reload: true)
        }
        return
      }
    }
    if newFilter == .archive { selectedFolderPath = "" }
    if newFilter == .archive, !isRemote, let rootURL, let activeRootID, let feature = previews.files.archive {
      _ = try? presentation.task { [self] in
        do {
          let archived = try await feature.load(root: rootURL, rootID: activeRootID)
          guard !isClosing, self.activeRootID == activeRootID, filter == .archive else { return }
          photos.removeAll { $0.archiveID != nil }; photos += archived.photos
          ensureValidSelection(reload: true)
        } catch { if !isClosing, !(error is CancellationError) { errorMessage = error.localizedDescription } }
      }
    }
    batchSelection.replace(with: nil)
    selectionID = nil
    previews.clearPlayback()
    ensureValidSelection(reload: true)
    if wasCollection { scanIfNeeded() }
  }
  public var hasFileFilters: Bool {
    fileTypeFilter != .all || (filter != .all && filter != .archive)
  }
  public var folderFileCount: Int {
    if let folderFileCountCache { return folderFileCountCache }
    let count = PhotoQuery.visiblePhotos(in: listedPhotos, folderRelativePath: selectedFolderPath,
      filter: filter == .archive ? .archive : .all, favorites: [], includeSubfolders: includesSubfolders,
      includeCompanions: showsSidecarFiles, onThisMac: !isRemote).count
    folderFileCountCache = count
    return count
  }
  /// True only while the folder on show is being listed and nothing of it is shown yet: never for the Subfolders
  /// scan, and never while a listing already on show is read again.
  public var isReadingFolder: Bool {
    if isScanning { return true }
    if let remoteFolders { return remoteFolders.loading.contains(selectedFolderPath) }
    guard let localFolders else { return false }
    return localFolders.loading.contains(selectedFolderPath) && localFolders.results[selectedFolderPath] == nil
  }
  public var folderReadError: String? {
    guard filter != .archive else { return nil }
    return remoteError ?? remoteFolders?.nodes[selectedFolderPath]?.error ?? localFolders?.errors[selectedFolderPath]
  }
  public func retrySelectedFolder() {
    guard !isClosing, !isFileOperation else { return }
    if isRemote { refresh(); return }
    guard let tree = localFolders else { return }
    let path = selectedFolderPath
    _ = try? presentation.task { [weak self] in
      guard let result = try? await tree.load(path, force: true), let self,
            !isClosing, localFolders === tree, selectedFolderPath == path else { return }
      installDirectory(path, result); ensureValidSelection(reload: true)
    }
  }
  public var fileFilterLabel: String {
    fileTypeFilter.rawValue + (filter == .favorites || filter == .notFavorited ? " · \(filter.title)" : "")
  }
  public var folderContainsSubfolders: Bool {
    if let remoteFolders { return !(remoteFolders.nodes[selectedFolderPath]?.children.isEmpty ?? true) }
    return !(localFolders?.results[selectedFolderPath]?.rootFolder.children.isEmpty ?? true)
  }
  public func setFileTypeFilter(_ value: FileTypeFilter) {
    guard !isClosing, !isFileOperation, value != fileTypeFilter else { return }
    fileTypeFilter = value
    batchSelection.replace(with: nil)
    ensureValidSelection(reload: false)
  }
  public func clearFileFilters() {
    guard !isClosing, !isFileOperation else { return }
    fileTypeFilter = .all
    if filter != .archive { filter = .all }
    batchSelection.replace(with: nil)
    ensureValidSelection(reload: false)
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
    search.setQuery(query, provider: currentSearchProvider(), remote: isRemote)
    if starting, !isRemote { requestLibraryScan() }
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
    openSearchFile(id: hit.id, folder: hit.photo.folderRelativePath, fallback: hit.photo)
  }

  /// `missing` stands for a file that may have gone: when the folder's listing lacks it, the reader says so.
  func openSearchFile(id: PhotoItem.ID, folder: String, fallback: PhotoItem? = nil, missing: PhotoItem? = nil) {
    guard !isClosing, !isFileOperation else { return }
    let token = UUID()
    resultToken = token
    openedSearchResult = id
    if let tree = localFolders, tree.results[folder] != nil {
      tree.reveal(folder)
      if let file = tree.results[folder]?.files.first(where: { $0.id == id }).map(displayed) ?? fallback { showFile(file, keepingSelection: isSelecting) }
      else if let missing { showMissingFile(missing) }
      return
    }
    let generation = scanGeneration
    _ = try? presentation.task { [self] in
      var item = fallback
      if let tree = remoteFolders {
        tree.reveal(folder); tree.setExpanded(folder, true)
        // A recently read file may be several levels below a freshly opened remote root.
        // List the intervening folders so their child rows exist in the outline.
        if missing != nil {
          var ancestor = tree.rootPath
          for part in folder.droppingPathPrefix(ancestor).pathParts().dropLast() {
            ancestor = (ancestor as NSString).appendingPathComponent(part)
            guard resultToken == token, scanGeneration == generation else { return }
            _ = try? await tree.load(ancestor)
          }
        }
        if let listed = try? await tree.load(folder).files.first(where: { $0.id == id }) { item = displayed(listed) }
      } else if let tree = localFolders {
        tree.reveal(folder)
        // The folder and the folders above it, so the tree can show the file; the tree's own limit is left room.
        var path = "", paths = [""]
        for part in folder.pathParts() { path = path.isEmpty ? part : path + "/" + part; paths.append(path) }
        for path in paths where tree.results[path] == nil && tree.results.count < 60 { _ = try? await tree.load(path) }
        if let listed = tree.results[folder]?.files.first(where: { $0.id == id }) { item = displayed(listed) }
      }
      guard !isClosing, resultToken == token, scanGeneration == generation else { return }
      guard let item else { if let missing { showMissingFile(missing) }; return }
      showFile(item, keepingSelection: isSelecting)
    }
  }
  /// The reader's existing "File missing" state for a file its folder no longer lists.
  private func showMissingFile(_ item: PhotoItem) {
    guard !isClosing, !isFileOperation else { return }
    if viewMode != .inspect {
      viewMode = .inspect
      rememberLayout()
      isFocusMode = false
    }
    folderIsSelected = false
    previews.clearPlayback()
    metadataTask?.cancel()
    metadata = ImageMetadata()
    missingPreview = item
    batchSelection.replace(with: item.id)
    selectionID = item.id
    selectionMissing = true
  }
  /// The line above the results: their count, "Searching…" with the files covered while the scan or the reading is
  /// still running, or "No results"; then any notice about what was not searched; and, when more results exist than
  /// the list shows, the line under it.
  public var searchSummary: SearchSummary {
    let state = search.state, count = searchResultCount
    let results = count == 1 ? "1 result" : "\(count.formatted()) results"
    let growing = isRemote ? isScanningSubfolders : libraryScan.isScanning && libraryScan.rootID == activeRootID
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
    if isRemote {
      if remoteFolders?.reviewLibrary != nil, let notice = state.progress.notice { notices.append(notice) }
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
  public var searchRootLabel: String {
    guard let remoteFolders else { return rootName }
    return remoteFolders.rootPath == "/" ? "/" : (remoteFolders.rootPath as NSString).lastPathComponent
  }
  /// While a search is active and the file on show is one of its text matches: the query's words and the line of
  /// the file's first match, for the document view to mark and scroll to. Nil otherwise.
  public var searchMarks: SearchMarks? {
    guard search.isActive, let id = selectionID, let hit = search.textHit(id), case .text(_, let line) = hit.match else { return nil }
    return SearchMarks(words: search.query.split(whereSeparator: \.isWhitespace).map(String.init), line: line)
  }
  public func select(_ photo: PhotoItem) {
    guard !isFileOperation, visiblePhotos.contains(where: { $0.id == photo.id }) else { return }
    folderIsSelected = false
    batchSelection.preview(photo.id, keepingSelection: isSelecting)
    preview(photo)
  }

  public func updateGridSelection(_ ids: Set<String>, currentID: String?) {
    guard !isFileOperation else { return }
    folderIsSelected = false
    let available = Set(visiblePhotos.map(\.id))
    batchSelection.update(ids: ids.intersection(available), currentID: currentID.flatMap { available.contains($0) ? $0 : nil }, keepingPreview: isSelecting)
    if let photo = visiblePhotos.first(where: { $0.id == batchSelection.currentID }) { preview(photo) }
    else { clearSelection() }
  }

  public func toggleSelectMode() {
    guard !isFileOperation else { return }
    isSelecting.toggle()
    if isSelecting { batchSelection.update(ids: [], currentID: selectionID, keepingPreview: true) }
    else { batchSelection.replace(with: selectionID) }
  }

  public func toggleCurrentSelection() {
    guard isSelecting, hasAvailableSelection, let selectionID else { return }
    var ids = batchSelection.ids
    if !ids.insert(selectionID).inserted { ids.remove(selectionID) }
    batchSelection.update(ids: ids, currentID: selectionID, keepingPreview: true)
  }

  private func preview(_ photo: PhotoItem) {
    let changed = selectionID != photo.id
    selectionID = photo.id
    selectionMissing = photo.remote == nil && !FileManager.default.isReadableFile(atPath: photo.url.path)
    if selectionMissing {
      previews.clearPlayback()
      metadataTask?.cancel()
      metadata = ImageMetadata()
      return
    }
    if changed || metadata.identity.isEmpty || (photo.format.isVideo && playback.player == nil && !playback.isPreparing) { prepareSelection(photo) }
  }
  public func navigate(by offset: Int) {
    let items = visiblePhotos
    guard !items.isEmpty, !rootUnavailable, !isScanning, !isFileOperation else { return }
    folderIsSelected = false
    let index = selectionID.flatMap { id in items.firstIndex { $0.id == id } } ?? (offset > 0 ? -1 : 0)
    let next = items[(index + offset % items.count + items.count) % items.count]
    if viewMode == .inspect, search.isActive, let hit = searchResults.first(where: { $0.id == next.id }) {
      openSearchResult(hit)
      return
    }
    batchSelection.preview(next.id, keepingSelection: isSelecting)
    preview(next)
  }

  public func toggleFavorite() {
    guard canFavorite, let feature = previews.library.favorites else { return }
    let targets = favoritePhotos
    let previousOrder = visiblePhotos.map(\.id)
    let previousID = selectionID
    let value = !allActionPhotosFavorite
    do {
      try feature.set(targets, favorite: value)
      if value { favorites.formUnion(targets.map(\.favoriteID)) }
      else { favorites.subtract(targets.map(\.favoriteID)) }
      if targets.count == 1, let previousID, let index = previousOrder.firstIndex(of: previousID) {
        let remaining = Dictionary(uniqueKeysWithValues: visiblePhotos.map { ($0.id, $0) })
        let nextID = (Array(previousOrder.dropFirst(index + 1)) + Array(previousOrder.prefix(index)))
          .first { remaining[$0] != nil } ?? (remaining[previousID] == nil ? nil : previousID)
        if let nextID, let next = remaining[nextID] {
          if isSelecting {
            batchSelection.update(ids: batchSelection.ids.intersection(remaining.keys), currentID: nextID, keepingPreview: true)
          } else { batchSelection.replace(with: nextID) }
          preview(next)
        } else { clearSelection() }
      } else { ensureValidSelection(reload: false) }
    } catch { errorMessage = "Could not save pin: \(error.localizedDescription)" }
  }
  public func isFavorite(_ photo: PhotoItem) -> Bool { favorites.contains(photo.favoriteID) }

  public func toggleContactSheet() {
    guard !isFileOperation, !visiblePhotos.isEmpty else { return }
    if viewMode == .inspect {
      previews.clearPlayback()
      viewMode = .contactSheet
      rememberLayout()
      isFocusMode = false
      if let photo = selectedPhoto, photo.remote != nil && photo.format.isVideo { previews.preparePlayback(photo) }
    } else {
      guard selectedPhoto != nil else { return }
      viewMode = .inspect
      rememberLayout()
      if let selectedPhoto { prepareSelection(selectedPhoto) }
    }
  }
  public func inspect(_ photo: PhotoItem) {
    guard !isFileOperation else { return }
    if search.isActive, let hit = searchResults.first(where: { $0.id == photo.id }) {
      openSearchResult(hit)
      return
    }
    viewMode = .inspect
    rememberLayout()
    preview(photo)
    if photo.format.isVideo && playback.player == nil { prepareSelection(photo) }
  }
  public func openViewer() {
    guard canInspect else { return }
    if viewMode == .contactSheet, let selectedPhoto {
      if search.isActive { inspect(selectedPhoto) }
      else {
        viewMode = .inspect
        rememberLayout()
        prepareSelection(selectedPhoto)
      }
    }
  }
  public func escape() {
    if viewMode == .contactSheet && isScanningSubfolders { stopSubfolderScan(); return }
    if let window = window(), window.styleMask.contains(.fullScreen) {
      window.toggleFullScreen(nil)
      isFocusMode = false
    } else if isFocusMode { isFocusMode = false }
    else if viewMode == .inspect { toggleContactSheet() }
  }
  /// The window entered or left full screen, by any means; leaving it ends the full-screen viewer.
  public func fullScreenDidChange(_ isFullScreen: Bool) {
    if !isFullScreen, isFocusMode { isFocusMode = false }
  }
  /// Brings the search field into view, leaving the full-screen viewer and showing the folders column, then
  /// gives it the focus once it exists.
  public var showsSearchableDocument: Bool {
    let findsText = switch selectedPhoto?.format.viewer {
    case .page, .pdf: true
    case .image, .video, nil: false
    }
    return viewMode == .inspect && findsText && !selectionMissing &&
      !isReadingFolder && folderReadError == nil && remoteError == nil && isSearchAvailable
  }

  public func revealFind() {
    guard showsSearchableDocument else { revealSearch(); return }
    // Letters typed before the field has the focus, as while the viewer leaves full screen, are held for it.
    findTypeAhead.begin(in: window())
    _ = revealSearchColumn()
    documentRenderer.find.open()
  }
  /// Holds letters typed after Find… until the find field has the focus.
  public let findTypeAhead = FieldTypeAhead(field: TypingGuard.findFieldIdentifier)

  public func revealSearch() {
    guard isSearchAvailable else { return }
    guard revealSearchColumn() else { focusSearch(); return }
    // A field made after a request does not answer it, so the request waits for the column to be drawn.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.focusSearch() }
  }

  private func revealSearchColumn() -> Bool {
    let hidden = isFocusMode || showsFolderOutline == false
    if isFocusMode {
      if let window = window(), window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
      isFocusMode = false
    }
    if showsFolderOutline == false { showsFolderOutline = true }
    return hidden
  }
  public func toggleFullScreen() {
    guard canInspect, let window = window() else { return }
    if window.styleMask.contains(.fullScreen) {
      isFocusMode = false
    } else {
      if viewMode == .contactSheet, let selectedPhoto { inspect(selectedPhoto) }
      beginFocusMode(watching: window)
    }
    window.toggleFullScreen(nil)
  }
  /// The full-screen viewer lasts only while its window is full screen: it ends when the window leaves full
  /// screen however that happens, closes, or has not entered full screen within `focusEntryTimeout`.
  func beginFocusMode(watching window: NSWindow) {
    endFocusWatch()
    isFocusMode = true
    let token = UUID()
    focusToken = token
    let center = NotificationCenter.default
    let end: @Sendable (Notification) -> Void = { [weak self] _ in
      MainActor.assumeIsolated { self?.endFocusMode(token) }
    }
    focusObservers.append(center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: nil, using: end))
    focusObservers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: nil, using: end))
    focusObservers.append(center.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: window, queue: nil) { [weak self] _ in
      MainActor.assumeIsolated { if self?.focusToken == token { self?.focusEntered = true } }
    })
    focusEntered = window.styleMask.contains(.fullScreen)
    DispatchQueue.main.asyncAfter(deadline: .now() + focusEntryTimeout) { [weak self, weak window] in
      guard let self, focusToken == token, !focusEntered, window?.styleMask.contains(.fullScreen) != true else { return }
      endFocusMode(token)
    }
  }
  private func endFocusMode(_ token: UUID) {
    guard focusToken == token else { return }
    isFocusMode = false
    endFocusWatch()
  }
  private func endFocusWatch() {
    focusObservers.forEach(NotificationCenter.default.removeObserver)
    focusObservers = []
    focusToken = nil
  }
  private var focusObservers: [NSObjectProtocol] = []
  private var focusToken: UUID?
  private var focusEntered = false
  /// How long the window may take to enter full screen before the viewer gives up; tests shorten it.
  var focusEntryTimeout: TimeInterval = 3
  public func togglePlayback() {
    guard hasAvailableSelection, viewMode == .inspect, selectedPhoto?.format.isVideo == true else { return }
    if playback.player == nil, let photo = selectedPhoto, photo.remote != nil, !playback.isPreparing {
      previews.preparePlayback(photo, downloadOriginal: true); return
    }
    playback.toggle()
  }

  public func loadOriginal() {
    guard let photo = selectedPhoto, photo.remote != nil, !isLoadingOriginal else { return }
    originalTask?.cancel(); isLoadingOriginal = true
    originalTask = try? presentation.task { [weak self] in
      guard let self, !isClosing else { return }
      do {
        let local = try await previews.media.resolveOriginal(photo)
        guard !Task.isCancelled, selectionID == photo.id else { return }
        originalPreview = local; isLoadingOriginal = false
      } catch {
        guard !Task.isCancelled else { return }
        isLoadingOriginal = false; errorMessage = error.localizedDescription
      }
    }
  }

  private func loadRemoteArchive() async {
    guard !isClosing, hasRemoteAuthority, let source = remoteSource, filter == .archive,
          let feature = previews.files.remoteArchive, feature.isActive else { return }
    let chosen = filter, path = remotePath
    let token = endScan()
    clearSelection(); photos = []; selectedFolderPath = ""; isScanning = true; remoteError = nil
    do {
      let value = try await feature.load(source: source, root: path)
      guard token == scanGeneration, filter == chosen else { return }
      photos = value; isScanning = false; ensureValidSelection(reload: true)
    } catch {
      guard token == scanGeneration else { return }
      isScanning = false; remoteError = error.localizedDescription
    }
  }

  private func remoteAction(_ action: String) async {
    guard isRemote, action == "delete" ? canDelete : canArchive else { return }
    await remoteAction(action, targets: actionPhotos, root: remotePath)
  }

  private func remoteAction(_ action: String, targets: [PhotoItem], root path: String) async {
    let source = remoteSource, tree = remoteFolders
    let oldOrder = visiblePhotos.map(\.id), oldCurrent = selectionID
    cancelRemoteScan()
    // Only Archive can be undone (by Restore); a remote Delete is permanent.
    if action == "archive" { holdOpened(targets) }
    beginFileOperation(action == "delete" ? "Deleting" : action == "restore" ? "Restoring" : "Archiving", total: targets.count, stopsPlayback: true)
    let result: RemoteMutationResult
    do {
      if action == "delete" {
        guard let feature = previews.files.remoteDelete else { isFileOperation = false; return }
        result = try await feature.delete(targets, root: path)
      } else {
        guard let feature = previews.files.remoteArchive else { isFileOperation = false; return }
        result = try await feature.apply(targets, root: path, restoring: action == "restore") { [weak self] in self?.setOperationProgress($0) }
      }
    } catch { isFileOperation = false; if !isClosing { errorMessage = error.localizedDescription }; return }
    isFileOperation = false
    let removedTargets = targets.filter { result.removed.contains($0.id) }
    if action == "delete" { forgetOpened(removedTargets) }
    guard !isClosing, remoteSource == source, remoteFolders === tree else { return }
    operationProgress = result.processed
    let removedPaths = Set(removedTargets.flatMap { $0.fileMembers.map(\.relativePath) })
    photos.removeAll { result.removed.contains($0.id) || removedPaths.contains($0.relativePath) }
    dropFromSearch(result.removed)
    tree?.remove(removedTargets)
    reconcileRemoval(oldOrder: oldOrder, oldCurrent: oldCurrent)
    let completed = result.removed.count
    showNotice("\(completed) \(action == "delete" ? "deleted" : action == "restore" ? "restored" : "archived")"
      + (operationProgress < targets.count ? " · \(targets.count - operationProgress) not processed" : ""))
    if action == "delete", completed > 0 {
      announce(completed == 1 && targets.count == 1 ? "Deleted \(targets[0].name)." : "Deleted \(completed) files.")
    }
    reportFailures(result.failures, "\(completed) \(action == "delete" ? "deleted" : "processed"); \(result.failures.count) failed.")
  }

  private func reconcileRemoval(oldOrder: [String], oldCurrent: String?) {
    let items = visiblePhotos, available = Set(items.map(\.id))
    batchSelection.reconcile(with: items.map(\.id))
    let nextID = MediaSelection.nextPreview(in: oldOrder, current: oldCurrent, removing: Set(oldOrder).subtracting(available))
    guard let next = items.first(where: { $0.id == nextID }) else { clearSelection(); return }
    batchSelection.preview(next.id, keepingSelection: isSelecting)
    preview(next)
  }

  public func refresh() {
    guard !isClosing else { return }
    invalidateQuickNames()
    if isRemote && search.isActive { search.restart() }
    let requestedGeneration = scanGeneration
    documentRevision += 1
    // Refresh, and Retry with it, is when a host found to have no Python 3 is asked again.
    let recheck: HostSource? = isLimitedHost ? remoteSource : nil
    let library = previews.remoteLibrary.feature
    let refreshesPage = switch selectedPhoto?.format.viewer {
    case .page, .pdf: true
    case .image, .video, nil: false
    }
    if refreshesPage, canRefresh, filter != .archive {
      let path = selectedFolderPath, rootID = activeRootID
      let remote = remoteFolders, local = localFolders
      // Icons mode with Subfolders on scans again too, so the incomplete-scan notice's Retry always retries.
      if remote == nil { scanIfNeeded(force: true) }
      _ = try? presentation.task { [self] in
        guard !isClosing, scanGeneration == requestedGeneration else { return }
        if let recheck { await library?.recheckHelper(recheck) }
        do {
          let result: ScanResult
          if let tree = remote { tree.invalidate(path); result = try await tree.load(path) }
          else if let tree = local { result = try await tree.load(path, force: true) }
          else { return }
          guard !isClosing, scanGeneration == requestedGeneration, activeRootID == rootID, selectedFolderPath == path else { return }
          installDirectory(path, result)
        } catch {
          if !isClosing, scanGeneration == requestedGeneration { errorMessage = error.localizedDescription }
        }
      }
      return
    }
    if let source = remoteSource, canRefresh {
      let path = remotePath, archived = filter == .archive
      _ = try? presentation.task { [self] in
        guard !isClosing, scanGeneration == requestedGeneration else { return }
        if let recheck { await library?.recheckHelper(recheck) }
        if archived { await loadRemoteArchive() }
        else { await openRemote(source, path: path, preserveSelection: true) }
      }
      return
    }
    refreshLocal()
  }

  /// Refresh on this Mac: the folder on show is listed again (the Archive while it is on show), and the Subfolders
  /// scan starts again when Icons mode needs it. The library is no longer rescanned when nothing needs it.
  private func refreshLocal() {
    let requestedGeneration = scanGeneration
    guard !isClosing, !isRemote, canRefresh, let rootURL, let rootID = activeRootID else { return }
    if !FileManager.default.isReadableFile(atPath: rootURL.path) {
      if let record = record(rootID) { makeUnavailable(record: record, url: rootURL) }
      return
    }
    let path = selectedFolderPath, tree = localFolders, archived = filter == .archive
    scanIfNeeded(force: true)
    _ = try? presentation.task { [self] in
      guard !isClosing, scanGeneration == requestedGeneration else { return }
      await previews.media.invalidate()
      guard !isClosing, scanGeneration == requestedGeneration, activeRootID == rootID else { return }
      if archived { await reloadArchive(rootURL: rootURL, rootID: rootID) }
      else if let tree, localFolders === tree { _ = try? await tree.load(path, force: true) }
      reloadRecents()
    }
  }

  /// After the reader moved files on this Mac: the folders it touched are listed again, through the tree, and the
  /// Archive is read again. The whole library is not rescanned; `rescan` starts the Subfolders scan again when one
  /// was interrupted, and a folder the tree could not list falls back to it.
  private func reloadAfterFileChange(_ folders: Set<String>, rootURL: URL, rootID: UUID, rescan: Bool) async {
    guard !isClosing, activeRootID == rootID else { return }
    var complete = true
    if let tree = localFolders {
      for path in folders.sorted() {
        do { _ = try await tree.load(path, force: true) } catch { complete = false }
        guard !isClosing, activeRootID == rootID, localFolders === tree else { return }
      }
    }
    await reloadArchive(rootURL: rootURL, rootID: rootID)
    if rescan || !complete { scanIfNeeded(force: true) }
  }
  private func reloadArchive(rootURL: URL, rootID: UUID) async {
    guard let feature = previews.files.archive,
          let archived = try? await feature.load(root: rootURL, rootID: rootID),
          !isClosing, activeRootID == rootID else { return }
    var next = photos
    next.removeAll { $0.archiveID != nil }
    // An interrupted grouped move can leave a member at its original location.
    let recovered = Set(archived.photos.flatMap(\.exportMembers).map(\.url))
    if !recovered.isEmpty { next.removeAll { recovered.contains($0.url) } }
    photos = next + archived.photos
    if !archived.warnings.isEmpty { errorMessage = archived.warnings.prefix(8).joined(separator: "\n\n") }
  }
  /// A file operation on this Mac ends a running Subfolders scan first, so a batch read before the change cannot
  /// put back what it moved. Returns whether one was running.
  private func endScanForFileChange() -> Bool {
    guard localScanTask != nil else { return false }
    endLocalScan(.stopped)
    return true
  }

  /// Revalidate access when returning from Finder; directory changes are handled by FSEvents.
  public func validateSourceAvailability() {
    guard !isScanning, !isFileOperation, let rootURL else { return }
    if !FileManager.default.isReadableFile(atPath: rootURL.path) {
      if let activeRootID, let record = record(activeRootID) { makeUnavailable(record: record, url: rootURL) }
    } else if let photo = selectedPhoto, !FileManager.default.isReadableFile(atPath: photo.url.path) {
      selectionMissing = true
      previews.clearPlayback()
      metadataTask?.cancel()
      metadata = ImageMetadata()
    }
  }

  public func deleteSelected() {
    guard canDelete else {
      if !isClosing, !isFileOperation, let reason = groupedActionHelp { showNotice(reason) }
      return
    }
    if isRemote { scheduleRemoteDeletion(); return }
    _ = try? presentation.task { [self] in await deleteSelection() }
  }

  /// Cancel on a video being fetched from a host: the copy stops and the poster offers Play original again, as the
  /// Remote Files window's Cancel did (Task 109).
  public func cancelVideoFetch() {
    guard playback.isPreparing, selectedPhoto?.remote != nil else { return }
    previews.clearPlayback()
  }

  // MARK: A row's actions

  /// A row in the tree acts on itself from its right-click menu and its accessibility actions, as a row of the Remote
  /// Files window did: it is shown first, then the action runs on it (Task 109).
  private var canActOnRow: Bool {
    !isClosing && !isFileOperation && !isExporting && !showsOpenChooser && !rootUnavailable && !isScanning
      && (!isRemote || hasRemoteAuthority)
  }
  public func canExport(_ photo: PhotoItem) -> Bool {
    canActOnRow && previews.files.canExport && photo.companionOwnerID == nil && (!isRemote || previews.files.canRemoteTransfer)
  }
  public func canDelete(_ photo: PhotoItem) -> Bool {
    canActOnRow && photo.companionOwnerID == nil && AssetCompanionNames.isPrimary(photo.name)
      && (isRemote ? previews.files.canRemoteDelete : previews.files.canTrash)
  }
  /// Export Exact Copy… on a row.
  public func exportFile(_ photo: PhotoItem) {
    guard canExport(photo) else { return }
    showFile(photo)
    exportSelected()
  }
  /// Move to Trash or Delete on a row.
  public func deleteFile(_ photo: PhotoItem) {
    guard canDelete(photo) else { return }
    showFile(photo)
    deleteSelected()
  }
  /// Whether a file has nothing to show in the reader, so opening it offers Export Exact Copy… instead. A notebook
  /// on show that Notebook Preview rendered has a page, as any page that renders does; one that reads as text is
  /// another file, as before Task 116.
  public func hasNoPreview(_ photo: PhotoItem) -> Bool {
    if exceedsViewingLimit(photo) { return true }
    // A PDF has its pages while PDF is on in Settings; off, it is another file with nothing to show, as before.
    if photo.format == .pdf { return !previews.showsPDF(photo) }
    guard photo.format == .file else { return false }
    guard let shown = documentRenderer.displayedDocument, let location = documentLocation else { return true }
    return !(shown.rendersStructured && shown.path == documentPath(photo) && shown.location == location)
  }

  /// A double click on a file: one with nothing to show offers Export Exact Copy…. Whether a notebook Notebook Preview
  /// may render has a page is known once its bytes are read, so the offer waits until its page is drawn or has failed.
  public func exportIfNoPreview(_ photo: PhotoItem) {
    guard decidedOnceShown(photo) else {
      if hasNoPreview(photo) { exportFile(photo) }
      return
    }
    Task { [weak self] in
      guard let self, await hasNoPreviewOnceShown(photo), selectedPhoto?.id == photo.id else { return }
      exportFile(photo)
    }
  }

  /// True for a notebook Notebook Preview may render: whether it has a page waits for its bytes.
  private func decidedOnceShown(_ photo: PhotoItem) -> Bool {
    photo.format == .file && !exceedsViewingLimit(photo) && previews.mayRenderStructured(photo) && documentLocation != nil
  }

  /// `hasNoPreview` once the file's page is drawn or has failed, waiting at most 10 seconds.
  public func hasNoPreviewOnceShown(_ photo: PhotoItem) async -> Bool {
    if decidedOnceShown(photo), let location = documentLocation {
      let renderer = documentRenderer, path = documentPath(photo)
      let deadline = ContinuousClock.now + .seconds(10)
      while !renderer.isShowing(path: path, location: location), !renderer.hasFailed(path: path, location: location),
            ContinuousClock.now < deadline {
        do { try await Task.sleep(for: .milliseconds(25)) } catch { break }
      }
    }
    return hasNoPreview(photo)
  }

  /// VoiceOver hears what a delete did, as it did in the Remote Files window. Tests replace it.
  public var announce: @MainActor (String) -> Void = { message in
    guard let window = NSApp?.mainWindow ?? NSApp?.keyWindow else { return }
    NSAccessibility.post(element: window, notification: .announcementRequested,
                         userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue])
  }

  // MARK: Remote Delete with Undo

  /// Remote items deleted but not yet sent to the host: one set for one library, sent when its wait ends.
  struct PendingDeletion {
    var items: [PhotoItem]
    let source: HostSource
    let tree: RemoteFolderIndex?
    let root: String
    var timer: Task<Void, Never>?
    var noticeID: UUID?
  }
  private var pendingDeletion: PendingDeletion?
  /// The ids and member paths of the items waiting to be deleted; every list leaves them out.
  @Published public private(set) var deletionHidden: Set<String> = [] { didSet { scopeChanged() } }
  /// How long a remote Delete waits with Undo before it reaches the host. Tests shorten it or replace the clock.
  var remoteDeletionDelay: Duration = .seconds(5)
  var deletionClock: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
  /// Edit ▸ Undo, ⌘Z, takes back a remote Delete while its notice with Undo is up (Task 109).
  public var canUndoPendingDeletion: Bool {
    guard !isClosing, let pending = pendingDeletion, let id = pending.noticeID else { return false }
    return notice?.id == id
  }
  public var undoPendingDeletionTitle: String { "Undo Delete \(pendingDeletion?.items.count ?? 0) Assets" }
  /// The items a remote Delete is waiting to send, in the order they were deleted.
  public var pendingDeletionItems: [PhotoItem] { pendingDeletion?.items ?? [] }
  private func isHiddenForDeletion(_ photo: PhotoItem) -> Bool {
    deletionHidden.contains(photo.id) || deletionHidden.contains(photo.relativePath)
  }
  private static func deletionKeys(_ items: [PhotoItem]) -> [String] {
    items.flatMap { [$0.id, $0.relativePath] + $0.fileMembers.map(\.relativePath) }
  }

  /// Remote Delete: the items leave the listing at once and the selection moves on as after a deletion. The notice
  /// offers Undo; only when `remoteDeletionDelay` passes without Undo does the batch delete run. Deleting more during
  /// the wait adds to the same set and starts the wait again.
  private func scheduleRemoteDeletion() {
    guard isRemote, canDelete, let source = remoteSource else { return }
    let targets = actionPhotos, oldOrder = visiblePhotos.map(\.id), oldCurrent = selectionID
    let archived = targets.first?.archiveID != nil
    if let pending = pendingDeletion,
       pending.source != source || pending.tree !== remoteFolders || (pending.items.first?.archiveID != nil) != archived {
      // One batch has one root: a set from another place is sent now, as its wait would have.
      pending.timer?.cancel(); pendingDeletion?.timer = nil
      sendPendingDeletion()
    }
    var pending = pendingDeletion ?? PendingDeletion(items: [], source: source, tree: remoteFolders, root: remotePath)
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

  /// The wait is over: the batch delete runs once for the whole set, after any file operation in progress.
  private func sendPendingDeletion() {
    guard let pending = pendingDeletion else { return }
    pendingDeletion = nil
    _ = try? presentation.task { [self] in
      while isFileOperation || isExporting {
        try? await Task.sleep(for: .milliseconds(100))
        guard !Task.isCancelled, !isClosing else { break }
      }
      guard !Task.isCancelled, !isClosing, remoteSource == pending.source, remoteFolders === pending.tree else {
        deletionHidden.subtract(Self.deletionKeys(pending.items))
        return
      }
      if let id = pending.noticeID, notice?.id == id { dismissNotice() }
      await remoteAction("delete", targets: pending.items, root: pending.root)
      deletionHidden.subtract(Self.deletionKeys(pending.items))
    }
  }

  /// Undo: every item waiting to be deleted comes back, and nothing is sent.
  public func undoPendingDeletion() {
    guard let pending = pendingDeletion else { return }
    cancelPendingDeletion()
    announce("Deletion undone. No files were deleted.")
    if let first = pending.items.first(where: { item in visiblePhotos.contains { $0.id == item.id } }),
       viewMode == .inspect, !isSelecting {
      preview(first)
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

  public func deleteSelection() async {
    if isRemote { await remoteAction("delete"); return }
    guard canDelete, let rootURL, let activeRootID, let feature = previews.files.trash else { return }
    let targets = actionPhotos
    let oldItems = visiblePhotos
    let oldCurrent = selectionID
    let wasScanning = endScanForFileChange()
    holdOpened(targets)
    beginFileOperation("Moving to Trash", total: targets.count, stopsPlayback: true)
    let result: TrashBatchResult
    do { result = try await feature.move(targets, root: rootURL, rootID: activeRootID) { [weak self] in self?.setOperationProgress($0) } }
    catch { isFileOperation = false; if !isClosing { errorMessage = error.localizedDescription }; return }
    guard !isClosing else { isFileOperation = false; return }
    let removed = Set(result.successes.map { $0.photo.id })
    let removedPaths = Set(result.successes.flatMap { $0.photo.fileMembers.map(\.relativePath) })
    photos.removeAll { removed.contains($0.id) || removedPaths.contains($0.relativePath) }
    dropFromSearch(removed)
    rootFolder = FolderTreeBuilder.build(rootURL: rootURL, photos: photos)
    isFileOperation = false
    if !result.partialRecoveries.isEmpty {
      await reloadAfterFileChange(Set(result.partialRecoveries.map(\.photo.folderRelativePath)), rootURL: rootURL,
                                  rootID: activeRootID, rescan: wasScanning)
    } else if wasScanning { scanIfNeeded(force: true) }
    reconcileRemoval(oldOrder: oldItems.map(\.id), oldCurrent: oldCurrent)
    let message = "Moved \(result.successes.count) to Trash"
      + (result.unprocessed.isEmpty ? "" : " · \(result.unprocessed.count) not processed")
    showNotice(message, action: result.successes.isEmpty ? nil : "Undo")
    if !result.successes.isEmpty { announce(message) }
    reportFailures(result.failures, "\(result.successes.count) moved; \(result.failures.count) could not be moved.")
  }

  public func cancelFileOperation() { previews.files.cancel() }
  public func archiveSelected() {
    guard canArchive else { return }
    _ = try? presentation.task { [self] in await archiveSelection() }
  }
  public func archiveSelection() async {
    if isRemote { await remoteAction(filter == .archive ? "restore" : "archive"); return }
    guard canArchive, let rootURL, let activeRootID, let feature = previews.files.archive else { return }
    let targets = actionPhotos
    let restoring = filter == .archive
    let wasScanning = endScanForFileChange()
    if !restoring { holdOpened(targets) }
    beginFileOperation(restoring ? "Restoring Archive" : "Archiving", total: targets.count, stopsPlayback: true)
    let result: ArchiveBatchResult
    do { result = try await feature.apply(targets, root: rootURL, restoring: restoring) { [weak self] in self?.setOperationProgress($0) } }
    catch { isFileOperation = false; if !isClosing { errorMessage = error.localizedDescription }; return }
    isFileOperation = false
    guard !isClosing else { return }
    let failures = result.failures
    operationProgress = result.processed
    // What was archived leaves the folders it was in at once, listed or not; restored files return with the listings.
    let failed = Set(failures.map(\.photo.id)), moved = targets.prefix(result.processed).filter { !failed.contains($0.id) }
    if !restoring {
      let ids = Set(moved.map(\.id)), paths = Set(moved.flatMap { $0.fileMembers.map(\.relativePath) })
      photos.removeAll { $0.archiveID == nil && (ids.contains($0.id) || paths.contains($0.relativePath)) }
      dropFromSearch(ids)
    }
    // An archived file keeps the folder it came from as its folder.
    await reloadAfterFileChange(Set(moved.map(\.folderRelativePath)), rootURL: rootURL, rootID: activeRootID,
                                rescan: wasScanning)
    selectionID = nil
    ensureValidSelection(reload: true)
    let completed = operationProgress - failures.count
    showNotice("\(restoring ? "Restored" : "Archived") \(completed)"
      + (operationProgress < targets.count ? " · \(targets.count - operationProgress) not processed" : ""))
    reportFailures(failures, "\(failures.count) could not be \(restoring ? "restored" : "archived").")
  }
  private func setOperationProgress(_ count: Int) { operationProgress = count }
  private func beginFileOperation(_ title: String, total: Int, stopsPlayback: Bool) {
    if case .failed = transfer?.phase { transfer = nil; transferRetry = nil }
    isFileOperation = true
    operationTitle = title
    operationTotal = total
    operationProgress = 0
    if stopsPlayback { previews.clearPlayback() }
  }
  private func reportFailures(_ failures: [FileActionFailure], _ summary: String) {
    guard !failures.isEmpty else { return }
    fileActionSummary = summary
    fileActionFailures = failures
  }
  public func undoTrash() { _ = try? presentation.task { [self] in await restoreLastTrash() } }
  public func restoreLastTrash() async {
    guard canUndoTrash, let feature = previews.files.trash else { return }
    let wasScanning = endScanForFileChange()
    beginFileOperation("Restoring from Trash", total: previews.files.undoAssetCount, stopsPlayback: false)
    let result: TrashRestoreResult
    do {
      guard let restored = try await feature.restoreLast() else { isFileOperation = false; return }
      result = restored
    } catch { isFileOperation = false; if !isClosing { errorMessage = error.localizedDescription }; return }
    isFileOperation = false
    guard !isClosing else { return }
    let group = result.group
    operationTotal = group.files.count
    if activeRootID == group.rootID, let rootURL {
      await reloadAfterFileChange(Set(result.restored.map(\.folderRelativePath)), rootURL: rootURL, rootID: group.rootID,
                                  rescan: wasScanning)
      selectionID = result.restored.first?.id
      ensureValidSelection(reload: true)
      let restoredIDs = Set(result.restored.map(\.id)).intersection(visiblePhotos.map(\.id))
      if !restoredIDs.isEmpty { updateGridSelection(restoredIDs, currentID: result.restored.first?.id) }
    }
    showNotice("Restored \(result.restored.count)")
    reportFailures(result.errors, "\(result.restored.count) restored; \(result.errors.count) could not be restored. No files were replaced.")
  }
  public func performNoticeAction() {
    if let id = pendingDeletion?.noticeID, notice?.id == id { undoPendingDeletion() }
    else if notice?.actionTitle == "Undo" { undoTrash() }
    else if let url = notice?.reveal { revealInFinder(url) }
  }
  public func dismissNotice() { noticeTask?.cancel(); notice = nil }

  public func exportSelected() {
    validateSourceAvailability()
    guard canExport, let photo = selectedPhoto else { return }
    if photo.remote != nil { exportRemote(photo); return }
    presentExport(photo)
  }

  private func presentExport(_ photo: PhotoItem) {
    guard !isClosing, previews.files.canExport else { return }
    if !photo.companions.isEmpty { exportPaired(photo); return }
    let panel = NSSavePanel()
    panel.title = "Export"
    panel.prompt = "Export"
    panel.nameFieldStringValue = photo.name
    panel.canCreateDirectories = true
    panel.isExtensionHidden = false
    panel.allowedContentTypes = [UTType(filenameExtension: photo.url.pathExtension) ?? .data]
    guard panel.runModal() == .OK, let url = panel.url else { return }
    // Looked at as soon as the panel returns: only the file there now may be replaced.
    let destination = ExportDestination(chosen: url)
    _ = try? presentation.task { [self] in await export(photo, to: destination) }
  }

  private func exportPaired(_ photo: PhotoItem) {
    guard !isClosing, !isExporting else { return }
    let panel = NSOpenPanel()
    panel.title = "Export"
    panel.message = "Includes \(photo.companions.count) companion files."
    panel.canChooseDirectories = true; panel.canChooseFiles = false
    panel.canCreateDirectories = true; panel.prompt = "Export Here"
    guard panel.runModal() == .OK, let destination = panel.url else { return }
    guard !isClosing, let feature = previews.files.exporter, feature.isActive else { return }
    let sourceRoot = rootURL
    isExporting = true
    do {
      try presentation.task { [self] in
        defer { isExporting = false }
        do {
          let plan = try await feature.plan(photo, root: sourceRoot, folder: destination)
          try Task.checkCancellation()
          guard !isClosing, feature.isActive else { return }
          if !plan.replacementNames.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Replace exported files?"
            alert.informativeText = "These files and all their metadata will be replaced:\n" + plan.replacementNames.joined(separator: "\n")
            alert.addButton(withTitle: "Replace"); alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
          }
          try Task.checkCancellation()
          guard !isClosing else { return }
          try await feature.export(plan, root: sourceRoot)
          if !isClosing { showNotice("Exported to \(destination.lastPathComponent)", reveal: destination) }
        } catch { if !isClosing { errorMessage = error.localizedDescription } }
      }
    } catch { isExporting = false; if !isClosing { errorMessage = error.localizedDescription } }
  }

  /// Exports an exact copy. Only the file the person agreed to replace may be replaced; any other file found at the
  /// name is reported, not replaced.
  public func export(_ photo: PhotoItem, to destination: ExportDestination) async {
    guard !isClosing, !isExporting else { return }
    isExporting = true
    let sourceRoot = rootURL
    defer { isExporting = false }
    do {
      try await previews.start()
      guard !isClosing, let feature = previews.files.exporter else { return }
      try await feature.copy(photo, root: sourceRoot, to: destination.url, replacing: destination.replacing)
      if !isClosing { showNotice("Exported exact copy to \(destination.url.lastPathComponent)", reveal: destination.url) }
    } catch { if !isClosing { errorMessage = "Could not export \(photo.name): \(error.localizedDescription)" } }
  }

  /// Opens, reopens or relocates a local library: the top level is listed and shown first, and only then does the
  /// whole-library scan start, when Subfolders needs it. Nothing here waits for the scan.
  private func activate(url: URL, record: LibraryRootInfo) async {
    guard !isClosing, let scanning = previews.library.scanning, scanning.isActive else { return }
    let opened = ContinuousClock.now
    ReaderStage.openingCheckpoint?("recent")
    let token = endScan()
    // The old tree retires in the background: a listing stuck in the file system must not hold this open.
    localFolders?.stop()
    let tree: LocalFolderIndex
    let resolved = url.resolvingSymlinksInPath()
    do {
      guard let catalog = previews.library.catalog else { throw CancellationError() }
      try catalog.activate(url, rootID: record.id)
      tree = try scanning.makeIndex(root: resolved, rootID: record.id)
    } catch { errorMessage = error.localizedDescription; return }
    // The new root owns its access while the previous preview retires. Its first
    // directory read can run during that wait and the catalog setup below.
    let firstListing = Task { try await tree.load("") }
    defer { if localFolders !== tree { tree.stop() } }
    await previews.retireSelection()
    ReaderStage.openingCheckpoint?("retire")
    guard scanGeneration == token, !isClosing, scanning.isActive else { return }
    localTreeSubscription = nil
    showsOpenChooser = false
    resetRemoteSession()
    rootURL = resolved
    rootName = record.displayName
    activeRootID = record.id
    rootUnavailable = false
    selectedFolderPath = ""
    filter = .all
    fileTypeFilter = .all
    folderIsSelected = true
    await settlePreferences()
    guard scanGeneration == token, !isClosing, scanning.isActive else { return }
    viewMode = previews.preferences.value.layout(for: record.id)
    isFocusMode = false
    photos = []
    rootFolder = nil
    scanIndex.reset(rootID: record.id); libraryScan = LibraryScanStatus(); staleScanFolders = []; wholeScanRootID = nil
    subfolderScanIssue = nil; scannedFolderCount = 0
    clearSelection()
    loadFavorites(rootID: record.id)
    loadChangeState(rootID: record.id)
    installLocalTree(tree)
    if let ready = tree.results[""] { installDirectory("", ready) }
    ReaderStage.openingCheckpoint?("setup")
    do {
      let listed = ContinuousClock.now
      let result = try await firstListing.value
      ReaderStage.openingCheckpoint?("listing")
      guard localFolders === tree, scanGeneration == token else { return }
      if rootFolder == nil { rootFolder = result.rootFolder }
      ensureValidSelection(reload: true)
      shownLocation = .local(record.id, "")
      let now = ContinuousClock.now
      ReaderLog.library.notice("""
        Top-level listing: \(ReaderLog.milliseconds(listed.duration(to: now)), privacy: .public) ms, \
        \(result.rootFolder.children.count, privacy: .public) folders, \(result.files.count, privacy: .public) files
        """)
      ReaderLog.library.notice("Library open: \(ReaderLog.milliseconds(opened.duration(to: now)), privacy: .public) ms to the top level")
      // After the first paint: the walk runs off the main actor and hands over its first batch no sooner than 150 ms on.
      scanIfNeeded(force: true)
      ReaderStage.openingCheckpoint?("selection")
    } catch {
      if !isClosing, localFolders === tree, !tree.isStopped { errorMessage = error.localizedDescription }
    }
  }

  // MARK: Ending a read, and the whole-library scan behind Subfolders

  /// Ends every read for the library on show: the folder listing an open is waiting for, the Subfolders scan of
  /// either kind and an Archive load. Their scanning state is cleared and a new generation begins, so a superseded
  /// read can neither leave its state behind nor commit. Every path that changes the generation goes through here.
  @discardableResult private func endScan() -> UUID {
    remoteTask?.cancel()
    cancelRemoteScan()
    endLocalScan(.stopped)
    isScanning = false
    let token = UUID()
    scanGeneration = token
    return token
  }

  /// A local library in Icons mode with Subfolders on: the folder on show needs the whole-library scan.
  private var needsSubfolderScan: Bool { viewMode == .contactSheet && localIncludesSubfolders && filter != .archive }
  /// The whole-library scan is needed for Subfolders, or for a search, which covers the whole library in either mode
  /// and with Subfolders on or off.
  private var needsLocalScan: Bool {
    !isClosing && !isRemote && (needsSubfolderScan || search.isActive)
      && rootURL != nil && activeRootID != nil && !rootUnavailable && !isFileOperation
  }

  /// Folders this library's scans were started from since the last whole scan; none is tried twice on its own.
  private var scanAttempts: Set<String> = []
  /// The library whose whole-library scan has run or is running.
  private var wholeScanRootID: UUID?

  /// For features that need every file of the library, such as a search across it: starts the whole-library scan
  /// unless one has run or is running for the library on show. A local library only.
  public func requestLibraryScan() {
    guard !isClosing, !isRemote, !rootUnavailable, let rootURL, let rootID = activeRootID,
          wholeScanRootID != rootID, let scanning = previews.library.scanning, scanning.isActive else { return }
    startWholeScan(rootURL: rootURL, rootID: rootID, scanning: scanning)
  }

  /// Starts the Subfolders scan when the folder on show needs one. `force` scans the whole library again, as opening
  /// it, Refresh and entering Icons mode do. Otherwise only a folder no scan has listed or will reach is scanned, on
  /// its own, and what earlier scans found is kept: a running scan is pointed at it, so it comes next.
  private func scanIfNeeded(force: Bool = false) {
    guard needsLocalScan, let rootURL, let rootID = activeRootID,
          let scanning = previews.library.scanning, scanning.isActive else { return }
    // Subfolders scans again when forced, as before; a search only needs a scan that did not finish to run again.
    let again = force && (needsSubfolderScan || (search.isActive && !libraryScan.isScanning && libraryScan.phase != .finished))
    if again || scanIndex.rootID != rootID { startWholeScan(rootURL: rootURL, rootID: rootID, scanning: scanning); return }
    let folder = selectedFolderPath
    guard !scanIndex.hasListed(folder) else { return }
    if localScanTask != nil {
      // A scan that has stopped taking folders is about to finish; it looks again when it does.
      _ = localScanInbox?.add(folder)
      return
    }
    guard !scanAttempts.contains(folder) else { return }
    startLocalScan(rootURL: rootURL, rootID: rootID, starts: [folder], scanning: scanning)
  }

  private func startWholeScan(rootURL: URL, rootID: UUID, scanning: ReaderScanningFeature) {
    // The new scan lists everything again.
    pendingScanRefresh = []
    endLocalScan(nil)
    // Everything earlier scans put in `photos` is replaced folder by folder as this one lists them.
    if scanIndex.rootID == rootID { staleScanFolders.formUnion(scanIndex.listedFolders) } else { staleScanFolders = [] }
    scanIndex.reset(rootID: rootID)
    scanAttempts = []; wholeScanRootID = rootID
    // A folder on show the walk from the root would not enter is a start of its own.
    let folder = selectedFolderPath
    let reachable = folder.pathParts().allSatisfy { !$0.hasPrefix(".") && !SkippedFolders.contains($0) }
    startLocalScan(rootURL: rootURL, rootID: rootID, starts: reachable ? [""] : ["", folder], scanning: scanning)
  }

  private func startLocalScan(rootURL: URL, rootID: UUID, starts: [String], scanning: ReaderScanningFeature) {
    endLocalScan(nil)
    let authorized: URL
    do { authorized = try scanning.authorizeLibraryScan(root: rootURL, rootID: rootID) }
    catch { failLocalScan(error, rootURL: rootURL, rootID: rootID); return }
    let token = UUID(), inbox = LibraryScanInbox(), limits = scanLimits
    localScanToken = token; localScanInbox = inbox
    scanAttempts.formUnion(starts)
    scanStarted = .now; scanApplyTime = .zero
    var status = libraryScan
    if status.rootID != rootID || scanIndex.listedFolders.isEmpty { status = LibraryScanStatus(); status.rootID = rootID }
    status.phase = .scanning; status.starts = starts; status.limit = nil
    libraryScan = status
    isScanningSubfolders = true; subfolderScanIssue = nil
    let stream = AsyncThrowingStream<LibraryScanBatch, Error> { continuation in
      let producer = Task { @MainActor in
        do {
          try await scanning.scanLibrary(root: rootURL, authorized: authorized, rootID: rootID, starts: starts,
                                         limits: limits, inbox: inbox) {
            continuation.yield($0)
          }
          continuation.finish()
        } catch { continuation.finish(throwing: error) }
      }
      continuation.onTermination = { _ in producer.cancel() }
    }
    localScanTask = Task { [weak self] in
      do {
        for try await batch in stream {
          guard let self, localScanToken == token else { return }
          await recordScanBaselines(batch, rootID: rootID, token: token)
          guard localScanToken == token, !Task.isCancelled else { return }
          applyScanBatch(batch, rootURL: rootURL)
          if batch.finished { return }
        }
        guard let self, localScanToken == token else { return }
        failLocalScan(CancellationError(), rootURL: rootURL, rootID: rootID)
      } catch {
        guard let self, localScanToken == token else { return }
        failLocalScan(error, rootURL: rootURL, rootID: rootID)
      }
    }
  }

  /// Adds a batch to `photos`. The work is proportional to the batch: the file list is copied once to publish
  /// it, and searched or sorted again only to replace folders an earlier scan put there.
  private func applyScanBatch(_ batch: LibraryScanBatch, rootURL: URL) {
    let stage = ReaderStage.start()
    defer { ReaderStage.end("storeMerge", stage) }
    guard !isClosing, let rootID = activeRootID, scanIndex.rootID == rootID, self.rootURL == rootURL else {
      // The library changed under the scan without ending it: end it now rather than leave its state behind.
      endLocalScan(.stopped)
      return
    }
    let started = ContinuousClock.now
    // A folder already listed, as a change event can have it listed again, is replaced rather than added twice.
    let relisted = Set(batch.folders.lazy.map(\.path).filter(scanIndex.hasListed))
    scanIndex.install(batch)
    var added: [PhotoItem] = [], replaced: Set<String> = []
    for folder in batch.folders {
      // A folder the tree has listed keeps that listing, which FSEvents keeps current.
      if localFolders?.results[folder.path] != nil { staleScanFolders.remove(folder.path); continue }
      if staleScanFolders.remove(folder.path) != nil || looseFolders.remove(folder.path) != nil || relisted.contains(folder.path) {
        replaced.insert(folder.path)
      }
      added += folder.files
    }
    if batch.finished {
      // Folders an earlier scan found and this one did not: gone, or no longer entered.
      replaced.formUnion(staleScanFolders); staleScanFolders = []
    }
    if !added.isEmpty || !replaced.isEmpty || batch.archive != nil || !batch.recovered.isEmpty {
      if replaced.isEmpty && (batch.archive == nil || batch.archive?.isEmpty == true && !photos.contains(where: { $0.archiveID != nil })) && batch.recovered.isEmpty {
        appendScanFiles(added, scopeStable: batch.skipped.isEmpty && batch.packages.isEmpty)
      } else {
        var next = photos
        if !replaced.isEmpty { next.removeAll { $0.archiveID == nil && replaced.contains($0.folderRelativePath) } }
        if let archive = batch.archive { next.removeAll { $0.archiveID != nil }; next += archive }
        next += added
        if !batch.recovered.isEmpty { next.removeAll { $0.archiveID == nil && batch.recovered.contains($0.url) } }
        photos = next
      }
    } else if !batch.skipped.isEmpty || !batch.packages.isEmpty { scopeChanged(); search.filesChanged() }
    var status = libraryScan
    status.folders = scanIndex.listedFolders.count; status.files = scanIndex.fileCount
    status.skipped += batch.skipped; status.unreadable = scanIndex.unreadable.count; status.revision += 1
    scannedFolderCount = status.folders
    if batch.finished {
      status.phase = .finished; status.limit = batch.limit
      if let tree = batch.rootFolder { rootFolder = tree }
    }
    libraryScan = status
    if selectionID == nil { ensureValidSelection(reload: false) }
    scanApplyTime += started.duration(to: .now)
    if batch.finished { finishLocalScan(batch) }
  }

  private func appendScanFiles(_ added: [PhotoItem], scopeStable: Bool) {
    let stage = ReaderStage.start()
    defer { ReaderStage.end("append", stage) }
    guard !added.isEmpty else {
      if !scopeStable { scopeChanged(); search.filesChanged() }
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
        filter: filter == .archive ? .archive : .all, favorites: [], includeSubfolders: includesSubfolders,
        includeCompanions: showsSidecarFiles, onThisMac: !isRemote).count
    }
    if var counts = oldCounts {
      let additions = PhotoQuery.visiblePhotos(in: delta, folderRelativePath: selectedFolderPath, filter: filter,
        favorites: favorites, includeSubfolders: includesSubfolders, includeCompanions: showsSidecarFiles, onThisMac: !isRemote)
      for photo in additions {
        for kind in FileTypeFilter.allCases where kind.includes(photo.format) { counts[kind, default: 0] += 1 }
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

  private func finishLocalScan(_ batch: LibraryScanBatch) {
    localScanTask = nil; localScanInbox = nil; localScanToken = UUID()
    isScanningSubfolders = false
    subfolderScanIssue = scanNotice(libraryScan)
    if !batch.warnings.isEmpty { errorMessage = batch.warnings.prefix(8).joined(separator: "\n\n") }
    logScan("finished")
    if !search.isActive { (currentSearchProvider() as? FileListSearch)?.prepare() }
    // A folder chosen while the scan ran that it did not reach is scanned on its own now.
    scanIfNeeded()
    refreshScanFolders()
  }

  private func failLocalScan(_ error: Error, rootURL: URL, rootID: UUID) {
    localScanTask = nil; localScanInbox = nil; localScanToken = UUID()
    isScanningSubfolders = false
    let cancelled = error is CancellationError
    libraryScan.phase = cancelled ? .stopped : .failed
    logScan(cancelled ? "ended" : "failed")
    refreshScanFolders()
    guard !cancelled, activeRootID == rootID else { return }
    if previews.library.canScan, let record = record(rootID) { makeUnavailable(record: record, url: rootURL) }
    else { subfolderScanIssue = error.localizedDescription }
  }

  /// Ends the local scan and keeps what it found. `phase` nil leaves the status for a scan about to replace it.
  private func endLocalScan(_ phase: LibraryScanStatus.Phase?) {
    guard localScanTask != nil else { return }
    localScanToken = UUID()
    localScanTask?.cancel(); localScanTask = nil
    localScanInbox?.close(); localScanInbox = nil
    if let phase { libraryScan.phase = phase }
    isScanningSubfolders = false
    logScan("ended")
    // A scan about to replace this one (`phase` nil) takes in the changes itself.
    if phase != nil { refreshScanFolders() }
  }

  /// Commit each group before publishing the batch. A superseding scan sees the committed
  /// first-listing dates and can discover the remaining folders in its own generation.
  private func recordScanBaselines(_ batch: LibraryScanBatch, rootID: UUID, token: UUID) async {
    guard tracksChanges, let feature = previews.library.favorites else { return }
    var chunk: [String: Date] = [:], committed: [String: Date] = [:]
    var writeTime = Duration.zero
    defer {
      if activeRootID == rootID, !isClosing, !committed.isEmpty {
        folderBaselines.merge(committed) { _, first in first }
        ReaderLog.library.notice("Baselines written: \(committed.count, privacy: .public) folders in \(ReaderLog.milliseconds(writeTime), privacy: .public) ms")
      }
    }
    func save() {
      guard !chunk.isEmpty else { return }
      let started = ContinuousClock.now
      ReaderStage.measure("baselineFlush") {
        if let stored = try? feature.recordBaselines(rootID: rootID, chunk) {
          committed.merge(stored) { _, first in first }
        }
      }
      writeTime += started.duration(to: .now)
      observedBaselineChunk?(chunk.count)
      chunk.removeAll(keepingCapacity: true)
    }
    for folder in batch.folders where !folder.files.isEmpty && folderBaselines[folder.path] == nil &&
        localFolders?.results[folder.path] == nil {
      chunk[folder.path] = ChangeTracking.baseline(of: folder.files)
      if chunk.count == Self.baselineChunkSize {
        save()
        await Task.yield()
        guard localScanToken == token, feature.isActive, !Task.isCancelled else { return }
      }
    }
    save()
  }

  private func logScan(_ outcome: String) {
    let status = libraryScan
    ReaderLog.library.notice("""
      Scan \(outcome, privacy: .public): \(ReaderLog.milliseconds(self.scanStarted.duration(to: .now)), privacy: .public) ms, \
      \(status.folders, privacy: .public) folders, \(status.files, privacy: .public) files, \
      \(status.skipped.count, privacy: .public) skipped, \(status.unreadable, privacy: .public) unreadable, \
      limit \(status.limit == nil ? 0 : 1, privacy: .public), \
      \(ReaderLog.milliseconds(self.scanApplyTime), privacy: .public) ms applying
      """)
  }

  /// The incomplete-scan notice: a limit reached, folders skipped by name, folders that could not be read.
  private func scanNotice(_ status: LibraryScanStatus) -> String? {
    var lines: [String] = []
    switch status.limit {
    case .folders(let count)?: lines.append("Stopped at \(count.formatted()) folders. Choose a smaller folder to continue.")
    case .files(let count)?: lines.append("Stopped at \(count.formatted()) files. Choose a smaller folder to continue.")
    case nil: break
    }
    if let skipped = Self.skippedNotice(status.skipped) { lines.append(skipped) }
    if status.unreadable > 0 {
      lines.append("\(status.unreadable) \(status.unreadable == 1 ? "folder" : "folders") could not be read.")
    }
    return lines.isEmpty ? nil : lines.joined(separator: "\n")
  }
  static func skippedNotice(_ paths: [String]) -> String? {
    guard !paths.isEmpty else { return nil }
    let names = Set(paths.map { ($0 as NSString).lastPathComponent }).sorted()
    let shown = names.prefix(3).joined(separator: ", ") + (names.count > 3 ? "…" : "")
    return "Skipped \(paths.count) \(paths.count == 1 ? "folder" : "folders") (\(shown)). Choose one to include its files."
  }

  /// Cancel, once "Reading folder…" has lasted a while: back to the library and folder shown before, or to the
  /// Quick Open palette when there is none.
  public func cancelReading() {
    guard !isClosing, !isFileOperation, isReadingFolder else { return }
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
    guard !isClosing, !isFileOperation, remoteError != nil else { return }
    returnToShownBefore()
  }
  /// Remove from Recents on a recent folder of this Mac that is unavailable: it leaves the list and the start page
  /// shows.
  public func removeUnavailableFromRecents() {
    guard !isClosing, !isFileOperation, rootUnavailable, let id = activeRootID else { return }
    removeRecent(id)
    closeLibrary()
    presentOpenChooser()
  }
  // MARK: Back

  /// Back is offered whenever a folder is on show or being read.
  public var canGoBack: Bool { !isClosing && !isFileOperation && activeRootID != nil && !startPageCoversLibrary }
  /// Back's help: while a folder is being read Back cancels it, as the Remote Files window's did.
  public var backHelp: String { isReadingFolder ? "Cancel opening this folder" : "Go back" }
  /// How many folders Back would step through before the start page; the interface check logs it.
  public var backSteps: Int { backHistory.count }

  /// Back, or ⌘[: the folder opened before this one in the window, or from the first one, the start page. While a
  /// folder is being read it cancels that instead (Task 109).
  public func goBack() {
    guard canGoBack else { return }
    if isReadingFolder { cancelReading(); return }
    guard let previous = backHistory.popLast() else { showStartPage(); return }
    backTarget = previous
    switch previous {
    case .local(_, let folder), .remote(_, let folder): selectFolder(folder)
    }
  }

  private func recordBack(from previous: ShownLocation?) {
    guard let shown = shownLocation else { backHistory = []; backLibrary = nil; backTarget = nil; return }
    // A host's folders are one library for Back, so Parent Folder above where it opened is a step too.
    let library = activeRootID?.uuidString
    if library != backLibrary { backHistory = []; backLibrary = library; backTarget = nil; return }
    if shown == backTarget { backTarget = nil; return }
    backTarget = nil
    guard let previous, previous != shown else { return }
    backHistory.append(previous)
    if backHistory.count > 100 { backHistory.removeFirst() }
  }

  /// Leaves the folder being read or failing for the library and folder shown before it, or the start page.
  private func returnToShownBefore() {
    let reading: ShownLocation? = remoteSource.map { .remote($0, selectedFolderPath) }
      ?? activeRootID.map { .local($0, selectedFolderPath) }
    let target = shownLocation == reading ? nil : shownLocation
    // Within the same local library only the folder changes; its Subfolders scan carries on.
    if case .local(let id, let folder)? = target, !isRemote, activeRootID == id, localFolders != nil {
      selectFolder(folder); return
    }
    endScan()
    remoteFolders?.cancelAll()
    switch target {
    case .local(let id, let folder)?:
      _ = try? presentation.task { [self] in
        await openRecent(id)
        if !folder.isEmpty, activeRootID == id, !isRemote { selectFolder(folder) }
      }
    case .remote(let source, let path)?:
      _ = try? presentation.task { [self] in await openRemote(source, path: path, browseFolder: true) }
    case nil:
      closeLibrary()
      presentOpenChooser()
    }
  }
  /// Returns to the start page with no library on show.
  func closeLibrary() {
    startPageCoversLibrary = false
    resetRemoteSession()
    localFolders?.stop(); localFolders = nil; localTreeSubscription = nil
    previews.library.closeLocalRoot()
    scanIndex.reset(rootID: nil); libraryScan = LibraryScanStatus(); staleScanFolders = []; wholeScanRootID = nil
    clearSelection(); photos = []; rootFolder = nil; rootURL = nil; activeRootID = nil; shownLocation = nil
    rootName = ""; selectedFolderPath = ""; filter = .all; rootUnavailable = false; isFocusMode = false
    folderBaselines = [:]; openedTimes = [:]; tracksChanges = false
    showsOpenChooser = false
  }

  private func prepareSelection(_ photo: PhotoItem) {
    originalTask?.cancel(); originalPreview = nil; isLoadingOriginal = false
    _ = try? presentation.task { [previews] in await previews.media.pin(photo.remote == nil ? nil : photo) }
    previews.clearPlayback()
    loadMetadata(for: photo)
    if !selectionMissing && (viewMode == .inspect || (photo.remote != nil && photo.format.isVideo)) { previews.preparePlayback(photo) }
  }
  private func loadMetadata(for photo: PhotoItem) {
    metadataTask?.cancel()
    let previews = previews
    metadata = ImageMetadata(identity: [MetadataRow(label: "Type", value: photo.format.rawValue),
      MetadataRow(label: "File size", value: ByteCountFormatter.string(fromByteCount: photo.fileSize, countStyle: .file))])
    metadataTask = try? presentation.task { [weak self] in
      guard let value = try? await previews.media.readMetadata(photo) else { return }
      guard !Task.isCancelled, self?.selectedPhoto?.metadataContentID == photo.metadataContentID else { return }
      self?.metadata = value
    }
  }
  private func ensureValidSelection(reload: Bool) {
    // Typing never changes the file on show, nor the checked files: while a search is active the actions reach only
    // the checked files the results show, and the selection is put right when the search ends.
    if search.isActive { return }
    let items = visiblePhotos
    guard let first = items.first else { clearSelection(); return }
    batchSelection.reconcile(with: items.map(\.id))
    let photo = items.first(where: { $0.id == selectionID && (isSelecting || batchSelection.ids.contains($0.id)) })
      ?? items.first(where: { $0.id == batchSelection.currentID }) ?? first
    batchSelection.preview(photo.id, keepingSelection: isSelecting)
    if reload { selectionID = nil }
    preview(photo)
  }
  private func clearSelection() {
    previews.clearPlayback()
    selectionID = nil
    batchSelection.replace(with: nil)
    selectionMissing = false
    metadataTask?.cancel()
    metadata = ImageMetadata()
  }
  private func makeUnavailable(record: LibraryRootInfo, url: URL? = nil) {
    endScan()
    resetRemoteSession()
    localFolders?.stop(); localFolders = nil; localTreeSubscription = nil
    previews.library.closeLocalRoot()
    scanIndex.reset(rootID: nil); libraryScan = LibraryScanStatus(); staleScanFolders = []; wholeScanRootID = nil
    clearSelection()
    photos = []
    rootFolder = nil
    rootName = record.displayName
    activeRootID = record.id
    rootURL = url
    rootUnavailable = true
    isFocusMode = false
    viewMode = .inspect
    loadFavorites(rootID: record.id)
    folderBaselines = [:]; openedTimes = [:]; tracksChanges = false
  }
  func showNotice(_ message: String, action: String? = nil, reveal: URL? = nil) {
    guard !isClosing else { return }
    noticeTask?.cancel()
    notice = ReaderNotice(message: message, actionTitle: reveal == nil ? action : ReaderNotice.revealTitle, reveal: reveal)
    startNoticeTimer()
  }
  /// A notice stays seven seconds on show. While the window is closed, or the start page covers the folder, it waits,
  /// and its seven seconds start when the folder is on show again.
  func startNoticeTimer() {
    noticeTask?.cancel()
    guard isWindowShown, !startPageCoversLibrary, notice != nil else { noticeTask = nil; return }
    let duration = noticeDuration
    noticeTask = Task { [weak self] in
      try? await Task.sleep(for: duration)
      guard !Task.isCancelled else { return }
      self?.notice = nil
    }
  }
  func stopNoticeTimer() { noticeTask?.cancel(); noticeTask = nil }
  private func loadFavorites(rootID: UUID) {
    guard let feature = previews.library.favorites, feature.isActive else { favorites = []; return }
    do { favorites = try feature.favorites(rootID: rootID) }
    catch { errorMessage = "Could not load pins: \(error.localizedDescription)" }
  }
  private func loadChangeState(rootID: UUID) {
    folderBaselines = [:]; openedTimes = [:]; tracksChanges = false
    guard let feature = previews.library.favorites, feature.isActive,
          let state = try? feature.changeState(rootID: rootID) else { return }
    folderBaselines = state.baselines; openedTimes = state.opened; tracksChanges = true
  }
  /// A folder's first listing sets its baseline from the files in it.
  private func recordBaseline(folder: String, files: [PhotoItem]) {
    guard tracksChanges, folderBaselines[folder] == nil, let rootID = activeRootID,
          let feature = previews.library.favorites, feature.isActive,
          let baseline = try? feature.recordBaseline(rootID: rootID, folder: folder, baseline: ChangeTracking.baseline(of: files)) else { return }
    folderBaselines[folder] = baseline
  }
  /// One folder's own listing: its baseline the first time, and its opened times for files it no longer has.
  /// Only this listing can tell that one of its files is gone; the reader's own moves are kept for Undo and Restore.
  private func recordListing(folder: String, files: [PhotoItem]) {
    let listed = files.filter { $0.archiveID == nil && $0.folderRelativePath == folder }
    recordBaseline(folder: folder, files: listed)
    guard let rootID = activeRootID, !openedTimes.isEmpty, let feature = previews.library.favorites, feature.isActive,
          let dropped = try? feature.pruneOpened(rootID: rootID, folder: folder, keeping: Set(listed.map(\.relativePath))) else { return }
    for key in dropped { openedTimes.removeValue(forKey: key) }
  }
  // A whole-library scan sets baselines for folders not listed before, written when it ends (see
  // `flushScanBaselines`). It never drops opened times: it skips folders the tree shows, so absence proves nothing.
  private func recordRemoteBaselines() {
    guard tracksChanges, !isClosing, let tree = remoteFolders, let rootID = activeRootID,
          let feature = previews.library.favorites, feature.isActive else { return }
    var missing: [String: Date] = [:]
    for (path, node) in tree.nodes where node.isLoaded && folderBaselines[path] == nil {
      // A folder whose listing has left the cache is skipped rather than given an empty baseline; a cached empty
      // listing gets the same baseline as opening the folder would give it.
      if let files = tree.cachedFiles(at: path) { missing[path] = ChangeTracking.baseline(of: files) }
    }
    guard !missing.isEmpty, let inForce = try? feature.recordBaselines(rootID: rootID, missing) else { return }
    folderBaselines.merge(inForce) { _, stored in stored }
  }
  /// Keeps the opened times of files the reader is about to move to the Trash or the Archive.
  private func holdOpened(_ targets: [PhotoItem]) {
    guard tracksChanges, let feature = previews.library.favorites, feature.isActive else { return }
    try? feature.holdOpened(keys: trackingKeys(targets).intersection(openedTimes.keys))
  }
  /// The keys files' opened times are kept under. An archived remote file's companions keep the paths they had
  /// before it was archived, as Archive held them under those.
  private func trackingKeys(_ photos: [PhotoItem]) -> Set<String> {
    Set(photos.flatMap { photo in
      let originals = photo.remote?.originals.dropFirst() ?? []
      let paths = originals.count == photo.companions.count && !originals.isEmpty ? Array(originals) : photo.companions.map(\.relativePath)
      return [photo.favoriteID] + paths.map { FavoriteRecord.makeKey(rootID: photo.rootID, relativePath: $0) }
    })
  }
  /// Drops the opened times of files a remote Delete removed for good. An archived file's entry, held since it was
  /// archived, goes too unless a file listed at its path since has taken it over.
  private func forgetOpened(_ deleted: [PhotoItem]) {
    guard tracksChanges, let feature = previews.library.favorites, feature.isActive else { return }
    guard let dropped = try? feature.forgetOpened(keys: trackingKeys(deleted.filter { $0.archiveID == nil }),
                                                  heldKeys: trackingKeys(deleted.filter { $0.archiveID != nil })) else { return }
    for key in dropped { openedTimes.removeValue(forKey: key) }
  }
  private func record(_ id: UUID) -> LibraryRootInfo? { try? previews.library.catalog?.record(id) }
  private func reloadRecents() {
    guard let catalog = previews.library.catalog, catalog.isActive else { return }
    do { recentFolders = try catalog.recents() }
    catch { errorMessage = "Could not load folders: \(error.localizedDescription)" }
  }
  private func metadataReaderChanged() {
    guard !isClosing else { return }
    let metadataGeneration = selectedPhoto.flatMap { previews.media.metadataGeneration(for: $0) }
    guard metadataGeneration != self.metadataGeneration else { return }
    self.metadataGeneration = metadataGeneration
    metadataTask?.cancel()
    if metadataGeneration != nil, let photo = selectedPhoto { loadMetadata(for: photo) }
  }
  /// The folder, its filters or its files changed: the list is recomputed.
  private func scopeChanged() {
    visibleCache = nil; listedCache = nil; kindCountsCache = nil; folderFileCountCache = nil; searchResultsCache = nil
  }

  // MARK: Library search

  /// The search's query or results changed: the list is recomputed. Neither the file on show nor the checked files
  /// change here; the actions reach only the checked files the results show.
  private var shownResultRevision = 0
  private func searchChanged() {
    if shownResultRevision != search.resultRevision {
      shownResultRevision = search.resultRevision
      visibleCache = nil
      searchResultsCache = nil
    }
    objectWillChange.send()
  }
  /// Reuse the provider until the library or its host grant changes.
  private func currentSearchProvider() -> any LibrarySearchProvider {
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
    if isRemote {
      guard remoteFolders?.reviewLibrary != nil,
            let images = previews.runtime.service(ReaderServices.PromptSearch.self, realm: previews.remoteRealm) else { return [] }
      return [images]
    }
    let documents: (any LibrarySearchTextSource)? = previews.runtime.service(ReaderServices.DocumentText.self)
    let pdfs: (any LibrarySearchTextSource)? = previews.runtime.service(ReaderServices.PDFText.self)
    let images: (any LibrarySearchTextSource)? = previews.runtime.service(ReaderServices.PromptSearch.self)
    return [documents, pdfs, images].compactMap { $0 }
  }
  /// A text source came, went or was replaced. Text from a source that has gone is dropped from memory.
  private func searchSourcesChanged() {
    guard !isClosing else { return }
    if previews.runtime.service(ReaderServices.PromptSearch.self) == nil { searchText.removeAll(from: "prompt-search") }
    if previews.runtime.service(ReaderServices.DocumentText.self) == nil { searchText.removeAll(from: "documents") }
    if previews.runtime.service(ReaderServices.PDFText.self) == nil { searchText.removeAll(from: "pdf") }
    search.restart()
  }
  /// A different library, or none: its search ends with it.
  private func endSearchForNewLibrary() {
    invalidateQuickNames()
    resultToken = UUID()
    openedSearchResult = nil
    if search.isActive { documentRenderer.find.clearLibraryMarks() }
    search.clear()
    searchProvider = nil
  }
  /// Files the reader removed are dropped from the results at once, before the search takes the change in.
  private func dropFromSearch(_ ids: Set<PhotoItem.ID>) {
    if isRemote && !ids.isEmpty { invalidateQuickNames() }
    guard search.isActive, !ids.isEmpty else { return }
    search.drop(ids)
    if search.provider is HostLibrarySearch { search.restart() }
  }
  private func catalogBecameAvailable() {
    guard !isClosing else { return }
    reloadRecents()
  }
  private func favoritesBecameAvailable() {
    guard !isClosing, let activeRootID else { return }
    loadFavorites(rootID: activeRootID)
    if !rootUnavailable { loadChangeState(rootID: activeRootID) }
  }
  private func scanningBecameAvailable() {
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
  private func installLocalTree(_ tree: LocalFolderIndex) {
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

  // MARK: Keeping the whole-library scan current

  /// Folders only the whole-library scan listed that a change on disk touched: they are listed again off the main
  /// actor, new folders below them walked and gone ones dropped, so Subfolders and search stay current. The tree's
  /// own folders are listed again by the tree, as before.
  private func scanFoldersChanged(_ paths: Set<String>, all: Bool) {
    guard !isRemote, let rootID = activeRootID, scanIndex.rootID == rootID, !scanIndex.listedFolders.isEmpty else { return }
    if all {
      // The file system could not say what changed below the root: a scan that is needed runs again.
      if needsLocalScan, localScanTask == nil, let rootURL, let scanning = previews.library.scanning, scanning.isActive {
        startWholeScan(rootURL: rootURL, rootID: rootID, scanning: scanning)
      }
      return
    }
    let tree = localFolders
    for path in paths {
      for folder in [path, (path as NSString).deletingLastPathComponent] where tree?.results[folder] == nil && scanIndex.hasListed(folder) {
        pendingScanRefresh.insert(folder)
      }
    }
    refreshScanFolders()
  }
  private var pendingScanRefresh: Set<String> = []
  private var scanRefreshTask: Task<Void, Never>?
  /// Waits while a scan runs, which may still reach those folders itself, and runs when it ends.
  private func refreshScanFolders() {
    guard scanRefreshTask == nil, localScanTask == nil, !pendingScanRefresh.isEmpty else { return }
    scanRefreshTask = try? presentation.task { [weak self] in
      while let self, !self.isClosing, !self.pendingScanRefresh.isEmpty {
        let folders = Array(self.pendingScanRefresh)
        self.pendingScanRefresh = []
        guard let rootURL = self.rootURL, let rootID = self.activeRootID, self.scanIndex.rootID == rootID,
              let scanning = self.previews.library.scanning, scanning.isActive else { break }
        let index = self.scanIndex, generation = index.generation
        let known = Set(index.listedFolders)
        let previous = Dictionary(uniqueKeysWithValues: folders.map { ($0, index.children(of: $0) ?? []) })
        let limit = max(folders.count, self.scanLimits.folders - known.count)
        guard let batch = try? await scanning.relist(root: rootURL, rootID: rootID, folders: folders, known: known,
                                                     previous: previous, limit: limit) else { continue }
        guard !self.isClosing, index.generation == generation, self.activeRootID == rootID else { continue }
        self.applyScanRefresh(batch)
      }
      self?.scanRefreshTask = nil
    }
  }
  /// A relisting replaces those folders' files where the tree does not list them, and drops what has gone.
  private func applyScanRefresh(_ batch: LibraryScanBatch) {
    let tree = localFolders
    var replaced = Set<String>(), added: [PhotoItem] = []
    for path in batch.gone {
      let prefix = path + "/"
      for folder in scanIndex.listedFolders where folder.isSameFolder(path, onThisMac: true) || folder.hasFolderPrefix(prefix, onThisMac: true) {
        replaced.insert(folder)
      }
    }
    scanIndex.install(batch)
    for folder in batch.folders where tree?.results[folder.path] == nil {
      replaced.insert(folder.path)
      added += folder.files
    }
    replaced = replaced.filter { tree?.results[$0] == nil }
    if !replaced.isEmpty {
      var next = photos
      next.removeAll { $0.archiveID == nil && replaced.contains($0.folderRelativePath) }
      photos = next + added
    }
    var status = libraryScan
    status.folders = scanIndex.listedFolders.count; status.files = scanIndex.fileCount; status.revision += 1
    status.skipped += batch.skipped.filter { !status.skipped.contains($0) }
    libraryScan = status
  }
}
