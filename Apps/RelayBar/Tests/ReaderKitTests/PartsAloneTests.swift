import Combine
import Composition
import Foundation
import XCTest
@testable import ReaderKit

/// Each part of the store is built here alone, against a fake of the context it states and fakes of the parts it
/// links to: no `LibraryStore`. Each answers from what the context says, reports to the context and tells its links,
/// and does nothing once its window is gone.
@MainActor
final class PartsAloneTests: XCTestCase {
  func testTransfersStandAlone() throws {
    let work = FileWork(), part = Transfers(work: work), scans = FakeScans()
    var host: FakeContext? = FakeContext()
    part.attach(host!, scans: scans)
    // No panel opens: a part with nothing to act on, or no window, never asks.
    part.panels = ReaderPanels(chooseUploadFile: { XCTFail("a panel was asked for"); return nil },
                               confirmUploadReplacement: { _ in XCTFail("a panel was asked for"); return false },
                               chooseFolderDownload: { _ in XCTFail("a panel was asked for"); return nil },
                               chooseExportFile: { _ in XCTFail("a panel was asked for"); return nil },
                               chooseExportFolder: { _ in XCTFail("a panel was asked for"); return nil },
                               confirmExportReplacement: { _ in XCTFail("a panel was asked for"); return false })
    part.revealInFinder = { _ in XCTFail("Finder was asked") }
    XCTAssertFalse(part.canExport, "nothing is selected")
    XCTAssertNil(part.transferFolder, "the fake has no folder index")
    // A file operation beginning dismisses a failed transfer, through the busy state the two share.
    part.transfer = FileTransfer(kind: .upload, name: "report.pdf", progress: RemoteTransferProgress(completed: 0, total: 10),
                                 phase: .failed("Permission denied"))
    work.beginOperation()
    XCTAssertNil(part.transfer)
    XCTAssertTrue(work.isFileOperation)
    work.end()
    XCTAssertEqual(host?.errors, [])
    host = nil
    part.transfer = FileTransfer(kind: .upload, name: "report.pdf", progress: RemoteTransferProgress(completed: 0, total: 10),
                                 phase: .failed("Permission denied"))
    part.uploadFile(); part.exportSelected(); part.retryTransfer()
    XCTAssertFalse(part.canExport, "with its window gone it offers nothing")
  }

  func testFileMutationsStandAlone() {
    let work = FileWork(), part = FileMutations(work: work), exports = FakeExports(), scans = FakeScans()
    var host: FakeContext? = FakeContext()
    part.attach(host!, exports: exports, scans: scans)
    XCTAssertFalse(part.canDelete, "nothing is selected")
    XCTAssertFalse(part.canArchive)
    XCTAssertFalse(part.isHiddenForDeletion(FakeContext.file("a.md")))
    XCTAssertEqual(part.deletionHidden, [])
    part.deleteSelected()
    XCTAssertEqual(host?.removed.count, 0, "nothing selected, nothing removed")
    XCTAssertFalse(work.isFileOperation)
    host = nil
    part.deleteSelected(); part.archiveSelected(); part.undoPendingDeletion()
    XCTAssertFalse(part.canDelete, "with its window gone it offers nothing")
    XCTAssertFalse(work.isFileOperation)
  }

  func testLibraryScansStandAlone() {
    let work = FileWork(), part = LibraryScans(localIncludesSubfolders: false, work: work)
    var host: FakeContext? = FakeContext()
    part.attach(host!)
    var ended = 0
    let watch = part.finishedLibraryScans.sink { ended += 1 }
    defer { watch.cancel() }
    part.searchActivityChanged(true)
    part.scanIfNeeded(force: true)
    XCTAssertFalse(part.isScanning, "the fake has no library on this Mac to scan")
    XCTAssertEqual(host?.found.count, 0)
    XCTAssertEqual(ended, 0)
    part.searchActivityChanged(false)
    host = nil
    part.scanIfNeeded(force: true); part.cancelRemoteRead()
    XCTAssertNil(part.endScanForClosing())
    XCTAssertFalse(part.isScanning)
  }

  func testLibrarySearchStateStandsAlone() async throws {
    let work = FileWork(), part = LibrarySearchState(work: work), scans = FakeScans(), deletions = FakeExports()
    var host: FakeContext? = FakeContext()
    host?.activeRootID = UUID()
    part.attach(host!, deletions: deletions, scans: scans)
    XCTAssertTrue(part.isSearchAvailable)
    part.setSearchQuery("notes")
    XCTAssertTrue(part.isSearchActive)
    try await waitUntil(seconds: 30, failing: "the scans were not told a search started") { scans.searchActive == [true] }
    part.clearSearch()
    try await waitUntil(seconds: 30, failing: "the scans were not told the search ended") { scans.searchActive == [true, false] }
    XCTAssertFalse(part.isSearchActive)
    // A file operation holds the search back, through the busy state the parts share.
    work.beginOperation()
    part.setSearchQuery("notes")
    XCTAssertFalse(part.isSearchActive)
    work.end()
    host = nil
    XCTAssertFalse(part.isSearchAvailable, "with its window gone it offers nothing")
    part.setSearchQuery("again"); part.focusSearch()
    XCTAssertFalse(part.isSearchActive)
    XCTAssertNil(part.quickOpenStatus)
  }
}

