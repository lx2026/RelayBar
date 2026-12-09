import Foundation

extension LibraryStore {
  // MARK: Back

  /// Back is offered whenever a folder is on show or being read.
  public var canGoBack: Bool { !isClosing && !mutations.isFileOperation && activeRootID != nil && !startPageCoversLibrary }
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

  func recordBack(from previous: ShownLocation?) {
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
  func returnToShownBefore() {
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

  func prepareSelection(_ photo: PhotoItem) {
    originalTask?.cancel(); originalPreview = nil; isLoadingOriginal = false
    _ = try? presentation.task { [previews] in await previews.media.pin(photo.remote == nil ? nil : photo) }
    previews.clearPlayback()
    loadMetadata(for: photo)
    if !selectionMissing && (viewMode == .inspect || (photo.remote != nil && photo.isVideo)) { previews.preparePlayback(photo) }
  }
  func loadMetadata(for photo: PhotoItem) {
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
  func ensureValidSelection(reload: Bool) {
    // Typing never changes the file on show, nor the checked files: while a search is active the actions reach only
    // the checked files the results show, and the selection is put right when the search ends.
    if searchState.search.isActive { return }
    let items = visiblePhotos
    guard let first = items.first else { clearSelection(); return }
    batchSelection.reconcile(with: items.map(\.id))
    let photo = items.first(where: { $0.id == selectionID && (isSelecting || batchSelection.ids.contains($0.id)) })
      ?? items.first(where: { $0.id == batchSelection.currentID }) ?? first
    batchSelection.preview(photo.id, keepingSelection: isSelecting)
    if reload { selectionID = nil }
    preview(photo)
  }
  func clearSelection() {
    previews.clearPlayback()
    selectionID = nil
    batchSelection.replace(with: nil)
    selectionMissing = false
    metadataTask?.cancel()
    metadata = ImageMetadata()
  }
  func makeUnavailable(record: LibraryRootInfo, url: URL? = nil) {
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
  func loadFavorites(rootID: UUID) {
    guard let feature = previews.library.favorites, feature.isActive else { favorites = []; return }
    do { favorites = try feature.favorites(rootID: rootID) }
    catch { errorMessage = "Could not load pins: \(error.localizedDescription)" }
  }
  func loadChangeState(rootID: UUID) {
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
  func recordListing(folder: String, files: [PhotoItem]) {
    let listed = files.filter { $0.archiveID == nil && $0.folderRelativePath == folder }
    recordBaseline(folder: folder, files: listed)
    guard let rootID = activeRootID, !openedTimes.isEmpty, let feature = previews.library.favorites, feature.isActive,
          let dropped = try? feature.pruneOpened(rootID: rootID, folder: folder, keeping: Set(listed.map(\.relativePath))) else { return }
    for key in dropped { openedTimes.removeValue(forKey: key) }
  }
  // A whole-library scan sets baselines for folders not listed before, written when it ends (see
  // `flushScanBaselines`). It never drops opened times: it skips folders the tree shows, so absence proves nothing.
  func recordRemoteBaselines() {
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
  func holdOpened(_ targets: [PhotoItem]) {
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
  func forgetOpened(_ deleted: [PhotoItem]) {
    guard tracksChanges, let feature = previews.library.favorites, feature.isActive else { return }
    guard let dropped = try? feature.forgetOpened(keys: trackingKeys(deleted.filter { $0.archiveID == nil }),
                                                  heldKeys: trackingKeys(deleted.filter { $0.archiveID != nil })) else { return }
    for key in dropped { openedTimes.removeValue(forKey: key) }
  }
  func record(_ id: UUID) -> LibraryRootInfo? { try? previews.library.catalog?.record(id) }
  func reloadRecents() {
    guard let catalog = previews.library.catalog, catalog.isActive else { return }
    do { recentFolders = try catalog.recents() }
    catch { errorMessage = "Could not load folders: \(error.localizedDescription)" }
  }
  func metadataReaderChanged() {
    guard !isClosing else { return }
    let metadataGeneration = selectedPhoto.flatMap { previews.media.metadataGeneration(for: $0) }
    guard metadataGeneration != self.metadataGeneration else { return }
    self.metadataGeneration = metadataGeneration
    metadataTask?.cancel()
    if metadataGeneration != nil, let photo = selectedPhoto { loadMetadata(for: photo) }
  }
  /// The folder, its filters or its files changed: the list is recomputed.
  func scopeChanged() {
    visibleCache = nil; listedCache = nil; kindCountsCache = nil; folderFileCountCache = nil; searchState.invalidateResults()
  }
}
