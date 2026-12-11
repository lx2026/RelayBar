import DocumentReview
import AppKit
import SwiftData
import SwiftUI
import WebKit
import XCTest
@testable import ReaderViews
@testable import ReaderKit

/// Writes offscreen pictures of adding a comment, in the whole reader at a wide window and at the smallest one, light
/// and dark: the selection with its Comment button, the editor open with the passage marked, and the mark after Save.
/// It also measures the mark's contrast, over the page and over selected text, and writes the numbers beside the
/// pictures. Runs when `READER_SNAPSHOT_DIR` is set; skipped otherwise.
@MainActor
final class CommentFlowSnapshotTests: XCTestCase {
  private static let document = """
  # Port forwarding notes

  1. Start the tunnel.
  2. Open the page in a new window.
  3. Start the tunnel again, then **open the page** in a new window.

  | Name | Port | State |
  | --- | --- | --- |
  | alpha | 8080 | open the page |
  | beta | 8081 | closed |

  端口转发打开页面，然后端口转发关闭页面，端口转发再次打开页面。

  A last paragraph says: start the tunnel, then open the page. That is all.

  """

  func testWritesTheCommentFlowAndMeasuresTheMark() async throws {
    guard let path = ProcessInfo.processInfo.environment["READER_SNAPSHOT_DIR"], !path.isEmpty else {
      throw XCTSkip("Set READER_SNAPSHOT_DIR to write the comment flow pictures.")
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

    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderCommentFlow-\(UUID())").appendingPathComponent("Field notes")
    addTeardownBlock { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let runs: [(name: String, size: NSSize, appearance: NSAppearance.Name)] = [
      ("wide-light", NSSize(width: 1_600, height: 900), .aqua), ("wide-dark", NSSize(width: 1_600, height: 900), .darkAqua),
      ("smallest-light", NSSize(width: 960, height: 640), .aqua), ("smallest-dark", NSSize(width: 960, height: 640), .darkAqua),
    ]
    for run in runs { try Data(Self.document.utf8).write(to: root.appendingPathComponent("notes-\(run.name).md")) }

    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let suite = "ReaderCommentFlow.\(UUID())", defaults = UserDefaults(suiteName: suite)!
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let store = LibraryStore(defaults: defaults, previews: ReaderComposition().startingWith(subfolders: false))
    await store.start(modelContext: model.mainContext)
    await store.openRoot(root)
    for _ in 0..<400 where store.visiblePhotos.count < runs.count || store.isScanning { try await Task.sleep(for: .milliseconds(5)) }
    store.setViewMode(.inspect)
    let comments = store.previews.comments, renderer = store.documentRenderer
    let host = NSHostingView(rootView: ReaderRootView(store: store, modelContainer: model))
    let window = QuietWindow(size: runs[0].size, styleMask: [.titled, .fullSizeContentView])
    window.contentView = host
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }

    func wait(_ what: String, _ condition: () -> Bool) async throws {
      for _ in 0..<400 where !condition() { try await Task.sleep(for: .milliseconds(25)) }
      XCTAssertTrue(condition(), "Timed out waiting until \(what)")
      if !condition() { throw CancellationError() }
    }
    func settle() async throws {
      for _ in 0..<6 { host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(80)) }
    }
    /// `pageFromWebKit`: the page is laid in from WebKit's own picture of it. Drawing the window's views sometimes
    /// leaves the page area empty after a save, while WebKit's picture of the same moment holds the page; a step
    /// with nothing drawn over the page uses that picture.
    func capture(_ name: String, pageFromWebKit: Bool = false) async throws {
      try await settle()
      let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      if pageFromWebKit {
        // A hidden page paints when a picture is asked for; the first may still hold the page as last painted.
        _ = try await renderer.webView.takeSnapshot(configuration: nil)
        try await Task.sleep(for: .milliseconds(300))
        let page = try await renderer.webView.takeSnapshot(configuration: nil)
        let frame = renderer.webView.convert(renderer.webView.bounds, to: host)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        page.draw(in: host.isFlipped ? NSRect(x: frame.minX, y: host.bounds.height - frame.maxY, width: frame.width, height: frame.height) : frame)
        NSGraphicsContext.restoreGraphicsState()
      }
      let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
      try data.write(to: directory.appendingPathComponent("comment-\(name).png"))
    }

    var measurements: [String] = []
    for run in runs {
      window.appearance = NSAppearance(named: run.appearance)
      window.setContentSize(run.size)
      host.frame = NSRect(origin: .zero, size: run.size)
      store.selectFile(try XCTUnwrap(store.visiblePhotos.first { $0.name == "notes-\(run.name).md" }))
      try await wait("the document is ready for comments") { comments.isAvailable && renderer.displayedDocument?.path.hasSuffix("notes-\(run.name).md") == true && !renderer.loading }
      try await waitUntil(seconds: 10, failing: "the article paragraphs did not render") {
        let count = try? await renderer.webView.evaluateJavaScript("document.querySelectorAll('article p').length") as? Int
        return (count ?? 0) > 0
      }
      // As a person's drag would: the last "open the page", in the page's own world.
      let selected = try await renderer.webView.callAsyncJavaScript("""
        const p = [...document.querySelectorAll('article p')].find(p => p.textContent.startsWith('A last paragraph'));
        const node = p.firstChild, at = node.data.indexOf('open the page');
        const r = document.createRange(); r.setStart(node, at); r.setEnd(node, at + 'open the page'.length);
        getSelection().removeAllRanges(); getSelection().addRange(r); return true;
        """, arguments: [:], in: nil, contentWorld: .page) as? Bool
      XCTAssertEqual(selected, true)
      try await wait("the selection is reported") { comments.selection?.quote.exact == "open the page" }
      try await capture("\(run.name)-1-selected")
      comments.beginAdding()
      try await wait("the passage is marked in place of the selection") { comments.draft != nil && comments.selection == nil }
      comments.draft?.text = "Too vague: which page, and in which window?"
      try await capture("\(run.name)-2-editor")
      let saved = await comments.saveDraft("Too vague: which page, and in which window?")
      XCTAssertTrue(saved)
      try await wait("the saved comment is placed on the page") { comments.entries.first?.placement == .found }
      try await capture("\(run.name)-3-saved", pageFromWebKit: true)
      let entry = try XCTUnwrap(comments.entries.first)
      XCTAssertEqual(entry.placement, .found)
      if run.size.width == runs[0].size.width {
        measurements.append(try await measure(renderer.webView, label: run.name, over: "the page"))
        _ = try await renderer.webView.callAsyncJavaScript("""
          const p = [...document.querySelectorAll('article p')].find(p => p.textContent.startsWith('A last paragraph'));
          const r = document.createRange(); r.selectNodeContents(p); getSelection().removeAllRanges(); getSelection().addRange(r); return true;
          """, arguments: [:], in: nil, contentWorld: .page)
        try await waitUntil(seconds: 5, failing: "the page selection did not appear") {
          let selected = try? await renderer.webView.evaluateJavaScript("getSelection()?.toString().length ?? 0") as? Int
          return (selected ?? 0) > 0
        }
        measurements.append(try await measure(renderer.webView, label: run.name, over: "selected text"))
        _ = try await renderer.webView.callAsyncJavaScript("getSelection().removeAllRanges(); return true", arguments: [:], in: nil, contentWorld: .page)
      }
    }
    try (measurements.joined(separator: "\n") + "\n").write(to: directory.appendingPathComponent("mark-contrast.txt"), atomically: true, encoding: .utf8)
    print(measurements.joined(separator: "\n"))
    await store.shutdown()
  }

