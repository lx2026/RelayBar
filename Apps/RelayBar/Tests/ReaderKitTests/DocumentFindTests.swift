import DocumentReview
import AppKit
import WebKit
import XCTest
@testable import ReaderViews
@testable import ReaderKit

@MainActor
final class DocumentFindTests: XCTestCase {
  func testShiftFFocusRouting() {
    func opens(_ page: CommentPageKind?, web: Bool = true, editing: Bool = false, searchable: Bool = true) -> Bool {
      MediaKeyboardShortcuts.opensFind(key: "F", modifiers: .shift, searchable: searchable,
                                     editingText: editing, webFocused: web, page: page)
    }
    XCTAssertTrue(opens(.markdown(positioned: ""), web: false))
    XCTAssertFalse(opens(.html, web: false))
    XCTAssertTrue(opens(.markdown(positioned: "")))
    for path in ["page.html", "notes.txt", "notes.json"] {
      let page = DisplayedDocument(location: .local(URL(fileURLWithPath: "/")), path: path,
                                   data: Data(), showsSource: path == "page.html", positioned: nil)
      XCTAssertTrue(opens(page.kind), path)
    }
    XCTAssertFalse(opens(.html))
    XCTAssertFalse(opens(.text, editing: true))
    XCTAssertFalse(opens(nil, web: false, searchable: false))
  }

  func testRenderedDocumentsSourceReloadAndBoundedNavigation() async throws {
    let root = try makeSearchLibrary(self, [
      "a.md": "A CAFÉ **noir**. Another Cafe\u{301} noir.",
      "a.html": "<p>Café <b>noir</b>.</p><p hidden>Café noir</p><script>let label='Café noir'</script>",
      "a.json": "{\"label\":\"Café noir\"}", "a.txt": String(repeating: "café noir  ", count: 5020),
    ])
    let renderer = DocumentRenderer()
    let window = QuietWindow(size: NSSize(width: 600, height: 400), styleMask: [.titled])
    window.contentView = renderer.webView
    defer { renderer.stop(); window.contentView = nil }
    let find = renderer.find
    find.open()
    find.setQuery("cafe noir")
    func show(_ path: String, count: Int) async throws {
      let before = renderer.finishedLoads
      renderer.show(path: path, location: .local(root))
      try await waitUntil { renderer.finishedLoads > before && find.count == count }
    }
    try await show("a.md", count: 2)
    find.step(-1)
    try await waitUntil { find.position == 2 }
    find.step(1)
    try await waitUntil { find.position == 1 }
    try await show("a.html", count: 1)
    let html = try await renderer.webView.evaluateJavaScript("document.body.outerHTML") as? String
    find.setQuery("noir")
    try await waitUntil { find.count == 1 }
    let seen = try await renderer.webView.evaluateJavaScript("""
      [typeof readerFind, typeof window.webkit?.messageHandlers?.readerFindShortcut, document.body.outerHTML]
      """) as? [String]
    XCTAssertEqual(seen, ["undefined", "undefined", try XCTUnwrap(html)])
    renderer.setShowsSource(true)
    try await waitUntil { find.count == 3 }
    find.setQuery("cafe noir")
    try await show("a.json", count: 1)
    try Data("{\"label\":\"café noir café noir\"}".utf8).write(to: root.appendingPathComponent("a.json"))
    await renderer.refresh()
    try await waitUntil { find.count == 2 }
    try await show("a.txt", count: 5000)
    XCTAssertEqual(find.status, "1 of 5,000+")
    find.setQuery("absent")
    try await waitUntil { find.status == "No matches" }
    find.setQuery("noir  café")
    try await waitUntil { find.count == 5000 }
    find.close()
    try await waitUntil { find.count == 0 }
    let painted = try await renderer.webView.evaluateJavaScript(
      "CSS.highlights.has('reader-find') || CSS.highlights.has('reader-find-current')", in: nil, contentWorld: .defaultClient)
    XCTAssertEqual(painted as? Bool, false)
  }

  func testOpeningASourceOnlyHitShowsAndMarksItsSource() async throws {
    let root = try makeSearchLibrary(self, ["links.md": "[Read more](https://example.org/hidden-target)", "next.md": "# Next"])
    let renderer = DocumentRenderer()
    let window = QuietWindow(size: NSSize(width: 600, height: 400), styleMask: [.titled])
    window.contentView = renderer.webView
    defer { renderer.stop(); window.contentView = nil }
    let location = DocumentLocation.local(root)
    let marks = SearchMarks(words: ["hidden-target"], line: 1)
    renderer.find.mark(marks, path: "links.md", location: location)
    renderer.show(path: "links.md", location: location)
    try await waitUntil { renderer.finishedLoads == 1 }
    XCTAssertFalse(renderer.showsSource)
    renderer.find.mark(marks, path: "links.md", location: location, reveal: UUID())
    try await waitUntil { renderer.showsSource && renderer.finishedLoads >= 2 }
    var painted = false
    for _ in 0..<100 {
      painted = try await renderer.webView.evaluateJavaScript("CSS.highlights.get('reader-library-hit')?.size === 1",
        in: nil, contentWorld: .defaultClient) as? Bool == true
      if painted { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertTrue(painted)
    renderer.show(path: "next.md", location: location)
    try await waitUntil { renderer.displayedDocument?.path == "next.md" }
    XCTAssertFalse(renderer.showsSource)
  }

  func testCommentFilesAreOutsideThePreviewResourceNamespace() async throws {
    let root = try makeSearchLibrary(self, ["notes/.relaybar/comments/report.md.json": "private", "notes/report.md": "public"])
    let resources = DocumentResources(location: .local(root))
    for path in ["notes/.relaybar/comments/report.md.json", "notes/.RELAYBAR/comments/report.md.json"] {
      do { _ = try await resources.data(at: path); XCTFail("Reserved path was accepted") }
      catch { XCTAssertEqual(error.localizedDescription, "Resource outside this folder.") }
    }
    let data = try await resources.data(at: "notes/report.md")
    XCTAssertEqual(String(decoding: data, as: UTF8.self), "public")
  }
}
