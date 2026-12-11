import Combine
import Composition
import DocumentReview
import Foundation
import PreviewSupport
import ReaderCore
import RemoteHostContracts

extension LibraryStore {
  static let baselineChunkSize = 96

  /// A library was left or opened: the whole-library scan of the one before is forgotten.
  func forgetLibraryScan(rootID: UUID?) {
    scanIndex.reset(rootID: rootID); libraryScan = LibraryScanStatus(); staleScanFolders = []; wholeScanRootID = nil
  }
  /// A folder on a host opens: what a scan of a library on this Mac found is forgotten.
  func forgetLocalScanForHost() {
    if scanIndex.rootID != nil { scanIndex.reset(rootID: nil); libraryScan = LibraryScanStatus(); wholeScanRootID = nil }
  }
  /// A library on this Mac opens: the last Subfolders notice and count go.
  func clearSubfolderProgress() { subfolderScanIssue = nil; scannedFolderCount = 0 }
  /// No library: no baselines or opened times.
  func forgetChangeState() { folderBaselines = [:]; openedTimes = [:]; tracksChanges = false }

  /// True for a file modified after its folder's baseline and after it was last shown in Files mode.
  public func isChanged(_ photo: PhotoItem) -> Bool {
    guard photo.archiveID == nil, photo.rootID == activeRootID else { return false }
    return ChangeTracking.isChanged(modified: ChangeTracking.modificationDate(of: photo),
      baseline: folderBaselines[photo.folderRelativePath], opened: openedTimes[photo.favoriteID])
  }

  public var includesSubfolders: Bool { remoteFolders != nil ? remoteIncludesSubfolders : localIncludesSubfolders }

  /// The saved Subfolders setting changed in Settings.
  func applyLocalIncludesSubfolders(_ value: Bool) {
    guard localIncludesSubfolders != value else { return }
    localIncludesSubfolders = value
    if localFolders != nil {
      if value { scanIfNeeded(force: true) }
      // A search still needs the scan, whatever Subfolders shows.
      else { if !search.isActive { endLocalScan(.stopped) }; subfolderScanIssue = nil }
      ensureValidSelection(reload: false)
    }
  }