  // MARK: Contrast

  private struct RGB: Hashable { let r: Int, g: Int, b: Int }

  private static func luminance(_ c: RGB) -> Double {
    func channel(_ v: Int) -> Double { let s = Double(v) / 255; return s <= 0.040_45 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4) }
    return 0.212_6 * channel(c.r) + 0.715_2 * channel(c.g) + 0.072_2 * channel(c.b)
  }
  private static func ratio(_ a: RGB, _ b: RGB) -> Double {
    let x = luminance(a), y = luminance(b)
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
  }

  /// Reads the mark's colours from a picture of the page: the tint behind the marked words, the darkest or lightest
  /// pixel of their text, the underline under them, and the page beside them; returns the contrast ratios.
  private func measure(_ web: WKWebView, label: String, over: String) async throws -> String {
    let reply = try await web.callAsyncJavaScript("""
      const h = CSS.highlights.get('reader-comment');
      const range = h && [...h][0];
      return range ? [...range.getClientRects()].map(r => [r.left, r.top, r.width, r.height]) : [];
      """, arguments: [:], in: nil, contentWorld: .defaultClient)
    let rects = try XCTUnwrap(reply as? [[Double]])
    let box = try XCTUnwrap(rects.first)
    let image = try await web.takeSnapshot(configuration: nil)
    let bitmap = try XCTUnwrap(image.representations.first as? NSBitmapImageRep ?? NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation)))
    let scale = Double(bitmap.pixelsWide) / web.bounds.width
    func pixel(_ x: Double, _ y: Double) -> RGB {
      let color = bitmap.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB) ?? .black
      return RGB(r: Int((color.redComponent * 255).rounded()), g: Int((color.greenComponent * 255).rounded()), b: Int((color.blueComponent * 255).rounded()))
    }
    var counts: [RGB: Int] = [:], samples: [RGB] = []
    for y in stride(from: box[1] + 1, to: box[1] + box[3] - 4, by: 0.5) {
      for x in stride(from: box[0] + 1, to: box[0] + box[2] - 1, by: 0.5) { let c = pixel(x, y); counts[c, default: 0] += 1; samples.append(c) }
    }
    let tint = try XCTUnwrap(counts.max { $0.value < $1.value }?.key)
    let text = try XCTUnwrap(samples.max { Self.ratio($0, tint) < Self.ratio($1, tint) })
    var lineCounts: [RGB: Int] = [:]
    for y in stride(from: box[1] + box[3] - 4, to: box[1] + box[3] + 2, by: 0.5) {
      for x in stride(from: box[0] + 2, to: box[0] + box[2] - 2, by: 0.5) {
        let c = pixel(x, y); if c != tint { lineCounts[c, default: 0] += 1 }
      }
    }
    let underline = lineCounts.max { $0.value < $1.value }?.key
    let page = pixel(box[0] + box[2] + 40, box[1] + box[3] / 2)
    func hex(_ c: RGB) -> String { String(format: "#%02x%02x%02x", c.r, c.g, c.b) }
    var line = "\(label), mark over \(over): tint \(hex(tint)), text \(hex(text)), page beside \(hex(page)); "
    line += String(format: "text on tint %.2f:1, tint against page %.2f:1", Self.ratio(text, tint), Self.ratio(tint, page))
    if let underline { line += String(format: ", underline %@ against page %.2f:1", hex(underline), Self.ratio(underline, page)) }
    return line
  }
}
