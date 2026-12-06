import AppKit
import BridgeProtocol
import OSLog
import SwiftData
import SwiftUI
import XCTest
@testable import Frame
@testable import FrameKit

/// Task 090: a folder opens at its top level at once, the Subfolders scan fills in behind it, and no reading or
/// scanning state can outlive what it describes.
@MainActor
final class FolderOpeningTests: XCTestCase {
  /// The catalog must outlive every store that reads it.
  private var catalogs: [ModelContainer] = []
  /// Every gate is opened before any store shuts down, so a held scan or listing can finish.
  private var gates: [KeyedGate] = []
  private func releaseGates() async { for gate in gates { await gate.releaseAll() } }

  private func defaults(subfolders: Bool = true) -> UserDefaults {
    let suite = "FrameFolderOpening.\(UUID())", defaults = UserDefaults(suiteName: suite)!
    defaults.set(subfolders, forKey: "localIncludesSubfolders")
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    return defaults
  }
  private func folder(_ files: [String], folders: [String] = []) throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("FrameFolderOpening-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    for folder in folders {
      try FileManager.default.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
    }
    for file in files {
      let url = root.appendingPathComponent(file)
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data("fixture".utf8).write(to: url)
    }
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    return root
  }
  private func catalog(tracking: Bool = false) throws -> ModelContainer {
    let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = tracking ? try ModelContainer(for: FrameCatalogStore.schema, configurations: configuration)
      : try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self, configurations: configuration)
    catalogs.append(container)
    return container
  }
  private func store(_ container: ModelContainer, subfolders: Bool = true, scanner: LibraryStore.Scanner? = nil,
                     previews: FrameComposition? = nil) async -> LibraryStore {
    let store = LibraryStore(defaults: defaults(subfolders: subfolders), scanner: scanner, previews: previews ?? FrameComposition())
    await store.start(modelContext: container.mainContext)
    addTeardownBlock { [self] in await releaseGates(); await store.shutdown() }
    return store
  }
  private func waitFor(_ what: String, timeout: Duration = .seconds(10), _ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
      guard ContinuousClock.now < deadline else { XCTFail("Timed out waiting for \(what)"); throw CancellationError() }
      try await Task.sleep(for: .milliseconds(5))
    }
  }
  /// Opens the folder once in Files mode and remembers Icons for it, as a library last left in Icons is.
  private func rememberIcons(_ store: LibraryStore, root: URL) async throws -> UUID {
    await store.openRoot(root)
    let id = try XCTUnwrap(store.activeRootID)
    try await store.previews.updatePreferences { $0.layouts[id.uuidString] = .contactSheet }
    return id
  }
  private func gate(_ failure: String = "The scan did not start") -> KeyedGate {
    let gate = KeyedGate(failure: failure, timeout: CancellationError())
    gates.append(gate)
    return gate
  }
  private func remoteStore(_ loader: @escaping RemoteFolderIndex.Loader) -> LibraryStore {
    let store = makeRemoteStore(defaults: defaults(), remoteFolderLoader: loader)
    addTeardownBlock { [self] in await releaseGates(); await store.shutdown() }
    return store
  }
  private func heldScanner(_ gate: KeyedGate) -> LibraryStore.Scanner {
    { root, id in
      await gate.wait(root.lastPathComponent)
      return try FileScanner.scan(rootURL: root, rootID: id)
    }
  }
  private func assertNothingScanning(_ store: LibraryStore, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertFalse(store.isScanning, message, file: file, line: line)
    XCTAssertFalse(store.isScanningSubfolders, message, file: file, line: line)
    XCTAssertFalse(store.isReadingFolder, message, file: file, line: line)
    XCTAssertFalse(store.libraryScan.isScanning, message, file: file, line: line)
  }

  // MARK: Top level first

  func testIconsRememberedShowsTheTopLevelBeforeTheScanFinishes() async throws {
    let root = try folder(["top.md", "Child/inside.png", "Child/Deeper/deep.md"])
    let gate = gate()
    let store = await store(try catalog(), scanner: heldScanner(gate))
    let id = try await rememberIcons(store, root: root)
    await store.openRecent(id)
    // The scan is held: the top level is on show anyway and nothing is "reading".
    try await gate.waitFor(root.lastPathComponent)
    XCTAssertEqual(store.viewMode, .contactSheet)
    XCTAssertNotNil(store.localFolders?.results[""])
    XCTAssertFalse(store.isReadingFolder)
    XCTAssertFalse(store.isScanning)
    XCTAssertTrue(store.isScanningSubfolders, "The Subfolders control shows the scan")
    XCTAssertEqual(store.libraryScan.phase, .scanning)
    XCTAssertEqual(store.folderListing(in: "").shown.map(\.name), ["Child"])
    XCTAssertEqual(store.visiblePhotos.map(\.name), ["top.md"])
    XCTAssertTrue(store.hasAvailableSelection, "The window works while the scan runs")
    await gate.release(root.lastPathComponent)
    try await waitFor("the scan") { store.libraryScan.phase == .finished }
    XCTAssertEqual(Set(store.visiblePhotos.map(\.name)), ["top.md", "inside.png", "deep.md"])
    assertNothingScanning(store, "A finished scan leaves nothing scanning")
  }

  func testTheWalkListsBreadthFirstAndHandsOverBatchesNoMoreOftenThanItsInterval() throws {
    let root = try folder((0..<120).map { "Folder \($0)/Inner/file.md" } + ["top.md"])
    var emitted: [(at: ContinuousClock.Instant, batch: LibraryScanBatch)] = []
    try LibraryScanWalker.walk(rootURL: root, rootID: UUID(), starts: [""], interval: .milliseconds(5)) {
      emitted.append((.now, $0))
    }
    let batches = emitted.map(\.batch)
    XCTAssertTrue(batches.last?.finished == true)
    XCTAssertTrue(batches.dropLast().allSatisfy { !$0.finished })
    for pair in zip(emitted.dropLast().dropLast(), emitted.dropLast().dropFirst()) {
      XCTAssertGreaterThanOrEqual(pair.0.at.duration(to: pair.1.at), .milliseconds(5))
    }
    let order = batches.flatMap { $0.folders.map(\.path) }
    XCTAssertEqual(order.first, "")
    // Every top-level folder is listed before any folder below one.
    let firstInner = try XCTUnwrap(order.firstIndex { $0.hasSuffix("/Inner") })
    XCTAssertEqual(order[1..<firstInner].count, 120)
    XCTAssertEqual(batches.reduce(0) { $0 + $1.fileCount }, 121)
    XCTAssertEqual(batches.last?.rootFolder?.photoCount, 121)
  }

  func testOpeningAnExistingLibraryWithIconsRemembered() async throws {
    guard let path = ProcessInfo.processInfo.environment["FRAME_OPEN_PROBE_ROOT"] else {
      throw XCTSkip("Set FRAME_OPEN_PROBE_ROOT to measure a local library.")
    }
    let root = URL(fileURLWithPath: path, isDirectory: true)
    let disk = try folder([])
    let config = ModelConfiguration(url: disk.appendingPathComponent("catalog.store"))
    let container = try ModelContainer(for: FrameCatalogStore.schema, configurations: config)
    let store = await store(container)
    let id = try await rememberIcons(store, root: root)
    let host = ProbeHost(rootView: FrameRootView(store: store, modelContainer: container))
    let window = QuietWindow(size: NSSize(width: 1280, height: 800))
    window.contentView = host; window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    host.layoutSubtreeIfNeeded()
    let meter = StallMeter()
    meter.start(trace: true)
    await Task.yield()
    let start = ContinuousClock.now
    let diskTime = OSAllocatedUnfairLock(initialState: Duration.zero)
    FrameStage.topReadMeasured = { duration in diskTime.withLock { $0 = duration } }
    var checkpoint = start, openingStages: [String] = []
    FrameStage.openingCheckpoint = { label in
      let now = ContinuousClock.now
      openingStages.append("\(label)=\(ms(checkpoint.duration(to: now)))")
      checkpoint = now
    }
    defer { FrameStage.openingCheckpoint = nil; FrameStage.topReadMeasured = nil }
    await store.openRecent(id)
    try await waitFor("root listing") { store.viewMode == .contactSheet && store.localFolders?.results[""] != nil && !store.isReadingFolder }
    host.layoutSubtreeIfNeeded()
    let first = start.duration(to: .now)
    FrameStage.openingCheckpoint?("paint")
    print("096 top " + openingStages.joined(separator: " ") + " disk=\(ms(diskTime.withLock { $0 }))")
    try await waitFor("scan completion", timeout: .seconds(90)) { store.libraryScan.phase == .finished }
    let complete = start.duration(to: .now)
    try await Task.sleep(for: .seconds(1))
    await meter.stop()
    func ms(_ duration: Duration) -> Int { Int(duration / .milliseconds(1)) }
    func footprint() throws -> Int {
      var info = task_vm_info_data_t()
      var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<natural_t>.size)
      let status = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
          task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
      }
      XCTAssertEqual(status, KERN_SUCCESS)
      return Int(info.phys_footprint / 1_048_576)
    }
    print("096 scan files=\(store.libraryScan.files) folders=\(store.libraryScan.folders) top=\(ms(first)) finish=\(ms(complete)) hold=\(ms(meter.longest)) stages=[\(meter.stages)] maxFlush=\(ms(meter.longestFlush)) apply=\(ms(store.scanApplyTime)) mib=\(try footprint())")
    func grid(in view: NSView) -> NSCollectionView? {
      (view as? NSCollectionView) ?? view.subviews.lazy.compactMap { grid(in: $0) }.first
    }
    if let grid = grid(in: host) {
      print("096 grid items=\(grid.numberOfItems(inSection: 0)) visible=\(grid.visibleItems().count) photoStride=\(MemoryLayout<PhotoItem>.stride)")
    }
    let terms = ["readme", "document", "documentation", "document", "project notes", "release",
                 "setup", "build", "system", "tests", "notes", "config", "change", "guide", "swift",
                 "folder", "files", "local", "update", "design", "example"]
    var worstSearch = (gap: Duration.zero, index: 0, stages: "")
    for (index, term) in terms.enumerated() {
      let meter = StallMeter()
      meter.start(trace: true)
      await Task.yield()
      let start = ContinuousClock.now
      // A query enters searching once before publishing its first progress.
      let before = store.searchText.cacheMisses
      let previous = store.search.onChange
      var sawWaiting = false, publications = 0, first: Int?
      store.search.onChange = {
        previous?()
        if store.search.state.phase == .waiting { sawWaiting = true }
        if sawWaiting && (store.search.state.phase == .searching || store.search.state.phase == .finished) {
          publications += 1
          if publications > 1 && store.search.state.progress.count > 0 && first == nil { first = ms(start.duration(to: .now)) }
        }
      }
      let work = OSAllocatedUnfairLock(initialState: (Duration.zero, Duration.zero))
      let lastRead = OSAllocatedUnfairLock<ContinuousClock.Instant?>(initialState: nil)
      let costs = OSAllocatedUnfairLock(initialState: [String: Duration]())
      SearchReadTiming.$observe.withValue({ name, duration in
        costs.withLock { $0[name, default: .zero] += duration }
      }) {
        SearchReadTiming.$observeRead.withValue({ read, matching in
          lastRead.withLock { $0 = .now }
          work.withLock { $0.0 += read; $0.1 += matching }
        }) { store.setSearchQuery(term) }
      }
      await store.search.settled()
      let times = work.withLock { $0 }
      let elapsed = ms(start.duration(to: .now))
      store.search.onChange = previous
      await meter.stop()
      if meter.longest > worstSearch.gap { worstSearch = (meter.longest, index, meter.stages) }
      if index == 0 {
        let sums = costs.withLock { $0 }
        let tail = lastRead.withLock { $0 }.map { ms($0.duration(to: .now)) } ?? 0
        print("096 source finalPublication=\(tail) " + sums.keys.sorted().map { "\($0)=\(ms(sums[$0]!))" }.joined(separator: " "))
      }
      if index == 10 || index == 20 {
        var heap = malloc_statistics_t()
        malloc_zone_statistics(nil, &heap)
        print("096 retained index=\(index) heapLive=\(heap.size_in_use) heapReserved=\(heap.size_allocated) images=\(ImageRepository.residentBytes) text=\(store.searchText.cost) hits=\(store.search.state.progress.count)")
      }
      print("096 search index=\(index) first=\(first ?? elapsed) finish=\(elapsed) hold=\(ms(meter.longest)) stages=[\(meter.stages)] mib=\(try footprint()) misses=\(store.searchText.cacheMisses - before) cached=\(store.searchText.count) bytes=\(store.searchText.cost) readerMs=\(ms(times.0)) prepareMs=\(ms(times.1))")
    }
    print("096 search-worst index=\(worstSearch.index) hold=\(ms(worstSearch.gap)) stages=[\(worstSearch.stages)]")
    await store.prepareQuickOpen()
    for typed in ["readme", "project"] {
      let start = ContinuousClock.now, meter = StallMeter()
      meter.start(trace: true)
      await Task.yield()
      _ = try await store.quickOpenRows(typed)
      let elapsed = ms(start.duration(to: .now))
      await meter.stop()
      print("096 palette ms=\(elapsed) hold=\(ms(meter.longest)) stages=[\(meter.stages)]")
    }
    let quit = ContinuousClock.now
    var previous = quit, label = "start"
    await store.shutdown { } step: { next in
      print("096 quit-step \(label) ms=\(ms(previous.duration(to: .now)))")
      previous = .now
      label = next
    }
    print("096 quit ms=\(ms(quit.duration(to: .now)))")
    XCTAssertLessThan(first, .seconds(1))
    XCTAssertLessThan(complete, .seconds(5))
    XCTAssertLessThan(meter.longest, .milliseconds(250))
  }

  /// A 5,000-folder, 50,000-file tree: the first listing comes at once, applying the whole scan costs the main
  /// actor under two seconds in a debug build, and a tree change afterwards rebuilds the sidebar in under 100 ms.
  func testFiftyThousandFilesOpenScanSearchAndQuit() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("FrameFolderOpening-\(UUID())")
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    var folders = 0, files = 0
    // Each tenth of a folder's files: four notes, three images and the three images' JSON companions.
    func fill(_ folder: URL, tenths: Int) throws {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      folders += 1
      for group in 0..<tenths {
        let names = (0..<4).map { "notes \(group)-\($0).md" } + (0..<3).flatMap { ["image \(group)-\($0).png", "image \(group)-\($0).png.json"] }
        for name in names { FileManager.default.createFile(atPath: folder.appendingPathComponent(name).path, contents: Data()) }
        files += names.count
      }
    }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    for top in 0..<20 {
      let topURL = root.appendingPathComponent("Group \(top)")
      try fill(topURL, tenths: 10)
      for middle in 0..<10 {
        let middleURL = topURL.appendingPathComponent("Set \(middle)")
        try fill(middleURL, tenths: 0)
        for leaf in 0..<24 { try fill(middleURL.appendingPathComponent("Leaf \(leaf)"), tenths: 1) }
      }
    }
    XCTAssertEqual(folders, 5_020)
    XCTAssertEqual(files, 50_000)
    let container = try catalog(tracking: true)
    let store = await store(container)
    let id = try await rememberIcons(store, root: root)

    var baselineChunks: [Int] = []
    store.observedBaselineChunk = { baselineChunks.append($0) }
    let opening = ContinuousClock.now
    await store.openRecent(id)
    let firstListing = opening.duration(to: .now)
    XCTAssertNotNil(store.localFolders?.results[""])
    XCTAssertFalse(store.isReadingFolder)
    XCTAssertLessThan(firstListing, .seconds(1), "The top level comes before any deeper work")
    try await waitFor("the scan", timeout: .seconds(120)) { store.libraryScan.phase == .finished }
    XCTAssertEqual(store.libraryScan.files, 50_000)
    XCTAssertEqual(store.libraryScan.folders, 5_021)
    XCTAssertTrue(store.libraryScan.isComplete)
    XCTAssertLessThan(store.scanApplyTime, .seconds(2), "Main-actor work of applying the scan")
    XCTAssertEqual(store.visiblePhotos.count, 35_000, "Every file but the folded companions")
    XCTAssertGreaterThan(baselineChunks.count, 1)
    XCTAssertTrue(baselineChunks.allSatisfy { (1...LibraryStore.baselineChunkSize).contains($0) })
    // One baseline for each folder holding files, written once, beside the top level's own.
    let baselines = try container.mainContext.fetchCount(FetchDescriptor<FolderBaselineRecord>())
    XCTAssertEqual(baselines, 1 + 20 + 20 * 10 * 24)
    print("[090] generated tree: first listing \(firstListing), main-actor apply \(store.scanApplyTime)")

    let host = NSHostingView(rootView: LibraryColumn(store: store).frame(width: 260, height: 700))
    let window = QuietWindow(size: NSSize(width: 260, height: 700))
    window.contentView = host
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    host.layoutSubtreeIfNeeded()
    let outline = try XCTUnwrap(Self.outline(in: host))
    let coordinator = try XCTUnwrap(outline.dataSource as? FileTree.Coordinator)
    coordinator.update(store)
    // Rows exist for expanded folders only: the root and its twenty groups.
    XCTAssertEqual(outline.numberOfRows, 1 + 20)
    for top in 0..<5 {
      store.localFolders?.toggle("Group \(top)")
      try await waitFor("Group \(top)") { store.localFolders?.results["Group \(top)"] != nil }
    }
    coordinator.update(store)
    let groupRows = (0..<5).map { store.folderListing(in: "Group \($0)").shown.count + store.treeFiles(in: "Group \($0)").count }
    XCTAssertEqual(groupRows, Array(repeating: 10 + 70, count: 5))
    XCTAssertEqual(outline.numberOfRows, 1 + 20 + groupRows.reduce(0, +))
    // A tree change: the root is listed again, as FSEvents would ask.
    _ = try await store.localFolders?.load("", force: true)
    let rebuilding = ContinuousClock.now
    coordinator.update(store)
    let rebuild = rebuilding.duration(to: .now)
    XCTAssertNotNil(coordinator.lastRebuild)
    XCTAssertLessThan(rebuild, .milliseconds(100), "A tree change rebuilds only what is expanded")
    print("[090] generated tree: sidebar rebuild after a tree change \(rebuild)")
    XCTAssertLessThan(opening.duration(to: .now), .seconds(60))
    let nameQuery = ContinuousClock.now
    store.setSearchQuery("notes")
    await store.search.settled()
    XCTAssertGreaterThan(store.search.state.progress.nameHits.count, 0)
    XCTAssertLessThan(nameQuery.duration(to: .now), .seconds(30))
    let palette = ContinuousClock.now
    let rows = try await store.quickOpenRows("image 0-1")
    XCTAssertFalse(rows.isEmpty)
    XCTAssertLessThan(palette.duration(to: .now), .seconds(4))
    let quit = ContinuousClock.now
    await store.shutdown()
    XCTAssertLessThan(quit.duration(to: .now), .seconds(2))

  }

  private static func outline(in view: NSView) -> NSOutlineView? {
    if let outline = view as? NSOutlineView { return outline }
    for child in view.subviews { if let found = outline(in: child) { return found } }
    return nil
  }

  // MARK: Skipped folders and limits

  func testSkippedFoldersAreListedAndOpenButAddNothingToSubfoldersAtTheRoot() async throws {
    let root = try folder(["top.md", "src/code.md", "node_modules/pkg/readme.md",
                           "node_modules/pkg/node_modules/inner/deep.md", "build/out.md"])
    let store = await store(try catalog())
    let id = try await rememberIcons(store, root: root)
    await store.openRecent(id)
    try await waitFor("the scan") { store.libraryScan.phase == .finished }
    XCTAssertEqual(Set(store.folderListing(in: "").shown.map(\.name)), ["src", "node_modules", "build"],
                   "A skipped folder is still listed")
    XCTAssertEqual(Set(store.visiblePhotos.map(\.relativePath)), ["top.md", "src/code.md"])
    XCTAssertEqual(store.libraryScan.skipped.sorted(), ["build", "node_modules"])
    XCTAssertEqual(store.subfolderScanIssue, "Skipped 2 folders (build, node_modules). Choose one to include its files.")
    XCTAssertTrue(store.libraryScan.isComplete, "Skipping by name is not an incomplete scan")

    // Choosing it opens it, and with Subfolders on scans it; a nested folder of that name is skipped again.
    store.selectFolder("node_modules")
    try await waitFor("node_modules") { store.scanIndex.hasListed("node_modules/pkg") && !store.isScanningSubfolders }
    try await waitFor("the selected folder listing") { store.localFolders?.results["node_modules"] != nil }
    XCTAssertEqual(store.visiblePhotos.map(\.relativePath), ["node_modules/pkg/readme.md"])
    XCTAssertTrue(store.libraryScan.skipped.contains("node_modules/pkg/node_modules"))
    // Back at the root it still contributes nothing, though its files are now known.
    store.selectFolder("")
    XCTAssertEqual(Set(store.visiblePhotos.map(\.relativePath)), ["top.md", "src/code.md"])
    // Listing it in the tree does not change that either.
    store.localFolders?.toggle("build")
    try await waitFor("build") { store.localFolders?.results["build"] != nil }
    XCTAssertEqual(Set(store.visiblePhotos.map(\.relativePath)), ["top.md", "src/code.md"])
    XCTAssertEqual(store.treeFiles(in: "build").map(\.name), ["out.md"])
  }

  func testTheScanStopsAtItsLimitsWithTheIncompleteScanNotice() async throws {
    let root = try folder((0..<6).flatMap { folder in (0..<4).map { "F\(folder)/file \($0).md" } } + ["top.md"])
    let store = await store(try catalog())
    store.scanLimits = LibraryScanLimits(folders: 3, files: 1_000)
    let id = try await rememberIcons(store, root: root)
    await store.openRecent(id)
    try await waitFor("the folder limit") { store.libraryScan.phase == .finished }
    XCTAssertEqual(store.libraryScan.limit, .folders(3))
    XCTAssertEqual(store.libraryScan.folders, 3)
    XCTAssertFalse(store.libraryScan.isComplete)
    XCTAssertEqual(store.subfolderScanIssue, "Stopped at 3 folders. Choose a smaller folder to continue.")
    assertNothingScanning(store, "A limit ends the scan")

    store.scanLimits = LibraryScanLimits(folders: 100, files: 9)
    store.refresh()
    try await waitFor("the file limit") { store.libraryScan.phase == .finished && store.libraryScan.limit != nil }
    XCTAssertEqual(store.libraryScan.limit, .files(9))
    XCTAssertEqual(store.libraryScan.files, 9)
    XCTAssertEqual(store.subfolderScanIssue, "Stopped at 9 files. Choose a smaller folder to continue.")
  }

  func testTheRemoteSubfoldersScanSkipsTheSameNamesBelowWhereItStarts() async throws {
    let source = BridgeSource(id: String(repeating: "c", count: 64), name: "Skip fixture")
    let listed = ListedPaths()
    let tree = RemoteFolderIndex(source: source, path: "/repo", loader: { _, path in
      await listed.add(path)
      let children = ["/repo": ["src", "node_modules", "build"], "/repo/src": ["dist"], "/repo/node_modules": ["pkg"]][path] ?? []
      return ScanResult(photos: [], rootFolder: FolderNode(id: path, name: (path as NSString).lastPathComponent, relativePath: path,
        photoCount: 0, children: children.map { FolderNode(id: path + "/" + $0, name: $0, relativePath: path + "/" + $0, photoCount: 0, children: []) }),
        files: [])
    })
    var result: RemoteScanSnapshot?
    try await RemoteSubfolderScan.run(index: tree, path: "/repo") { result = $0 }
    let paths = await listed.paths
    XCTAssertEqual(paths, ["/repo", "/repo/src"])
    XCTAssertEqual(result?.skipped.sorted(), ["/repo/build", "/repo/node_modules", "/repo/src/dist"])
    XCTAssertEqual(LibraryStore.skippedNotice(result?.skipped ?? []),
                   "Skipped 3 folders (build, dist, node_modules). Choose one to include its files.")
    // Started from a skipped folder, the scan enters it.
    try await RemoteSubfolderScan.run(index: tree, path: "/repo/node_modules") { result = $0 }
    let again = await listed.paths
    XCTAssertEqual(Array(again.suffix(2)), ["/repo/node_modules", "/repo/node_modules/pkg"])
    await tree.shutdown()
  }

  func testAFeatureThatNeedsEveryFileCanAskForTheWholeScanInFilesMode() async throws {
    let root = try folder(["top.md", "A/a.md", "A/B/b.md"])
    let store = await store(try catalog())
    await store.openRoot(root)
    XCTAssertEqual(store.viewMode, .inspect)
    XCTAssertEqual(store.libraryScan.phase, .idle, "Files mode needs no scan")
    var changes = 0
    let watching = store.scanIndex.changes.sink { _ in changes += 1 }
    defer { watching.cancel() }
    store.requestLibraryScan()
    XCTAssertTrue(store.isScanningSubfolders)
    try await waitFor("the scan") { store.libraryScan.phase == .finished }
    XCTAssertEqual(Set(store.scanIndex.allFiles.map(\.relativePath)), ["top.md", "A/a.md", "A/B/b.md"])
    XCTAssertEqual(store.scanIndex.files(in: "A/B")?.map(\.name), ["b.md"])
    XCTAssertTrue(store.libraryScan.isComplete)
    XCTAssertGreaterThanOrEqual(changes, 2, "A reset, then at least one batch")
    store.requestLibraryScan()
    XCTAssertFalse(store.isScanningSubfolders, "A library already scanned is not scanned again on request")
  }

  // MARK: Every abandoned scan leaves its state clear

  func testOpeningAnotherLibraryWhileTheScanRunsLeavesNoScanningStateBehind() async throws {
    let first = try folder(["a.md", "A/deep.md"]), second = try folder(["b.md"])
    let gate = gate()
    let store = await store(try catalog(), scanner: heldScanner(gate))
    let firstID = try await rememberIcons(store, root: first)
    await store.openRecent(firstID)
    try await gate.waitFor(first.lastPathComponent)
    XCTAssertTrue(store.isScanningSubfolders)
    await store.openRoot(second)
    assertNothingScanning(store, "The new library is in Files mode and needs no scan")
    await gate.release(first.lastPathComponent)
    try await Task.sleep(for: .milliseconds(100))
    assertNothingScanning(store, "The superseded scan's late result changes nothing")
    XCTAssertEqual(store.photos.map(\.name), ["b.md"])
    XCTAssertNil(store.scanIndex.files(in: "A"))
  }

  func testAnOpenThatFailsAfterEndingTheScanLeavesItsStateClear() async throws {
    let first = try folder(["a.md", "A/deep.md"]), second = try folder(["b.md"])
    let gate = gate()
    let store = await store(try catalog(), scanner: heldScanner(gate))
    let firstID = try await rememberIcons(store, root: first)
    await store.openRoot(second)
    let secondID = try XCTUnwrap(store.activeRootID)
    await store.openRecent(firstID)
    try await gate.waitFor(first.lastPathComponent)
    // The second library's folder goes away: reopening it ends the running scan and then fails.
    try FileManager.default.removeItem(at: second)
    await store.openRecent(secondID)
    assertNothingScanning(store, "A failed open leaves nothing scanning")
    await gate.release(first.lastPathComponent)
    try await Task.sleep(for: .milliseconds(100))
    assertNothingScanning(store, "The superseded scan cannot set it again")
  }

  func testOpeningARemoteFolderWhileTheLocalScanRunsLeavesNoScanningStateBehind() async throws {
    let root = try folder(["a.md", "A/deep.md"])
    let gate = gate()
    let listings = self.gate("The listing did not start")
    let source = BridgeSource(id: String(repeating: "e", count: 64), name: "Remote fixture")
    let composition = FrameComposition.fixture(library: FixtureRemoteLibrary(loader: { _, path in
      await listings.wait(path)
      return Self.remoteListing(path, files: ["remote.md"])
    }))
    let store = await store(try catalog(), scanner: heldScanner(gate), previews: composition)
    let id = try await rememberIcons(store, root: root)
    await store.openRecent(id)
    try await gate.waitFor(root.lastPathComponent)
    let opening = Task { await store.openRemote(source, path: "/held") }
    try await listings.waitFor("/held")
    XCTAssertFalse(store.isScanningSubfolders, "Opening the remote folder ended the local scan")
    XCTAssertTrue(store.isReadingFolder)
    // A newer open supersedes the held one; neither leaves anything behind.
    await listings.release("/next")
    await store.openRemote(source, path: "/next")
    XCTAssertEqual(store.visiblePhotos.map(\.name), ["remote.md"])
    assertNothingScanning(store, "The newer open finished")
    await listings.release("/held")
    await opening.value
    await gate.release(root.lastPathComponent)
    try await Task.sleep(for: .milliseconds(100))
    assertNothingScanning(store, "Neither superseded read changes anything")
    XCTAssertEqual(store.remotePath, "/next")
  }

  func testStoppingTurningSubfoldersOffAndFileOperationsEndTheScan() async throws {
    let root = try folder(["a.md", "b.md", "A/deep.md"])
    let gate = gate()
    let store = await store(try catalog(), scanner: heldScanner(gate))
    let id = try await rememberIcons(store, root: root)
    await store.openRecent(id)
    try await gate.waitFor(root.lastPathComponent)
    store.escape()
    assertNothingScanning(store, "Escape stops the scan")
    XCTAssertEqual(store.libraryScan.phase, .stopped)
    XCTAssertEqual(store.subfolderScanIssue, "Stopped. Showing folders loaded so far.")

    store.refresh()
    XCTAssertTrue(store.isScanningSubfolders, "Refresh scans again")
    await store.setIncludesSubfolders(false)
    try await waitFor("Subfolders off") { !store.includesSubfolders }
    assertNothingScanning(store, "Turning Subfolders off ends the scan")
    XCTAssertNil(store.subfolderScanIssue)

    await store.setIncludesSubfolders(true)
    try await waitFor("Subfolders on") { store.isScanningSubfolders }
    let file = try XCTUnwrap(store.visiblePhotos.first { $0.name == "a.md" })
    store.updateGridSelection([file.id], currentID: file.id)
    await store.archiveSelection()
    XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("a.md").path))
    XCTAssertFalse(store.visiblePhotos.contains { $0.name == "a.md" })
    XCTAssertTrue(store.isScanningSubfolders, "The interrupted scan starts again after the operation")
    await gate.releaseAll()
    try await waitFor("the scan") { store.libraryScan.phase == .finished }
    XCTAssertFalse(store.visiblePhotos.contains { $0.name == "a.md" }, "No batch read before the change puts it back")
    assertNothingScanning(store, "Finished")
  }

  func testARemoteListingThatNeverAnswersFailsIntoTheErrorStateWithRetry() async throws {
    let calls = NeverAnsweringList()
    let client = RelayRemoteClient(transport: { try await calls.send($0) }, listingTimeout: .milliseconds(150))
    addTeardownBlock { await client.shutdown() }
    let store = remoteStore { try await client.list(source: $0, path: $1) }
    let source = BridgeSource(id: String(repeating: "f", count: 64), name: "Silent host")
    let started = ContinuousClock.now
    await store.openRemote(source, path: "/silent")
    XCTAssertLessThan(started.duration(to: .now), .seconds(5))
    XCTAssertTrue(store.remoteError?.hasPrefix("The remote folder did not answer within") == true, store.remoteError ?? "no error")
    assertNothingScanning(store, "The listing ended in the error state")
    // Retry, once the host answers.
    await calls.answer()
    store.refresh()
    try await waitFor("Retry") { store.remoteError == nil && !store.isReadingFolder && !store.visiblePhotos.isEmpty }
    XCTAssertEqual(store.visiblePhotos.map(\.name), ["answer.md"])
  }

  func testTheListingTimeoutCountsEachReplyAndTheDefaultIsSeventyFiveSeconds() async throws {
    // A host that keeps answering status requests is not timed out.
    let calls = NeverAnsweringList(pendingReplies: 4, statusDelay: .milliseconds(60))
    await calls.answer()
    let client = RelayRemoteClient(transport: { try await calls.send($0) }, listingTimeout: .milliseconds(150))
    let result = try await client.list(source: BridgeSource(id: String(repeating: "f", count: 64), name: "Slow host"), path: "/slow")
    XCTAssertEqual(result.files.map(\.name), ["answer.md"])
    await client.shutdown()
    XCTAssertEqual(RelayRemoteClient.defaultListingTimeout, .seconds(75))
  }

  func testCancelWhileReadingReturnsToTheFolderShownBeforeOrToTheChooser() async throws {
    let listings = self.gate("The listing did not start")
    await listings.release("/shown")
    let source = BridgeSource(id: String(repeating: "c", count: 64), name: "Cancel fixture")
    let store = remoteStore { _, path in
      await listings.wait(path)
      return Self.remoteListing(path, files: ["\((path as NSString).lastPathComponent).md"])
    }
    await store.openRemote(source, path: "/shown")
    XCTAssertEqual(store.visiblePhotos.map(\.name), ["shown.md"])
    let held = Task { await store.openRemote(source, path: "/held", browseFolder: true) }
    try await listings.waitFor("/held")
    XCTAssertTrue(store.isReadingFolder)
    store.cancelReading()
    try await waitFor("the folder shown before") { store.remotePath == "/shown" && !store.isReadingFolder }
    XCTAssertEqual(store.visiblePhotos.map(\.name), ["shown.md"])
    await listings.release("/held")
    await held.value
    XCTAssertEqual(store.remotePath, "/shown", "The cancelled read never commits")

    // With nothing shown before, Cancel focuses the start page.
    let first = remoteStore { _, path in
      await listings.wait(path)
      return Self.remoteListing(path, files: [])
    }
    let opening = Task { await first.openRemote(source, path: "/first") }
    try await listings.waitFor("/first")
    first.cancelReading()
    XCTAssertFalse(first.showsOpenChooser)
    XCTAssertGreaterThan(first.startFocusRequests, 0)
    XCTAssertNil(first.activeRootID)
    assertNothingScanning(first, "Cancelled")
    await listings.release("/first")
    await opening.value
    XCTAssertNil(first.activeRootID, "The cancelled open never commits")
  }

  func testReadingFolderOffersCancelOnlyAfterItHasLasted() async throws {
    QuietWindow.prepareTestProcess()
    let listings = self.gate("The listing did not start")
    let store = remoteStore { _, path in
      await listings.wait(path)
      return Self.remoteListing(path, files: [])
    }
    let opening = Task { await store.openRemote(BridgeSource(id: String(repeating: "d", count: 64), name: "Slow"), path: "/slow") }
    try await listings.waitFor("/slow")
    let previous = ReadingFolderView.cancelDelay
    ReadingFolderView.cancelDelay = .milliseconds(200)
    defer { ReadingFolderView.cancelDelay = previous }
    let host = NSHostingView(rootView: ReadingFolderView(store: store).frame(width: 400, height: 300))
    let window = QuietWindow(size: NSSize(width: 400, height: 300))
    window.contentView = host
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    // The button sits in a band below the spinner and its label; nothing else is ever drawn there.
    func cancelShown() throws -> Bool {
      host.layoutSubtreeIfNeeded()
      let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      let background = try XCTUnwrap(bitmap.colorAt(x: 2, y: 2))
      let band = (bitmap.pixelsHigh * 58 / 100)..<(bitmap.pixelsHigh * 70 / 100)
      for y in band {
        for x in stride(from: bitmap.pixelsWide / 3, to: bitmap.pixelsWide * 2 / 3, by: 2) {
          guard let color = bitmap.colorAt(x: x, y: y) else { continue }
          if abs(color.brightnessComponent - background.brightnessComponent) > 0.08 { return true }
        }
      }
      return false
    }
    try await Task.sleep(for: .milliseconds(50))
    XCTAssertFalse(try cancelShown(), "No Cancel at first")
    try await waitFor("Cancel") { (try? cancelShown()) == true }
    await listings.release("/slow")
    await opening.value
  }

  private static func accessibleButton(labelled label: String, in element: Any, depth: Int = 0) -> Bool {
    guard depth < 30, let element = element as? NSAccessibilityProtocol else { return false }
    if element.accessibilityRole() == .button,
       element.accessibilityLabel() == label || element.accessibilityTitle() == label { return true }
    return (element.accessibilityChildren() ?? []).contains { accessibleButton(labelled: label, in: $0, depth: depth + 1) }
  }

  func testOpensAndScansAreLoggedWithCountsAndDurationsButNoNames() async throws {
    let root = try folder(["secret-name.md", "Private folder/inside.md"])
    let started = Date()
    let store = await store(try catalog(tracking: true))
    let id = try await rememberIcons(store, root: root)
    await store.openRecent(id)
    try await waitFor("the scan") { store.libraryScan.phase == .finished }
    let log = try OSLogStore(scope: .currentProcessIdentifier)
    let entries = try log.getEntries(at: log.position(date: started),
                                     matching: NSPredicate(format: "subsystem == %@", "com.lx2026.Frame"))
      .compactMap { $0 as? OSLogEntryLog }.map(\.composedMessage)
    XCTAssertTrue(entries.contains { $0.hasPrefix("Top-level listing: ") && $0.contains("1 folders, 1 files") }, "\(entries)")
    XCTAssertTrue(entries.contains { $0.hasPrefix("Library open: ") }, "\(entries)")
    XCTAssertTrue(entries.contains { $0.hasPrefix("Scan finished: ") && $0.contains("2 folders, 2 files") }, "\(entries)")
    XCTAssertTrue(entries.contains { $0.hasPrefix("Baselines written: ") }, "\(entries)")
    let names = [root.lastPathComponent, "secret-name", "Private folder", "inside", NSHomeDirectory()]
    XCTAssertFalse(entries.contains { entry in names.contains { entry.contains($0) } }, "No name or path is logged")
  }

  // MARK: Pictures

  /// The sidebar and the Icons header while the scan runs and after it skipped folders, and "Reading folder…"
  /// with Cancel. Written only when FRAME_SNAPSHOT_DIR is set.
  func testFolderOpeningSnapshots() async throws {
    guard let path = ProcessInfo.processInfo.environment["FRAME_SNAPSHOT_DIR"], !path.isEmpty else {
      throw XCTSkip("Set FRAME_SNAPSHOT_DIR to capture the folder-opening states.")
    }
    QuietWindow.prepareTestProcess()
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let root = try folder(["Field notes.md", "Studies/Light.md", "Studies/Sketch.png", "node_modules/pkg/readme.md",
                           "build/out.md", "Archive notes/2026.md"])
    func record(_ store: LibraryStore, container: ModelContainer, _ state: String) async throws {
      let host = NSHostingView(rootView: FrameRootView(store: store, modelContainer: container))
      let window = QuietWindow(size: NSSize(width: 1180, height: 640), styleMask: [.titled, .fullSizeContentView])
      window.contentView = host
      window.orderInOffscreen()
      defer { window.orderOut(nil); window.contentView = nil }
      for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
        window.appearance = NSAppearance(named: appearance)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(400))
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: directory.appendingPathComponent("frame-090-\(state)-\(suffix).png"))
      }
    }
    // The scan held: the top level and the tree are on show, the header shows the scan with Stop.
    let container = try catalog()
    let gate = gate()
    let scanning = await store(container, scanner: heldScanner(gate))
    let id = try await rememberIcons(scanning, root: root)
    await scanning.openRecent(id)
    try await gate.waitFor(root.lastPathComponent)
    XCTAssertTrue(scanning.isScanningSubfolders)
    try await record(scanning, container: container, "scanning")
    await gate.release(root.lastPathComponent)
    await scanning.shutdown()

    // The walk skipped two folders: the header carries the incomplete-scan notice.
    let walked = await store(container)
    try await walked.previews.updatePreferences { $0.layouts[id.uuidString] = .contactSheet }
    await walked.openRecent(id)
    try await waitFor("the scan") { walked.libraryScan.phase == .finished }
    XCTAssertNotNil(walked.subfolderScanIssue)
    try await record(walked, container: container, "skipped-notice")
    await walked.shutdown()

    // A listing that does not come back: "Reading folder…" with Cancel.
    let previous = ReadingFolderView.cancelDelay
    ReadingFolderView.cancelDelay = .zero
    defer { ReadingFolderView.cancelDelay = previous }
    let listings = self.gate("The listing did not start")
    let reading = remoteStore { _, path in
      await listings.wait(path)
      return Self.remoteListing(path, files: [])
    }
    let opening = Task { await reading.openRemote(BridgeSource(id: String(repeating: "b", count: 64), name: "Studio"), path: "/projects") }
    try await listings.waitFor("/projects")
    XCTAssertTrue(reading.isReadingFolder)
    try await record(reading, container: container, "reading")
    await listings.release("/projects")
    await opening.value
  }

  // MARK: Catalog bookkeeping

  func testBaselinesForManyFoldersAreWrittenAtOnceAndKeepExistingOnes() async throws {
    let container = try catalog(tracking: true)
    let store = await store(container)
    let feature = try XCTUnwrap(store.previews.library.favorites)
    let mine = UUID(), other = UUID(), early = Date(timeIntervalSince1970: 1_000), late = Date(timeIntervalSince1970: 2_000)
    _ = try feature.recordBaseline(rootID: mine, folder: "kept", baseline: early)
    _ = try feature.recordBaseline(rootID: other, folder: "kept", baseline: late)
    var baselines = Dictionary(uniqueKeysWithValues: (0..<2_000).map { ("folder \($0)", late) })
    baselines["kept"] = late
    let started = ContinuousClock.now
    let inForce = try XCTUnwrap(try feature.recordBaselines(rootID: mine, baselines))
    let elapsed = started.duration(to: .now)
    XCTAssertEqual(inForce.count, 2_001)
    XCTAssertEqual(inForce["kept"], early, "An existing baseline is kept")
    XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<FolderBaselineRecord>()), 2_002)
    let state = try XCTUnwrap(try feature.changeState(rootID: other))
    XCTAssertEqual(state.baselines, ["kept": late], "Another library's rows are untouched")
    XCTAssertLessThan(elapsed, .seconds(2), "One fetch and one save, not one of each per folder")
    print("[090] 2,000 baselines in one write: \(elapsed)")
  }

  func testAWholeScanWritesTheBaselinesOfTheFoldersItListed() async throws {
    let root = try folder(["top.md", "A/a.md", "A/B/b.md", "Empty/.keep"])
    let container = try catalog(tracking: true)
    let store = await store(container)
    let id = try await rememberIcons(store, root: root)
    await store.openRecent(id)
    try await waitFor("the scan") { store.libraryScan.phase == .finished }
    XCTAssertEqual(Set(store.folderBaselines.keys), ["", "A", "A/B", "Empty"])
    let stored = try container.mainContext.fetch(FetchDescriptor<FolderBaselineRecord>()).filter { $0.rootID == id }
    XCTAssertEqual(Set(stored.map(\.folderPath)), ["", "A", "A/B", "Empty"])
  }

  // MARK: Fixtures

  nonisolated static func remoteListing(_ path: String, files: [String]) -> ScanResult {
    let items = files.map { name in
      PhotoItem(id: path + "/" + name, rootID: UUID(), url: URL(fileURLWithPath: "/fixture/" + name), relativePath: path + "/" + name,
                folderRelativePath: path, name: name, format: .markdown, fileSize: 7, createdAt: nil, modifiedAt: nil, fileIdentifier: nil)
    }
    return ScanResult(photos: items, rootFolder: FolderNode(id: path, name: (path as NSString).lastPathComponent,
                                                            relativePath: path, photoCount: items.count, children: []), files: items)
  }
}

