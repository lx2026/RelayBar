import Combine
import Composition
import DocumentReview
import Foundation
import PreviewSupport
import ReaderCore
import RemoteHostContracts

/// The Subfolders scans, on this Mac and on a host: the whole-library scan and its index, keeping it current as files
/// change, the Subfolders settings, the generation that ends a superseded read, and the folders' baselines and
/// opened times behind the changed marks. What it needs of the window it asks through `LibraryScansContext`.
@MainActor public final class LibraryScans: ObservableObject {
  private weak var context: (any LibraryScansContext)?
  private var host: any LibraryScansContext { context! }
  private weak var operationState: (any FileOperationState)?
  /// The file operations: a scan does not start while one runs.
  private var operations: any FileOperationState { operationState! }
  private weak var searchState: (any ScanSearch)?
  /// The library search: it needs the whole-library scan, and reads what each batch adds.
  private var search: any ScanSearch { searchState! }
  init(localIncludesSubfolders: Bool) { self.localIncludesSubfolders = localIncludesSubfolders }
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
  /// The file shown in Files mode was opened at `modified`.
  func markOpened(_ key: String, at modified: Date) { openedTimes[key] = modified }
  /// A new folder on a host starts with Subfolders off.
  func resetRemoteIncludesSubfolders() { remoteIncludesSubfolders = false }
  /// The folder on show is being read, or its read ended.
  func setReading(_ value: Bool) { isScanning = value }
  /// The read of a folder on a host that `endScan` ends.
  func trackRemoteRead(_ task: Task<ScanResult, Error>) { remoteTask = task }
  /// A file was added to `photos` outside any listing; a scan's batch replaces its folder.
  func noteLooseFolder(_ folder: String) { looseFolders.insert(folder) }
  /// A folder's own listing replaced its files; no scan's batch needs to replace them.
  func folderListed(_ folder: String) { staleScanFolders.remove(folder); looseFolders.remove(folder) }
  /// Subfolders on this Mac changed in Settings.
  func applyLocalIncludesSubfolders(_ value: Bool) {
    guard localIncludesSubfolders != value else { return }
    localIncludesSubfolders = value
    if !host.isRemote {
      if value { scanIfNeeded(force: true) }
      // A search still needs the scan, whatever Subfolders shows.
      else { if !search.isSearchActive { endLocalScan(.stopped) }; subfolderScanIssue = nil }
      host.ensureValidSelection(reload: false)
    }
  }
  deinit {
    localScanTask?.cancel()
    remoteTask?.cancel()
    remoteScanTask?.cancel()
  }
  /// The window closes: the read of a folder on a host and the Subfolders scan there end.
  func cancelReads() { remoteTask?.cancel(); remoteScanTask?.cancel() }
  /// Waits for the read of a folder on a host to end, as the window closes.
  func joinRemoteRead() async { _ = try? await remoteTask?.value }
  /// Waits for the Subfolders scan on a host to end, as the window closes.
  func joinRemoteScan() async { await remoteScanTask?.value }
  func attach(_ context: any LibraryScansContext, operations: any FileOperationState, search: any ScanSearch) {
    self.context = context; operationState = operations; searchState = search
  }

  /// Each listed folder's baseline by path, and the modification time each file had when it was last shown in
  /// Files mode, keyed like favourites.
  @Published public internal(set) var folderBaselines: [String: Date] = [:]
  @Published public internal(set) var openedTimes: [String: Date] = [:]
  /// True while the catalog can keep baselines and opened times.
  var tracksChanges = false
  /// True for a file modified after its folder's baseline and after it was last shown in Files mode.
  public func isChanged(_ photo: PhotoItem) -> Bool {
    guard photo.archiveID == nil, photo.rootID == host.activeRootID else { return false }
    return ChangeTracking.isChanged(modified: ChangeTracking.modificationDate(of: photo),
      baseline: folderBaselines[photo.folderRelativePath], opened: openedTimes[photo.favoriteID])
  }

