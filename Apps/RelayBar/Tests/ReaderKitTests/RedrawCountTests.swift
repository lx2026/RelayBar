import AppKit
import RemoteHostContracts
import SwiftData
import SwiftUI
import XCTest
@testable import ReaderViews
@testable import ReaderKit

/// How many times the reader's main views work out what they draw for five everyday actions: a progress tick of an
/// upload, a keystroke in the search field, a batch of a Subfolders scan, a Delete and a change of the selected file.
/// The counts of commit 8e6d4d5, before the store was split into parts, were recorded with that commit's own code into
/// `Golden/redraw-counts.txt`; the split may do no worse for any view and action, and a progress tick redraws the strip
/// and nothing that lists files. Set `RECORD_REDRAWS=1` to write the file instead of comparing.
///
/// The window is drawn into a picture as a person's screen would be, without being put in the window list.
@MainActor
final class RedrawCountTests: XCTestCase {
  static let views = ["ReaderRootView", "LibraryColumn", "FileTree", "ReaderColumn", "FileView", "IconsWorkspace",
                      "NativeContactSheet", "SearchResultsColumn", "SearchResultsList", "DetailsRail", "OperationStrip"]
  /// The views that list files: a progress tick must not redraw them.
  static let listing: Set<String> = ["LibraryColumn", "FileTree", "ReaderColumn", "IconsWorkspace", "NativeContactSheet"]

  private static let source = HostSource(id: String(repeating: "e", count: 64), name: "Redraw host")

  private actor Host {
    func list(_ path: String) -> HostListing {
      let names = path == "/photos/sub" ? ["e.md", "f.md"] : ["a.md", "b.md", "c.md", "notes.md"]
      var entries = names.map { HostEntry(name: $0, path: path + "/" + $0, directory: false, size: 12, modified: "2026-11-24T10:00:00Z") }
      if path == "/photos" {
        entries.append(HostEntry(name: "sub", path: "/photos/sub", directory: true, size: 0, modified: "2026-11-24T10:00:00Z"))
      }
      return HostListing(id: UUID(), entries: entries)
    }
  }

  /// Holds a call until opened.
  private actor Gate {
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var isOpen = false
    func wait() async { if !isOpen { await withCheckedContinuation { waiting.append($0) } } }
    func open() { isOpen = true; waiting.forEach { $0.resume() }; waiting = [] }
  }

  /// The upload's progress reporter, kept so the test can send a tick.
  private final class Ticks: @unchecked Sendable {
    var report: (@Sendable (RemoteTransferProgress) -> Void)?
  }

