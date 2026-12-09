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
    XCTAssertFalse(part.isScanning, "the window has no library, so no walk to run")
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

  // MARK: Each part alone against a fake folder index (N2)

  /// A final removal, as a host's Delete is: the files leave at once with Undo on the notice, nothing is asked until the
  /// wait ends, then the removal runs once for both while the window is busy, and its notice replaces the wait's.
  func testAFinalRemovalWaitsWithUndoThenRemovesBothAndReportsThem() async throws {
    let work = FileWork(), part = FileMutations(work: work), host = FakeContext(), index = FakeFolderIndex(), scans = FakeScans()
    let removal = FakeRemoval(final: true, work: work)
    index.services = LibraryServices(removal: removal)
    let (a, b, c) = (FakeContext.file("a.md"), FakeContext.file("b.md"), FakeContext.file("c.md"))
    host.folderIndex = index; host.photos = [a, b, c]; host.actionPhotos = [a, b]; host.selectionID = a.id
    host.trashUndo = FakeTrashUndo()
    part.attach(host, exports: FakeExports(), scans: scans)
    var heard: [String] = []
    part.announce = { heard.append($0) }
    let clock = ManualClock()
    part.deletionClock = { try await clock.sleep(for: $0) }

    XCTAssertTrue(part.canDelete)
    XCTAssertEqual(part.deleteTitle, "Delete")
    XCTAssertFalse(part.canUndoTrash, "a final removal's Undo is the one during its wait")
    part.deleteSelected()
    XCTAssertEqual(host.notices, ["Deleting 2 files…"])
    XCTAssertEqual(host.notice?.actionTitle, "Undo")
    XCTAssertTrue(part.canUndoPendingDeletion)
    XCTAssertTrue(part.isHiddenForDeletion(a) && part.isHiddenForDeletion(b) && !part.isHiddenForDeletion(c))
    XCTAssertEqual(host.shownBefore, [["a.md", "b.md", "c.md"]], "the selection moves on from the order shown before")
    XCTAssertEqual(host.playbackStops, 1)
    XCTAssertEqual(removal.asked, [], "nothing is removed during the wait")
    XCTAssertFalse(work.isFileOperation)

    await clock.waitUntilSleeping(1)
    clock.advance(by: .seconds(5))
    try await waitUntil(seconds: 30, failing: "the removal never reported") { host.notices.last == "2 deleted" }
    XCTAssertEqual(removal.asked, [["a.md", "b.md"]])
    XCTAssertEqual(removal.busyWhenAsked, [true], "the window is busy while the removal runs")
    XCTAssertFalse(work.isFileOperation, "and idle once it ends")
    XCTAssertEqual(part.operationTitle, "Deleting")
    XCTAssertEqual(host.removed.map(\.ids), [["a.md", "b.md"]])
    XCTAssertEqual(host.photos.map(\.id), ["c.md"])
    XCTAssertEqual(scans.forgotten, [["a.md", "b.md"]], "a final removal drops the opened times")
    XCTAssertEqual(scans.held, [])
    XCTAssertEqual(part.deletionHidden, [])
    XCTAssertEqual(heard, ["Deleted 2 files."])

    // Undo within the wait: the file comes back and nothing is asked.
    host.actionPhotos = [c]; host.selectionID = c.id
    part.deleteSelected()
    XCTAssertEqual(host.notices.last, "Deleting c.md…")
    await clock.waitUntilSleeping(1)
    part.undoPendingDeletion()
    XCTAssertEqual(part.deletionHidden, [])
    XCTAssertNil(host.notice, "the wait's notice goes")
    XCTAssertEqual(host.undone, ["c.md"])
    XCTAssertEqual(heard.last, "Deletion undone. No files were deleted.")
    XCTAssertEqual(clock.sleeping, 0, "the wait was ended")
    clock.advance(by: .seconds(5))
    XCTAssertEqual(removal.asked.count, 1)
    XCTAssertFalse(work.isFileOperation)
  }

  /// A removal that is not final, as this Mac's Trash is: it runs at once, keeps the opened times, and its notice
  /// offers its Undo.
  func testARemovalThatCanBePutBackRunsAtOnce() async {
    let work = FileWork(), part = FileMutations(work: work), host = FakeContext(), index = FakeFolderIndex(), scans = FakeScans()
    let removal = FakeRemoval(final: false, work: work)
    index.services = LibraryServices(removal: removal)
    let (a, b) = (FakeContext.file("a.md"), FakeContext.file("b.md"))
    host.folderIndex = index; host.photos = [a, b]; host.actionPhotos = [a]; host.selectionID = a.id
    host.trashUndo = FakeTrashUndo()
    part.attach(host, exports: FakeExports(), scans: scans)
    part.announce = { _ in }
    XCTAssertEqual(part.deleteTitle, "Move to Trash")
    XCTAssertTrue(part.canUndoTrash)
    await part.deleteSelection()
    XCTAssertEqual(removal.asked, [["a.md"]])
    XCTAssertEqual(removal.busyWhenAsked, [true])
    XCTAssertFalse(work.isFileOperation)
    XCTAssertEqual(part.operationTitle, "Moving to Trash")
    XCTAssertEqual(host.notices, ["Moved 1 to Trash"])
    XCTAssertEqual(host.notice?.actionTitle, "Undo")
    XCTAssertEqual(host.removed.first?.rebuildsTree, true)
    XCTAssertEqual(host.shownBefore, [["a.md", "b.md"]])
    XCTAssertEqual(scans.ended, 1, "a running walk ends before the files change")
    XCTAssertEqual(scans.held, [["a.md"]], "what can be put back keeps its opened times")
    XCTAssertEqual(scans.forgotten, [])
  }

  /// Archive on two files: both leave, the first file is selected after, and the strip said "Archiving".
  func testArchiveOfTwoFiles() async {
    let work = FileWork(), part = FileMutations(work: work), host = FakeContext(), index = FakeFolderIndex(), scans = FakeScans()
    let archiving = FakeArchiving(work: work)
    index.services = LibraryServices(archiving: archiving)
    let (a, b, c) = (FakeContext.file("a.md"), FakeContext.file("b.md"), FakeContext.file("c.md"))
    host.folderIndex = index; host.photos = [a, b, c]; host.actionPhotos = [a, b]; host.selectionID = a.id
    part.attach(host, exports: FakeExports(), scans: scans)
    XCTAssertTrue(part.canArchive)
    XCTAssertFalse(part.canDelete, "this library hands out no removal")
    await part.archiveSelection()
    XCTAssertEqual(archiving.asked.map(\.ids), [["a.md", "b.md"]])
    XCTAssertEqual(archiving.asked.map(\.restoring), [false])
    XCTAssertEqual(archiving.asked.map(\.busy), [true])
    XCTAssertFalse(work.isFileOperation)
    XCTAssertEqual(part.operationTitle, "Archiving")
    XCTAssertEqual(host.removed.map(\.ids), [["a.md", "b.md"]])
    XCTAssertEqual(host.selectedAfter, [nil], "the first file of the list is selected")
    XCTAssertEqual(host.notices, ["2 archived"])
    XCTAssertEqual(scans.held, [["a.md", "b.md"]])
    // Restore, while the Archive is on show.
    host.filter = .archive; host.actionPhotos = [c]
    await part.archiveSelection()
    XCTAssertEqual(archiving.asked.last?.restoring, true)
    XCTAssertEqual(part.operationTitle, "Restoring")
    XCTAssertEqual(host.notices.last, "1 restored")
  }

  /// Upload… through faked panels: the strip shows its progress, Cancel ends it with nothing left behind, a second
  /// upload lists the folder again and selects the file; then Download Folder… the same way.
  func testUploadAndDownloadThroughTheStrip() async throws {
    let work = FileWork(), part = Transfers(work: work), host = FakeContext(), index = FakeFolderIndex()
    let clock = ManualClock(), copying = FakeCopying(clock: clock), panels = FakePanels()
    index.services = LibraryServices(copying: copying)
    index.rootFolder = "/srv"
    let uploaded = FakeContext.file("notes.md", folder: "/srv")
    host.folderIndex = index; host.folderOnShow = "/srv"
    part.attach(host, scans: FakeScans())
    part.panels = panels.panels
    part.revealInFinder = { _ in XCTFail("Finder was asked") }
    XCTAssertTrue(part.canUpload)
    XCTAssertTrue(part.canDownloadFolder)
    XCTAssertEqual(part.transferFolder, "/srv")

    panels.uploadFile = URL(fileURLWithPath: "/fixture/notes.md")
    part.uploadFile()
    XCTAssertEqual(part.transfer?.title, "Uploading notes.md")
    XCTAssertTrue(work.isFileOperation)
    await clock.waitUntilSleeping(1)
    try await waitUntil(seconds: 30, failing: "no progress reached the strip") { part.transfer?.progress.completed == 5 }
    XCTAssertEqual(part.transfer?.progress.total, 10)
    part.cancelTransfer()
    XCTAssertEqual(part.transfer?.phase, .cancelling)
    try await waitUntil(seconds: 30, failing: "Cancel never ended the upload") { part.transfer == nil }
    XCTAssertEqual(host.notices, ["Canceled notes.md"])
    XCTAssertFalse(work.isFileOperation)
    XCTAssertEqual(index.listed, [], "a cancelled upload lists nothing")

    index.listings["/srv"] = [uploaded]
    part.uploadFile()
    await clock.waitUntilSleeping(1)
    clock.advance(by: .seconds(1))
    try await waitUntil(seconds: 30, failing: "the upload never ended") { host.notices.last == "Uploaded notes.md" }
    XCTAssertEqual(copying.sent.map(\.folder), ["/srv", "/srv"])
    XCTAssertEqual(index.listed, ["/srv"])
    XCTAssertEqual(host.relisted, ["/srv"])
    XCTAssertEqual(host.selected, [uploaded.id])
    XCTAssertNil(part.transfer)
    XCTAssertFalse(work.isFileOperation)

    let destination = URL(fileURLWithPath: "/fixture/Downloads/srv", isDirectory: true)
    panels.downloadTo = destination
    part.downloadFolder()
    XCTAssertEqual(part.transfer?.title, "Downloading srv")
    XCTAssertTrue(work.isFileOperation)
    await clock.waitUntilSleeping(1)
    try await waitUntil(seconds: 30, failing: "no progress reached the strip") { part.transfer?.progress.completed == 7 }
    clock.advance(by: .seconds(1))
    try await waitUntil(seconds: 30, failing: "the download never ended") { host.notices.last == "Downloaded srv" }
    XCTAssertEqual(host.notice?.reveal, destination)
    XCTAssertEqual(copying.fetched.map(\.folder), ["/srv"])
    XCTAssertFalse(work.isFileOperation)
    XCTAssertEqual(panels.asked, ["upload", "upload", "replace notes.md", "download srv"],
                   "the second upload asked before replacing the file the folder now lists")
    XCTAssertEqual(copying.sent.map(\.replacing), [false, true])
    XCTAssertEqual(host.errors, [])
  }

  /// Subfolders where the library hands out a walk below the folder: the listing is reported as it comes, a file
  /// operation ends the walk first, and a batch read before it cannot put a removed file back. Where the library
  /// hands out only the walk of the whole library, Subfolders is the saved setting.
  func testSubfoldersWalkReportsItsListingAndARemovalEndsIt() async throws {
    let work = FileWork(), part = LibraryScans(localIncludesSubfolders: false, work: work), host = FakeContext()
    let index = FakeFolderIndex(), clock = ManualClock(), walk = FakeFolderWalk(clock: clock)
    let (a, b) = (FakeContext.file("a.md"), FakeContext.file("b.md", folder: "deeper"))
    walk.first = [a, b]; walk.second = [a, b]
    index.services = LibraryServices(folderWalk: walk)
    host.folderIndex = index; host.activeRootID = index.rootID
    part.attach(host)
    await part.setIncludesSubfolders(true)
    XCTAssertTrue(part.includesSubfolders)
    try await waitUntil(seconds: 30, failing: "the walk's listing never arrived") { host.listed.count == 1 }
    XCTAssertEqual(host.listed, [["a.md", "deeper/b.md"]])
    XCTAssertTrue(part.isScanningSubfolders)
    XCTAssertEqual(host.savedSubfolders, [], "a walk below the folder is the window's own setting")

    XCTAssertFalse(part.endScanForFileChange(), "the walk below a folder is not started again after")
    XCTAssertFalse(part.isScanningSubfolders)
    try await waitUntil(seconds: 30, failing: "the walk never returned") { walk.finished == 1 }
    XCTAssertEqual(host.listed.count, 1, "what the ended walk read afterwards is not shown")

    await part.setIncludesSubfolders(false)
    XCTAssertEqual(host.subfoldersOff, 1)
    XCTAssertFalse(part.includesSubfolders)

    // The whole library's walk instead: Subfolders is the saved setting, and no walk below a folder runs.
    let other = FakeFolderIndex()
    host.folderIndex = other
    await part.setIncludesSubfolders(true)
    XCTAssertEqual(host.savedSubfolders, [true])
    XCTAssertEqual(walk.finished, 1)
    XCTAssertFalse(work.isFileOperation)
  }

  /// Search and Quick Open over a library whose names come across a connection: a query finds the files, a removed
  /// file leaves the results at once, and Quick Open leaves out what was removed after the names were asked.
  func testSearchAndQuickOpenLeaveOutARemovedFile() async throws {
    let work = FileWork(), part = LibrarySearchState(work: work), host = FakeContext(), index = FakeFolderIndex()
    let names = FakeNames(files: ["alpha.md", "beta.md", "gamma.md"])
    index.services = LibraryServices(reading: FakeReading(acrossConnection: true, names: names))
    let files = ["alpha.md", "beta.md", "gamma.md"].map { FakeContext.file($0) }
    host.folderIndex = index; host.photos = files; host.activeRootID = index.rootID
    part.attach(host, deletions: FakeExports(), scans: FakeScans())

    part.setSearchQuery("md")
    try await waitUntil(seconds: 30, failing: "the search never finished: \(part.search.state.phase) \(part.searchResultCount) \(part.search.isActive)") {
      part.search.state.phase == .finished && part.searchResultCount == 3
    }
    XCTAssertEqual(Set(part.searchResults.map(\.photo.id)), ["alpha.md", "beta.md", "gamma.md"])

    await part.prepareQuickOpen()
    XCTAssertEqual(names.asked, 1)
    let before = try await part.quickOpenRows("md").filter(isFile).map(\.title).sorted()
    XCTAssertEqual(before, ["alpha.md", "beta.md", "gamma.md"])

    // Removed after the names were asked, and gone from the window's list: the names still held name it, and the
    // index's rule leaves it out of what they offer.
    index.filesRemoved([files[1]])
    host.photos.removeAll { $0.id == files[1].id }
    let after = try await part.quickOpenRows("md").filter(isFile).map(\.title).sorted()
    XCTAssertEqual(after, ["alpha.md", "gamma.md"], "names asked before the removal leave the removed file out")
    XCTAssertEqual(names.asked, 1)

    // The window reports the removal to the search: the results lose the file at once, and the names are asked again.
    part.dropFromSearch([files[1].id])
    XCTAssertEqual(Set(part.searchResults.map(\.photo.id)), ["alpha.md", "gamma.md"])
    names.files = ["alpha.md", "gamma.md"]
    await part.prepareQuickOpen()
    XCTAssertEqual(names.asked, 2)
    let asked = try await part.quickOpenRows("md").filter(isFile).map(\.title).sorted()
    XCTAssertEqual(asked, ["alpha.md", "gamma.md"])
    part.clearSearch()
    XCTAssertFalse(work.isFileOperation)
  }

  private func isFile(_ row: QuickOpenRow) -> Bool { if case .file = row.destination { true } else { false } }
}
