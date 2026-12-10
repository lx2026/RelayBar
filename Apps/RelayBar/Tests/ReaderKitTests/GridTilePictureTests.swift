import AppKit
import CompositionFixtures
import ReaderCore
import SwiftData
import SwiftUI
import XCTest
@testable import ReaderKit
@testable import ReaderViews

/// Pictures of the grid's tiles for a file of each kind, light and dark, drawn off screen. Opted in with
/// `READER_SNAPSHOT_DIR`; the PDF stage changes what each kind's tile draws, so its pictures are compared with the same
/// grid drawn at `8e6d4d5`.
@MainActor
final class GridTilePictureTests: XCTestCase {
  /// The viewers' files, a PDF, a JSON file and a folder, all in one grid.
  static func writeFiles(to root: URL) throws {
    try ViewerPictureTests.writeFiles(to: root)
    try PDFFixtures.make().write(to: root.appendingPathComponent("Report.pdf"))
    try Data(#"{"tide": [1.2, 2.4, 3.1], "port": "north"}"#.utf8).write(to: root.appendingPathComponent("Heights.json"))
    try FileManager.default.createDirectory(at: root.appendingPathComponent("Archive"), withIntermediateDirectories: true)
    for (index, name) in ["Report.pdf", "Heights.json", "Archive"].enumerated() {
      try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_100 + Double(index))],
                                            ofItemAtPath: root.appendingPathComponent(name).path)
    }
  }

  private func openLibrary() async throws -> (LibraryStore, ModelContainer) {
    let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let root = temporary.appendingPathComponent("Field notes")
    addTeardownBlock { try? FileManager.default.removeItem(at: temporary) }
    try Self.writeFiles(to: root)
    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let id = UUID()
    let bookmark = try root.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    model.mainContext.insert(LibraryRootRecord(id: id, displayName: root.lastPathComponent, bookmarkData: bookmark))
    try model.mainContext.save()
    let suite = "ReaderGridTiles.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let store = LibraryStore(defaults: defaults, previews: ReaderComposition().startingWith(subfolders: false))
    await store.start(modelContext: model.mainContext)
    addTeardownBlock { await store.shutdown() }
    await store.openRecent(id)
    return (store, model)
  }

  private func cards(in view: NSView) -> [ThumbnailCard] {
    (view as? ThumbnailCard).map { [$0] } ?? view.subviews.flatMap(cards)
  }

  /// Every tile has what it will show: a folder or page drawing, a thumbnail or its symbol, a video's length, and no
  /// fade still running.
  private func tilesAreDrawn(_ cards: [ThumbnailCard]) -> Bool {
    cards.allSatisfy { card in
      guard card.pictureOpacity == 1 else { return false }
      guard card.kind == .media else { return true }
      guard card.picture != nil || card.placeholder != nil else { return false }
      if case .duration(nil) = card.chip { return false }
      return true
    }
  }

  private func waitFor(_ what: String, _ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(20)
    while !condition() {
      guard ContinuousClock.now < deadline else { return XCTFail("\(what) did not happen within 20 seconds") }
      try await Task.sleep(for: .milliseconds(20))
    }
  }

  func testPictureTheGridsTiles() async throws {
    guard let path = ProcessInfo.processInfo.environment["READER_SNAPSHOT_DIR"], !path.isEmpty else {
      throw XCTSkip("Set READER_SNAPSHOT_DIR to picture the grid's tiles.")
    }
    QuietWindow.prepareTestProcess()
    let directory = URL(fileURLWithPath: path, isDirectory: true).appendingPathComponent("grid")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let (store, catalog) = try await openLibrary()
    let host = NSHostingView(rootView: ReaderRootView(store: store, modelContainer: catalog))
    let window = QuietWindow(size: NSSize(width: 1100, height: 900), styleMask: [.titled, .fullSizeContentView])
    window.contentView = host
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    store.setViewMode(.contactSheet)

    func capture() throws -> Data {
      host.layoutSubtreeIfNeeded()
      let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }
    for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      window.appearance = NSAppearance(named: appearance)
      try await waitFor("eleven tiles") { host.layoutSubtreeIfNeeded(); return cards(in: host).count == 11 }
      try await waitFor("every tile drawn") { tilesAreDrawn(cards(in: host)) }
      XCTAssertEqual(Set(cards(in: host).map(\.title)), Set(ViewerPictureTests.files.map(\.name)
        + ["Report.pdf", "Heights.json", "Archive"]))
      // Drawn once nothing changes between two captures.
      var last = try capture()
      try await waitFor("the grid to settle") {
        guard let next = try? capture() else { return false }
        defer { last = next }
        return next == last
      }
      try last.write(to: directory.appendingPathComponent("grid-\(suffix).png"))
    }
  }
}