  func testTheMainViewsRedrawNoMoreThanAt8e6d4d5() async throws {
    let host = Host(), subfolder = Gate(), upload = Gate(), ticks = Ticks()
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: Self.remoteHost { _, path, _, _ in
      if path == "/photos/sub" { await subfolder.wait() }
      return await host.list(path)
    })
    let container = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let transfers = FixtureRemoteTransfers(uploading: { _, _, _, _, progress in
      ticks.report = progress
      progress(RemoteTransferProgress(completed: 1_400_000, total: 3_200_000))
      await upload.wait()
    })
    let store = makeRemoteStore(defaults: UserDefaults(suiteName: "Redraws.\(UUID())")!,
                                remoteFolderLoader: { try await client.list(source: $0, path: $1) },
                                actions: FixtureRemoteActions(deletion: { _, _ in [] }), transfers: transfers)
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("redraws-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent("report.pdf")
    try Data(repeating: 1, count: 64).write(to: file)
    store.rd_setPanels(ReaderPanels(chooseUploadFile: { file }, confirmUploadReplacement: { _ in true },
                                    chooseFolderDownload: { _ in nil }, chooseExportFile: { _ in nil },
                                    chooseExportFolder: { _ in nil }, confirmExportReplacement: { _ in false }))
    store.rd_holdDeletion()
    addTeardownBlock {
      await MainActor.run { ViewEvaluations.observer = nil }
      await subfolder.open(); await upload.open()
      await store.shutdown(); await client.shutdown()
      try? FileManager.default.removeItem(at: folder)
    }
    await store.start(modelContext: container.mainContext)
    await store.openRemote(Self.source, path: "/photos")
    try await waitUntil(seconds: 30, failing: "the folder was not listed") { store.visiblePhotos.count == 4 }

    let view = NSHostingView(rootView: ReaderRootView(store: store, modelContainer: container))
    view.appearance = NSAppearance(named: .aqua)
    view.frame = NSRect(x: 0, y: 0, width: 1180, height: 640)
    var counts: [String: Int] = [:]
    ViewEvaluations.observer = { counts[$0, default: 0] += 1 }
    try await settle(view, "the window did not settle after opening the folder") { true }

    var measured: [(String, [String: Int])] = []
    func measure(_ name: String, _ action: () -> Void, until changed: @escaping () -> Bool) async throws {
      try await settle(view, "\(name): the window did not settle before the action") { true }
      counts = [:]
      action()
      try await settle(view, "\(name): the action did not land", until: changed)
      measured.append((name, counts))
    }

    let b = try XCTUnwrap(store.visiblePhotos.first { $0.name == "b.md" })
    let c = try XCTUnwrap(store.visiblePhotos.first { $0.name == "c.md" })
    store.updateGridSelection([b.id], currentID: b.id)
    try await measure("selection change", { store.updateGridSelection([c.id], currentID: c.id) },
                      until: { store.selectedPhoto?.id == c.id })

    store.rd_setSearchQuery("note")
    try await settle(view, "the first keystroke's search did not end") {
      store.rd_searchFinished && !store.rd_searchResults.isEmpty
    }
    try await measure("search keystroke", { store.rd_setSearchQuery("notes") },
                      until: { store.rd_searchQuery == "notes" && store.rd_searchFinished && !store.rd_searchResults.isEmpty })
    store.rd_clearSearch()
    try await settle(view, "the search did not clear") { store.rd_searchResults.isEmpty }

    Task { await store.rd_setIncludesSubfolders(true) }
    try await settle(view, "the Subfolders scan did not start") { store.rd_isScanningSubfolders }
    try await measure("scan batch", { Task { await subfolder.open() } },
                      until: { !store.rd_isScanningSubfolders && store.visiblePhotos.count == 6 })

    store.updateGridSelection([b.id], currentID: b.id)
    try await measure("delete", { store.rd_deleteSelected() }, until: { store.rd_canUndoPendingDeletion })
    store.rd_undoPendingDeletion()
    try await settle(view, "the Delete was not undone") { !store.rd_canUndoPendingDeletion }
    store.dismissNotice()

    store.rd_uploadFile()
    try await settle(view, "the upload did not start") { store.rd_transferCompleted == 1_400_000 }
    try await measure("upload progress tick", {
      ticks.report?(RemoteTransferProgress(completed: 2_000_000, total: 3_200_000))
    }, until: { store.rd_transferCompleted == 2_000_000 })

    let text = measured.map { name, counts in
      name + ": " + Self.views.map { "\($0)=\(counts[$0, default: 0])" }.joined(separator: " ")
    }.joined(separator: "\n") + "\n"
    let golden = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Golden/redraw-counts.txt")
    if let path = ProcessInfo.processInfo.environment["REDRAW_COUNTS_OUT"], !path.isEmpty {
      try text.write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
    }
    if ProcessInfo.processInfo.environment["RECORD_REDRAWS"] == "1" {
      try text.write(to: golden, atomically: true, encoding: .utf8)
      return
    }
    let recorded = try Self.parse(String(contentsOf: golden, encoding: .utf8))
    let now = try Self.parse(text)
    XCTAssertEqual(Set(recorded.keys), Set(now.keys))
    for (action, before) in recorded {
      for view in Self.views {
        let was = before[view, default: 0], count = now[action]?[view, default: 0] ?? 0
        XCTAssertLessThanOrEqual(count, was, "\(action): \(view) redrew \(count) times, \(was) at 8e6d4d5")
      }
    }
    let tick = try XCTUnwrap(now["upload progress tick"])
    XCTAssertGreaterThan(tick["OperationStrip", default: 0], 0, "the strip shows the tick")
    for view in Self.listing { XCTAssertEqual(tick[view, default: 0], 0, "a progress tick redrew \(view)") }
  }

  /// Each part's own state changed directly, not through the store: the main views on show that observe the part
  /// redraw, and those that do not observe it stay as they were.
  func testAChangeToOnePartRedrawsOnlyTheViewsThatDrawIt() async throws {
    let host = Host()
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: Self.remoteHost { _, path, _, _ in await host.list(path) })
    let container = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let store = makeRemoteStore(defaults: UserDefaults(suiteName: "PartRedraws.\(UUID())")!,
                                remoteFolderLoader: { try await client.list(source: $0, path: $1) })
    addTeardownBlock {
      await MainActor.run { ViewEvaluations.observer = nil }
      await store.shutdown(); await client.shutdown()
    }
    await store.start(modelContext: container.mainContext)
    await store.openRemote(Self.source, path: "/photos")
    try await waitUntil(seconds: 30, failing: "the folder was not listed") { store.visiblePhotos.count == 4 }
    let first = try XCTUnwrap(store.visiblePhotos.first)
    store.updateGridSelection([first.id], currentID: first.id)
    // A failed transfer keeps the strip on show, so the strip is among the views a change can reach.
    store.transfers.transfer = FileTransfer(kind: .upload, name: "a.md", progress: RemoteTransferProgress(completed: 1, total: 4),
                                            phase: .failed("Fixture"))

    let view = NSHostingView(rootView: ReaderRootView(store: store, modelContainer: container))
    view.appearance = NSAppearance(named: .aqua)
    view.frame = NSRect(x: 0, y: 0, width: 1180, height: 640)
    var counts: [String: Int] = [:]
    ViewEvaluations.observer = { counts[$0, default: 0] += 1 }
    try await settle(view, "the window did not settle") { true }
    let shown = Set(counts.keys)
    XCTAssertTrue(shown.isSuperset(of: ["ReaderRootView", "LibraryColumn", "FileTree", "ReaderColumn", "FileView", "OperationStrip"]),
                  "\(shown.sorted())")
    let observers = try Self.observers()

