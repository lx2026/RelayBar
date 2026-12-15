import AppKit
import RemoteHostContracts
import DocumentReview
import PreviewSupport
import SwiftData
import SwiftUI
import XCTest
@testable import ReaderViews
@testable import ReaderKit

@MainActor final class StartPageTests: XCTestCase {
  private static let nightly = HostSource(id: String(repeating: "c", count: 64), name: "gpu-box")
  private static let staging = HostSource(id: String(repeating: "d", count: 64), name: "staging")
  private static let root = "/runs/nightly"

  private func fixture() async throws -> (LibraryStore, ModelContainer, URL) {
    let parent = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appendingPathComponent("Reader-\(UUID().uuidString.prefix(8))", isDirectory: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: parent) }
    let notes = parent.appendingPathComponent("Notes", isDirectory: true)
    try FileManager.default.createDirectory(at: notes.appendingPathComponent("Drafts"), withIntermediateDirectories: true)
    for path in ["todo.md", "Drafts/journal.md", "earlier.md"] {
      try Data("# Notes".utf8).write(to: notes.appendingPathComponent(path))
    }
    let nightly = Self.nightly, staging = Self.staging, root = Self.root
    let locations = [(staging, "/srv/reports"), (nightly, root), (nightly, "/prompts"), (staging, "/logs")]
    let library = FixtureRemoteLibrary(readCatalog: {
      .fixture([nightly, staging], locations: locations.map { HostLocation(id: $0.1, source: $0.0, path: $0.1) })
    }, loader: { source, path in
      // `/runs` is the home folder of each host.
      let next = path == "/runs" ? ["weekly", "nightly", ".cache"] : path == root ? ["Dec"] : path == root + "/Dec" ? ["03"] : []
      let children = next.map { FolderNode(id: path + "/" + $0, name: $0, relativePath: path + "/" + $0, photoCount: 0, children: []) }
      let names = path == root + "/Dec/03" ? ["summary.md", "eval-report.html"] : []
      let files = names.map { name in
        let full = path + "/" + name
        var item = searchItem(full, rootID: RelayRemoteClient.rootID(source.id))
        item.remote = RemoteAssetReference(source: source, listingID: UUID(),
          entry: HostEntry(name: name, path: full, directory: false, size: 10, modified: "fixture"), companions: [])
        return item
      }
      return ScanResult(photos: files, rootFolder: FolderNode(id: path, name: path, relativePath: path, photoCount: files.count, children: children))
    }, readHome: { _ in "/runs" })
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

