import AppKit
import RemoteHostContracts
import SwiftData
import SwiftUI
import XCTest
@testable import ReaderViews
@testable import ReaderKit

/// The window before and after an action in each part of the store: a scan of the subfolders under way, a search's
/// results, a Delete's notice and an upload's progress. The store passes no part's notice on, so each picture can only
/// change if the views that show the part observe it; the test waits, with a long guard, for the window's picture to
/// change after the part's state did. The view is drawn without a window, so nothing enters the window list. PNGs only
/// when `READER_SNAPSHOT_DIR` is set.
@MainActor
final class PartPictureTests: XCTestCase {
  private static let source = HostSource(id: String(repeating: "d", count: 64), name: "Picture host")

  private actor Host {
    func list(_ path: String) -> HostListing {
      let names = path == "/photos/sub" ? ["e.md"] : ["a.md", "b.md", "c.md", "notes.md"]
      var entries = names.map { HostEntry(name: $0, path: path + "/" + $0, directory: false, size: 12, modified: "2026-11-24T10:00:00Z") }
      if path == "/photos" {
        entries.append(HostEntry(name: "sub", path: "/photos/sub", directory: true, size: 0, modified: "2026-11-24T10:00:00Z"))
      }
      return HostListing(id: UUID(), entries: entries)
    }
  }

  func testEachPartsChangeReachesTheWindow() async throws {
    // Windows other tests of this process left behind; this test must add none.
    let windowsBefore = Set((NSApp?.windows ?? []).map(ObjectIdentifier.init))
    let host = Host(), subfolder = ListingGate(), upload = ListingGate()
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost.doubles(browsing: BrowsingDouble(list: { _, path, _, _ in
      if path == "/photos/sub" { await subfolder.wait() }
      return await host.list(path)
    })))
    let container = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let transfers = FixtureRemoteTransfers(uploading: { _, _, _, _, progress in
      progress(RemoteTransferProgress(completed: 1_400_000, total: 3_200_000))
      await upload.wait()
    })
    let store = makeRemoteStore(defaults: UserDefaults(suiteName: "Pictures.\(UUID())")!,
                                remoteFolderLoader: { try await client.list(source: $0, path: $1) },
                                actions: FixtureRemoteActions(deletion: { _, _ in [] }), transfers: transfers)
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pictures-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent("report.pdf")
    try Data(repeating: 1, count: 64).write(to: file)
    store.transfers.panels = ReaderPanels(chooseUploadFile: { file }, confirmUploadReplacement: { _ in true },
                                          chooseFolderDownload: { _ in nil }, chooseExportFile: { _ in nil },
                                          chooseExportFolder: { _ in nil }, confirmExportReplacement: { _ in false })
    store.mutations.deletionClock = { _ in try await Task.sleep(for: .seconds(3_600)) }
    addTeardownBlock {
      await subfolder.open(); await upload.open()
      await store.shutdown(); await client.shutdown()
      try? FileManager.default.removeItem(at: folder)
    }
    await store.start(modelContext: container.mainContext)
    await store.openRemote(Self.source, path: "/photos")
    try await waitUntil(seconds: 30, failing: "the folder was not listed") { store.visiblePhotos.count == 4 }

    // The window's content is drawn into pictures as it is, without a window: nothing enters the window list.
    let view = NSHostingView(rootView: ReaderRootView(store: store, modelContainer: container))
    view.appearance = NSAppearance(named: .aqua)
    view.frame = NSRect(x: 0, y: 0, width: 1180, height: 640)