  @Published public private(set) var localIncludesSubfolders: Bool { didSet { host.scopeChanged() } }
  @Published public private(set) var remoteIncludesSubfolders = false { didSet { host.scopeChanged() } }

  /// True while the Subfolders scan runs, for a local or a remote library. It never makes the folder "reading".
  @Published public internal(set) var isScanningSubfolders = false
  @Published public internal(set) var scannedFolderCount = 0
  /// The incomplete-scan notice: limits reached, folders skipped or not read, or a Stop.
  @Published public internal(set) var subfolderScanIssue: String?
  /// How far the local whole-library scan behind Subfolders has got. With `scanIndex`, the API Task 091's
  /// library-wide search builds on.
  @Published public internal(set) var libraryScan = LibraryScanStatus()
  /// The files the local whole-library scan found for the library on show, by folder.
  public let scanIndex = LibraryScanIndex()
  public var includesSubfolders: Bool { host.isRemote ? remoteIncludesSubfolders : localIncludesSubfolders }

  @Published public internal(set) var isScanning = false

  var localScanTask: Task<Void, Never>?
  var localScanToken = UUID()
  var localScanInbox: LibraryScanInbox?
  /// Folders whose files in `photos` came from an earlier scan of this library; a new scan's batch replaces them.
  var staleScanFolders: Set<String> = []
  /// Folders with single entries added outside any listing (a file chosen by link); a scan's batch replaces them.
  var looseFolders: Set<String> = []
  static let baselineChunkSize = 96
  var observedBaselineChunk: ((Int) -> Void)?
  var scanStarted = ContinuousClock.now
  /// Main-actor time spent applying the running scan's batches, for the log and the tests.
  var scanApplyTime = Duration.zero
  /// Where the local scan stops; tests lower it.
  var scanLimits = LibraryScanLimits.standard

  var remoteTask: Task<ScanResult, Error>?

  private var remoteScanTask: Task<Void, Never>?
  private var remoteScanGeneration = UUID()

  var scanGeneration = UUID()

  public func setIncludesSubfolders(_ value: Bool) async {
    guard !host.isClosing, !operations.isFileOperation, host.filter != .archive else { return }
    if host.isRemote {
      remoteIncludesSubfolders = value
      cancelRemoteScan()
      if value { startRemoteScan() }
      else {
        host.photos = host.photos.filter { $0.folderRelativePath == host.remotePath }
        host.ensureValidSelection(reload: false)
      }
    } else {
      do { try await host.previews.updatePreferences { $0.localIncludesSubfolders = value } }
      catch { host.errorMessage = error.localizedDescription }
    }
  }

  /// Stop, or Escape in Icons mode: ends the Subfolders scan and keeps what it has found.
  public func stopSubfolderScan() {
    guard isScanningSubfolders else { return }
    if host.isRemote { cancelRemoteScan() } else { endLocalScan(.stopped) }
    subfolderScanIssue = "Stopped. Showing folders loaded so far."
  }
  func cancelRemoteScan() {
    remoteScanTask?.cancel(); remoteScanTask = nil; remoteScanGeneration = UUID()
    isScanningSubfolders = false; subfolderScanIssue = nil; scannedFolderCount = 0
  }
  func startRemoteScan() {
    guard !host.isClosing, let tree = host.remoteFolders, remoteIncludesSubfolders, !isScanning,
          let feature = host.previews.remoteLibrary.feature, feature.isActive else { return }
    cancelRemoteScan()
    let token = UUID(); remoteScanGeneration = token
    let path = host.remotePath
    isScanningSubfolders = true
    remoteScanTask = Task { [weak self] in
      do {
        try await feature.scan(tree, path: path) { [weak self] snapshot in
          guard let self, let host = self.context, self.remoteScanGeneration == token else { return }
          let wasEmpty = host.photos.isEmpty
          host.photos = snapshot.files
          self.scannedFolderCount = snapshot.folders
          let issues = snapshot.issues + [Self.skippedNotice(snapshot.skipped)].compactMap { $0 }
          self.subfolderScanIssue = issues.isEmpty ? nil : issues.joined(separator: "\n")
          self.isScanningSubfolders = !snapshot.finished
          if wasEmpty && host.selectionID == nil { host.ensureValidSelection(reload: false) }
        }
      } catch {
        guard let self, self.context != nil, self.remoteScanGeneration == token else { return }
        self.isScanningSubfolders = false
        if !(error is CancellationError) { self.subfolderScanIssue = error.localizedDescription }
      }
    }
  }

