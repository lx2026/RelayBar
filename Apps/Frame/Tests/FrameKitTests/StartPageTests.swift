import AppKit
import BridgeProtocol
import DocumentReview
import PreviewSupport
import SwiftData
import SwiftUI
import XCTest
@testable import Frame
@testable import FrameKit

@MainActor final class StartPageTests: XCTestCase {
  private static let nightly = BridgeSource(id: String(repeating: "c", count: 64), name: "gpu-box")
  private static let staging = BridgeSource(id: String(repeating: "d", count: 64), name: "staging")
  private static let root = "/runs/nightly"

  private func fixture() async throws -> (LibraryStore, ModelContainer, URL) {
    let parent = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appendingPathComponent("Frame-\(UUID().uuidString.prefix(8))", isDirectory: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: parent) }
    let notes = parent.appendingPathComponent("Notes", isDirectory: true)
    try FileManager.default.createDirectory(at: notes.appendingPathComponent("Drafts"), withIntermediateDirectories: true)
    for path in ["todo.md", "Drafts/journal.md", "earlier.md"] {
      try Data("# Notes".utf8).write(to: notes.appendingPathComponent(path))
    }
    let nightly = Self.nightly, staging = Self.staging, root = Self.root
    let locations = [(staging, "/srv/reports"), (nightly, root), (nightly, "/prompts"), (staging, "/logs")]
    let library = FixtureRemoteLibrary(readCatalog: {
      var catalog = BridgeResponse()
      catalog.sources = [nightly, staging]
      catalog.locations = locations.map { BridgeLocation(id: $0.1, source: $0.0, path: $0.1) }
      return catalog
    }, loader: { source, path in
      let next = path == root ? "Dec" : path == root + "/Dec" ? "03" : nil
      let children = next.map { [FolderNode(id: path + "/" + $0, name: $0, relativePath: path + "/" + $0, photoCount: 0, children: [])] } ?? []
      let names = path == root + "/Dec/03" ? ["summary.md", "eval-report.html"] : []
      let files = names.map { name in
        let full = path + "/" + name
        var item = searchItem(full, rootID: RelayRemoteClient.rootID(source.id))
        item.remote = RemoteAssetReference(source: source, listingID: UUID(),
          entry: BridgeEntry(name: name, path: full, directory: false, size: 10, modified: "fixture"), companions: [])
        return item
      }
      return ScanResult(photos: files, rootFolder: FolderNode(id: path, name: path, relativePath: path, photoCount: files.count, children: children))
    })
    let (store, catalog) = try await openSearchStore(self, notes, composition: .fixture(library: library))
    let local = try XCTUnwrap(store.activeRootID).uuidString
    let key = RelayRemoteClient.rootID(nightly.id).uuidString + ":" + root
    try store.previews.preferences.store.update {
      $0.recentFiles[local] = ["gone.md", "Drafts/journal.md", "todo.md", "earlier.md"]
      $0.recentFiles[key] = [root + "/Dec/03/summary.md", root + "/Dec/03/eval-report.html", root + "/archived-forecast.md"]
      $0.recentFiles[RelayRemoteClient.rootID(staging.id).uuidString + ":/srv/reports"] = ["/srv/reports/weekly.html"]
    }
    await store.openRemotePath(nightly, path: root)
    store.leaveForStartPage()
    await store.refreshRemoteLocations()
    return (store, catalog, notes)
  }

  private func content(_ store: LibraryStore, _ text: String = "", expanded: Bool = false) -> StartPageContent {
    StartPage.content(text, libraries: store.startLibraries(), hosts: store.startHosts, expanded: expanded)
  }

  /// Remove from Recents on a remote folder goes to RelayBar's history and drops the files the reader remembers
  /// there; Clear Recent Locations empties that history and leaves saved hosts and this Mac's folders alone.
  func testRemoteRecentsCanBeRemovedOneAtATimeOrCleared() async throws {
    actor History {
      var locations: [BridgeLocation]
      init(_ locations: [BridgeLocation]) { self.locations = locations }
      func remove(_ id: String) { locations.removeAll { $0.id == id } }
      func clear() { locations = [] }
    }
    let nightly = Self.nightly, staging = Self.staging, root = Self.root
    let history = History([(staging, "/srv/reports"), (nightly, root), (staging, "/logs")].map {
      BridgeLocation(id: UUID().uuidString, source: $0.0, path: $0.1)
    })
    let library = FixtureRemoteLibrary(readCatalog: {
      var catalog = BridgeResponse()
      catalog.sources = [nightly, staging]; catalog.removableSources = [staging.id]
      catalog.locations = await history.locations
      return catalog
    })
    let hosts = FixtureRemoteHosts(removingRecent: { await history.remove($0.id) }, clearing: { await history.clear() })
    let notes = try makeSearchLibrary(self, ["todo.md": "# Notes"]).resolvingSymlinksInPath()
    let (store, _) = try await openSearchStore(self, notes, composition: .fixture(library: library, hosts: hosts))
    let local = try XCTUnwrap(store.activeRootID).uuidString
    let nightlyKey = RelayRemoteClient.rootID(nightly.id).uuidString + ":" + root
    let reportsKey = RelayRemoteClient.rootID(staging.id).uuidString + ":/srv/reports"
    try store.previews.preferences.store.update {
      $0.recentFiles[local] = ["todo.md"]
      $0.recentFiles[nightlyKey] = [root + "/summary.md"]
      $0.recentFiles[reportsKey] = ["/srv/reports/weekly.html"]
    }
    store.leaveForStartPage()
    await store.refreshRemoteLocations()
    func folders() -> [String] { content(store, expanded: true).rows.filter { !$0.indented && $0.section == "Recent Folders" }.map(\.title) }
    XCTAssertEqual(Set(folders()), ["reports", "nightly", "logs", notes.lastPathComponent])

    let row = try XCTUnwrap(content(store).rows.first { $0.title == "nightly" })
    guard case .remote(let location) = row.destination else { return XCTFail("a remote folder row") }
    await store.removeRemoteRecent(location)
    XCTAssertFalse(folders().contains("nightly"))
    XCTAssertNil(store.previews.preferences.store.value.recentFiles[nightlyKey], "its remembered files go with it")
    await store.refreshRemoteLocations()
    XCTAssertFalse(folders().contains("nightly"), "a reloaded catalog does not bring it back")
    XCTAssertEqual(store.previews.preferences.store.value.recentFiles[reportsKey], ["/srv/reports/weekly.html"])

    await store.clearRemoteRecents()
    XCTAssertEqual(folders(), [notes.lastPathComponent])
    XCTAssertEqual(store.startHosts, [nightly, staging])
    XCTAssertEqual(store.removableHosts, [staging.id])
    XCTAssertEqual(store.previews.preferences.store.value.recentFiles[local], ["todo.md"])
    XCTAssertNil(store.previews.preferences.store.value.recentFiles[reportsKey])
    XCTAssertNil(store.errorMessage)
  }

  /// The reader opens on the start page every time; the folder that was on show last time is only listed.
  func testStartNeverRestoresTheLastFolder() async throws {
    let root = try makeSearchLibrary(self, ["notes.md": "# Notes"]).resolvingSymlinksInPath()
    let (seed, catalog) = try await openSearchStore(self, root)
    let id = try XCTUnwrap(seed.activeRootID)
    await seed.shutdown()
    let suite = "FrameStartPage.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
    let store = LibraryStore(defaults: defaults)
    addTeardownBlock { await store.shutdown() }
    await store.start(modelContext: catalog.mainContext)
    XCTAssertEqual(store.recentFolders.first?.id, id)
    XCTAssertNil(store.activeRootID)
    XCTAssertNil(store.rootURL)
    XCTAssertNil(store.localFolders)
    XCTAssertFalse(store.showsOpenChooser)
  }

  func testFirstRunAndCatalogMessagesUseOnlyNonemptySections() async throws {
    let store = makeRemoteStore()
    addTeardownBlock { await store.shutdown() }
    await store.refreshRemoteLocations()
    let page = StartPageView(store: store)
    let firstRun = content(store)
    XCTAssertTrue(StartPageView.sections(firstRun, folderStatus: false).isEmpty)
    XCTAssertTrue(page.canAddPath, "With no host yet, Add Path… still offers Add SSH Host")
    XCTAssertEqual(StartPageView.sections(firstRun, folderStatus: true).map(\.id), ["Recent Folders"])
    let (linked, _, _) = try await fixture()
    XCTAssertTrue(StartPageView(store: linked).canAddPath)
    XCTAssertEqual(StartPageView.sections(content(linked), folderStatus: false).map(\.id), ["Recent Folders", "Recent Hosts"])
  }

  func testOrderLimitsMatchingAndSections() async throws {
    let (store, _, _) = try await fixture()
    let rest = content(store)
    XCTAssertEqual(rest.rows.map(\.title), ["nightly", "summary.md", "eval-report.html", "Notes", "journal.md", "todo.md", "reports", "weekly.html", "prompts", "Show All Recent Folders…", "gpu-box", "staging"])
    XCTAssertEqual(rest.rows[1].detail, "Dec/03")
    XCTAssertEqual(rest.rows[4].detail, "Drafts")
    XCTAssertEqual(rest.firstSelection, rest.rows[1].id)
    XCTAssertTrue(content(store, expanded: true).rows.contains { $0.title == "Show Less" })
    XCTAssertTrue(content(store, expanded: true).rows.contains { $0.title == "logs" })
    XCTAssertFalse(content(store, "gone").rows.contains { $0.title == "gone.md" })
    let match = content(store, "fcst")
    XCTAssertEqual(match.rows.map(\.title), ["nightly", "archived-forecast.md"])
    XCTAssertEqual(match.rows.last?.prepared?.emphasis(try XCTUnwrap(SearchMatching.Query("fcst")), inName: true), [9, 13, 15, 16])
    XCTAssertEqual(content(store, "earlier").rows.map(\.title), ["Notes", "earlier.md"])
    XCTAssertEqual(content(store, "prmpts").rows.map(\.title), ["prompts"])
    XCTAssertEqual(content(store, "stg").rows.map(\.section), ["Recent Hosts"])
    XCTAssertTrue(content(store, "zzqq").rows.isEmpty)
    let hosts = (0..<9).map { BridgeSource(id: String($0), name: "Host \($0)") }
    XCTAssertEqual(StartPage.content("", libraries: [], hosts: hosts, expanded: false).rows.map(\.title), hosts.prefix(6).map(\.name))
  }

  func testFileOpensInsideItsLibraryAndVanishedFileShowsMissing() async throws {
    let (store, _, notes) = try await fixture()
    let rest = content(store)
    let remote = try XCTUnwrap(rest.rows.first { $0.id == rest.firstSelection })
    await store.openQuickRow(remote)?.value
    try await waitUntil { store.selectedPhoto?.relativePath == Self.root + "/Dec/03/summary.md" }
    XCTAssertEqual(store.remoteFolders?.rootPath, Self.root)
    XCTAssertFalse(store.selectionMissing)
    XCTAssertEqual(store.viewMode, .inspect)
    XCTAssertTrue(store.remoteFolders?.expanded.contains(Self.root + "/Dec") == true)
    XCTAssertTrue(store.remoteFolders?.rows.contains { $0.node.path == Self.root + "/Dec/03" } == true)
    store.leaveForStartPage()
    let local = try XCTUnwrap(content(store).rows.first { $0.title == "journal.md" })
    await store.openQuickRow(local)?.value
    try await waitUntil { store.selectedPhoto?.relativePath == "Drafts/journal.md" }
    XCTAssertTrue(store.localFolders?.expanded.contains("Drafts") == true)
    XCTAssertEqual(store.viewMode, .inspect)
    XCTAssertFalse(store.selectionMissing)
    store.leaveForStartPage()
    XCTAssertEqual(content(store).rows.first?.title, "Notes")
    try FileManager.default.removeItem(at: notes.appendingPathComponent("Drafts/journal.md"))
    await store.openQuickRow(local)?.value
    try await waitUntil { store.selectionMissing }
    XCTAssertEqual(store.rootName, "Notes")
    XCTAssertEqual(store.selectedPhoto?.name, "journal.md")
    let vanished = try XCTUnwrap(content(store, "forecast").rows.last)
    await store.openQuickRow(vanished)?.value
    try await waitUntil { store.selectionMissing && store.isRemote }
    XCTAssertEqual(store.remoteFolders?.rootPath, Self.root)
    XCTAssertEqual(store.selectedPhoto?.name, "archived-forecast.md")
  }

  func testAddPathVisibilityAndRemoteFilesGuards() async throws {
    let (store, _, _) = try await fixture()
    XCTAssertTrue(store.startPageShowsRemote)
    await store.setShowsRemoteFolders(false)
    XCTAssertFalse(store.startPageShowsRemote)
    XCTAssertTrue(store.startHosts.isEmpty)
    XCTAssertEqual(content(store).rows.map(\.title), ["Notes", "journal.md", "todo.md"])
    await store.setShowsRemoteFolders(true)
    await store.refreshRemoteLocations()
    XCTAssertFalse(StartPage.canAddPath(nil, "/srv"))
    XCTAssertFalse(StartPage.canAddPath(Self.staging, "srv"))
    await store.openRemotePath(Self.staging, path: "srv")
    XCTAssertNil(store.activeRootID)
    XCTAssertTrue(StartPage.canAddPath(Self.staging, "/srv"))
    await store.openRemotePath(Self.staging, path: "/srv")
    XCTAssertEqual(store.remoteFolders?.rootPath, "/srv")
    // Remote Files… while a comment is being written leaves the document and the draft alone.
    let recent = try XCTUnwrap(content(store, "summary").rows.last)
    await store.openQuickRow(recent)?.value
    try await waitUntil { store.selectedPhoto?.name == "summary.md" }
    let draft = DocumentComments.Draft(quote: .init(exact: "report"), place: .init(), rect: .zero)
    store.previews.comments.draft = draft
    store.showStartPage()
    XCTAssertEqual(store.previews.comments.draft, draft)
    XCTAssertEqual(store.selectedPhoto?.name, "summary.md")
    XCTAssertEqual(store.remoteFolders?.rootPath, Self.root)
    store.previews.comments.draft = nil
    store.showStartPage()
    XCTAssertNil(store.activeRootID)
  }

  private func host<V: View>(_ view: V, size: NSSize) -> (QuietWindow, NSHostingView<V>) {
    let window = QuietWindow(size: size)
    let host = NSHostingView(rootView: view)
    window.contentView = host
    window.orderInOffscreen()
    addTeardownBlock { window.orderOut(nil); window.contentView = nil }
    return (window, host)
  }

  /// Keyboard behavior always runs. PNGs are optional and come from the same mounted controls.
  func testPageKeyboardAndSnapshots() async throws {
    let (store, catalog, _) = try await fixture()
    let (window, page) = host(FrameRootView(store: store, modelContainer: catalog), size: NSSize(width: 1280, height: 800))
    try await waitUntil { TypingGuard.field(for: window.firstResponder) == .quickOpen }
    let field = try XCTUnwrap(page.firstView(NSTextField.self) { $0.identifier == TypingGuard.quickOpenIdentifier })
    let delegate = try XCTUnwrap(field.delegate as? FrameSearchField.Coordinator)
    let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
    func type(_ keys: [(UInt16, String)]) async throws {
      var expected = editor.string
      for (code, text) in keys {
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
          windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
          isARepeat: false, keyCode: code))
        editor.interpretKeyEvents([event])
        expected += text
        XCTAssertEqual(editor.string, expected, "Each key appends to the mounted editor")
        try await waitUntil { delegate.config.value == expected }
        XCTAssertEqual(editor.selectedRange(), NSRange(location: expected.utf16.count, length: 0))
      }
    }
    func key(_ selector: Selector) {
      XCTAssertTrue(delegate.control(field, textView: editor, doCommandBy: selector))
    }
    try await record(page, window, "rest")
    try await type([(15, "r")])
    store.presentOpenChooser()
    try await waitUntil { delegate.config.focusRequest == store.startFocusRequests }
    XCTAssertEqual(editor.selectedRange(), NSRange(location: 1, length: 0), "Refocusing the active field preserves its caret")
    try await type([(14, "e"), (35, "p"), (31, "o"), (15, "r"), (17, "t")])
    try await record(page, window, "typing")
    key(#selector(NSResponder.cancelOperation(_:)))
    try await waitUntil { field.stringValue.isEmpty }
    try await type([(6, "z"), (6, "z"), (12, "q"), (12, "q")])
    try await record(page, window, "no-matches")
    key(#selector(NSResponder.cancelOperation(_:)))
    try await waitUntil { field.stringValue.isEmpty }
    key(#selector(NSResponder.moveDown(_:)))
    key(#selector(NSResponder.moveUp(_:)))
    key(#selector(NSResponder.insertNewline(_:)))
    try await waitUntil { store.selectedPhoto?.relativePath == Self.root + "/Dec/03/summary.md" }
    store.leaveForStartPage()
    await store.setShowsRemoteFolders(false)
    try await waitUntil { TypingGuard.field(for: window.firstResponder) == .quickOpen }
    try await record(page, window, "local-only")
    let localField = try XCTUnwrap(page.firstView(NSTextField.self) { $0.identifier == TypingGuard.quickOpenIdentifier })
    let localDelegate = try XCTUnwrap(localField.delegate as? FrameSearchField.Coordinator)
    XCTAssertTrue(localDelegate.control(localField, textView: try XCTUnwrap(localField.currentEditor() as? NSTextView),
                                        doCommandBy: #selector(NSResponder.insertNewline(_:))))
    try await waitUntil { store.selectedPhoto?.name == "journal.md" }
    let (panel, sheet) = host(AddPathSheet(store: store, hosts: [Self.nightly, Self.staging], host: Self.staging.id),
                              size: NSSize(width: 430, height: 245))
    try await record(sheet, panel, "add-path")
  }

  func testAddPathSheetOpensOnlyAnAbsolutePathOnTheChosenHost() async throws {
    let (store, _, _) = try await fixture()
    let (window, sheet) = host(AddPathSheet(store: store, hosts: store.startHosts, host: Self.staging.id),
                               size: NSSize(width: 430, height: 245))
    sheet.layoutSubtreeIfNeeded()
    let field = try XCTUnwrap(sheet.firstView(NSTextField.self) { $0.isEditable })
    func submit(_ value: String) async throws {
      XCTAssertTrue(window.makeFirstResponder(field))
      let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
      editor.insertText(value, replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
      try await Task.sleep(for: .milliseconds(30))
      editor.insertNewline(nil)
      await Task.yield()
    }
    try await submit("relative")
    XCTAssertNil(store.activeRootID)
    try await submit("/reports")
    try await waitUntil { store.remoteFolders?.rootPath == "/reports" }
    XCTAssertEqual(store.remoteSource, Self.staging)
  }

  func testCatalogLoadingAndError() async throws {
    let gate = KeyedGate(failure: "Catalog", timeout: CancellationError())
    addTeardownBlock { await gate.releaseAll() }
    let library = FixtureRemoteLibrary(readCatalog: {
      await gate.wait("catalog")
      throw BridgeError("Remote folders are unavailable. Retry in a moment.")
    })
    let root = try makeSearchLibrary(self, ["Notes/todo.md": "# Tasks"])
    let (store, catalog) = try await openSearchStore(self, root.appendingPathComponent("Notes", isDirectory: true), composition: .fixture(library: library))
    store.leaveForStartPage()
    let (window, page) = host(FrameRootView(store: store, modelContainer: catalog), size: NSSize(width: 1280, height: 800))
    try await waitUntil { store.isLoadingRemoteLocations }
    await gate.releaseAll()
    try await waitUntil { store.remoteCatalogError != nil && !store.isLoadingRemoteLocations }
    XCTAssertTrue(store.startHosts.isEmpty)
    XCTAssertTrue(store.remoteLocations.isEmpty)
    try await record(page, window, "catalog-error")
  }

  private func record(_ view: NSView, _ window: NSWindow, _ name: String) async throws {
    guard let path = ProcessInfo.processInfo.environment["FRAME_SNAPSHOT_DIR"] else { return }
    let directory = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      window.appearance = NSAppearance(named: appearance)
      try await Task.sleep(for: .milliseconds(200))
      view.layoutSubtreeIfNeeded()
      let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: bitmap)
      try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        .write(to: directory.appendingPathComponent("frame-098-\(name)-\(label).png"))
      XCTAssertFalse(window.isKeyWindow)
      XCTAssertLessThan(window.frame.maxX, -50_000)
    }
  }
}