/// The parts' links, faked: the scans, the copies' export and the file operations' Delete wait.
@MainActor
private final class FakeScans: ScanControl, SearchScans {
  var isScanning = false
  var libraryScan = LibraryScanStatus()
  let scanIndex = LibraryScanIndex()
  var isScanningSubfolders = false
  var searchActive: [Bool] = []
  var finishedLibraryScans: AnyPublisher<Void, Never> { Empty().eraseToAnyPublisher() }
  func requestLibraryScan() {}
  func searchActivityChanged(_ isActive: Bool) { searchActive.append(isActive) }
  func endScanForFileChange() -> Bool { false }
  func scanIfNeeded(force: Bool) {}
  func cancelRemoteScan() {}
  func holdOpened(_ targets: [PhotoItem]) {}
  func forgetOpened(_ deleted: [PhotoItem]) {}
}

@MainActor
private final class FakeExports: ExportActivity, DeletionVisibility {
  var isExporting = false
  var deletionHidden: Set<String> = []
  func isHiddenForDeletion(_ photo: PhotoItem) -> Bool { deletionHidden.contains(photo.id) }
}

/// A window with no library on show, as each part's context states it; it records what the parts report.
@MainActor
private final class FakeContext: TransfersContext, FileMutationsContext, LibraryScansContext, LibrarySearchContext {
  static func file(_ name: String) -> PhotoItem {
    PhotoItem(id: name, rootID: UUID(), url: URL(fileURLWithPath: "/fixture/" + name), relativePath: name, folderRelativePath: "",
              name: name, kind: BuiltInKinds.catalog.facts(forName: name), fileSize: 12, createdAt: nil, modifiedAt: nil,
              fileIdentifier: nil)
  }
  let previews = ReaderComposition.fixture()
  let presentation = EffectScope()
  var isClosing = false
  var showsOpenChooser = false
  var folderIndex: (any FolderIndex)? = nil
  var libraryIsReachable = true
  var folderOnShow = ""
  var rootURL: URL? = nil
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
  var isSelecting = false
  var actionPhotos: [PhotoItem] = []
  var visiblePhotos: [PhotoItem] = []
  var documentRenderer: DocumentRenderer { previews.documentRenderer }
  var rootName = ""
  var favorites: Set<PhotoItem.ID> = []
  var activeAdditions: Set<String> = []

  var errors: [String] = []
  var removed: [RemovedFiles] = []
  var found: [ScannedFiles] = []

  func files(in path: String) -> [PhotoItem] { [] }
  func installDirectory(_ path: String, _ result: ScanResult) {}
  func selectFile(_ photo: PhotoItem, keepingSelection: Bool) {}
  func showFile(_ photo: PhotoItem, keepingSelection: Bool) {}
  func showNotice(_ message: String, action: String?, reveal: URL?) {}
  func showError(_ message: String) { errors.append(message) }
  func validateSourceAvailability() {}
  func scopeChanged() {}
  func filesRemoved(_ removed: RemovedFiles) { self.removed.append(removed) }
  func selectAfterChange(_ id: PhotoItem.ID?) {}
  func preview(_ photo: PhotoItem) {}
  func updateGridSelection(_ ids: Set<String>, currentID: String?) {}
  func reconcileRemoval(oldOrder: [String], oldCurrent: String?) {}
  func dismissNotice() {}
  func reloadAfterFileChange(_ folders: Set<String>, rootURL: URL, rootID: UUID, rescan: Bool) async {}
  func scanListed(_ files: [PhotoItem]) {}
  func subfoldersTurnedOff() {}
  func scanFound(_ found: ScannedFiles) { self.found.append(found) }
  func scanSkippedFolders() {}
  func scanBuiltTree(_ tree: FolderNode) {}
  func ensureValidSelection(reload: Bool) {}
  func record(_ id: UUID) -> LibraryRootInfo? { nil }
  func makeUnavailable(record: LibraryRootInfo, url: URL?) {}
  func displayed(_ value: PhotoItem) -> PhotoItem { value }
  func openSearchFile(id: PhotoItem.ID, folder: String, fallback: PhotoItem?, missing: PhotoItem?) {}
  func searchResultsChanged() {}
  func quickOpenPlaces() -> QuickOpenPlaces { QuickOpenPlaces(localRoot: nil, recentFiles: [], libraries: []) }
}