  /// A file operation on this Mac ends a running Subfolders scan first, so a batch read before the change cannot
  /// put back what it moved. Returns whether one was running.
  func endScanForFileChange() -> Bool {
    guard localScanTask != nil else { return false }
    endLocalScan(.stopped)
    return true
  }


  /// Folders this library's scans were started from since the last whole scan; none is tried twice on its own.
  var scanAttempts: Set<String> = []
  /// The library whose whole-library scan has run or is running.
  var wholeScanRootID: UUID?
  var pendingScanRefresh: Set<String> = []
  var scanRefreshTask: Task<Void, Never>?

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
  private var needsSubfolderScan: Bool { host.viewMode == .contactSheet && localIncludesSubfolders && host.filter != .archive }
  /// The whole-library scan is needed for Subfolders, or for a search, which covers the whole library in either mode
  /// and with Subfolders on or off.
  private var needsLocalScan: Bool {
    !host.isClosing && !host.isRemote && (needsSubfolderScan || search.isSearchActive)
      && host.rootURL != nil && host.activeRootID != nil && !host.rootUnavailable && !operations.isFileOperation
  }

  /// For features that need every file of the library, such as a search across it: starts the whole-library scan
  /// unless one has run or is running for the library on show. A local library only.
  public func requestLibraryScan() {
    guard !host.isClosing, !host.isRemote, !host.rootUnavailable, let rootURL = host.rootURL, let rootID = host.activeRootID,
          wholeScanRootID != rootID, let scanning = host.previews.library.scanning, scanning.isActive else { return }
    startWholeScan(rootURL: rootURL, rootID: rootID, scanning: scanning)
  }

