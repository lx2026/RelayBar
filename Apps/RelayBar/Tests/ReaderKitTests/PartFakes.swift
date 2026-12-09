import Combine
import Composition
import Foundation
import ReaderCore
import RemoteHostContracts
@testable import ReaderKit

// Fakes for running each part of the store alone: a folder index that hands out whatever services a test gives it,
// the services themselves, a window that records what the parts report, and the parts' links to one another. None of
// them knows a library on this Mac from one on a host; a test makes a library "like a host's" only by the services
// it hands out (a final removal, copies across, a walk below the folder), which is all a part may ever see.

/// A folder index holding the files a test puts in it. Its place is always a folder on this Mac: a part that asked
/// which side it is would get the same answer for every test's library.
@MainActor final class FakeFolderIndex: FolderIndex {
  var services = LibraryServices()
  var place: LibraryPlace { .local(rootID: rootID, root: URL(fileURLWithPath: "/fixture")) }
  let rootID = FakeContext.libraryID
  var rootFolder = ""
  private(set) var revision = 0
  private let changed = PassthroughSubject<Void, Never>()
  var changes: AnyPublisher<Void, Never> { changed.eraseToAnyPublisher() }
  var expandedFolders: Set<String> = [""]
  var loadingFolders: Set<String> = []
  /// What each folder lists, by path.
  var listings: [String: [PhotoItem]] = [:]
  /// The folders a test lists, and when a file was removed, by path.
  private(set) var listed: [String] = []
  private(set) var removedAt: [String: Date] = [:]

  func error(at folder: String) -> String? { nil }
  func setExpanded(_ folder: String, _ isExpanded: Bool) {}
  func reveal(_ folder: String) {}
  func cachedFiles(at folder: String) -> [PhotoItem]? { listings[folder].map(leavingOutRemovals) }
  func leavingOutRemovals<Item>(_ items: [Item], file: (Item) -> PhotoItem) -> [Item] {
    items.filter { removedAt[file($0).relativePath] == nil }
  }
  func leavingOutRemovals<Item>(_ items: [Item], listedAt asked: Date, path: (Item) -> String) -> [Item] {
    items.filter { item in removedAt[path(item)].map { $0 < asked } ?? true }
  }
  func list(_ folder: String, force: Bool) async throws -> ScanResult {
    listed.append(folder)
    let files = leavingOutRemovals(listings[folder] ?? [])
    return ScanResult(photos: files, rootFolder: FolderNode(id: folder, name: folder, relativePath: folder, photoCount: files.count,
                                                            children: []))
  }
  func contains(_ folder: String) -> Bool { true }
  func isTopOfDisk(_ folder: String) -> Bool { false }
  func childFolders(at folder: String) -> [String] { [] }
  var rootLabel: String? { nil }
  var searchListings: [[PhotoItem]] { [] }
  var listedFolderNames: [QuickName] { [] }
  func foldersListed(since date: Date) -> Set<String> { [] }
  func filesRemoved(_ files: [PhotoItem]) {
    let now = Date()
    for file in files { for member in file.fileMembers { removedAt[member.relativePath] = now } }
    revision += 1
    changed.send()
  }
  var reviewLibrary: RemoteReviewLibrary? { nil }
  func stop() {}
  func shutdown() async {}
}

/// Move to Trash or Delete, as a test states it: whether it is final, its words, and what it is asked.
@MainActor final class FakeRemoval: FileRemoval {
  let isFinal: Bool
  let title: String
  let progressTitle: String
  var isAvailable = true
  var help: String { title + " help" }
  private let work: FileWork
  /// The ids of each set it was asked to remove, and whether the window was busy then.
  private(set) var asked: [[String]] = []
  private(set) var busyWhenAsked: [Bool] = []
  /// How the change is worded once done.
  var words: (_ removed: Int) -> (notice: String, action: String?, announcement: String?)
  init(final: Bool, work: FileWork) {
    isFinal = final; self.work = work
    title = final ? "Delete" : "Move to Trash"
    progressTitle = final ? "Deleting" : "Moving to Trash"
    words = final ? { ("\($0) deleted", nil, "Deleted \($0) files.") } : { ("Moved \($0) to Trash", "Undo", "Moved \($0) to Trash") }
  }
  func remove(_ files: [PhotoItem], in folder: String, progress: @escaping @MainActor (Int) -> Void) async throws -> FileChange? {
    asked.append(files.map(\.id)); busyWhenAsked.append(work.isFileOperation)
    progress(files.count)
    let said = words(files.count)
    var change = FileChange(notice: said.notice, failureSummary: "")
    change.removed = files; change.processed = files.count
    change.noticeAction = said.action; change.announcement = said.announcement
    change.rebuildsTree = !isFinal
    return change
  }
  func cancel() {}
}