/// A host whose listing request gets no reply until `answer()`, and which then answers `pendingReplies` status
/// requests with "pending" before the listing itself.
private actor NeverAnsweringList {
  private var answered = false
  private var pendingReplies: Int
  private let statusDelay: Duration
  init(pendingReplies: Int = 0, statusDelay: Duration = .zero) {
    self.pendingReplies = pendingReplies; self.statusDelay = statusDelay
  }
  func answer() { answered = true }
  func send(_ request: BridgeRequest) async throws -> BridgeResponse {
    var response = BridgeResponse()
    switch request.operation {
    case "list":
      // Ignores cancellation, as a stuck connection would; only the timeout ends the wait.
      while !answered { try? await Task.sleep(for: .milliseconds(20)) }
      if pendingReplies > 0 { response.status = "pending"; response.jobID = UUID(); return response }
      return listing(request.path ?? "/")
    case "status":
      try await Task.sleep(for: statusDelay)
      pendingReplies -= 1
      if pendingReplies > 0 { response.status = "pending"; response.jobID = request.jobID; return response }
      return listing("/slow")
    default: return response
    }
  }
  private func listing(_ path: String) -> BridgeResponse {
    var response = BridgeResponse()
    response.listingID = UUID()
    response.entries = [BridgeEntry(name: "answer.md", path: path + "/answer.md", directory: false, size: 7, modified: "2026-11-24T10:00:00Z")]
    return response
  }
}

private actor ListedPaths {
  private(set) var paths: [String] = []
  func add(_ path: String) { paths.append(path) }
}

@MainActor private final class ProbeHost: NSHostingView<FrameRootView> {
  override func layout() { FrameStage.measure("hostLayout") { super.layout() } }
}
