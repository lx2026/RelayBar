import Foundation

extension LibraryStore {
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
    forgetLibraryScan(rootID: nil)
    clearSelection(); photos = []; rootURL = nil; activeRootID = nil; shownLocation = nil
    rootName = ""; selectedFolderPath = ""; filter = .all; rootUnavailable = false; isFocusMode = false
    forgetChangeState()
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
    metadata = ImageMetadata(identity: [MetadataRow(label: "Type", value: photo.typeName),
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
    forgetLibraryScan(rootID: nil)
    clearSelection()
    photos = []
    rootName = record.displayName
    activeRootID = record.id
    rootURL = url
    rootUnavailable = true
    isFocusMode = false
    viewMode = .inspect
    loadFavorites(rootID: record.id)
    forgetChangeState()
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
  func record(_ id: UUID) -> LibraryRootInfo? { try? previews.library.catalog?.record(id) }
  func reloadRecents() {
    guard let catalog = previews.library.catalog, catalog.isActive else { return }
    do {
      let ids = Set(folderPins.compactMap(\.localID))
      let refreshPins = !ids.isEmpty || !pinnedLocalFolders.isEmpty
      (recentFolders, pinnedLocalFolders) = try catalog.folders(pinned: ids)
      if refreshPins { folderPinsRevision &+= 1 }
    }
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
    visibleCache = nil; listedCache = nil; kindCountsCache = nil; folderFileCountCache = nil; searchResultsCache = nil
    scopeRevision &+= 1
  }
}
