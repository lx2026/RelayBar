import AssetGrouping
import AppKit
import UniformTypeIdentifiers

extension LibraryStore {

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
  // MARK: Remote Delete with Undo

  /// Edit ▸ Undo, ⌘Z, takes back a remote Delete while its notice with Undo is up (Task 109).
  public var canUndoPendingDeletion: Bool {
    guard !isClosing, let pending = pendingDeletion, let id = pending.noticeID else { return false }
    return notice?.id == id
  }
  public var undoPendingDeletionTitle: String { "Undo Delete \(pendingDeletion?.items.count ?? 0) Assets" }
  /// The items a remote Delete is waiting to send, in the order they were deleted.
  public var pendingDeletionItems: [PhotoItem] { pendingDeletion?.items ?? [] }
  func isHiddenForDeletion(_ photo: PhotoItem) -> Bool {
    deletionHidden.contains(photo.id) || deletionHidden.contains(photo.relativePath)
  }
  private static func deletionKeys(_ items: [PhotoItem]) -> [String] {
    items.flatMap { [$0.id, $0.relativePath] + $0.fileMembers.map(\.relativePath) }
  }

  /// Remote Delete: the items leave the listing at once and the selection moves on as after a deletion. The notice
  /// offers Undo; only when `remoteDeletionDelay` passes without Undo does the batch delete run. Deleting more during
  /// the wait adds to the same set and starts the wait again.
  func scheduleRemoteDeletion() {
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
  func setOperationProgress(_ count: Int) { operationProgress = count }
  func beginFileOperation(_ title: String, total: Int, stopsPlayback: Bool) {
    if case .failed = transfer?.phase { transfer = nil; transferRetry = nil }
    isFileOperation = true
    operationTitle = title
    operationTotal = total
    operationProgress = 0
    if stopsPlayback { previews.clearPlayback() }
  }
  func reportFailures(_ failures: [FileActionFailure], _ summary: String) {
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