  func testPinnedFoldersStayOnThePageAndOpenFromTheKeyboard() async throws {
    let (store, catalog, notes) = try await fixture()
    let local = try XCTUnwrap(store.recentFolders.first)
    let remote = try XCTUnwrap(store.remoteLocations.first { $0.path == Self.root })
    store.toggleFolderPin(.local(local.id))
    store.toggleFolderPin(.remote(remote))
    let rows = content(store, expanded: true).rows
    XCTAssertEqual(rows.first?.section, "Pinned Folders")
    XCTAssertEqual(rows.filter(\.isPinnedFolder).map(\.title), ["nightly", "Notes"])
    XCTAssertEqual(rows.filter { $0.title == "Notes" || $0.title == "nightly" }.count, 2)
    XCTAssertTrue(rows.contains { $0.title == "todo.md" }, "pinning preserves recent files")
    let (window, page) = host(ReaderRootView(store: store, modelContainer: catalog), size: NSSize(width: 960, height: 640))
    try await waitUntil { TypingGuard.field(for: window.firstResponder) == .quickOpen }
    try await record(page, window, "pins", prefix: "143")
    store.removeRecent(local.id)
    XCTAssertTrue(content(store).rows.contains { $0.isPinnedFolder && $0.title == "Notes" })
    let keys = try Keys(page)
    try await keys.type("Notes")
    keys.press(#selector(NSResponder.insertNewline(_:)))
    try await waitUntil { !store.showsStartPage && !store.isReadingFolder }
    XCTAssertEqual(store.rootURL?.path, notes.resolvingSymlinksInPath().path)
    XCTAssertTrue(store.isFolderPinned(""))
    store.toggleFolderPin("")
    XCTAssertEqual(store.recentFolders.first?.id, local.id)
    XCTAssertFalse(store.isFolderPinned(""))
  }

  func testSidebarPinChangesTheMountedRowAndQuickOpenWithoutNavigation() async throws {
    let (store, catalog, _) = try await fixture()
    let id = try XCTUnwrap(store.recentFolders.first?.id)
    await store.openRecent(id)
    let (window, page) = host(ReaderRootView(store: store, modelContainer: catalog), size: NSSize(width: 960, height: 640))
    func action(_ name: String) -> NSAccessibilityCustomAction? {
      page.layoutSubtreeIfNeeded()
      guard let tree = TreeKeys.outline(in: page), let row = TreeKeys.rowIndex("Drafts", in: tree),
            let cell = tree.view(atColumn: 0, row: row, makeIfNecessary: true) else { return nil }
      return cell.accessibilityCustomActions()?.first { $0.name == name }
    }
    try await waitUntil { action("Pin Folder") != nil }
    let selection = store.selectionID
    XCTAssertTrue(action("Pin Folder")?.handler?() == true)
    try await waitUntil { action("Unpin Folder") != nil }
    XCTAssertEqual(store.selectionID, selection)
    XCTAssertEqual(store.selectedFolderPath, "")
    store.presentOpenChooser()
    try await waitUntil { TypingGuard.field(for: window.firstResponder) == .quickOpen }
    let results = try await store.quickOpenRows("")
    XCTAssertEqual(results.first?.section, "Pinned Folders")
    XCTAssertEqual(results.first?.title, "Drafts")
    try await record(page, window, "quick-open", prefix: "143")
    let keys = try Keys(page)
    keys.press(#selector(NSResponder.cancelOperation(_:)))
    try await waitUntil { !store.showsOpenChooser && action("Unpin Folder") != nil }
    XCTAssertTrue(action("Unpin Folder")?.handler?() == true)
    try await waitUntil { action("Pin Folder") != nil }
    XCTAssertTrue(store.folderPins.isEmpty)
  }

  func testRemoteFolderTileUpdatesItsPinInPlace() async throws {
    let (store, _, _) = try await fixture()
    await store.openRemotePath(Self.nightly, path: Self.root)
    XCTAssertEqual(store.gridFolders.map(\.name), ["Dec"])
    let (window, page) = host(NativeContactSheet(store: store), size: NSSize(width: 680, height: 400))
    func tile() -> ThumbnailCard? {
      page.layoutSubtreeIfNeeded()
      return page.firstView(ThumbnailCard.self) { $0.title == "Dec" }
    }
    func toggle(_ title: String) throws {
      let action = try XCTUnwrap(tile()?.accessibilityCustomActions()?.first { $0.name == title })
      XCTAssertTrue(action.handler?() == true)
    }
    try await waitUntil { tile() != nil }
    try toggle("Pin Folder")
    XCTAssertTrue(store.isFolderPinned(Self.root + "/Dec"))
    try await waitUntil(failing: "The visible remote tile should show a pin") { tile()?.favorite == true }
    try await record(page, window, "tile", prefix: "143")
    try toggle("Unpin Folder")
    try await waitUntil(failing: "The visible remote tile should lose its pin") { tile()?.favorite == false }
    XCTAssertEqual(store.selectedFolderPath, Self.root)
  }

  func testSubfolderPinsUseCatalogBookmarksOutsideRecentLimitsAndSurviveRestart() async throws {
    let root = try makeSearchLibrary(self, ["Books/notes.md": "Notes", "keep.md": "Keep"]).resolvingSymlinksInPath()
    let prefs = root.appendingPathComponent(".preferences.json")
    let (store, catalog) = try await openSearchStore(self, root, composition: ReaderComposition(preferencesURL: prefs))
    let tree = FileTree.Coordinator(store)
    let folder = FileTree.Coordinator.Node(path: "Books", name: "Books")
    let selected = store.selectionID
    let rootID = try XCTUnwrap(store.activeRootID)
    let pin = try XCTUnwrap(tree.rowActions(folder).first { $0.title == "Pin Folder" })
    XCTAssertTrue(pin.enabled)
    pin.run()
    XCTAssertTrue(store.isFolderPinned("Books"), store.errorMessage ?? "no error")
    XCTAssertEqual(store.selectionID, selected)
    XCTAssertEqual(store.selectedFolderPath, "")
    XCTAssertTrue(store.favorites.isEmpty)
    XCTAssertEqual(store.recentFolders.map(\.id), [rootID])
    XCTAssertEqual(tree.rowActions(folder).map(\.title), ["Open", "Unpin Folder"])
    let matches = try await store.quickOpenRows("Books")
    XCTAssertEqual(matches.filter { $0.title == "Books" }.map(\.section), ["Pinned Folders"])
    let tile = try XCTUnwrap(store.gridFolders.first { $0.path == "Books" })
    let cell = MediaCell()
    cell.configureFolder(tile, active: false, store: store)
    XCTAssertTrue(try XCTUnwrap(cell.view as? ThumbnailCard).favorite)
    XCTAssertTrue(cell.view.accessibilityCustomActions()?.contains { $0.name == "Unpin Folder" } == true)
    let menu = tree.libraryMenu()
    menu.performActionForItem(at: try XCTUnwrap(menu.items.firstIndex { $0.title == "Pin Folder" }))
    XCTAssertTrue(store.isFolderPinned(""), store.errorMessage ?? "no error")
    for n in 0..<9 {
      let other = root.appendingPathComponent("Other\(n)", isDirectory: true)
      try FileManager.default.createDirectory(at: other, withIntermediateDirectories: false)
      _ = try store.previews.library.catalog?.open(other)
    }
    await store.shutdown()
    let suite = "FolderPins.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let reopened = LibraryStore(defaults: defaults, previews: ReaderComposition(preferencesURL: prefs))
    addTeardownBlock { await reopened.shutdown() }
    await reopened.start(modelContext: catalog.mainContext)
    XCTAssertFalse(reopened.recentFolders.contains { $0.id == rootID })
    XCTAssertEqual(content(reopened).rows.filter(\.isPinnedFolder).map(\.title), [root.lastPathComponent, "Books"])
    let results = try await reopened.quickOpenRows("Books")
    let shortcut = try XCTUnwrap(results.first { $0.isPinnedFolder })
    await reopened.openQuickRow(shortcut)?.value
    XCTAssertEqual(reopened.rootURL?.path, root.appendingPathComponent("Books").path)
    XCTAssertTrue(reopened.isFolderPinned(""))
    reopened.toggleFolderPin("")
    XCTAssertFalse(reopened.isFolderPinned(""))
    XCTAssertEqual(reopened.recentFolders.first?.name, "Books")
    XCTAssertNil(reopened.errorMessage)
  }

  func testRemotePinsSurviveHistoryAndRelaunchButRequireTheHostAndLeaveWithIt() async throws {
    let nightly = Self.nightly, staging = Self.staging, root = Self.root
    let location = HostLocation(id: UUID(), source: nightly, path: root + "/")
    let folder = try makeSearchLibrary(self, [:])
    let prefs = folder.appendingPathComponent(".prefs.json")
    let seed = makeRemoteStore(preferencesURL: prefs, remoteCatalogLoader: {
      .fixture([nightly, staging], locations: [location])
    })
    await seed.refreshRemoteLocations()
    seed.toggleFolderPin(.remote(location))
    XCTAssertEqual(content(seed).rows.filter { $0.title == "nightly" }.count, 1)
    await seed.shutdown()

    actor History {
      var locations: [HostLocation]
      init(_ location: HostLocation) { locations = [location] }
      func clear() { locations = [] }
    }
    let history = History(location)
    let store = makeRemoteStore(preferencesURL: prefs, remoteCatalogLoader: {
      .fixture([nightly, staging], locations: await history.locations, removable: [nightly.id])
    }, remoteFolderLoader: { source, path in
      XCTAssertEqual(source, nightly)
      XCTAssertEqual(path, root)
      return ScanResult(photos: [], rootFolder: FolderNode(id: path, name: path, relativePath: path, photoCount: 0, children: []))
    }, hosts: FixtureRemoteHosts(clearing: { await history.clear() }))
    addTeardownBlock { await store.shutdown() }
    try await store.previews.start()
    XCTAssertTrue(content(store).rows.isEmpty, "no unauthorised host from saved preferences")
    await store.refreshRemoteLocations()
    XCTAssertEqual(content(store).rows.filter(\.isPinnedFolder).count, 1)
    await store.clearRemoteRecents()
    XCTAssertTrue(store.remoteLocations.isEmpty)
    let rows = try await store.quickOpenRows("nightly")
    let pinned = try XCTUnwrap(rows.first { $0.isPinnedFolder })
    XCTAssertEqual(pinned.host, nightly.name)
    await store.openQuickRow(pinned)?.value
    XCTAssertTrue(store.isFolderPinned(root))
    store.toggleFolderPin(root + "/café")
    XCTAssertFalse(store.isFolderPinned(root + "/cafe\u{301}"))
    store.toggleFolderPin(.remote(HostLocation(id: UUID(), source: staging, path: root)))
    XCTAssertEqual(content(store).rows.filter(\.isPinnedFolder).count, 3)
    await store.removeHost(nightly)
    XCTAssertEqual(store.folderPins, [.remote(host: staging.id, path: root)])
    XCTAssertEqual(content(store).rows.filter(\.isPinnedFolder).map(\.host), [staging.name])
    XCTAssertNil(store.errorMessage)
  }

  /// Remove from Recents on a remote folder goes to RelayBar's history and drops the files the reader remembers
  /// there; Clear Recent Locations empties that history and leaves saved hosts and this Mac's folders alone.
  func testRemoteRecentsCanBeRemovedOneAtATimeOrCleared() async throws {
    actor History {
      var locations: [HostLocation]
      init(_ locations: [HostLocation]) { self.locations = locations }
      func remove(_ id: UUID) { locations.removeAll { $0.id == id } }
      func clear() { locations = [] }
    }
    let nightly = Self.nightly, staging = Self.staging, root = Self.root
    let history = History([(staging, "/srv/reports"), (nightly, root), (staging, "/logs")].map {
      HostLocation(id: UUID(), source: $0.0, path: $0.1)
    })
    let library = FixtureRemoteLibrary(readCatalog: {
      .fixture([nightly, staging], locations: await history.locations, removable: [staging.id])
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
    func folders() -> [String] { content(store, expanded: true).rows.filter { $0.section == "Recent Folders" && $0.id != "toggle-folders" }.map(\.title) }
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
    let suite = "StartPageTests.\(UUID())"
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

  func testFirstConnectionFocusTypingRetryAndAliasOpen() async throws {
    actor Attempts {
      var targets: [HostTarget] = []
      func connect(_ target: HostTarget, folder: String?, source: HostSource) throws -> (HostLocation, ScanResult) {
        targets.append(target)
        XCTAssertNil(folder)
        guard target == .known(source) else { throw HostError("Check the host address.") }
        let root = "/home/studio"
        return (HostLocation(id: UUID(), source: source, path: root),
                ScanResult(photos: [], rootFolder: FolderNode(id: root, name: "studio", relativePath: root, photoCount: 0, children: [])))
      }
    }
    let studio = Self.staging, lab = Self.nightly, attempts = Attempts()
    let store = makeRemoteStore(remoteCatalogLoader: { .fixture([studio, lab]) },
      remoteFolderLoader: { _, _ in XCTFail("Listed the first folder twice"); throw HostError("Unexpected") },
      hosts: FixtureRemoteHosts(connecting: { try await attempts.connect($0, folder: $1, source: studio) }))
    addTeardownBlock { await store.shutdown() }
    let catalog = try ModelContainer(for: ReaderCatalogStore.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    await store.start(modelContext: catalog.mainContext)
    await store.refreshRemoteLocations()
    let (window, page) = host(ReaderRootView(store: store, modelContainer: catalog), size: NSSize(width: 960, height: 640))
    try await waitUntil { TypingGuard.field(for: window.firstResponder) == .quickOpen }
    let keys = try Keys(page)
    XCTAssertEqual(keys.field.placeholderString, "user@host or SSH alias")
    XCTAssertNil(window.attachedSheet)
    try await record(page, window, "aliases", prefix: "144")
    try await keys.type("alex@studio.invalid")
    let untouched = await attempts.targets
    XCTAssertTrue(untouched.isEmpty)
    keys.press(#selector(NSResponder.insertNewline(_:)))
    try await waitUntil { await attempts.targets.count == 1 }
    try await waitUntil { keys.field.isEnabled && keys.field.currentEditor() != nil }
    XCTAssertEqual(keys.field.stringValue, "alex@studio.invalid")
    try await record(page, window, "retry", prefix: "144")
    let retry = try Keys(page)
    try await retry.type("stag")
    retry.press(#selector(NSResponder.moveDown(_:)))
    retry.press(#selector(NSResponder.insertNewline(_:)))
    try await waitUntil { store.remoteSource == studio && !store.isReadingFolder && store.remotePath == "/home/studio" }
    XCTAssertFalse(store.showsStartPage)
    XCTAssertNil(window.attachedSheet)
    let targets = await attempts.targets
    XCTAssertEqual(targets, [.address("alex@studio.invalid", name: ""), .known(studio)])
  }

  func testFirstRunAndCatalogMessagesUseOnlyNonemptySections() async throws {
    let store = makeRemoteStore()
    addTeardownBlock { await store.shutdown() }
    await store.refreshRemoteLocations()
    let firstRun = content(store)
    XCTAssertTrue(StartPageView.sections(firstRun, folderStatus: false).isEmpty)
    XCTAssertTrue(store.canAddPath, "With no host yet, Add Path… still offers Add SSH Host")
    XCTAssertEqual(StartPageView.sections(firstRun, folderStatus: true).map(\.id), ["Recent Folders"])
    let (linked, _, _) = try await fixture()
    XCTAssertTrue(linked.canAddPath)
    XCTAssertEqual(StartPageView.sections(content(linked), folderStatus: false).map(\.id), ["Recent Files", "Recent Folders", "Recent Hosts"])
  }

  func testOrderLimitsMatchingAndSections() async throws {
    let (store, _, notes) = try await fixture()
    let rest = content(store)
    XCTAssertEqual(rest.rows.map(\.title), ["summary.md", "eval-report.html", "journal.md", "todo.md", "weekly.html",
      "nightly", "Notes", "reports", "prompts", "Show All Recent Folders…", "gpu-box", "staging"])
    XCTAssertEqual(rest.rows.map(\.section), Array(repeating: "Recent Files", count: 5) + Array(repeating: "Recent Folders", count: 5)
      + ["Recent Hosts", "Recent Hosts"])
    // Each row says where it is after its name: a host before its path, the folder a file is in.
    XCTAssertEqual(rest.rows[0].host, "gpu-box")
    XCTAssertEqual(rest.rows[0].place, Self.root + "/Dec/03")
    XCTAssertEqual(rest.rows[0].detail, "Dec/03", "only the part below the folder is matched")
    XCTAssertEqual(rest.rows[2].place, (notes.path as NSString).abbreviatingWithTildeInPath + "/Drafts")
    XCTAssertEqual(rest.rows[3].place, (notes.path as NSString).abbreviatingWithTildeInPath)
    XCTAssertNil(rest.rows[2].host)
    XCTAssertEqual(rest.rows[5].host, "gpu-box")
    XCTAssertEqual(rest.rows[5].place, Self.root)
    XCTAssertEqual(rest.rows[10].place, "2 recent paths")
    XCTAssertEqual(rest.rows[0].spokenLabel, "summary.md, gpu-box, /runs/nightly/Dec/03")
    XCTAssertEqual(rest.rows[10].spokenLabel, "gpu-box, 2 recent paths")
    XCTAssertEqual(rest.firstSelection, rest.rows[0].id)
    XCTAssertTrue(content(store, expanded: true).rows.contains { $0.title == "Show Less" })
    XCTAssertTrue(content(store, expanded: true).rows.contains { $0.title == "logs" })
    XCTAssertFalse(content(store, "gone").rows.contains { $0.title == "gone.md" })
    // No file hangs under a folder: a folder is listed only when its own name matches.
    let match = content(store, "fcst")
    XCTAssertEqual(match.rows.map(\.title), ["archived-forecast.md"])
    XCTAssertEqual(match.rows.last?.prepared?.emphasis(try XCTUnwrap(SearchMatching.Query("fcst")), inName: true), [9, 13, 15, 16])
    XCTAssertEqual(content(store, "earlier").rows.map(\.title), ["earlier.md"])
    XCTAssertEqual(content(store, "prmpts").rows.map(\.title), ["prompts"])
    XCTAssertEqual(content(store, "stg").rows.map(\.section), ["Recent Hosts"])
    XCTAssertTrue(content(store, "zzqq").rows.isEmpty)
    let hosts = (0..<9).map { HostSource(id: String($0), name: "Host \($0)") }
    XCTAssertEqual(StartPage.content("", libraries: [], hosts: hosts, expanded: false).rows.map(\.title), hosts.prefix(6).map(\.name))
  }

  private static func library(_ name: String, files: [String] = [], opened: Double?, host: HostSource? = nil,
                              unavailable: Bool = false) -> StartLibrary {
    if let host {
      let location = HostLocation(id: name, source: host, path: "/srv/" + name)
      var row = QuickOpenRow(id: "remote:" + name, title: name, detail: location.path, section: "Recent Folders",
                             symbol: "folder", destination: .remote(location), prepared: .init(name: name, path: name))
      row.host = host.name
      return StartLibrary(row: row, library: .remote(location), key: name, files: files.map { location.path + "/" + $0 },
                          prefix: location.path + "/", opened: opened.map(Date.init(timeIntervalSince1970:)))
    }
    let id = UUID()
    var row = QuickOpenRow(id: "recent:" + name, title: name, detail: "~/" + name, section: "Recent Folders",
                           symbol: "folder", destination: .recent(id), prepared: .init(name: name, path: name))
    row.unavailable = unavailable
    return StartLibrary(row: row, library: .local(id), key: name, files: files, prefix: "",
                        opened: opened.map(Date.init(timeIntervalSince1970:)))
  }

  /// Folders on this Mac and on hosts are one list, newest first, the folder last on show first and unavailable
  /// folders last; the four shown first include both kinds when both exist.
  func testFoldersAreOneListNewestFirstWithBothKindsShown() {
    let host = Self.nightly
    let libraries = [Self.library("A", opened: 4), Self.library("B", opened: 3), Self.library("Gone", opened: 10, unavailable: true),
                     Self.library("C", opened: 2), Self.library("E", opened: 1), Self.library("R1", opened: 5, host: host),
                     Self.library("R2", opened: nil, host: host), Self.library("R3", opened: 0.5, host: host)]
    func titles(_ list: [StartLibrary]) -> [String] { list.map(\.row.title) }
    XCTAssertEqual(titles(StartPage.ordered(libraries, last: nil)), ["R1", "A", "B", "C", "E", "R3", "R2", "Gone"])
    XCTAssertEqual(titles(StartPage.ordered(libraries, last: "C")), ["C", "R1", "A", "B", "E", "R3", "R2", "Gone"])
    XCTAssertEqual(titles(StartPage.ordered(libraries, last: "Gone")).last, "Gone", "an unavailable folder stays last")
    let locals = StartPage.ordered(libraries.filter { !["R1"].contains($0.row.title) }, last: nil)
    XCTAssertEqual(titles(StartPage.firstShown(locals)), ["A", "B", "C", "R3"], "the newest host folder takes the fourth place")
    XCTAssertEqual(titles(StartPage.firstShown(StartPage.ordered(libraries, last: nil))), ["R1", "A", "B", "C"])
    XCTAssertEqual(titles(StartPage.firstShown(locals.filter { !$0.isRemote })), ["A", "B", "C", "E"])
    let page = StartPage.content("", libraries: locals, hosts: [host], expanded: false)
    XCTAssertEqual(page.rows.filter { $0.section == "Recent Folders" }.map(\.title), ["A", "B", "C", "R3", "Show All Recent Folders…"])
    XCTAssertEqual(page.rows.last?.place, "2 recent paths")
    XCTAssertEqual(StartPage.content("", libraries: [Self.library("R1", opened: 1, host: host)], hosts: [host], expanded: false)
      .rows.last?.place, "1 recent path")
    XCTAssertEqual(StartPage.content("", libraries: [], hosts: [host], expanded: false).rows.last?.place, "")
  }

  /// Recent Files lists two from each folder, newest folder first, up to eight, with the folder each is in.
  func testRecentFilesComeFromEveryFolderNewestFirst() {
    let host = Self.staging
    let libraries = [Self.library("A", files: ["a1.md", "x/a2.md", "a3.md"], opened: 9),
                     Self.library("R", files: ["r1.md"], opened: 8, host: host)]
      + (1...4).map { Self.library("L\($0)", files: ["l\($0)-1.md", "l\($0)-2.md"], opened: Double(8 - $0)) }
    let files = StartPage.content("", libraries: libraries, hosts: [], expanded: false).rows.filter { $0.section == "Recent Files" }
    XCTAssertEqual(files.map(\.title), ["a1.md", "a2.md", "r1.md", "l1-1.md", "l1-2.md", "l2-1.md", "l2-2.md", "l3-1.md"])
    XCTAssertEqual(files.map(\.place).prefix(3), ["~/A", "~/A/x", "/srv/R"])
    XCTAssertEqual(files[2].host, "staging")
  }

  /// Typing "note": a name that contains it comes first, and a name with its letters only scattered through it is
  /// listed only while fewer than five names contain the text.
  func testTypingPutsNamesThatContainTheTextFirst() {
    let downloads = Self.library("Downloads", files: ["Insurance quote estimate.pdf", "comment-test/notes.md", "RenewalNotice.pdf"], opened: 2)
    var page = StartPage.content("note", libraries: [downloads], hosts: [], expanded: false)
    XCTAssertEqual(page.rows.map(\.title), ["notes.md", "Insurance quote estimate.pdf", "RenewalNotice.pdf"])
    XCTAssertEqual(page.firstSelection, page.rows[0].id)
    let more = Self.library("Papers", files: ["footnote.md", "Notebook.md", "keynote.key", "my notes.txt"], opened: 1)
    page = StartPage.content("note", libraries: [downloads, more], hosts: [], expanded: false)
    XCTAssertEqual(page.rows.map(\.title), ["notes.md", "Notebook.md", "my notes.txt", "footnote.md", "keynote.key"])
    let folders = ["notes", "Notebooks", "keynotes", "footnotes", "Night owl theme"].map { Self.library($0, opened: 1) }
    page = StartPage.content("note", libraries: [downloads] + folders, hosts: [], expanded: false)
    XCTAssertEqual(page.rows.map(\.title), ["notes.md", "notes", "Notebooks", "keynotes", "footnotes"],
                   "five names contain it across files and folders, so no letters-in-order match is listed")
    page = StartPage.content("note", libraries: [downloads, folders[4]], hosts: [], expanded: false)
    XCTAssertEqual(page.rows.map(\.title).last, "Night owl theme", "with fewer than five, it is listed after them")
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
    XCTAssertEqual(content(store).rows.first { $0.section == "Recent Folders" }?.title, "Notes")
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
    XCTAssertEqual(content(store).rows.map(\.title), ["journal.md", "todo.md", "Notes"])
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
    let comments = store.previews.comments
    let draft = DocumentComments.Draft(quote: .init(exact: "report"), place: .init(), position: nil, geometry: .init(rect: .zero), text: "")
    comments.draft = draft
    store.showStartPage()
    XCTAssertEqual(comments.draft, draft)
    XCTAssertEqual(store.selectedPhoto?.name, "summary.md")
    XCTAssertEqual(store.remoteFolders?.rootPath, Self.root)
    comments.draft = nil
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
    let (window, page) = host(ReaderRootView(store: store, modelContainer: catalog), size: NSSize(width: 1280, height: 800))
    try await waitUntil { TypingGuard.field(for: window.firstResponder) == .quickOpen }
    let field = try XCTUnwrap(page.firstView(NSTextField.self) { $0.identifier == TypingGuard.quickOpenIdentifier })
    let delegate = try XCTUnwrap(field.delegate as? ReaderSearchField.Coordinator)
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
    let localDelegate = try XCTUnwrap(localField.delegate as? ReaderSearchField.Coordinator)
    XCTAssertTrue(localDelegate.control(localField, textView: try XCTUnwrap(localField.currentEditor() as? NSTextView),
                                        doCommandBy: #selector(NSResponder.insertNewline(_:))))
    try await waitUntil { store.selectedPhoto?.name == "journal.md" }
    let (panel, sheet) = host(AddPathSheet(store: store, hosts: [Self.nightly, Self.staging], host: Self.staging.id),
                              size: NSSize(width: 430, height: Self.sheetHeight))
    let pathField = try await Self.pathField(sheet)
    try await waitUntil { pathField.stringValue == "/runs/" }
    try await waitUntil { Self.press(pathField, #selector(NSResponder.moveDown(_:))) }
    try await record(sheet, panel, "add-path")
  }

  /// The mounted start page's field and the keys it passes to the page.
  private struct Keys {
    let field: NSTextField
    let delegate: ReaderSearchField.Coordinator
    let editor: NSTextView
    @MainActor init(_ page: NSView) throws {
      field = try XCTUnwrap(page.firstView(NSTextField.self) { $0.identifier == TypingGuard.quickOpenIdentifier })
      delegate = try XCTUnwrap(field.delegate as? ReaderSearchField.Coordinator)
      editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
    }
    @MainActor func press(_ selector: Selector, times: Int = 1) {
      for _ in 0..<times { XCTAssertTrue(delegate.control(field, textView: editor, doCommandBy: selector)) }
    }
    @MainActor func type(_ text: String) async throws {
      editor.insertText(text, replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
      try await waitUntil { delegate.config.value == text }
    }
  }

  /// With the keyboard alone: ↓ moves through files, then folders, then hosts; ↩ on a host opens Add Path… for it and
  /// ↩ on a folder opens it.
  func testKeyboardMovesThroughFilesFoldersAndHosts() async throws {
    let (store, catalog, _) = try await fixture()
    let (window, page) = host(ReaderRootView(store: store, modelContainer: catalog), size: NSSize(width: 960, height: 640))
    try await waitUntil { TypingGuard.field(for: window.firstResponder) == .quickOpen }
    let keys = try Keys(page)
    let rows = content(store).rows
    let files = rows.filter { $0.section == "Recent Files" }.count
    keys.press(#selector(NSResponder.moveDown(_:)), times: rows.count)
    keys.press(#selector(NSResponder.insertNewline(_:)))
    try await waitUntil { window.attachedSheet != nil }
    let sheet = try XCTUnwrap(window.attachedSheet)
    let path = try await Self.pathField(try XCTUnwrap(sheet.contentView))
    try await waitUntil { path.stringValue == "/runs/" }
    XCTAssertTrue(Self.press(path, #selector(NSResponder.insertNewline(_:))))
    try await waitUntil { store.remoteFolders?.rootPath == "/runs" && window.attachedSheet == nil }
    XCTAssertEqual(store.remoteSource, Self.staging, "Add Path… opened for the last host, the last row")
    store.leaveForStartPage()
    try await waitUntil { TypingGuard.field(for: window.firstResponder) == .quickOpen }
    let again = try Keys(page)
    let now = content(store).rows
    // The folder Add Path… opened is now the last one on show; ↩ on the first folder of a host opens it.
    let index = try XCTUnwrap(now.firstIndex { row in
      if row.section == "Recent Folders", case .remote = row.destination { return true } else { return false }
    })
    XCTAssertEqual(now.filter { $0.section == "Recent Files" }.count, files)
    again.press(#selector(NSResponder.moveDown(_:)), times: index)
    again.press(#selector(NSResponder.insertNewline(_:)))
    guard case .remote(let location) = now[index].destination else { return XCTFail("a host folder") }
    try await waitUntil(
      failing: "wanted \(location.path); open \(store.remoteFolders?.rootPath ?? "nothing"), reading \(store.isReadingFolder),"
        + " sheet \(window.attachedSheet != nil), field \(String(describing: TypingGuard.field(for: window.firstResponder)))"
    ) { store.remoteFolders?.rootPath == RemoteFolderIndex.normalize(location.path) && !store.isReadingFolder }
  }

  /// Task 109, item 12: a host with recent paths says how many and expands to list them under it; Right and Left
  /// expand and collapse it while the field is empty, and ↩ on one of its paths opens it. The Remote Files window's
  /// note is back under the hosts.
  func testAHostExpandsToItsRecentPathsWithRightAndLeft() async throws {
    let (store, catalog, _) = try await fixture()
    let libraries = store.startLibraries()
    let closed = StartPage.content("", libraries: libraries, hosts: store.remoteHosts, expanded: false)
    let hostRow = try XCTUnwrap(closed.rows.first { $0.id == "host:" + Self.nightly.id })
    XCTAssertEqual(hostRow.lead, "2 recent paths")
    XCTAssertEqual(hostRow.expandedHost, false)
    let open = StartPage.content("", libraries: libraries, hosts: store.remoteHosts, expanded: false,
                                 expandedHosts: [Self.nightly.id])
    let index = try XCTUnwrap(open.rows.firstIndex { $0.id == "host:" + Self.nightly.id })
    XCTAssertEqual(open.rows[index].expandedHost, true)
    XCTAssertEqual(open.rows[(index + 1)...].prefix { $0.nested }.map(\.title).sorted(), ["/prompts", Self.root])
    XCTAssertNil(StartPage.content("gpu", libraries: libraries, hosts: store.remoteHosts, expanded: false,
                                   expandedHosts: [Self.nightly.id]).rows.first { $0.nested }, "Typing lists no paths under hosts")
    XCTAssertEqual(StartPageView.privacyNote, "Recent paths stay on this Mac. RelayBar connects only after you open one.")

    let (window, page) = host(ReaderRootView(store: store, modelContainer: catalog), size: NSSize(width: 960, height: 640))
    try await waitUntil { TypingGuard.field(for: window.firstResponder) == .quickOpen }
    let keys = try Keys(page)
    let rows = content(store).rows
    let at = try XCTUnwrap(rows.firstIndex { $0.id == "host:" + Self.nightly.id })
    keys.press(#selector(NSResponder.moveDown(_:)), times: at)
    keys.press(#selector(NSResponder.moveRight(_:)))
    keys.press(#selector(NSResponder.moveLeft(_:)))
    keys.press(#selector(NSResponder.moveRight(_:)))
    try await record(page, window, "host-expanded", prefix: "task-109")
    keys.press(#selector(NSResponder.moveDown(_:)))
    keys.press(#selector(NSResponder.insertNewline(_:)))
    try await waitUntil { store.remoteSource == Self.nightly && store.remoteFolders != nil && !store.isReadingFolder }
    XCTAssertTrue(["/prompts", Self.root].contains(store.remoteFolders?.rootPath ?? ""), "↩ on a path under the host opens it")
    XCTAssertNil(window.attachedSheet, "Not Add Path…")
  }

  /// Pictures of the start page for Task 111 when READER_SNAPSHOT_DIR is set: many recents (with an unavailable folder
  /// and hosts) as opened, all shown, typing with matches and with none; a few; none; each at the smallest window and a
  /// large one. The bar's place is checked in every picture of one size; the field's too.
  func testStartPagePictures() async throws {
    let parent = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appendingPathComponent("Reader-\(UUID().uuidString.prefix(8))", isDirectory: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: parent) }
    let names = ["Old Archive", "Invoices", "Photos 2026", "Drafts", "Reports", "Field Notes"]
    let files = ["Field Notes": ["notes.md", "trip/route.md", "Insurance quote estimate.pdf"], "Reports": ["q3/summary.md", "RenewalNotice.pdf"],
                 "Drafts": ["chapter-2.md"], "Photos 2026": ["harbor.jpg"], "Invoices": ["march.pdf"], "Old Archive": []]
    for name in names {
      for file in files[name] ?? [] {
        let url = parent.appendingPathComponent(name).appendingPathComponent(file)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("# Text".utf8).write(to: url)
      }
      try FileManager.default.createDirectory(at: parent.appendingPathComponent(name), withIntermediateDirectories: true)
    }
    let gpu = Self.nightly, staging = Self.staging, build = HostSource(id: String(repeating: "e", count: 64), name: "build-01")
    let places = [(gpu, "/runs/nightly", 60.0), (gpu, "/data/models", 30), (staging, "/srv/reports", -3_600), (staging, "/srv/prompts", -7_200)]
    let library = FixtureRemoteLibrary(readCatalog: {
      let locations = places.map { HostLocation(id: $0.1, source: $0.0, path: $0.1) }
      return HostCatalog(sources: [gpu, staging, build], removableSources: [], locations: locations,
                         opened: Dictionary(uniqueKeysWithValues: places.map { (UUID.named($0.1), Date().addingTimeInterval($0.2)) }))
    })
    let (store, catalog) = try await openSearchStore(self, parent.appendingPathComponent(names[0]), composition: .fixture(library: library))
    try FileManager.default.removeItem(at: parent.appendingPathComponent(names[0]))
    for name in names.dropFirst() { await store.openRoot(parent.appendingPathComponent(name)) }
    try await waitUntil { !store.isReadingFolder }
    try store.previews.preferences.store.update { value in
      for folder in store.recentFolders { value.recentFiles[folder.id.uuidString] = files[folder.name] ?? [] }
      value.recentFiles[RelayRemoteClient.rootID(gpu.id).uuidString + ":/runs/nightly"] = ["/runs/nightly/Dec/03/eval-report.html"]
      value.recentFiles[RelayRemoteClient.rootID(staging.id).uuidString + ":/srv/reports"] = ["/srv/reports/weekly.html"]
    }
    store.leaveForStartPage()
    await store.refreshRemoteLocations()
    XCTAssertFalse(content(store).rows.contains { $0.title == "Old Archive" }, "not among the four shown first")
    XCTAssertEqual(content(store, expanded: true).rows.last { $0.section == "Recent Folders" && $0.id != "toggle-folders" }?.title,
                   "Old Archive", "the unavailable folder is last")

    let sizes = [("960x640", NSSize(width: 960, height: 640)), ("1600x1000", NSSize(width: 1_600, height: 1_000))]
    let (window, page) = host(ReaderRootView(store: store, modelContainer: catalog), size: sizes[0].1)
    try await waitUntil { TypingGuard.field(for: window.firstResponder) == .quickOpen }
    let keys = try Keys(page)
    for (label, size) in sizes {
      window.setContentSize(size)
      var bars: [Int] = [], fields: [CGFloat] = []
      func shoot(_ name: String) async throws {
        try await waitUntil(failing: "the bar did not lay out for \(name)") {
          page.layoutSubtreeIfNeeded()
          return Self.barTop(page) != nil
        }
        bars.append(try XCTUnwrap(Self.barTop(page)))
        fields.append(keys.field.convert(keys.field.bounds, to: page).minY)
        try await record(page, window, "\(name)-\(label)", prefix: "start-111")
      }
      try await shoot("many")
      let rows = content(store).rows
      let toggle = try XCTUnwrap(rows.firstIndex { $0.id == "toggle-folders" })
      keys.press(#selector(NSResponder.moveDown(_:)), times: toggle)
      keys.press(#selector(NSResponder.insertNewline(_:)))
      try await shoot("show-all")
      keys.press(#selector(NSResponder.insertNewline(_:)))
      try await keys.type("note")
      try await shoot("typing-note")
      try await keys.type("zzqq")
      try await shoot("no-matches")
      keys.press(#selector(NSResponder.cancelOperation(_:)))
      try await waitUntil { keys.field.stringValue.isEmpty }
      XCTAssertEqual(Set(bars).count, 1, "the bar stays where it is at \(label): \(bars)")
      XCTAssertEqual(Set(fields).count, 1, "the field stays where it is at \(label): \(fields)")
    }

    // The palette over a folder.
    await store.openRoot(parent.appendingPathComponent("Field Notes"))
    try await waitUntil { !store.isReadingFolder && store.activeRootID != nil }
    store.presentOpenChooser()
    for (label, size) in sizes {
      window.setContentSize(size)
      page.layoutSubtreeIfNeeded()
      try await record(page, window, "palette-\(label)", prefix: "start-111")
    }
  }

  /// A few recents, and none, at both sizes.
  func testStartPagePicturesWithFewAndNone() async throws {
    let gpu = Self.nightly
    let library = FixtureRemoteLibrary(readCatalog: {
      HostCatalog(sources: [gpu], removableSources: [], locations: [HostLocation(id: "n", source: gpu, path: "/runs/nightly")],
                  opened: [UUID.named("n"): Date().addingTimeInterval(-60)])
    })
    let root = try makeSearchLibrary(self, ["Notes/todo.md": "# Tasks"]).appendingPathComponent("Notes", isDirectory: true)
    let (few, fewCatalog) = try await openSearchStore(self, root, composition: .fixture(library: library))
    try few.previews.preferences.store.update { $0.recentFiles[try XCTUnwrap(few.activeRootID).uuidString] = ["todo.md"] }
    few.leaveForStartPage()
    await few.refreshRemoteLocations()
    XCTAssertEqual(content(few).rows.map(\.title), ["todo.md", "Notes", "nightly", "gpu-box"])
    let none = makeRemoteStore()
    addTeardownBlock { await none.shutdown() }
    let noneCatalog = try ModelContainer(for: ReaderCatalogStore.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    await none.start(modelContext: noneCatalog.mainContext)
    await none.refreshRemoteLocations()
    XCTAssertTrue(content(none).rows.isEmpty)
    for (name, store, catalog) in [("few", few, fewCatalog), ("none", none, noneCatalog)] {
      for (label, size) in [("960x640", NSSize(width: 960, height: 640)), ("1600x1000", NSSize(width: 1_600, height: 1_000))] {
        let (window, page) = host(ReaderRootView(store: store, modelContainer: catalog), size: size)
        try await waitUntil { TypingGuard.field(for: window.firstResponder) == .quickOpen }
        try await record(page, window, "\(name)-\(label)", prefix: "start-111")
        window.orderOut(nil)
      }
    }
  }

  /// The height of the line above the bar, read from the page's pixels at its leading edge, outside the column.
  private static func barTop(_ page: NSView) -> Int? {
    guard let bitmap = page.bitmapImageRepForCachingDisplay(in: page.bounds) else { return nil }
    page.cacheDisplay(in: page.bounds, to: bitmap)
    let paper = bitmap.colorAt(x: 4, y: 4)
    return (8..<bitmap.pixelsHigh).first { bitmap.colorAt(x: 4, y: $0) != paper }
  }

  private static let sheetHeight = 470.0

  /// The sheet's Remote path field, once the sheet is laid out.
  private static func pathField(_ sheet: NSView) async throws -> NSTextField {
    var field: NSTextField?
    try await waitUntil {
      sheet.layoutSubtreeIfNeeded()
      field = sheet.firstView(NSTextField.self) { $0.delegate is PathField.Coordinator }
      return field != nil
    }
    return try XCTUnwrap(field)
  }

  /// Text and accessibility labels visible in a SwiftUI-hosted view (once AXEnhancedUserInterface is enabled).
  private static func accessibilityTexts(in root: AnyObject, depth: Int = 0) -> [String] {
    guard depth < 40 else { return [] }
    var result: [String] = []
    if root.responds(to: NSSelectorFromString("accessibilityValue")),
       let value = root.perform(NSSelectorFromString("accessibilityValue"))?.takeUnretainedValue() as? String,
       !value.isEmpty {
      result.append(value)
    }
    if let label = (root.accessibilityLabel?() ?? nil), !label.isEmpty { result.append(label) }
    if let title = (root.accessibilityTitle?() ?? nil), !title.isEmpty { result.append(title) }
    for child in (root.accessibilityChildren?() ?? nil) ?? [] {
      result.append(contentsOf: accessibilityTexts(in: child as AnyObject, depth: depth + 1))
    }
    return result
  }

  /// A key the sheet's field handles, as AppKit's field editor would send it; true when the sheet took it.

  private static func press(_ field: NSTextField, _ selector: Selector) -> Bool {
    guard let delegate = field.delegate as? PathField.Coordinator else { return false }
    field.window?.makeFirstResponder(field)
    guard let editor = field.currentEditor() as? NSTextView else { return false }
    return delegate.control(field, textView: editor, doCommandBy: selector)
  }

  /// The list, what is selected and what Open opens, without a view.
  func testAddPathRule() {
    XCTAssertNil(StartPage.pathParts("relative/name"))
    XCTAssertNil(StartPage.pathParts("/srv/../etc/"))
    XCTAssertEqual(StartPage.pathParts("/")?.folder, "/")
    XCTAssertEqual(StartPage.pathParts("/")?.name, "")
    XCTAssertEqual(StartPage.pathParts("/srv//app/out")?.folder, "/srv/app")
    XCTAssertEqual(StartPage.pathParts("/srv//app/out")?.name, "out")
    XCTAssertEqual(StartPage.pathParts("/srv/")?.name, "")

    // Name order, hidden folders left out, nothing selected while nothing is typed.
    let folders = ["reports", "Archive", ".cache", "rep", "models", "data 10", "data 9"]
    var list = StartPage.pathList(folders, folder: "/srv", name: "")
    XCTAssertEqual(list.rows.map(\.title), ["Archive", "data 9", "data 10", "models", "rep", "reports"])
    XCTAssertEqual(list.rows.first?.id, "/srv/Archive")
    XCTAssertNil(list.selection)
    XCTAssertNil(list.empty)
    XCTAssertEqual(StartPage.pathList(["home"], folder: "/", name: "").rows.map(\.id), ["/home"])

    // Typing narrows by Quick Open's rule; the best match is selected and a whole name always is.
    list = StartPage.pathList(folders, folder: "/srv", name: "rep")
    XCTAssertEqual(list.rows.map(\.title), ["rep", "reports"])
    XCTAssertEqual(list.selection, "/srv/rep")
    XCTAssertEqual(StartPage.pathList(folders, folder: "/srv", name: "rpts").selection, "/srv/reports", "letters in order")
    XCTAssertEqual(StartPage.pathList(["rep", "Rep"], folder: "/srv", name: "Rep").selection, "/srv/Rep")
    list = StartPage.pathList(folders, folder: "/srv", name: ".c")
    XCTAssertEqual(list.rows.map(\.title), [".cache"], "a hidden folder shows once a full stop is typed")
    XCTAssertEqual(StartPage.pathList(folders, folder: "/srv", name: "zz").empty, "No matches")
    XCTAssertEqual(StartPage.pathList([], folder: "/srv", name: "").empty, "No folders")
    XCTAssertEqual(StartPage.pathList([".cache"], folder: "/srv", name: "").empty, "No folders")
    XCTAssertEqual(StartPage.pathList([], folder: "/srv", name: "x").empty, "No folders")

    // A click or ↑ ↓ chooses a listed folder; Open opens it, or the field with none.
    list = StartPage.pathList(folders, folder: "/srv", name: "")
    XCTAssertEqual(StartPage.pathSelection(list, chosen: "/srv/models"), "/srv/models")
    XCTAssertNil(StartPage.pathSelection(list, chosen: "/srv/gone"))
    XCTAssertEqual(StartPage.pathToOpen("/srv/", selected: nil), "/srv/")
    XCTAssertEqual(StartPage.pathToOpen("/srv/rep", selected: "/srv/reports"), "/srv/reports")
    XCTAssertTrue(StartPage.canAddPath(Self.nightly, StartPage.pathToOpen("/srv/", selected: nil)))

    // Going into a folder and up, and a folder two levels down with the pointer alone.
    XCTAssertEqual(StartPage.entering("/"), "/")
    XCTAssertEqual(StartPage.entering("/srv"), "/srv/")
    XCTAssertNil(StartPage.enclosing("/"))
    XCTAssertNil(StartPage.enclosing("relative"))
    XCTAssertEqual(StartPage.enclosing("/srv/"), "/")
    XCTAssertEqual(StartPage.enclosing("/srv/app/re"), "/srv/")
    var text = StartPage.entering("/home/me")
    text = StartPage.entering(try! XCTUnwrap(StartPage.pathList(["runs"], folder: StartPage.pathParts(text)!.folder, name: "").rows.first?.id))
    text = StartPage.entering(try! XCTUnwrap(StartPage.pathList(["nightly"], folder: StartPage.pathParts(text)!.folder, name: "").rows.first?.id))
    XCTAssertEqual(text, "/home/me/runs/nightly/")

    // The home folder fills only a field the person has not typed in; the hint shows only for a path that is not absolute.
    XCTAssertTrue(StartPage.fillsHome("", filled: nil))
    XCTAssertTrue(StartPage.fillsHome("/home/me/", filled: "/home/me/"))
    XCTAssertFalse(StartPage.fillsHome("/srv/typed", filled: "/home/me/"))
    XCTAssertTrue(StartPage.showsPathHint(""))
    XCTAssertTrue(StartPage.showsPathHint("srv"))
    XCTAssertFalse(StartPage.showsPathHint("/srv/"))
  }

  /// The field starts at the host's home folder; ↓, Tab, ⌘↓ and ⌘↑ move through folders, and ↩ opens the selected one.
  func testAddPathSheetGoesTwoFoldersDownFromTheHomeFolder() async throws {
    let (store, _, _) = try await fixture()
    let (_, sheet) = host(AddPathSheet(store: store, hosts: store.startHosts, host: Self.nightly.id),
                          size: NSSize(width: 430, height: Self.sheetHeight))
    let field = try await Self.pathField(sheet)
    try await waitUntil { field.stringValue == "/runs/" }
    try await waitUntil { Self.press(field, #selector(NSResponder.moveDown(_:))) }
    XCTAssertTrue(Self.press(field, #selector(NSResponder.insertTab(_:))))
    try await waitUntil { field.stringValue == "/runs/nightly/" } // the first folder in name order
    try await waitUntil { Self.press(field, #selector(NSResponder.moveDown(_:))) }
    XCTAssertTrue(Self.press(field, #selector(NSResponder.moveToEndOfDocument(_:))))
    try await waitUntil { field.stringValue == "/runs/nightly/Dec/" }
    XCTAssertTrue(Self.press(field, #selector(NSResponder.moveToBeginningOfDocument(_:))))
    try await waitUntil { field.stringValue == "/runs/nightly/" }
    try await waitUntil { Self.press(field, #selector(NSResponder.moveDown(_:))) }
    XCTAssertTrue(Self.press(field, #selector(NSResponder.insertNewline(_:))))
    try await waitUntil { store.remoteFolders?.rootPath == Self.root + "/Dec" }
    XCTAssertEqual(store.remoteSource, Self.nightly)
  }

  /// Typing narrows the list and ↩ opens the best match.
  func testAddPathSheetOpensTheBestMatchForWhatIsTyped() async throws {
    let (store, _, _) = try await fixture()
    let (window, sheet) = host(AddPathSheet(store: store, hosts: store.startHosts, host: Self.nightly.id),
                               size: NSSize(width: 430, height: Self.sheetHeight))
    let field = try await Self.pathField(sheet)
    try await waitUntil { field.stringValue == "/runs/" }
    XCTAssertTrue(window.makeFirstResponder(field))
    let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
    editor.insertText("wk", replacementRange: NSRange(location: (editor.string as NSString).length, length: 0))
    try await waitUntil { Self.press(field, #selector(NSResponder.moveDown(_:))) }
    XCTAssertTrue(Self.press(field, #selector(NSResponder.insertNewline(_:))))
    try await waitUntil { store.remoteFolders?.rootPath == "/runs/weekly" }
  }

  /// A host that does not answer shows its words with Retry (in the snapshot), and a typed path still opens.
  func testAddPathSheetStaysUsableWhenTheHostDoesNotAnswer() async throws {
    actor Calls { var count = 0; func next() { count += 1 } }
    let calls = Calls(), staging = Self.staging
    let library = FixtureRemoteLibrary(readCatalog: { .fixture([staging]) }, loader: { _, path in
      ScanResult(photos: [], rootFolder: FolderNode(id: path, name: path, relativePath: path, photoCount: 0, children: []))
    }, readHome: { _ in
      await calls.next()
      throw HostError("The host could not be found.")
    })
    let root = try makeSearchLibrary(self, ["Notes/todo.md": "# Tasks"])
    let (store, _) = try await openSearchStore(self, root.appendingPathComponent("Notes", isDirectory: true),
                                               composition: .fixture(library: library))
    await store.refreshRemoteLocations()
    let (window, sheet) = host(AddPathSheet(store: store, hosts: store.startHosts, host: Self.staging.id),
                               size: NSSize(width: 430, height: Self.sheetHeight))
    let field = try await Self.pathField(sheet)
    var asked = 0
    let deadline = ContinuousClock.now + .seconds(5)
    while asked == 0 {
      guard ContinuousClock.now < deadline else { return XCTFail("The home folder was not asked for") }
      try await Task.sleep(for: .milliseconds(10))
      asked = await calls.count
    }
    try await record(sheet, window, "add-path-failed")
    XCTAssertEqual(field.stringValue, "", "nothing is filled in")
    XCTAssertTrue(window.makeFirstResponder(field))
    let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
    editor.insertText("/srv/reports", replacementRange: NSRange(location: 0, length: 0))
    XCTAssertTrue(Self.press(field, #selector(NSResponder.insertNewline(_:))))
    try await waitUntil { store.remoteFolders?.rootPath == "/srv/reports" }
    asked = await calls.count
    XCTAssertEqual(asked, 1, "the home folder is asked for once")
  }

  /// Task 109: a path that fails leaves the sheet up, with the host and path as typed and the reason under them, and
  /// the folder on show behind it.
  func testAddPathSheetKeepsAFailedTryWithItsReason() async throws {
    actor Asked { var paths: [String] = []; func add(_ path: String) { paths.append(path) } }
    let asked = Asked(), staging = Self.staging
    let library = FixtureRemoteLibrary(readCatalog: { .fixture([staging]) }, loader: { _, path in
      await asked.add(path)
      if path.hasPrefix("/missing") { throw HostError("No such folder") }
      return ScanResult(photos: [], rootFolder: FolderNode(id: path, name: path, relativePath: path, photoCount: 0, children: []))
    }, readHome: { _ in "/srv" })
    let root = try makeSearchLibrary(self, ["Notes/todo.md": "# Tasks"])
    let (store, _) = try await openSearchStore(self, root.appendingPathComponent("Notes", isDirectory: true),
                                               composition: .fixture(library: library))
    await store.refreshRemoteLocations()
    let shown = store.activeRootID
    let (window, sheet) = host(AddPathSheet(store: store, hosts: store.startHosts, host: staging.id),
                               size: NSSize(width: 430, height: Self.sheetHeight))
    let field = try await Self.pathField(sheet)
    try await waitUntil { field.stringValue == "/srv/" }
    XCTAssertTrue(window.makeFirstResponder(field))
    let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
    editor.insertText("/missing/report.md", replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
    try await waitUntil(failing: "the typed path did not appear") { field.stringValue == "/missing/report.md" }
    XCTAssertTrue(Self.press(field, #selector(NSResponder.insertNewline(_:))))
    try await waitUntil(failing: "the folder was not asked for") {
      let paths = await asked.paths
      return paths.contains("/missing/report.md") && paths.contains("/missing")
    }
    _ = NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"),
                      with: NSNumber(value: true), with: "AXEnhancedUserInterface")
    defer {
      _ = NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"),
                        with: NSNumber(value: false), with: "AXEnhancedUserInterface")
    }
    try await waitUntil(failing: "the failure message did not appear") {
      sheet.layoutSubtreeIfNeeded()
      return Self.accessibilityTexts(in: sheet).contains { $0.contains("No such folder") }
    }
    XCTAssertEqual(field.stringValue, "/missing/report.md", "The path stays as typed")
    XCTAssertEqual(store.activeRootID, shown, "The folder on show stays")
    try await record(sheet, window, "add-path-error", prefix: "task-109")
  }

  func testAddPathSheetOpensOnlyAnAbsolutePathOnTheChosenHost() async throws {
    let (store, _, _) = try await fixture()
    let (window, sheet) = host(AddPathSheet(store: store, hosts: store.startHosts, host: Self.staging.id),
                               size: NSSize(width: 430, height: Self.sheetHeight))
    sheet.layoutSubtreeIfNeeded()
    let field = try await Self.pathField(sheet)
    func submit(_ value: String) async throws {
      XCTAssertTrue(window.makeFirstResponder(field))
      let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
      editor.insertText(value, replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
      try await waitUntil(failing: "the field did not take \(value)") { field.stringValue == value }
      XCTAssertTrue(Self.press(field, #selector(NSResponder.insertNewline(_:))))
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
      throw HostError("Remote folders are unavailable. Retry in a moment.")
    })
    let root = try makeSearchLibrary(self, ["Notes/todo.md": "# Tasks"])
    let (store, catalog) = try await openSearchStore(self, root.appendingPathComponent("Notes", isDirectory: true), composition: .fixture(library: library))
    store.leaveForStartPage()
    let (window, page) = host(ReaderRootView(store: store, modelContainer: catalog), size: NSSize(width: 1280, height: 800))
    try await waitUntil { store.isLoadingRemoteLocations }
    await gate.releaseAll()
    try await waitUntil { store.remoteCatalogError != nil && !store.isLoadingRemoteLocations }
    XCTAssertTrue(store.startHosts.isEmpty)
    XCTAssertTrue(store.remoteLocations.isEmpty)
    try await record(page, window, "catalog-error")
  }

  private func record(_ view: NSView, _ window: NSWindow, _ name: String, prefix: String = "reader-098") async throws {
    guard let path = ProcessInfo.processInfo.environment["READER_SNAPSHOT_DIR"] else { return }
    let directory = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      window.appearance = NSAppearance(named: appearance)
      try await Task.sleep(for: .milliseconds(200))
      view.layoutSubtreeIfNeeded()
      let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: bitmap)
      try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        .write(to: directory.appendingPathComponent("\(prefix)-\(name)-\(label).png"))
      XCTAssertFalse(window.isKeyWindow)
      XCTAssertLessThan(window.frame.maxX, -50_000)
    }
  }
}