  /// Starts the Subfolders scan when the folder on show needs one. `force` scans the whole library again, as opening
  /// it, Refresh and entering Icons mode do. Otherwise only a folder no scan has listed or will reach is scanned, on
  /// its own, and what earlier scans found is kept: a running scan is pointed at it, so it comes next.
  func scanIfNeeded(force: Bool = false) {
    guard needsLocalScan, let rootURL = host.rootURL, let rootID = host.activeRootID,
          let scanning = host.previews.library.scanning, scanning.isActive else { return }
    // Subfolders scans again when forced, as before; a search only needs a scan that did not finish to run again.
    let again = force && (needsSubfolderScan || (search.isSearchActive && !libraryScan.isScanning && libraryScan.phase != .finished))
    if again || scanIndex.rootID != rootID { startWholeScan(rootURL: rootURL, rootID: rootID, scanning: scanning); return }
    let folder = host.selectedFolderPath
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
    let folder = host.selectedFolderPath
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
          guard let self, let window = self.context, localScanToken == token else { return }
          // The window stays while the batch is recorded and applied, as it did when the store ran the scan.
          defer { withExtendedLifetime(window) {} }
          await recordScanBaselines(batch, rootID: rootID, token: token)
          guard localScanToken == token, !Task.isCancelled else { return }
          applyScanBatch(batch, rootURL: rootURL)
          if batch.finished { return }
        }
        guard let self, self.context != nil, localScanToken == token else { return }
        failLocalScan(CancellationError(), rootURL: rootURL, rootID: rootID)
      } catch {
        guard let self, self.context != nil, localScanToken == token else { return }
        failLocalScan(error, rootURL: rootURL, rootID: rootID)
      }
    }
  }

  /// Adds a batch to `photos`. The work is proportional to the batch: the file list is copied once to publish
  /// it, and searched or sorted again only to replace folders an earlier scan put there.
  private func applyScanBatch(_ batch: LibraryScanBatch, rootURL: URL) {
    let stage = ReaderStage.start()
    defer { ReaderStage.end("storeMerge", stage) }
    guard !host.isClosing, let rootID = host.activeRootID, scanIndex.rootID == rootID, self.host.rootURL == rootURL else {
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
      if host.localFolders?.results[folder.path] != nil { staleScanFolders.remove(folder.path); continue }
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
      if replaced.isEmpty && (batch.archive == nil || batch.archive?.isEmpty == true && !host.photos.contains(where: { $0.archiveID != nil })) && batch.recovered.isEmpty {
        host.appendScanFiles(added, scopeStable: batch.skipped.isEmpty && batch.packages.isEmpty)
      } else {
        var next = host.photos
        if !replaced.isEmpty { next.removeAll { $0.archiveID == nil && replaced.contains($0.folderRelativePath) } }
        if let archive = batch.archive { next.removeAll { $0.archiveID != nil }; next += archive }
        next += added
        if !batch.recovered.isEmpty { next.removeAll { $0.archiveID == nil && batch.recovered.contains($0.url) } }
        host.photos = next
      }
    } else if !batch.skipped.isEmpty || !batch.packages.isEmpty { host.scopeChanged(); search.filesChanged() }
    var status = libraryScan
    status.folders = scanIndex.listedFolders.count; status.files = scanIndex.fileCount
    status.skipped += batch.skipped; status.unreadable = scanIndex.unreadable.count; status.revision += 1
    scannedFolderCount = status.folders
    if batch.finished {
      status.phase = .finished; status.limit = batch.limit
      if let tree = batch.rootFolder { host.rootFolder = tree }
    }
    libraryScan = status
    if host.selectionID == nil { host.ensureValidSelection(reload: false) }
    scanApplyTime += started.duration(to: .now)
    if batch.finished { finishLocalScan(batch) }
  }


  private func finishLocalScan(_ batch: LibraryScanBatch) {
    localScanTask = nil; localScanInbox = nil; localScanToken = UUID()
    isScanningSubfolders = false
    subfolderScanIssue = scanNotice(libraryScan)
    if !batch.warnings.isEmpty { host.errorMessage = batch.warnings.prefix(8).joined(separator: "\n\n") }
    logScan("finished")
    if !search.isSearchActive { search.prepareForSearch() }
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
    guard !cancelled, host.activeRootID == rootID else { return }
    if host.previews.library.canScan, let record = host.record(rootID) { host.makeUnavailable(record: record, url: rootURL) }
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
    guard tracksChanges, let feature = host.previews.library.favorites else { return }
    var chunk: [String: Date] = [:], committed: [String: Date] = [:]
    var writeTime = Duration.zero
    defer {
      if host.activeRootID == rootID, !host.isClosing, !committed.isEmpty {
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
        host.localFolders?.results[folder.path] == nil {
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
    guard !host.isRemote, let rootID = host.activeRootID, scanIndex.rootID == rootID, !scanIndex.listedFolders.isEmpty else { return }
    if all {
      // The file system could not say what changed below the root: a scan that is needed runs again.
      if needsLocalScan, localScanTask == nil, let rootURL = host.rootURL, let scanning = host.previews.library.scanning, scanning.isActive {
        startWholeScan(rootURL: rootURL, rootID: rootID, scanning: scanning)
      }
      return
    }
    let tree = host.localFolders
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
    scanRefreshTask = try? host.presentation.task { [weak self] in
      while let self, let host = self.context, !host.isClosing, !self.pendingScanRefresh.isEmpty {
        let folders = Array(self.pendingScanRefresh)
        self.pendingScanRefresh = []
        guard let rootURL = self.host.rootURL, let rootID = host.activeRootID, self.scanIndex.rootID == rootID,
              let scanning = host.previews.library.scanning, scanning.isActive else { break }
        let index = self.scanIndex, generation = index.generation
        let known = Set(index.listedFolders)
        let previous = Dictionary(uniqueKeysWithValues: folders.map { ($0, index.children(of: $0) ?? []) })
        let limit = max(folders.count, self.scanLimits.folders - known.count)
        guard let batch = try? await scanning.relist(root: rootURL, rootID: rootID, folders: folders, known: known,
                                                     previous: previous, limit: limit) else { continue }
        guard !host.isClosing, index.generation == generation, host.activeRootID == rootID else { continue }
        self.applyScanRefresh(batch)
      }
      self?.scanRefreshTask = nil
    }
  }
  /// A relisting replaces those folders' files where the tree does not list them, and drops what has gone.
  private func applyScanRefresh(_ batch: LibraryScanBatch) {
    let tree = host.localFolders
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
      var next = host.photos
      next.removeAll { $0.archiveID == nil && replaced.contains($0.folderRelativePath) }
      host.photos = next + added
    }
    var status = libraryScan
    status.folders = scanIndex.listedFolders.count; status.files = scanIndex.fileCount; status.revision += 1
    status.skipped += batch.skipped.filter { !status.skipped.contains($0) }
    libraryScan = status
  }

  func loadChangeState(rootID: UUID) {
    folderBaselines = [:]; openedTimes = [:]; tracksChanges = false
    guard let feature = host.previews.library.favorites, feature.isActive,
          let state = try? feature.changeState(rootID: rootID) else { return }
    folderBaselines = state.baselines; openedTimes = state.opened; tracksChanges = true
  }
  /// A folder's first listing sets its baseline from the files in it.
  private func recordBaseline(folder: String, files: [PhotoItem]) {
    guard tracksChanges, folderBaselines[folder] == nil, let rootID = host.activeRootID,
          let feature = host.previews.library.favorites, feature.isActive,
          let baseline = try? feature.recordBaseline(rootID: rootID, folder: folder, baseline: ChangeTracking.baseline(of: files)) else { return }
    folderBaselines[folder] = baseline
  }
  /// One folder's own listing: its baseline the first time, and its opened times for files it no longer has.
  /// Only this listing can tell that one of its files is gone; the reader's own moves are kept for Undo and Restore.
  func recordListing(folder: String, files: [PhotoItem]) {
    let listed = files.filter { $0.archiveID == nil && $0.folderRelativePath == folder }
    recordBaseline(folder: folder, files: listed)
    guard let rootID = host.activeRootID, !openedTimes.isEmpty, let feature = host.previews.library.favorites, feature.isActive,
          let dropped = try? feature.pruneOpened(rootID: rootID, folder: folder, keeping: Set(listed.map(\.relativePath))) else { return }
    for key in dropped { openedTimes.removeValue(forKey: key) }
  }
  // A whole-library scan sets baselines for folders not listed before, written when it ends (see
  // `flushScanBaselines`). It never drops opened times: it skips folders the tree shows, so absence proves nothing.
  func recordRemoteBaselines() {
    guard tracksChanges, !host.isClosing, let tree = host.remoteFolders, let rootID = host.activeRootID,
          let feature = host.previews.library.favorites, feature.isActive else { return }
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
    guard tracksChanges, let feature = host.previews.library.favorites, feature.isActive else { return }
    try? feature.holdOpened(keys: trackingKeys(targets).intersection(openedTimes.keys))
  }
  /// The keys files' opened times are kept under. An archived remote file's companions keep the paths they had
  /// before it was archived, as Archive held them under those.
  private func trackingKeys(_ photos: [PhotoItem]) -> Set<String> {
    Set(host.photos.flatMap { photo in
      let originals = photo.remote?.originals.dropFirst() ?? []
      let paths = originals.count == photo.companions.count && !originals.isEmpty ? Array(originals) : photo.companions.map(\.relativePath)
      return [photo.favoriteID] + paths.map { FavoriteRecord.makeKey(rootID: photo.rootID, relativePath: $0) }
    })
  }
  /// Drops the opened times of files a remote Delete removed for good. An archived file's entry, held since it was
  /// archived, goes too unless a file listed at its path since has taken it over.
  func forgetOpened(_ deleted: [PhotoItem]) {
    guard tracksChanges, let feature = host.previews.library.favorites, feature.isActive else { return }
    guard let dropped = try? feature.forgetOpened(keys: trackingKeys(deleted.filter { $0.archiveID == nil }),
                                                  heldKeys: trackingKeys(deleted.filter { $0.archiveID != nil })) else { return }
    for key in dropped { openedTimes.removeValue(forKey: key) }
  }

}

/// What `LibraryScans` needs of the window: where the library is and which folder is on show, its trees, to add what
/// a scan found to its files and keep the selection valid, to mark a library unavailable when its scan finds it gone,
/// and to show an error.
@MainActor protocol LibraryScansContext: AnyObject {
  var isClosing: Bool { get }
  var previews: ReaderComposition { get }
  var presentation: EffectScope { get }
  var errorMessage: String? { get set }
  var isRemote: Bool { get }
  var rootURL: URL? { get }
  var activeRootID: UUID? { get }
  var rootUnavailable: Bool { get }
  var localFolders: LocalFolderIndex? { get }
  var remoteFolders: RemoteFolderIndex? { get }
  var remotePath: String { get }
  var selectedFolderPath: String { get }
  var viewMode: ReaderViewMode { get }
  var filter: PhotoFilter { get }
  var selectionID: PhotoItem.ID? { get }
  var photos: [PhotoItem] { get set }
  var rootFolder: FolderNode? { get set }
  func scopeChanged()
  func appendScanFiles(_ added: [PhotoItem], scopeStable: Bool)
  func ensureValidSelection(reload: Bool)
  func record(_ id: UUID) -> LibraryRootInfo?
  func makeUnavailable(record: LibraryRootInfo, url: URL?)
}

/// What a transfer needs of the scans: whether the folder on show is being read.
@MainActor protocol ScanActivity: AnyObject {
  var isScanning: Bool { get }
}

/// What a file operation needs of the scans: it waits for the read on show, ends a running Subfolders scan before it
/// changes files and starts it again after, and keeps or drops the opened times of the files it moves.
@MainActor protocol ScanControl: ScanActivity {
  func endScanForFileChange() -> Bool
  func scanIfNeeded(force: Bool)
  func cancelRemoteScan()
  func holdOpened(_ targets: [PhotoItem])
  func forgetOpened(_ deleted: [PhotoItem])
}

/// What a search needs of the scans: the whole-library scan, its index and how far it got, and the Subfolders scan
/// on a host that grows what a search covers.
@MainActor protocol SearchScans: AnyObject {
  var libraryScan: LibraryScanStatus { get }
  var scanIndex: LibraryScanIndex { get }
  var isScanningSubfolders: Bool { get }
  func requestLibraryScan()
}

extension LibraryScans: ScanControl, SearchScans {}

/// What a scan needs of the library search: whether one is active, as it needs the whole library; to tell it the
/// files changed; and to have its reading ready once a scan ends.
@MainActor protocol ScanSearch: AnyObject {
  var isSearchActive: Bool { get }
  func filesChanged()
  func prepareForSearch()
}

extension LibrarySearchState: ScanSearch {
  var isSearchActive: Bool { search.isActive }
  func filesChanged() { search.filesChanged() }
  func prepareForSearch() { (currentSearchProvider() as? FileListSearch)?.prepare() }
}