  public func setIncludesSubfolders(_ value: Bool) async {
    guard !isClosing, !isFileOperation, filter != .archive else { return }
    if remoteFolders != nil {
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

  /// Stop, or Escape in Icons mode: ends the Subfolders scan and keeps what it has found.
  public func stopSubfolderScan() {
    guard isScanningSubfolders else { return }
    if localScanTask != nil { endLocalScan(.stopped) } else { cancelRemoteScan() }
    subfolderScanIssue = "Stopped. Showing folders loaded so far."
  }

  func cancelRemoteScan() {
    remoteScanTask?.cancel(); remoteScanTask = nil; remoteScanGeneration = UUID()
    isScanningSubfolders = false; subfolderScanIssue = nil; scannedFolderCount = 0
  }

  func startRemoteScan() {
    guard !isClosing, let index = remoteFolders, let feature = previews.remoteLibrary.feature, feature.isActive,
          remoteIncludesSubfolders, !isScanning else { return }
    cancelRemoteScan()
    let token = UUID(); remoteScanGeneration = token
    let path = folderOnShow
    isScanningSubfolders = true
    remoteScanTask = Task { [weak self] in
      do {
        try await feature.scan(index, path: path) { [weak self] snapshot in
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

  /// A file operation ends a running Subfolders scan first, so a batch read before the change cannot put back what it
  /// moved. Returns whether the walk of the whole library was running, to be started again after; the walk below a
  /// folder is not started again.
  func endScanForFileChange() -> Bool {
    if remoteFolders != nil { cancelRemoteScan() }
    guard localScanTask != nil else { return false }
    endLocalScan(.stopped)
    return true
  }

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
  private var needsSubfolderScan: Bool {
    viewMode == .contactSheet && localIncludesSubfolders && filter != .archive
  }
  /// The whole-library scan is needed for Subfolders, or for a search, which covers the whole library in either mode
  /// and with Subfolders on or off.
  private var needsLocalScan: Bool {
    !isClosing && localFolders != nil && (needsSubfolderScan || search.isActive)
      && activeRootID != nil && !rootUnavailable && !isFileOperation
  }

  /// For features that need every file of the library, such as a search across it: starts the whole-library scan
  /// unless one has run or is running for the library on show. A local library only.
  public func requestLibraryScan() {
    guard !isClosing, let local = localFolders, !rootUnavailable, activeRootID == local.rootID,
          wholeScanRootID != local.rootID, previews.library.canScan else { return }
    startWholeScan(local)
  }

  /// Starts the Subfolders scan when the folder on show needs one. `force` scans the whole library again, as opening
  /// it, Refresh and entering Icons mode do. Otherwise only a folder no scan has listed or will reach is scanned, on
  /// its own, and what earlier scans found is kept: a running scan is pointed at it, so it comes next.
  func scanIfNeeded(force: Bool = false) {
    guard needsLocalScan, let local = localFolders, previews.library.canScan, activeRootID == local.rootID else { return }
    let rootID = local.rootID
    // Subfolders scans again when forced, as before; a search only needs a scan that did not finish to run again.
    let again = force && (needsSubfolderScan || (search.isActive && !libraryScan.isScanning && libraryScan.phase != .finished))
    if again || scanIndex.rootID != rootID { startWholeScan(local); return }
    let folder = selectedFolderPath
    guard !scanIndex.hasListed(folder) else { return }
    if localScanTask != nil {
      // A scan that has stopped taking folders is about to finish; it looks again when it does.
      _ = localScanInbox?.add(folder)
      return
    }
    guard !scanAttempts.contains(folder) else { return }
    startLocalScan(local, starts: [folder])
  }

  private func startWholeScan(_ local: LocalFolderIndex) {
    let rootID = local.rootID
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
    startLocalScan(local, starts: reachable ? [""] : ["", folder])
  }

  private func startLocalScan(_ local: LocalFolderIndex, starts: [String]) {
    endLocalScan(nil)
    let libraryRoot = local.root, rootID = local.rootID
    let authorized: URL
    guard let scanning = previews.library.scanning else {
      failLocalScan(CompositionError("Local scanning is unavailable."), root: libraryRoot, rootID: rootID)
      return
    }
    do { authorized = try scanning.authorizeLibraryScan(root: libraryRoot, rootID: rootID) }
    catch { failLocalScan(error, root: libraryRoot, rootID: rootID); return }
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
          try await scanning.scanLibrary(root: libraryRoot, authorized: authorized, rootID: rootID, starts: starts,
                                         limits: limits, inbox: inbox) { continuation.yield($0) }
          continuation.finish()
        } catch { continuation.finish(throwing: error) }
      }
      continuation.onTermination = { _ in producer.cancel() }
    }
    localScanTask = Task { [weak self] in
      do {
        for try await batch in stream {
          guard let self, localScanToken == token else { return }
          defer { withExtendedLifetime(self) {} }
          await recordScanBaselines(batch, rootID: rootID, token: token)
          guard localScanToken == token, !Task.isCancelled else { return }
          applyScanBatch(batch, root: libraryRoot)
          if batch.finished { return }
        }
        guard let self, localScanToken == token else { return }
        failLocalScan(CancellationError(), root: libraryRoot, rootID: rootID)
      } catch {
        guard let self, localScanToken == token else { return }
        failLocalScan(error, root: libraryRoot, rootID: rootID)
      }
    }
  }

  /// Adds a batch to `photos`. The work is proportional to the batch: the file list is copied once to publish
  /// it, and searched or sorted again only to replace folders an earlier scan put there.
  private func applyScanBatch(_ batch: LibraryScanBatch, root libraryRoot: URL) {
    let stage = ReaderStage.start()
    defer { ReaderStage.end("storeMerge", stage) }
    guard !isClosing, let rootID = activeRootID, scanIndex.rootID == rootID, localFolders?.root == libraryRoot else {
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
      if folderIndex?.cachedFiles(at: folder.path) != nil { staleScanFolders.remove(folder.path); continue }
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
      applyScannedFiles(added: added, replacedFolders: replaced, archive: batch.archive, recovered: batch.recovered,
                        scopeStable: batch.skipped.isEmpty && batch.packages.isEmpty)
    } else if !batch.skipped.isEmpty || !batch.packages.isEmpty {
      scopeChanged(); search.filesChanged()
    }
    var status = libraryScan
    status.folders = scanIndex.listedFolders.count; status.files = scanIndex.fileCount
    status.skipped += batch.skipped; status.unreadable = scanIndex.unreadable.count; status.revision += 1
    scannedFolderCount = status.folders
    if batch.finished {
      status.phase = .finished; status.limit = batch.limit
    }
    libraryScan = status
    if selectionID == nil { ensureValidSelection(reload: false) }
    scanApplyTime += started.duration(to: .now)
    if batch.finished { finishLocalScan(batch) }
  }

  private func applyScannedFiles(added: [PhotoItem], replacedFolders: Set<String>, archive: [PhotoItem]?,
                                 recovered: Set<URL>, scopeStable: Bool) {
    if replacedFolders.isEmpty && recovered.isEmpty
        && (archive == nil || archive?.isEmpty == true && !photos.contains(where: { $0.archiveID != nil })) {
      appendScanFiles(added, scopeStable: scopeStable)
      return
    }
    var next = photos
    if !replacedFolders.isEmpty { next.removeAll { $0.archiveID == nil && replacedFolders.contains($0.folderRelativePath) } }
    if let archive { next.removeAll { $0.archiveID != nil }; next += archive }
    next += added
    if !recovered.isEmpty { next.removeAll { $0.archiveID == nil && recovered.contains($0.url) } }
    photos = next
  }

  private func finishLocalScan(_ batch: LibraryScanBatch) {
    localScanTask = nil; localScanInbox = nil; localScanToken = UUID()
    isScanningSubfolders = false
    subfolderScanIssue = scanNotice(libraryScan)
    if !batch.warnings.isEmpty { errorMessage = batch.warnings.prefix(8).joined(separator: "\n\n") }
    logScan("finished")
    prepareForSearch()
    // A folder chosen while the scan ran that it did not reach is scanned on its own now.
    scanIfNeeded()
    refreshScanFolders()
  }

  private func failLocalScan(_ error: Error, root: URL, rootID: UUID) {
    localScanTask = nil; localScanInbox = nil; localScanToken = UUID()
    isScanningSubfolders = false
    let cancelled = error is CancellationError
    libraryScan.phase = cancelled ? .stopped : .failed
    logScan(cancelled ? "ended" : "failed")
    refreshScanFolders()
    guard !cancelled, activeRootID == rootID else { return }
    if previews.library.canScan, let record = record(rootID) {
      makeUnavailable(record: record, url: root)
    } else {
      subfolderScanIssue = error.localizedDescription
    }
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
        folderIndex?.cachedFiles(at: folder.path) == nil {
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

  // MARK: Keeping the whole-library scan current

  /// Folders only the whole-library scan listed that a change on disk touched: they are listed again off the main
  /// actor, new folders below them walked and gone ones dropped, so Subfolders and search stay current. The tree's
  /// own folders are listed again by the tree, as before.
  func scanFoldersChanged(_ paths: Set<String>, all: Bool) {
    guard let local = localFolders, let rootID = activeRootID, scanIndex.rootID == rootID,
          !scanIndex.listedFolders.isEmpty else { return }
    if all {
      // The file system could not say what changed below the root: a scan that is needed runs again.
      if needsLocalScan, localScanTask == nil, previews.library.canScan, local.rootID == rootID { startWholeScan(local) }
      return
    }
    let tree = folderIndex
    for path in paths {
      for folder in [path, (path as NSString).deletingLastPathComponent] where tree?.cachedFiles(at: folder) == nil && scanIndex.hasListed(folder) {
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
        guard let local = self.localFolders, let scanning = self.previews.library.scanning, scanning.isActive,
              let rootID = self.activeRootID, local.rootID == rootID, self.scanIndex.rootID == rootID else { break }
        let index = self.scanIndex, generation = index.generation
        let known = Set(index.listedFolders)
        let previous = Dictionary(uniqueKeysWithValues: folders.map { ($0, index.children(of: $0) ?? []) })
        let limit = max(folders.count, self.scanLimits.folders - known.count)
        guard let batch = try? await scanning.relist(root: local.root, rootID: rootID, folders: folders, known: known,
                                                     previous: previous, limit: limit) else { continue }
        guard !self.isClosing, index.generation == generation, self.activeRootID == rootID else { continue }
        self.applyScanRefresh(batch)
      }
      self?.scanRefreshTask = nil
    }
  }

  /// A relisting replaces those folders' files where the tree does not list them, and drops what has gone.
  private func applyScanRefresh(_ batch: LibraryScanBatch) {
    let tree = folderIndex
    var replaced = Set<String>(), added: [PhotoItem] = []
    for path in batch.gone {
      let prefix = path + "/"
      for folder in scanIndex.listedFolders where folder.isSameFolder(path, onThisMac: true) || folder.hasFolderPrefix(prefix, onThisMac: true) {
        replaced.insert(folder)
      }
    }
    scanIndex.install(batch)
    for folder in batch.folders where tree?.cachedFiles(at: folder.path) == nil {
      replaced.insert(folder.path)
      added += folder.files
    }
    replaced = replaced.filter { tree?.cachedFiles(at: $0) == nil }
    if !replaced.isEmpty {
      applyScannedFiles(added: added, replacedFolders: replaced, archive: nil, recovered: [], scopeStable: false)
    }
    var status = libraryScan
    status.folders = scanIndex.listedFolders.count; status.files = scanIndex.fileCount; status.revision += 1
    status.skipped += batch.skipped.filter { !status.skipped.contains($0) }
    libraryScan = status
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

  /// The folders a tree on a host listed as they were expanded get their baselines; a tree on this Mac names none.
  func recordRemoteBaselines() {
    guard tracksChanges, !isClosing, let tree = folderIndex, let rootID = activeRootID,
          let feature = previews.library.favorites, feature.isActive else { return }
    var missing: [String: Date] = [:]
    for path in tree.foldersListed(since: .distantPast) where folderBaselines[path] == nil {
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

  func appendScanFiles(_ added: [PhotoItem], scopeStable: Bool) {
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
}
