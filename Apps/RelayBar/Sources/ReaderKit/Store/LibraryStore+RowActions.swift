import AssetGrouping
import AppKit
import UniformTypeIdentifiers

extension LibraryStore {

  // MARK: A row's actions

  /// A row in the tree acts on itself from its right-click menu and its accessibility actions, as a row of the Remote
  /// Files window did: it is shown first, then the action runs on it (Task 109).
  var canActOnRow: Bool {
    !isClosing && !mutations.isFileOperation && !transfers.isExporting && !showsOpenChooser && !rootUnavailable && !isScanning
      && (!isRemote || hasRemoteAuthority)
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
      if hasNoPreview(photo) { transfers.exportFile(photo) }
      return
    }
    Task { [weak self] in
      guard let self, await hasNoPreviewOnceShown(photo), selectedPhoto?.id == photo.id else { return }
      transfers.exportFile(photo)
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
  public func performNoticeAction() {
    if let id = mutations.pendingDeletion?.noticeID, notice?.id == id { mutations.undoPendingDeletion() }
    else if notice?.actionTitle == "Undo" { mutations.undoTrash() }
    else if let url = notice?.reveal { transfers.revealInFinder(url) }
  }
  public func dismissNotice() { noticeTask?.cancel(); notice = nil }

  /// Opens, reopens or relocates a local library: the top level is listed and shown first, and only then does the
  /// whole-library scan start, when Subfolders needs it. Nothing here waits for the scan.
  func activate(url: URL, record: LibraryRootInfo) async {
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
}