/// Archive and Restore, as a test states them.
@MainActor final class FakeArchiving: FileArchiving {
  var isAvailable = true
  private let work: FileWork
  private(set) var asked: [(ids: [String], restoring: Bool, busy: Bool)] = []
  init(work: FileWork) { self.work = work }
  func progressTitle(restoring: Bool) -> String { restoring ? "Restoring" : "Archiving" }
  func apply(_ files: [PhotoItem], restoring: Bool, in folder: String,
             progress: @escaping @MainActor (Int) -> Void) async throws -> FileChange? {
    asked.append((files.map(\.id), restoring, work.isFileOperation))
    progress(files.count)
    var change = FileChange(notice: "\(files.count) \(restoring ? "restored" : "archived")", failureSummary: "")
    change.removed = files; change.processed = files.count; change.selection = .first
    return change
  }
  func cancel() {}
}

/// Upload… and Download Folder…: each copy says how far it got, then waits on the test's clock until the test moves
/// it on or the person cancels.
@MainActor final class FakeCopying: FolderCopying {
  var isAvailable = true
  let peer: AnyHashable = "fixture"
  let clock: ManualClock
  private(set) var sent: [(name: String, folder: String, replacing: Bool)] = []
  private(set) var fetched: [(folder: String, destination: URL)] = []
  init(clock: ManualClock) { self.clock = clock }
  func send(_ file: URL, into folder: String, replacing: Bool,
            progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
    sent.append((file.lastPathComponent, folder, replacing))
    progress(RemoteTransferProgress(completed: 5, total: 10))
    try await clock.sleep(for: .seconds(1))
    progress(RemoteTransferProgress(completed: 10, total: 10))
  }
  func fetchFolder(_ folder: String, to destination: URL,
                   progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
    fetched.append((folder, destination))
    progress(RemoteTransferProgress(completed: 7, total: nil))
    try await clock.sleep(for: .seconds(1))
  }
}

/// The walk below the folder on show: one listing, a wait on the test's clock, then a second listing whether or not
/// the walk was ended meanwhile, as a batch already read would arrive.
@MainActor final class FakeFolderWalk: FolderWalking {
  var isAvailable = true
  let clock: ManualClock
  var first: [PhotoItem] = [], second: [PhotoItem] = []
  private(set) var finished = 0
  init(clock: ManualClock) { self.clock = clock }
  func walk(from folder: String, publish: @escaping @MainActor (RemoteScanSnapshot) -> Void) async throws {
    publish(RemoteScanSnapshot(photos: first, files: first, folders: 1, issues: [], finished: false))
    try? await clock.sleep(for: .seconds(1))
    publish(RemoteScanSnapshot(photos: second, files: second, folders: 2, issues: [], finished: true))
    finished += 1
  }
}

/// Reading for search: over the files listed, crossing a connection or not, with the names Quick Open asks for.
@MainActor final class FakeReading: LibraryReading {
  let readsAcrossConnection: Bool
  var names: (any LibraryNames)?
  init(acrossConnection: Bool, names: (any LibraryNames)? = nil) { readsAcrossConnection = acrossConnection; self.names = names }
  var providerKey: String { "fake" }
  func provider(listed: FileListSearch) -> any LibrarySearchProvider { listed }
  func textSources() -> SearchSources { SearchSources() }
}

