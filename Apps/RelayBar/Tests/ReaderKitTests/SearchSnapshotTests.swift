import AppKit
import RemoteHostContracts
import SwiftData
import SwiftUI
import WebKit
import XCTest
@testable import ReaderViews
@testable import ReaderKit

/// Pictures of the results list, light and dark, written only when `READER_SNAPSHOT_DIR` is set: name matches, text
/// matches with their lines, a search still running, no results, Icons mode, and a remote library's line.
@MainActor
final class SearchSnapshotTests: XCTestCase {
  private func record(_ host: NSView, in window: NSWindow, _ name: String, to directory: URL) async throws {
    for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      window.appearance = NSAppearance(named: appearance)
      host.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .milliseconds(300))
      host.layoutSubtreeIfNeeded()
      let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
      XCTAssertGreaterThan(data.count, 2_000)
      try data.write(to: directory.appendingPathComponent("\(name.hasPrefix("094-") ? "reader" : "reader-091")-\(name)-\(suffix).png"))
    }
  }

  private func show<Content: View>(_ view: Content) -> (QuietWindow, NSHostingView<Content>) {
    let host = NSHostingView(rootView: view)
    let window = QuietWindow(size: NSSize(width: 1280, height: 740), styleMask: [.titled, .fullSizeContentView])
    window.contentView = host
    window.orderInOffscreen()
    addTeardownBlock { window.orderOut(nil); window.contentView = nil }
    return (window, host)
  }

  func testQuickOpenSnapshotsAndKeys() async throws {
    guard let path = ProcessInfo.processInfo.environment["READER_SNAPSHOT_DIR"] else { throw XCTSkip("Set READER_SNAPSHOT_DIR for palette images.") }
    let directory = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let root = try makeSearchLibrary(self, ["Reading list.md": "# Reading list", "Drafts/January/Reports/report.md": "# Report",
                                           "Reports.md": "# Reports"])
    let gate = KeyedGate(failure: "Scan", timeout: CancellationError())
    let (store, catalog) = try await openSearchStore(self, root, scanner: { url, id in
      await gate.wait("index")
      return try FileScanner.scan(rootURL: url, rootID: id)
    })
    addTeardownBlock { await gate.releaseAll() }
    await store.setShowsRemoteFolders(false)
    let (window, host) = show(ReaderRootView(store: store, modelContainer: catalog))
    let file = try XCTUnwrap(store.files(in: "").first { $0.name == "Reading list.md" })
    store.showFile(file)
    store.noteDisplayed(file)
    store.revealFind()
    try await waitUntil { TypingGuard.field(for: window.firstResponder) == .find }
    try await record(host, in: window, "094-fields", to: directory)
    store.presentOpenChooser()
    try await waitUntil { TypingGuard.field(for: window.firstResponder) == .quickOpen && store.scans.libraryScan.isScanning }
    try await record(host, in: window, "094-indexing", to: directory)
    await gate.releaseAll()
    try await waitUntil { store.scans.libraryScan.phase == .finished }
    try await record(host, in: window, "094-empty", to: directory)
    let field = try XCTUnwrap(host.firstView(NSTextField.self) { $0.identifier == TypingGuard.quickOpenIdentifier })
    let delegate = try XCTUnwrap(field.delegate as? ReaderSearchField.Coordinator)
    let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
    func type(_ text: String) {
      field.stringValue = text
      delegate.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
    }
    type("nothing-matches")
    try await record(host, in: window, "094-no-matches", to: directory)
    type("rpmd")
    try await record(host, in: window, "094-typing", to: directory)
    XCTAssertTrue(delegate.control(field, textView: editor, doCommandBy: #selector(NSResponder.moveDown(_:))))
    XCTAssertTrue(delegate.control(field, textView: editor, doCommandBy: #selector(NSResponder.moveUp(_:))))
    XCTAssertTrue(delegate.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:))))
    try await waitUntil { store.selectedPhoto?.relativePath == "Drafts/January/Reports/report.md" }
    store.revealFind()
    try await waitUntil { TypingGuard.field(for: window.firstResponder) == .find }
    store.presentOpenChooser()
    try await waitUntil { TypingGuard.field(for: window.firstResponder) == .quickOpen }
    let nextField = try XCTUnwrap(host.firstView(NSTextField.self) { $0.identifier == TypingGuard.quickOpenIdentifier })
    let nextDelegate = try XCTUnwrap(nextField.delegate as? ReaderSearchField.Coordinator)
    XCTAssertTrue(nextDelegate.control(nextField, textView: try XCTUnwrap(nextField.currentEditor() as? NSTextView),
      doCommandBy: #selector(NSResponder.cancelOperation(_:))))
    XCTAssertFalse(store.showsOpenChooser)
    try await waitUntil { TypingGuard.field(for: window.firstResponder) == .find }
  }

  func testResultsListSnapshots() async throws {
    guard let path = ProcessInfo.processInfo.environment["READER_SNAPSHOT_DIR"], !path.isEmpty else {
      throw XCTSkip("Set READER_SNAPSHOT_DIR to capture the search results.")
    }
    QuietWindow.prepareTestProcess()
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let root = try makeSearchLibrary(self, [
      "Field notes/harbor survey.md": "# Survey\n\nTide tables for the outer harbor.\n",
      "Field notes/2026/harbour-lights.txt": "Lights seen from the pier.",
      "Studies/Harbor at dusk.png": "png",
      "Studies/old harbor sketches.md": "# Sketches\n",
      "Letters/to-the-keeper.md": "# Dear keeper\n\nThe lighthouse on the north harbor wall needs a new lamp; the keeper says the old one flickers at dusk and again before dawn, which the boats have noticed.\n",
      "Letters/reply.md": "# Reply\n\nWe will send the lamp with the harbor master next week.\n",
      "index.md": "# Index\n\nEverything about the coast.\n",
    ])
    let (store, catalog) = try await openSearchStore(self, root)
    defer { withExtendedLifetime(catalog) {} }
    let index = try XCTUnwrap(store.files(in: "").first { $0.name == "index.md" })
    store.showFile(index)
    let (window, host) = show(ReaderRootView(store: store, modelContainer: catalog))

    try await searchAndSettle(store, "harbor")
    XCTAssertEqual(store.searchState.searchResultCount, 5)
    try await record(host, in: window, "name-and-text-hits", to: directory)
    try await searchAndSettle(store, "lamp")
    XCTAssertTrue(store.searchState.searchResults.allSatisfy(\.isTextMatch))
    try await record(host, in: window, "text-hits", to: directory)
    let opened = try XCTUnwrap(store.searchState.searchResults.first { $0.photo.name == "to-the-keeper.md" })
    store.searchState.openSearchResult(opened)
    try await waitUntil { store.selectedPhoto?.name == "to-the-keeper.md" }
    try await record(host, in: window, "text-hit-open", to: directory)
    store.revealFind()
    store.documentRenderer.find.setQuery("keeper")
    try await waitUntil { store.documentRenderer.find.count != nil }
    try await record(host, in: window, "find-in-document", to: directory)
    let web = store.documentRenderer.webView!
    for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      window.appearance = NSAppearance(named: appearance)
      try await Task.sleep(for: .milliseconds(300))
      let image = try await web.takeSnapshot(configuration: nil)
      let bitmap = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
      try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        .write(to: directory.appendingPathComponent("reader-091-page-marks-\(label).png"))
    }
    store.documentRenderer.find.close()
    store.searchState.search.wait = .seconds(30)
    store.searchState.setSearchQuery("lighth")
    XCTAssertEqual(store.searchState.searchSummary.line, "Searching…")
    try await record(host, in: window, "searching", to: directory)
    store.searchState.search.wait = .milliseconds(200)
    try await searchAndSettle(store, "zebra")
    XCTAssertEqual(store.searchState.searchSummary.line, "No results")
    try await record(host, in: window, "no-results", to: directory)
    store.setViewMode(.contactSheet)
    try await searchAndSettle(store, "harbor")
    try await record(host, in: window, "icons", to: directory)
  }

  func testRemoteResultsSnapshot() async throws {
    guard let path = ProcessInfo.processInfo.environment["READER_SNAPSHOT_DIR"], !path.isEmpty else {
      throw XCTSkip("Set READER_SNAPSHOT_DIR to capture the search results.")
    }
    QuietWindow.prepareTestProcess()
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let library = FixtureRemoteLibrary(loader: { _, path in
      let files = [("harbor survey.md", PhotoFormat.markdown), ("harbor-02.png", .png), ("notes.md", .markdown)]
        .map { RemoteSearchTests.item(path + "/" + $0.0, format: $0.1) }
      let children = path == "/srv/shots" ? [FolderNode(id: "/srv/shots/day 2", name: "day 2", relativePath: "/srv/shots/day 2", photoCount: 0, children: [])] : []
      return ScanResult(photos: files, rootFolder: FolderNode(id: path, name: path, relativePath: path, photoCount: files.count, children: children))
    })
    let suite = "ReaderSearchSnapshot.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let store = LibraryStore(defaults: defaults, previews: ReaderComposition(remoteSession: SessionDoubles(library: library)))
    addTeardownBlock { await store.shutdown() }
    await store.openRemote(RemoteSearchTests.source, path: "/srv/shots")
    store.setViewMode(.inspect)
    store.setRemoteFolderExpanded("/srv/shots/day 2", true)
    try await waitUntil { store.remoteFolders?.cachedFiles(at: "/srv/shots/day 2") != nil }
    let catalog = try ModelContainer(for: ReaderCatalogStore.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let (window, host) = show(ReaderRootView(store: store, modelContainer: catalog))
    try await searchAndSettle(store, "harbor")
    XCTAssertEqual(store.searchState.searchSummary.notices, [])
    try await record(host, in: window, "remote", to: directory)
    store.presentOpenChooser()
    try await waitUntil { TypingGuard.field(for: window.firstResponder) == .quickOpen }
    try await record(host, in: window, "094-host", to: directory)
  }
}