    let changes: [(String, () -> Void, () -> Bool)] = [
      ("fileWork", { store.fileWork.isExporting = true }, { store.fileWork.isExporting }),
      ("scans", { store.scans.scannedFolderCount += 7 }, { store.scans.scannedFolderCount >= 7 }),
      ("searchState", { store.searchState.namesRevision += 1 }, { store.searchState.namesRevision > 0 }),
      ("mutations", { store.mutations.fileActionSummary = "1 file could not be changed" },
       { !store.mutations.fileActionSummary.isEmpty }),
      ("transfers", { store.transfers.transfer?.progress = RemoteTransferProgress(completed: 2, total: 4) },
       { store.transfers.transfer?.progress.completed == 2 }),
    ]
    var report: [String] = []
    for (part, change, landed) in changes {
      counts = [:]
      change()
      try await settle(view, "\(part): the change did not land", until: landed)
      let redrawn = Set(counts.keys), drawing = shown.filter { observers[$0, default: []].contains(part) }
      report.append("\(part): \(redrawn.sorted().joined(separator: " "))")
      XCTAssertTrue(redrawn.isSuperset(of: drawing), "\(part): \(drawing.subtracting(redrawn).sorted()) draw it and did not redraw")
      XCTAssertTrue(redrawn.isSubset(of: drawing), "\(part): \(redrawn.subtracting(drawing).sorted()) do not draw it and redrew")
    }
    if let path = ProcessInfo.processInfo.environment["REDRAW_COUNTS_OUT"], !path.isEmpty {
      try (report.joined(separator: "\n") + "\n").write(to: URL(fileURLWithPath: path + ".parts"), atomically: true, encoding: .utf8)
    }
  }

  /// The parts each main view observes, read from its source.
  static func observers() throws -> [String: Set<String>] {
    let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ReaderViews")
      .standardizedFileURL
    let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL }
      .filter { $0.pathExtension == "swift" } ?? []
    var result: [String: Set<String>] = [:]
    for file in files {
      for (name, block) in ViewObservationTests.types(in: try String(contentsOf: file, encoding: .utf8)) where views.contains(name) {
        result[name, default: []].formUnion(ViewObservationTests.observedParts(in: block))
      }
    }
    return result
  }

  static func parse(_ text: String) throws -> [String: [String: Int]] {
    var result: [String: [String: Int]] = [:]
    for line in text.split(separator: "\n") {
      let halves = line.components(separatedBy: ": ")
      guard halves.count == 2 else { throw CocoaError(.fileReadCorruptFile) }
      var counts: [String: Int] = [:]
      for pair in halves[1].split(separator: " ") {
        let parts = pair.split(separator: "=")
        counts[String(parts[0])] = Int(parts[1])
      }
      result[halves[0]] = counts
    }
    return result
  }

  /// Draws the window into a picture until `condition` holds and two pictures a moment apart are the same, with a
  /// long guard: the view has then worked out everything the change asked of it.
  private func settle(_ view: NSView, _ failure: String, until condition: @escaping () -> Bool) async throws {
    try await waitUntil(seconds: 60, failing: failure) {
      guard condition() else { _ = try picture(view); return false }
      let first = try picture(view)
      try await Task.sleep(for: .milliseconds(100))
      let same = try picture(view) == first
      return condition() && same
    }
  }

  private func picture(_ view: NSView) throws -> Data {
    view.layoutSubtreeIfNeeded()
    let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: bitmap)
    return try XCTUnwrap(bitmap.tiffRepresentation)
  }
}

// The calls that differ between commit 8e6d4d5 and the store's parts; the copy that recorded the counts at 8e6d4d5
// differs from this file only here.
@MainActor
extension LibraryStore {
  func rd_setPanels(_ panels: ReaderPanels) { transfers.panels = panels }
  func rd_holdDeletion() { mutations.deletionClock = { _ in try await Task.sleep(for: .seconds(3_600)) } }
  func rd_setSearchQuery(_ query: String) { searchState.setSearchQuery(query) }
  func rd_clearSearch() { searchState.clearSearch() }
  var rd_searchQuery: String { searchState.searchQuery }
  var rd_searchFinished: Bool { searchState.search.state.phase == .finished }
  var rd_searchResults: [SearchHit] { searchState.searchResults }
  func rd_setIncludesSubfolders(_ value: Bool) async { await scans.setIncludesSubfolders(value) }
  var rd_isScanningSubfolders: Bool { scans.isScanningSubfolders }
  func rd_deleteSelected() { mutations.deleteSelected() }
  func rd_undoPendingDeletion() { mutations.undoPendingDeletion() }
  var rd_canUndoPendingDeletion: Bool { mutations.canUndoPendingDeletion }
  func rd_uploadFile() { transfers.uploadFile() }
  var rd_transferCompleted: Int64? { transfers.transfer?.progress.completed }
}

extension RedrawCountTests {
  static func remoteHost(list: @escaping @Sendable (String, String, Bool, Bool) async throws -> HostListing) -> RemoteHost {
    RemoteHost.doubles(browsing: BrowsingDouble(list: list))
  }
}