@MainActor final class FakeNames: LibraryNames {
  let id = UUID()
  var files: [String]
  private(set) var asked = 0
  init(files: [String]) { self.files = files }
  func names() async throws -> HostNames {
    asked += 1
    let wire: [String: Any] = ["files": files, "modified": files.map { _ in 0.0 }, "folders": [String]()]
    return try JSONDecoder().decode(HostNames.self, from: JSONSerialization.data(withJSONObject: wire))
  }
}

/// This Mac's Trash Undo, holding one batch.
@MainActor final class FakeTrashUndo: TrashUndo {
  var canTrash = true
  var undoCount = 1
  var undoTitle: String { "Undo Trash \(undoAssetCount) Assets" }
  var undoAssetCount = 1
  func restoreLast() async throws -> TrashRestoreResult? { nil }
}

/// The parts' links, faked: the scans, the copies' export and the file operations' Delete wait.
@MainActor final class FakeScans: ScanControl, SearchScans {
  var isScanning = false
  var libraryScan = LibraryScanStatus()
  let scanIndex = LibraryScanIndex()
  var isScanningSubfolders = false
  var searchActive: [Bool] = []
  private(set) var ended = 0
  private(set) var held: [[String]] = []
  private(set) var forgotten: [[String]] = []
  var finishedLibraryScans: AnyPublisher<Void, Never> { Empty().eraseToAnyPublisher() }
  func requestLibraryScan() {}
  func searchActivityChanged(_ isActive: Bool) { searchActive.append(isActive) }
  func endScanForFileChange() -> Bool { ended += 1; return false }
  func scanIfNeeded(force: Bool) {}
  func cancelRemoteScan() {}
  func holdOpened(_ targets: [PhotoItem]) { held.append(targets.map(\.id)) }
  func forgetOpened(_ deleted: [PhotoItem]) { forgotten.append(deleted.map(\.id)) }
}

@MainActor final class FakeExports: ExportActivity, DeletionVisibility {
  var isExporting = false
  var deletionHidden: Set<String> = []
  func isHiddenForDeletion(_ photo: PhotoItem) -> Bool { deletionHidden.contains(photo.id) }
}

/// A window as each part's context states it, with no `ReaderComposition` and no store: it holds what a test sets
/// and records what the parts report. With no folder index it is a window with no library on show.
@MainActor final class FakeContext: TransfersContext, FileMutationsContext, LibraryScansContext, LibrarySearchContext {
  /// The one library every fake file belongs to.
  static let libraryID = UUID()
  static func file(_ name: String, folder: String = "") -> PhotoItem {
    let path = folder.isEmpty ? name : folder + "/" + name
    return PhotoItem(id: path, rootID: libraryID, url: URL(fileURLWithPath: "/fixture/" + path), relativePath: path,
                     folderRelativePath: folder, name: name, kind: BuiltInKinds.catalog.facts(forName: name), fileSize: 12,
                     createdAt: nil, modifiedAt: nil, fileIdentifier: nil)
  }
  let presentation = EffectScope()
  let kinds = BuiltInKinds.catalog
  let searchReadPriority = SearchReadPriority()
  var trashUndo: (any TrashUndo)? = nil
  var changeRecords: (any ChangeRecords)? = nil
  var isClosing = false
  var showsOpenChooser = false
  var folderIndex: (any FolderIndex)? = nil
  var libraryIsReachable = true
  var folderOnShow = ""
  var filter: PhotoFilter = .all
  var fileTypeFilter: FileTypeFilter = .all
  var selectedFolderPath = ""
  var selectedPhoto: PhotoItem? = nil
  var visibleSelectedPhoto: PhotoItem? = nil
  var hasAvailableSelection = false
  var selectionID: PhotoItem.ID? = nil
  var batchSelection = MediaSelection()
  var viewMode: ReaderViewMode = .inspect
  var canActOnRow = false
  var photos: [PhotoItem] = []
  var notice: ReaderNotice? = nil
  var rootUnavailable = false
  var selectionMissing = false
  var activeRootID: UUID? = nil
  var actionPhotos: [PhotoItem] = []
  var visiblePhotos: [PhotoItem] { photos }
  var rootName = ""
  var favorites: Set<PhotoItem.ID> = []
  var activeAdditions: Set<String> = []

