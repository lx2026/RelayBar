import PreviewSupport
import RemoteHostContracts
import Foundation

extension LibraryStore {

  // MARK: Ending a read, and the whole-library scan behind Subfolders

  /// Ends every read for the library on show: the folder listing an open is waiting for, the Subfolders scan of
  /// either kind and an Archive load. Their scanning state is cleared and a new generation begins, so a superseded
  /// read can neither leave its state behind nor commit. Every path that changes the generation goes through here.
  @discardableResult func endScan() -> UUID {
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
    !isClosing && !isRemote && (needsSubfolderScan || searchState.search.isActive)
      && rootURL != nil && activeRootID != nil && !rootUnavailable && !mutations.isFileOperation
  }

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
  func scanIfNeeded(force: Bool = false) {
    guard needsLocalScan, let rootURL, let rootID = activeRootID,
          let scanning = previews.library.scanning, scanning.isActive else { return }
    // Subfolders scans again when forced, as before; a search only needs a scan that did not finish to run again.
    let again = force && (needsSubfolderScan || (searchState.search.isActive && !libraryScan.isScanning && libraryScan.phase != .finished))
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
    } else if !batch.skipped.isEmpty || !batch.packages.isEmpty { scopeChanged(); searchState.search.filesChanged() }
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
        filter: filter == .archive ? .archive : .all, favorites: [], includeSubfolders: includesSubfolders,
        includeCompanions: showsSidecarFiles, onThisMac: !isRemote).count
    }
    if var counts = oldCounts {
      let additions = PhotoQuery.visiblePhotos(in: delta, folderRelativePath: selectedFolderPath, filter: filter,
        favorites: favorites, includeSubfolders: includesSubfolders, includeCompanions: showsSidecarFiles, onThisMac: !isRemote)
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

  private func finishLocalScan(_ batch: LibraryScanBatch) {
    localScanTask = nil; localScanInbox = nil; localScanToken = UUID()
    isScanningSubfolders = false
    subfolderScanIssue = scanNotice(libraryScan)
    if !batch.warnings.isEmpty { errorMessage = batch.warnings.prefix(8).joined(separator: "\n\n") }
    logScan("finished")
    if !searchState.search.isActive { (searchState.currentSearchProvider() as? FileListSearch)?.prepare() }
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
  func endLocalScan(_ phase: LibraryScanStatus.Phase?) {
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

  // MARK: Keeping the whole-library scan current

  /// Folders only the whole-library scan listed that a change on disk touched: they are listed again off the main
  /// actor, new folders below them walked and gone ones dropped, so Subfolders and search stay current. The tree's
  /// own folders are listed again by the tree, as before.
  func scanFoldersChanged(_ paths: Set<String>, all: Bool) {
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
