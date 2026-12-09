import PreviewSupport
import RemoteHostContracts
import Foundation
import SwiftData
import XCTest
@testable import ReaderKit

/// Upload…, Download Folder… and Export Exact Copy… as the reader runs them behind the one operation strip, and the
/// saved hosts and history the start page reaches through the session.
@MainActor
final class RemoteTransferTests: XCTestCase {
  /// A host folder the reader lists through a session, with files that uploads add to.
  private actor Host {
    let source = HostSource(id: String(repeating: "c", count: 64), name: "Transfers")
    var files: [String: Int64] = ["a.jpg": 12, "take.mov": 600 * 1_024 * 1_024, "clip.mp4": 300 * 1_024 * 1_024, "notes.md": 7]
    var folders = ["sub"]
    var uploads: [String] = []
    var downloads: [String] = []
    var opened: [String] = []
    var failures = 0
    /// Refuses the next upload that does not replace, as a host does when someone made a file of that name meanwhile.
    var conflict: HostError?
    var gate: KeyedGate?
    func list(_ root: String) -> HostListing {
      HostListing(id: UUID(), entries: files.sorted { $0.key < $1.key }.map {
        HostEntry(name: $0.key, path: root + "/" + $0.key, directory: false, size: $0.value, modified: "fixture")
      } + folders.map { HostEntry(name: $0, path: root + "/" + $0, directory: true, size: 0, modified: "fixture") })
    }
    func add(_ name: String, size: Int64) { files[name] = size }
    func hold(_ gate: KeyedGate) { self.gate = gate }
    func fail(_ count: Int) { failures = count }
    func conflict(_ error: HostError) { conflict = error }
    func upload(_ file: URL, replacing: Bool, progress: @Sendable (RemoteTransferProgress) -> Void) async throws {
      uploads.append(file.lastPathComponent + (replacing ? " replacing" : ""))
      progress(RemoteTransferProgress(completed: 512, total: 1_024))
      if let gate { await gate.wait(); try Task.checkCancellation() }
      if failures > 0 { failures -= 1; throw HostError("Permission denied") }
      if !replacing, let error = conflict { conflict = nil; throw error }
      files[file.lastPathComponent] = 1_024
    }
    func download(_ path: String, directory: Bool, to destination: URL,
                  progress: @Sendable (RemoteTransferProgress) -> Void) async throws {
      downloads.append(path + (directory ? "/" : ""))
      progress(RemoteTransferProgress(completed: 4_096, total: directory ? nil : files[(path as NSString).lastPathComponent]))
      if let gate { await gate.wait(); try Task.checkCancellation() }
      if directory { try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true) }
      else { try Data("copy".utf8).write(to: destination) }
    }
    func record(_ path: String) { opened.append(path) }
  }

  private var scratch: URL!
  /// The store's favourites live here; it must outlive the store.
  private var container: ModelContainer?

  override func setUp() async throws {
    scratch = FileManager.default.temporaryDirectory.appendingPathComponent("RemoteTransfer.\(UUID())")
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    let scratch = scratch!
    addTeardownBlock { try? FileManager.default.removeItem(at: scratch) }
  }

  private func store(_ host: Host, panels: ReaderPanels? = nil) async throws -> LibraryStore {
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost.doubles(browsing: BrowsingDouble(list: { _, path, _, _ in await host.list(path) })))
    let container = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    self.container = container
    let transfers = FixtureRemoteTransfers(
      uploading: { file, _, _, replacing, progress in try await host.upload(file, replacing: replacing, progress: progress) },
      downloading: { _, path, directory, destination, progress in
        try await host.download(path, directory: directory, to: destination, progress: progress)
      })
    let hosts = FixtureRemoteHosts(recording: { _, path in await host.record(path) })
    let store = makeRemoteStore(defaults: UserDefaults(suiteName: "RemoteTransfer.\(UUID())")!,
                                remoteFolderLoader: { try await client.list(source: $0, path: $1) },
                                transfers: transfers, hosts: hosts)
    if let panels { store.transfers.panels = panels }
    addTeardownBlock { await store.shutdown(); await client.shutdown() }
    await store.start(modelContext: container.mainContext)
    await store.openRemote(host.source, path: "/photos")
    return store
  }

  private func local(_ name: String) throws -> URL {
    let url = scratch.appendingPathComponent(UUID().uuidString).appendingPathComponent(name)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(repeating: 1, count: 1_024).write(to: url)
    return url
  }

  /// Panels that answer as the test says and count what they were asked.
  @MainActor private final class Answers {
    var upload: URL?
    var replace = false
    var folder: URL?
    var export: URL?
    var asked: [String] = []
    func panels() -> ReaderPanels {
      ReaderPanels(chooseUploadFile: { [unowned self] in asked.append("upload"); return upload },
                   confirmUploadReplacement: { [unowned self] in asked.append("replace \($0)"); return replace },
                   chooseFolderDownload: { [unowned self] in asked.append("folder \($0)"); return folder },
                   chooseExportFile: { [unowned self] in asked.append("export \($0.name)"); return export },
                   chooseExportFolder: { [unowned self] _ in asked.append("export folder"); return nil },
                   confirmExportReplacement: { [unowned self] _ in asked.append("export replace"); return false })
    }
  }

  func testUploadPutsTheFileInTheFolderOnShowThenSelectsIt() async throws {
    let host = Host(), answers = Answers()
    answers.upload = try local("new.png")
    let store = try await store(host, panels: answers.panels())
    XCTAssertTrue(store.transfers.canUpload)
    XCTAssertTrue(store.transfers.canDownloadFolder)
    store.transfers.uploadFile()
    XCTAssertEqual(store.transfers.transfer?.title, "Uploading new.png")
    try await waitUntil { store.transfers.transfer == nil && !store.mutations.isFileOperation && store.selectedPhoto?.name == "new.png" }
    XCTAssertEqual(store.notice?.message, "Uploaded new.png")
    let uploads = await host.uploads
    XCTAssertEqual(uploads, ["new.png"])
    XCTAssertEqual(answers.asked, ["upload"])
  }

  func testUploadOverAFileOfTheSameNameAsksFirstAndNeverReplacesAFolder() async throws {
    let host = Host(), answers = Answers()
    let store = try await store(host, panels: answers.panels())
    answers.upload = try local("a.jpg")
    store.transfers.uploadFile()
    XCTAssertNil(store.transfers.transfer, "Declining the replace alert uploads nothing")
    answers.replace = true
    store.transfers.uploadFile()
    try await waitUntil { store.transfers.transfer == nil && !store.mutations.isFileOperation }
    answers.upload = try local("sub")
    store.transfers.uploadFile()
    XCTAssertEqual(store.errorMessage, "RelayBar will not replace a remote folder or symbolic link.")
    XCTAssertEqual(answers.asked, ["upload", "replace a.jpg", "upload", "replace a.jpg", "upload"])
    let uploads = await host.uploads
    XCTAssertEqual(uploads, ["a.jpg replacing"])
  }

  func testCancelStopsTheTransferAndSaysSo() async throws {
    let host = Host(), answers = Answers(), gate = KeyedGate(failure: "Upload did not start", timeout: CancellationError())
    answers.upload = try local("slow.bin")
    await host.hold(gate)
    let store = try await store(host, panels: answers.panels())
    store.transfers.uploadFile()
    try await gate.waitFor()
    try await waitUntil { store.transfers.transfer?.progress.completed == 512 }
    XCTAssertEqual(store.transfers.transfer?.bytes, "50% · 512 bytes of 1 KB", "A percentage and the bytes, as in the Remote Files window (Task 109)")
    XCTAssertFalse(store.transfers.canUpload, "One transfer at a time")
    store.transfers.cancelTransfer()
    XCTAssertEqual(store.transfers.transfer?.title, "Canceling slow.bin")
    await gate.releaseAll()
    try await waitUntil { store.transfers.transfer == nil && !store.mutations.isFileOperation }
    XCTAssertEqual(store.notice?.message, "Canceled slow.bin")
    let files = await host.files
    XCTAssertNil(files["slow.bin"])
  }

  func testAFailedUploadStaysInTheStripWithRetry() async throws {
    let host = Host(), answers = Answers()
    answers.upload = try local("retry.txt")
    await host.fail(1)
    let store = try await store(host, panels: answers.panels())
    store.transfers.uploadFile()
    try await waitUntil { store.transfers.transfer?.failure != nil }
    XCTAssertEqual(store.transfers.transfer?.title, "Couldn’t upload retry.txt")
    XCTAssertEqual(store.transfers.transfer?.failure, "Permission denied")
    XCTAssertFalse(store.mutations.isFileOperation)
    store.transfers.retryTransfer()
    try await waitUntil { store.transfers.transfer == nil && store.selectedPhoto?.name == "retry.txt" }
    let uploads = await host.uploads
    XCTAssertEqual(uploads, ["retry.txt", "retry.txt"])
    XCTAssertEqual(answers.asked, ["upload"], "Retry sends the same file without asking again")
  }

  /// Retry asks before replacing when the upload was refused for a name taken meanwhile, by the reason the host gives
  /// and whatever its words (Task 115).
  func testRetryAfterAnUploadConflictAsksBeforeReplacingWhateverTheWords() async throws {
    let host = Host(), answers = Answers()
    answers.upload = try local("late.txt")
    answers.replace = true
    await host.conflict(HostError("Someone got there first.", reason: .uploadConflict))
    let store = try await store(host, panels: answers.panels())
    store.transfers.uploadFile()
    try await waitUntil { store.transfers.transfer?.failure != nil }
    XCTAssertEqual(store.transfers.transfer?.failure, "Someone got there first.")
    store.transfers.retryTransfer()
    try await waitUntil { store.transfers.transfer == nil && store.selectedPhoto?.name == "late.txt" }
    let uploads = await host.uploads
    XCTAssertEqual(uploads, ["late.txt", "late.txt replacing"])
    XCTAssertEqual(answers.asked, ["upload", "replace late.txt"])
  }

  /// A refusal in the conflict's words but without its reason is retried as any failure is: without replacing and
  /// without asking.
  func testRetryAfterAnUploadFailureWithoutTheConflictReasonNeverReplaces() async throws {
    let host = Host(), answers = Answers()
    answers.upload = try local("late.txt")
    answers.replace = true
    await host.conflict(HostError(RemoteFileRules.uploadConflict))
    let store = try await store(host, panels: answers.panels())
    store.transfers.uploadFile()
    try await waitUntil { store.transfers.transfer?.failure != nil }
    XCTAssertEqual(store.transfers.transfer?.failure, RemoteFileRules.uploadConflict)
    store.transfers.retryTransfer()
    try await waitUntil { store.transfers.transfer == nil && store.selectedPhoto?.name == "late.txt" }
    let uploads = await host.uploads
    XCTAssertEqual(uploads, ["late.txt", "late.txt"])
    XCTAssertEqual(answers.asked, ["upload"])
  }

  func testDownloadFolderCopiesTheFolderOnShowWithNoTotal() async throws {
    let host = Host(), answers = Answers()
    answers.folder = scratch.appendingPathComponent("photos")
    let gate = KeyedGate(failure: "Download did not start", timeout: CancellationError())
    await host.hold(gate)
    let store = try await store(host, panels: answers.panels())
    store.transfers.downloadFolder()
    try await gate.waitFor()
    try await waitUntil { store.transfers.transfer?.progress.completed == 4_096 }
    XCTAssertEqual(store.transfers.transfer?.title, "Downloading photos")
    XCTAssertNil(store.transfers.transfer?.progress.total)
    XCTAssertEqual(store.transfers.transfer?.bytes, "4 KB")
    await gate.releaseAll()
    try await waitUntil { store.transfers.transfer == nil && !store.mutations.isFileOperation }
    XCTAssertEqual(store.notice?.message, "Downloaded photos")
    // The notice offers Reveal in Finder for what was downloaded, as the Remote Files window did (Task 109).
    XCTAssertEqual(store.notice?.actionTitle, "Reveal in Finder")
    var revealed: [URL] = []
    store.transfers.revealInFinder = { revealed.append($0) }
    store.performNoticeAction()
    XCTAssertEqual(revealed, [answers.folder!])
    XCTAssertEqual(answers.asked, ["folder photos"])
    let downloads = await host.downloads
    XCTAssertEqual(downloads, ["/photos/"])
  }

  /// After a host table was opened, a host text file between 2 and 10 MiB is still within the viewing limit, so a
  /// double click does not offer Export Exact Copy… for it (review of Task 116, finding E).
  func testTheViewingLimitAfterATableIsTheTextLimit() async throws {
    let host = Host()
    await host.add("rows.csv", size: 30)
    await host.add("log.txt", size: 5 * 1_024 * 1_024)
    let store = try await store(host)
    store.clearFileFilters()
    let rows = try XCTUnwrap(store.visiblePhotos.first { $0.name == "rows.csv" })
    let log = try XCTUnwrap(store.visiblePhotos.first { $0.name == "log.txt" })
    XCTAssertFalse(store.exceedsViewingLimit(log))
    store.showFile(rows)
    store.previews.showDocument(rows, path: store.documentPath(rows), location: try XCTUnwrap(store.documentLocation))
    let renderer = store.documentRenderer
    try await waitUntil(seconds: 10, failing: "the table was asked for") { renderer.error != nil || renderer.displayedDocument != nil }
    XCTAssertEqual(renderer.documentLimit, PreviewLimits.document, "a table is read up to the text limit")
    XCTAssertFalse(store.exceedsViewingLimit(log), "a 5 MiB host text file still reads as text")
  }

  func testExportExactCopyCopiesAFileOverTheViewingLimit() async throws {
    let host = Host(), answers = Answers()
    answers.export = scratch.appendingPathComponent("take.mov")
    let store = try await store(host, panels: answers.panels())
    store.clearFileFilters()
    let take = try XCTUnwrap(store.visiblePhotos.first { $0.name == "take.mov" })
    XCTAssertTrue(store.exceedsViewingLimit(take))
    XCTAssertFalse(store.exceedsViewingLimit(try XCTUnwrap(store.visiblePhotos.first { $0.name == "notes.md" })))
    // A video is played from a host up to 512 MiB, as before Task 100 (Task 109).
    XCTAssertFalse(store.exceedsViewingLimit(try XCTUnwrap(store.visiblePhotos.first { $0.name == "clip.mp4" })))
    store.selectFile(take)
    XCTAssertTrue(store.transfers.canExport)
    store.transfers.exportSelected()
    try await waitUntil { store.transfers.transfer == nil && !store.mutations.isFileOperation }
    XCTAssertEqual(store.notice?.message, "Exported exact copy to take.mov")
    XCTAssertEqual(store.notice?.actionTitle, "Reveal in Finder")
    var revealed: [URL] = []
    store.transfers.revealInFinder = { revealed.append($0) }
    store.performNoticeAction()
    XCTAssertEqual(revealed, [answers.export!])
    XCTAssertEqual(try String(contentsOf: answers.export!, encoding: .utf8), "copy")
    let downloads = await host.downloads
    XCTAssertEqual(downloads, ["/photos/take.mov"])
  }

  func testOpeningAFolderIsRecordedOncePerOpen() async throws {
    let host = Host()
    let store = try await store(host)
    var opened: [String] = []
    for _ in 0..<200 {
      opened = await host.opened
      if !opened.isEmpty { break }
      try await Task.sleep(for: .milliseconds(5))
    }
    XCTAssertEqual(opened, ["/photos"])
    store.refresh()
    store.selectFolder("/photos/sub")
    try await waitUntil { store.selectedFolderPath == "/photos/sub" && !store.scans.isScanning }
    try await Task.sleep(for: .milliseconds(50))
    opened = await host.opened
    XCTAssertEqual(opened, ["/photos"], "Refreshing or moving inside the library is not a new open")
    await store.openRemote(host.source, path: "/photos")
    for _ in 0..<200 where await host.opened.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
    opened = await host.opened
    XCTAssertEqual(opened, ["/photos", "/photos"])
  }

  func testAddSSHHostAndRemoveSavedHostGoThroughRelayBar() async throws {
    actor Calls { var added: [String] = []; var removed: [String] = []; var reads = 0
      func add(_ host: String) { added.append(host) }; func remove(_ id: String) { removed.append(id) }; func read() { reads += 1 } }
    let calls = Calls(), saved = HostSource(id: String(repeating: "d", count: 64), name: "Build")
    let hosts = FixtureRemoteHosts(adding: { _, host in
      await calls.add(host)
      if host.hasPrefix("-") { throw HostError("Enter a valid SSH host.") }
      return saved
    }, removing: { await calls.remove($0.id) })
    let store = makeRemoteStore(remoteCatalogLoader: {
      await calls.read()
      return .fixture([saved], removable: [saved.id])
    }, hosts: hosts)
    addTeardownBlock { await store.shutdown() }
    do {
      _ = try await store.addHost(name: "", sshHost: "-oProxyCommand=x")
      XCTFail("RelayBar's check was skipped")
    } catch { XCTAssertEqual(error.localizedDescription, "Enter a valid SSH host.") }
    let added = try await store.addHost(name: "Build", sshHost: "build.invalid")
    XCTAssertEqual(added, saved)
    XCTAssertEqual(store.removableHosts, [saved.id], "the catalog is read again after a host is added")
    await store.removeHost(saved)
    let removed = await calls.removed, reads = await calls.reads
    XCTAssertEqual(removed, [saved.id])
    XCTAssertEqual(reads, 2)
  }
}