  var errors: [String] = []
  var notices: [String] = []
  var removed: [RemovedFiles] = []
  var found: [ScannedFiles] = []
  var listed: [[String]] = []
  var relisted: [String] = []
  var shownBefore: [[String]] = []
  var selectedAfter: [PhotoItem.ID?] = []
  var undone: [String] = []
  var savedSubfolders: [Bool] = []
  var subfoldersOff = 0
  var playbackStops = 0
  var selected: [String] = []

  func files(in path: String) -> [PhotoItem] { photos.filter { $0.folderRelativePath == path } }
  func folderRelisted(_ path: String, _ result: ScanResult) {
    relisted.append(path)
    photos = photos.filter { $0.folderRelativePath != path } + result.files
  }
  func selectFile(_ photo: PhotoItem, keepingSelection: Bool) { selected.append(photo.id) }
  func showFile(_ photo: PhotoItem, keepingSelection: Bool) { selected.append(photo.id) }
  func showNotice(_ message: String, action: String?, reveal: URL?) {
    notices.append(message)
    notice = ReaderNotice(message: message, actionTitle: action, reveal: reveal)
  }
  func dismissNotice() { notice = nil }
  func showError(_ message: String) { errors.append(message) }
  func validateSourceAvailability() {}
  func scopeChanged() {}
  func filesRemoved(_ removed: RemovedFiles) {
    self.removed.append(removed)
    photos.removeAll { removed.ids.contains($0.id) }
    folderIndex?.filesRemoved(removed.items)
  }
  func removalShown(shownBefore: [String], current: String?) { self.shownBefore.append(shownBefore) }
  func selectAfterChange(_ id: PhotoItem.ID?) { selectedAfter.append(id) }
  func foldersChanged(_ folders: Set<String>, rescan: Bool) async { relisted += folders.sorted() }
  func trashRestored(_ result: TrashRestoreResult, rescan: Bool) async {}
  func deletionUndone(_ first: PhotoItem) { undone.append(first.id) }
  func playbackMustStop() { playbackStops += 1 }
  func saveIncludesSubfolders(_ value: Bool) async throws { savedSubfolders.append(value) }
  func scanListed(_ files: [PhotoItem]) { listed.append(files.map(\.id)); photos = files }
  func subfoldersTurnedOff() { subfoldersOff += 1 }
  func scanFound(_ found: ScannedFiles) { self.found.append(found) }
  func scanSkippedFolders() {}
  func scanBuiltTree(_ tree: FolderNode) {}
  func ensureValidSelection(reload: Bool) {}
  func libraryUnreadable(rootID: UUID, at url: URL) -> Bool { false }
  func displayed(_ value: PhotoItem) -> PhotoItem { value }
  func openSearchFile(id: PhotoItem.ID, folder: String, fallback: PhotoItem?, missing: PhotoItem?) {}
  func searchResultsChanged() {}
  func libraryMarksEnded() {}
  func quickOpenPlaces() -> QuickOpenPlaces { QuickOpenPlaces(localRoot: nil, recentFiles: [], libraries: []) }
}

/// Panels that answer as a test says, and record what was asked.
@MainActor final class FakePanels {
  var uploadFile: URL?
  var downloadTo: URL?
  private(set) var asked: [String] = []
  var panels: ReaderPanels {
    ReaderPanels(chooseUploadFile: { [unowned self] in asked.append("upload"); return uploadFile },
                 confirmUploadReplacement: { [unowned self] name in asked.append("replace " + name); return true },
                 chooseFolderDownload: { [unowned self] name in asked.append("download " + name); return downloadTo },
                 chooseExportFile: { [unowned self] photo in asked.append("export " + photo.name); return nil },
                 chooseExportFolder: { [unowned self] photo in asked.append("export folder " + photo.name); return nil },
                 confirmExportReplacement: { [unowned self] _ in asked.append("replace exported"); return false })
  }
}

extension LibraryStore {
  /// Puts a library on this Mac on show without the catalog: its folder index, with the services the window gives one.
  /// The copies act only on a library on show, as a person can reach them only there.
  func showLibraryForTest(at root: URL) {
    installLocalTree(LocalFolderIndex(root: root, rootID: UUID(), kinds: previews.kinds))
  }
}