    // Scans: the subfolders' scan is under way while their listing is held.
    try await pair("scan", view, action: { Task { await store.scans.setIncludesSubfolders(true) } },
                   changed: { store.scans.isScanningSubfolders })
    await subfolder.open()
    try await waitUntil(seconds: 30, failing: "the subfolders' scan did not end") { !store.scans.isScanningSubfolders }
    // Search: the results of a query.
    try await pair("search", view, action: { store.searchState.setSearchQuery("notes") },
                   changed: { !store.searchState.searchQuery.isEmpty && !store.searchState.searchResults.isEmpty })
    // The picture shows the results list itself, not only its count: the table has the result's row and draws it.
    let results = try XCTUnwrap(Self.table(in: view, named: "Search results"))
    XCTAssertEqual(results.numberOfRows, store.searchState.searchResultCount)
    XCTAssertGreaterThan(try ink(of: results, row: 0, in: view), 0, "the first result's row is drawn")
    store.searchState.clearSearch()
    try await waitUntil(seconds: 30, failing: "the search did not clear") { store.searchState.searchResults.isEmpty }
    // File changes: a Delete waiting, with its notice and Undo.
    let target = try XCTUnwrap(store.visiblePhotos.first { $0.name == "b.md" })
    store.updateGridSelection([target.id], currentID: target.id)
    try await pair("delete", view, action: { store.mutations.deleteSelected() },
                   changed: { store.mutations.canUndoPendingDeletion })
    store.mutations.undoPendingDeletion()
    try await waitUntil(seconds: 30, failing: "the Delete was not undone") { !store.mutations.canUndoPendingDeletion }
    store.dismissNotice()
    // Transfers: an upload part way.
    try await pair("transfer", view, action: { store.transfers.uploadFile() },
                   changed: { store.transfers.transfer?.progress.completed == 1_400_000 })
    // The system's text input may make its own window, which it never shows; the reader makes none and shows none.
    XCTAssertEqual(NSApp.windows.filter { $0.isVisible && !windowsBefore.contains(ObjectIdentifier($0)) }
                     .map { "\(type(of: $0))" }, [], "this test put no window on show")
    XCTAssertNil(view.window)
  }

  /// Takes the window's picture, runs `action`, waits for the part's state to change and then, with a long guard, for
  /// the picture to change with it.
  private func pair(_ name: String, _ view: NSView, action: () -> Void, changed: () -> Bool) async throws {
    try await waitUntil(seconds: 30, failing: "\(name): the window did not settle before the action") {
      let first = try picture(view)
      try await Task.sleep(for: .milliseconds(100))
      return try picture(view) == first
    }
    let before = try picture(view)
    action()
    try await waitUntil(seconds: 30, failing: "\(name): the part's state did not change") { changed() }
    try await waitUntil(seconds: 30, failing: "\(name): the window did not show the change") { try picture(view) != before }
    try await waitUntil(seconds: 30, failing: "\(name): the window did not settle after the action") {
      let first = try picture(view)
      try await Task.sleep(for: .milliseconds(100))
      return try picture(view) == first
    }
    try save(before, "\(name)-before")
    try save(try picture(view), "\(name)-after")
  }

  private static func table(in view: NSView, named label: String) -> NSTableView? {
    if let table = view as? NSTableView, table.accessibilityLabel() == label { return table }
    return view.subviews.lazy.compactMap { table(in: $0, named: label) }.first
  }

  /// How many pixels of a row of `table` differ from the row's background in the window's picture.
  private func ink(of table: NSTableView, row: Int, in view: NSView) throws -> Int {
    view.layoutSubtreeIfNeeded()
    let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: bitmap)
    let rect = view.convert(table.rect(ofRow: row), from: table)
    let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
    func color(_ x: CGFloat, _ y: CGFloat) -> NSColor? {
      let top = view.isFlipped ? y : view.bounds.height - y
      return bitmap.colorAt(x: Int(x * scale), y: Int(top * scale))?.usingColorSpace(.deviceRGB)
    }
    guard let background = color(rect.maxX - 2, rect.midY) else { return 0 }
    var count = 0
    for x in stride(from: rect.minX, to: rect.maxX, by: 1) {
      for y in stride(from: rect.minY, to: rect.maxY, by: 1) {
        guard let pixel = color(x, y) else { continue }
        if abs(pixel.brightnessComponent - background.brightnessComponent) > 0.25 { count += 1 }
      }
    }
    return count
  }

  private func picture(_ view: NSView) throws -> Data {
    view.layoutSubtreeIfNeeded()
    let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: bitmap)
    return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
  }

  private func save(_ png: Data, _ name: String) throws {
    guard let path = ProcessInfo.processInfo.environment["READER_SNAPSHOT_DIR"], !path.isEmpty else { return }
    let directory = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try png.write(to: directory.appendingPathComponent("reader-parts-\(name).png"))
  }
}
