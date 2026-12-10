import DocumentReview
import AppKit
import SwiftData
import SwiftUI
import XCTest
@testable import ReaderViews
@testable import ReaderKit

/// Writes offscreen PNGs of the comments button in the reader's top row, the list, the editor and the Comment
/// button by a selection, light and dark, when `READER_SNAPSHOT_DIR` is set; skipped otherwise.
@MainActor
final class CommentsSnapshotTests: XCTestCase {
  func testWritesCommentsSnapshots() async throws {
    guard let path = ProcessInfo.processInfo.environment["READER_SNAPSHOT_DIR"], !path.isEmpty else {
      throw XCTSkip("Set READER_SNAPSHOT_DIR to write comments snapshots.")
    }
    QuietWindow.prepareTestProcess()
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
    // The argument domain is the whole test process's: put the one setting back afterwards.
    let shownScrollBars = arguments["AppleShowScrollBars"] as? String
    addTeardownBlock {
      var restored = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
      restored["AppleShowScrollBars"] = shownScrollBars
      UserDefaults.standard.setVolatileDomain(restored, forName: UserDefaults.argumentDomain)
    }
    arguments["AppleShowScrollBars"] = "WhenScrolling"
    UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)

    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderCommentsSnapshot-\(UUID())").appendingPathComponent("Field notes")
    addTeardownBlock { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let report = """
    # Quarterly report

    Sales were flat in the first half.

    In the third quarter revenue grew 40% year over year, which nobody expected after the spring.

    Closing words on the outlook for next year.

    """
    try Data(report.utf8).write(to: root.appendingPathComponent("report.md"))
    var file = CommentsFile(document: CommentDocumentFacts(name: "report.md"))
    let created = Date().addingTimeInterval(-3_600)
    try file.apply(.add(ReaderComment(id: "one", created: created, body: "This figure disagrees with table 2. Check the source before the review.",
                                     quote: CommentQuote(exact: "revenue grew 40% year over year"), lines: CommentLineRange(start: 5, end: 5))))
    try file.apply(.add(ReaderComment(id: "two", created: created, body: "The old paragraph said more about the spring.",
                                     quote: CommentQuote(exact: "a sentence that was rewritten"))))
    try file.apply(.add(ReaderComment(id: "three", created: created, status: .resolved, body: "Fixed.",
                                     quote: CommentQuote(exact: "Sales were flat"))))
    var json = file.json
    if case .array(var items) = json["comments"] {
      items[0].set("replies", .array([.object([("author", .string("agent")), ("created", .string("2026-11-24T21:02:00Z")),
                                               ("body", .string("Corrected to 34% in the table and the text."))])]))
      json.set("comments", .array(items))
    }
    let url = root.appendingPathComponent(CommentsFile.path(for: "report.md"))
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try json.encoded().write(to: url)

    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let suite = "ReaderCommentsSnapshot.\(UUID())", defaults = UserDefaults(suiteName: suite)!
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let store = LibraryStore(defaults: defaults, previews: ReaderComposition().startingWith(subfolders: false))
    await store.start(modelContext: model.mainContext)
    await store.openRoot(root)
    for _ in 0..<400 where store.visiblePhotos.isEmpty || store.scans.isScanning { try await Task.sleep(for: .milliseconds(5)) }
    store.setViewMode(.inspect)
    store.selectFile(try XCTUnwrap(store.visiblePhotos.first { $0.name == "report.md" }))
    let comments = store.previews.comments
    let host = NSHostingView(rootView: ReaderRootView(store: store, modelContainer: model))
    let window = QuietWindow(size: NSSize(width: 1280, height: 740), styleMask: [.titled, .fullSizeContentView])
    window.contentView = host
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    for _ in 0..<400 where comments.entries.count < 3 || comments.entries.contains(where: { $0.placement == .pending }) {
      try await Task.sleep(for: .milliseconds(25))
    }
    XCTAssertEqual(comments.openCount, 2)
    XCTAssertEqual(comments.entries.first { $0.id == "two" }?.placement, .changed)

    func capture(_ view: NSView, _ name: String) async throws {
      for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
        view.window?.appearance = NSAppearance(named: appearance)
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: directory.appendingPathComponent("reader-comments-\(name)-\(suffix).png"))
      }
    }
    // The reader with the comments button in its top row, and the Comment button by a selection on the page.
    _ = try await store.documentRenderer.webView.callAsyncJavaScript("""
      const p = [...document.querySelectorAll('article p')].find(p => p.textContent.includes('revenue grew'));
      const r = document.createRange(); r.selectNodeContents(p); getSelection().removeAllRanges(); getSelection().addRange(r); return true;
      """, arguments: [:], in: nil, contentWorld: .page)
    for _ in 0..<200 where comments.selection == nil { try await Task.sleep(for: .milliseconds(25)) }
    XCTAssertNotNil(comments.selection)
    try await capture(host, "window")

    func standalone<V: View>(_ view: V, size: NSSize) -> (NSView, QuietWindow) {
      let hosted = NSHostingView(rootView: view.background(ReaderPalette.paper))
      let window = QuietWindow(size: size)
      window.contentView = hosted
      hosted.frame = NSRect(origin: .zero, size: size)
      return (hosted, window)
    }
    let (list, listWindow) = standalone(CommentsList(comments: comments, documentPath: "report.md"), size: NSSize(width: 360, height: 520))
    try await capture(list, "list")
    listWindow.contentView = nil
    let (editor, editorWindow) = standalone(CommentEditor(comments: comments),
                                            size: NSSize(width: 340, height: 250))
    try await capture(editor, "editor")
    editorWindow.contentView = nil
    let (button, buttonWindow) = standalone(HStack(spacing: 12) {
      CommentsButton(comments: comments, documentPath: "report.md")
      CommentSelectionButton(comments: comments)
    }.padding(12), size: NSSize(width: 220, height: 52))
    try await capture(button, "buttons")
    buttonWindow.contentView = nil
    await store.shutdown()
  }
}
