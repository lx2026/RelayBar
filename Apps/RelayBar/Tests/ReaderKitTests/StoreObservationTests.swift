import AppKit
import Observation
import RemoteHostContracts
import SwiftUI
import XCTest
@testable import ReaderKit

/// Verifies that `@Observable` on `LibraryStore` isolates SwiftUI view redraws by property:
/// search keystrokes, background scan ticks, and operation/transfer progress ticks only invalidate
/// views that read those properties, and memoized cache hits never drop observation tracking.
@MainActor
final class StoreObservationTests: XCTestCase {
  private final class Counter { var value = 0 }

  private struct ProbeView: View {
    let counter: Counter
    let read: @MainActor () -> Void
    var body: some View {
      counter.value += 1
      read()
      return Color.clear.frame(width: 10, height: 10)
    }
  }

  private func mount(_ view: some View) -> (QuietWindow, NSHostingView<AnyView>) {
    QuietWindow.prepareTestProcess()
    let host = NSHostingView(rootView: AnyView(view))
    let window = QuietWindow(size: NSSize(width: 200, height: 200))
    window.contentView = host
    window.orderInOffscreen()
    host.layoutSubtreeIfNeeded()
    addTeardownBlock { MainActor.assumeIsolated { window.orderOut(nil); window.contentView = nil } }
    return (window, host)
  }

  private func flush(_ host: NSView) async throws {
    for _ in 0..<4 {
      await Task.yield()
      host.layoutSubtreeIfNeeded()
    }
  }

  func testSearchKeystrokeDoesNotRedrawUnrelatedViews() async throws {
    let root = try makeSearchLibrary(self, ["alpha.md": "# Alpha", "beta.md": "# Beta", "gamma.md": "# Gamma"])
    let (store, _) = try await openSearchStore(self, root)
    store.search.wait = .seconds(60) // hold debounced search so keystrokes only mutate query/phase
    store.setSearchQuery("a")
    try await waitUntil(failing: "initial library scan did not settle") { !store.libraryScan.isScanning }

    let searchCount = Counter(), viewerCount = Counter(), gridCount = Counter(), stripCount = Counter(), scanCount = Counter()
    let (_, host) = mount(HStack {
      ProbeView(counter: searchCount) { _ = store.searchQuery; _ = store.searchSummary }
      ProbeView(counter: viewerCount) { _ = store.selectedPhoto; _ = store.viewMode; _ = store.isSearching; _ = store.showsTransfer }
      ProbeView(counter: gridCount) { _ = store.visiblePhotos; _ = store.gridFolders; _ = store.isSearching }
      ProbeView(counter: stripCount) { _ = store.transfer; _ = store.operationProgress; _ = store.operationTitle }
      ProbeView(counter: scanCount) { _ = store.libraryScan; _ = store.scannedFolderCount }
    })
    try await flush(host)

    let beforeSearch = searchCount.value
    let beforeViewer = viewerCount.value
    let beforeGrid = gridCount.value
    let beforeStrip = stripCount.value
    let beforeScan = scanCount.value

    store.setSearchQuery("al")
    try await waitUntil(failing: "search field probe did not redraw on keystroke") {
      host.layoutSubtreeIfNeeded()
      return searchCount.value > beforeSearch
    }
    try await flush(host)

    XCTAssertEqual(viewerCount.value, beforeViewer, "search keystroke must not redraw viewer")
    XCTAssertEqual(gridCount.value, beforeGrid, "search keystroke before results change must not redraw grid")
    XCTAssertEqual(stripCount.value, beforeStrip, "search keystroke must not redraw operation strip")
    XCTAssertEqual(scanCount.value, beforeScan, "search keystroke must not redraw scan status")
  }

  func testIncrementalScanExtendsAnAlreadyUsedIndex() async throws {
    let store = LibraryStore()
    let root = UUID()
    let batches = (0..<200).map { batch in
      (0..<100).map { item in searchItem("folder-\(batch)/file-\(item).md", rootID: root) }
    }
    let selected = batches[0][0]
    store.photos = [selected]
    store.selectionID = selected.id
    let started = ContinuousClock.now
    for batch in batches.dropFirst() {
      store.appendScanFiles(batch, scopeStable: true)
      let last = try XCTUnwrap(batch.last)
      XCTAssertEqual(store.libraryPhoto(last.id), last)
      XCTAssertEqual(store.selectedPhoto, selected)
    }
    print("Incremental scan, 199 batches of 100 with warm lookup:", started.duration(to: .now))
    XCTAssertEqual(store.photos.count, 19_901)
    store.photos = []
    store.appendScanFiles(batches[0], scopeStable: true)
    XCTAssertEqual(store.selectedPhoto, selected, "A selected file may reappear in a later batch")
    await store.shutdown()
  }

  func testScanBatchDoesNotRedrawViewerOrSearchOrStrip() async throws {
    let root = try makeSearchLibrary(self, ["alpha.md": "# Alpha", "beta.md": "# Beta"])
    let (store, _) = try await openSearchStore(self, root)

    let selected = try XCTUnwrap(store.photos.first)
    store.selectionID = selected.id
    let scanCount = Counter(), viewerCount = Counter(), searchCount = Counter(), stripCount = Counter()
    let (_, host) = mount(HStack {
      ProbeView(counter: scanCount) { _ = store.libraryScan; _ = store.scannedFolderCount }
      ProbeView(counter: viewerCount) { _ = store.selectedPhoto; _ = store.viewMode; _ = store.metadata }
      ProbeView(counter: searchCount) { _ = store.searchQuery; _ = store.isSearching }
      ProbeView(counter: stripCount) { _ = store.transfer; _ = store.operationProgress }
    })
    try await flush(host)

    let beforeScan = scanCount.value
    let beforeViewer = viewerCount.value
    let beforeSearch = searchCount.value
    let beforeStrip = stripCount.value

    store.appendScanFiles([searchItem("other/extra.md", rootID: selected.rootID)], scopeStable: true)
    store.scannedFolderCount += 1
    var nextScan = store.libraryScan
    nextScan.folders += 5
    nextScan.files += 40
    store.libraryScan = nextScan
    store.namesRevision += 1
    try await waitUntil(failing: "scan probe did not redraw on scan batch") {
      host.layoutSubtreeIfNeeded()
      return scanCount.value > beforeScan
    }
    try await flush(host)

    XCTAssertEqual(viewerCount.value, beforeViewer, "scan batch must not redraw viewer")
    XCTAssertEqual(searchCount.value, beforeSearch, "scan batch must not redraw search field")
    XCTAssertEqual(stripCount.value, beforeStrip, "scan batch must not redraw operation strip")
    XCTAssertEqual(store.selectedPhoto, selected)

    var replacement = selected
    replacement.companionOwnerID = "new-owner"
    store.photos = [replacement]
    try await waitUntil(failing: "viewer missed a changed selection") {
      host.layoutSubtreeIfNeeded()
      return viewerCount.value > beforeViewer
    }
    XCTAssertEqual(store.selectedPhoto, replacement)
    let replaced = viewerCount.value
    store.photos = []
    try await waitUntil(failing: "viewer missed the removal") {
      host.layoutSubtreeIfNeeded()
      return viewerCount.value > replaced
    }
    XCTAssertNil(store.selectedPhoto)
  }

  func testTransferAndOperationTicksOnlyRedrawOperationStrip() async throws {
    let root = try makeSearchLibrary(self, ["alpha.md": "# Alpha"])
    let (store, _) = try await openSearchStore(self, root)
    store.transfer = FileTransfer(kind: .upload, name: "clip.mp4", progress: RemoteTransferProgress(completed: 10, total: 100))

    let stripCount = Counter(), workspaceCount = Counter(), gridCount = Counter(), searchCount = Counter()
    let (_, host) = mount(HStack {
      ProbeView(counter: stripCount) { _ = store.transfer; _ = store.operationProgress; _ = store.operationTotal; _ = store.operationTitle }
      ProbeView(counter: workspaceCount) { _ = store.isFileOperation; _ = store.showsTransfer; _ = store.selectedPhoto; _ = store.viewMode }
      ProbeView(counter: gridCount) { _ = store.visiblePhotos; _ = store.gridFolders }
      ProbeView(counter: searchCount) { _ = store.searchQuery; _ = store.isSearching }
    })
    try await flush(host)

    let beforeStrip = stripCount.value
    let beforeWorkspace = workspaceCount.value
    let beforeGrid = gridCount.value
    let beforeSearch = searchCount.value

    store.transfer?.progress = RemoteTransferProgress(completed: 60, total: 100)
    store.operationProgress = 3
    try await waitUntil(failing: "operation strip probe did not redraw on progress tick") {
      host.layoutSubtreeIfNeeded()
      return stripCount.value > beforeStrip
    }
    try await flush(host)

    XCTAssertEqual(workspaceCount.value, beforeWorkspace, "progress tick while strip stays visible must not redraw workspace")
    XCTAssertEqual(gridCount.value, beforeGrid, "progress tick must not redraw grid")
    XCTAssertEqual(searchCount.value, beforeSearch, "progress tick must not redraw search")
  }

  func testMemoizedCacheHitsPreserveObservationTracking() async throws {
    let root = try makeSearchLibrary(self, ["alpha.md": "# Alpha", "beta.md": "# Beta"])
    let (store, _) = try await openSearchStore(self, root)

    // Warm the memoized caches before tracking.
    _ = store.visiblePhotos
    _ = store.kindCounts
    _ = store.folderFileCount

    let visibleChanged = Counter(), countsChanged = Counter(), fileCountChanged = Counter()
    withObservationTracking { _ = store.visiblePhotos } onChange: { MainActor.assumeIsolated { visibleChanged.value += 1 } }
    withObservationTracking { _ = store.kindCounts } onChange: { MainActor.assumeIsolated { countsChanged.value += 1 } }
    withObservationTracking { _ = store.folderFileCount } onChange: { MainActor.assumeIsolated { fileCountChanged.value += 1 } }

    store.filter = .favorites

    XCTAssertEqual(visibleChanged.value, 1, "cached visiblePhotos read must still track scopeRevision")
    XCTAssertEqual(countsChanged.value, 1, "cached kindCounts read must still track scopeRevision")
    XCTAssertEqual(fileCountChanged.value, 1, "cached folderFileCount read must still track scopeRevision")
  }
}
