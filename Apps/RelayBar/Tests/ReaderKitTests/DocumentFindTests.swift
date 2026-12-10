import SwiftData
import DocumentReview
import AppKit
import WebKit
import XCTest
@testable import ReaderViews
@testable import ReaderKit

@MainActor
final class DocumentFindTests: XCTestCase {
  /// ⇧F pressed in the window, through the window's own key handler, opens Find in a rendered document whether or not
  /// its page has the focus, but never in a page shown as a web page, which takes its own keys, never while text is
  /// typed (in a field of the app, the find field, the comment editor or a field inside the page) and never for a file
  /// that is not a document. One rule says so for both apps (`ReaderKeyRoute`).
  func testShiftFFocusRouting() async throws {
    let root = try makeSearchLibrary(self, [
      "a.md": "Café noir", "page.html": "<p>Café noir</p>", "notes.txt": "café noir", "notes.json": "{\"a\":1}",
      "b.png": "fixture",
    ])
    let suite = "DocumentFind.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let store = LibraryStore(defaults: defaults, previews: ReaderComposition().startingWith(subfolders: false))
    await store.start(modelContext: model.mainContext)
    await store.openRoot(root)
    try await waitUntil(seconds: 10) { store.localFolders?.results[""] != nil && !store.scans.isScanning && store.visiblePhotos.count == 5 }
    let renderer = store.documentRenderer
    let window = QuietWindow(size: NSSize(width: 600, height: 400), styleMask: [.titled])
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
    let field = NSTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 20))
    let findField = NSTextField(frame: NSRect(x: 0, y: 30, width: 100, height: 20))
    findField.identifier = TypingGuard.findFieldIdentifier
    let commentField = NSTextField(frame: NSRect(x: 0, y: 60, width: 100, height: 20))
    commentField.identifier = TypingGuard.commentFieldIdentifier
    renderer.webView.frame = content.bounds
    content.addSubview(renderer.webView)
    content.addSubview(field)
    content.addSubview(findField)
    content.addSubview(commentField)
    window.contentView = content
    defer { renderer.stop(); window.contentView = nil; _ = model }
    let keys = MediaKeyboardShortcuts.Coordinator(store: store)
    enum Focus { case window, page, field, findField, commentField, pageField }
    func opens(_ name: String, _ focus: Focus) async throws -> Bool {
      let file = try XCTUnwrap(store.visiblePhotos.first { $0.name == name })
      store.showFile(file)
      if name != "b.png" {
        // The stage shows the document as the window draws it; here the test shows it in the store's renderer.
        if renderer.displayedDocument?.path != name { renderer.show(path: name, location: .local(root)) }
        try await waitUntil { renderer.displayedDocument?.path == name }
      }
      // Closing Find gives the page the focus, so it closes before the focus is set.
      renderer.find.close()
      switch focus {
      case .window: window.makeFirstResponder(nil)
      case .page, .pageField: window.makeFirstResponder(renderer.webView)
      case .field: window.makeFirstResponder(field)
      case .findField: window.makeFirstResponder(findField)
      case .commentField: window.makeFirstResponder(commentField)
      }
      XCTAssertEqual(DocumentFocus.ownsKeys(window.firstResponder), focus == .page || focus == .pageField)
      if focus == .pageField {
        _ = try await renderer.webView.evaluateJavaScript(
          "const f = document.createElement('input'); f.id = 'typed'; document.body.append(f); f.focus(); true",
          in: nil, contentWorld: .defaultClient)
        try await waitUntil { renderer.pageTyping.isTyping }
      }
      let event = try XCTUnwrap(GoldenSurfaces.keyEvent(3, .shift))
      _ = keys.handle(event, in: window)
      defer { renderer.find.close() }
      return renderer.find.isOpen
    }
    for name in ["a.md", "notes.txt"] {
      let opened = try await opens(name, .window), fromPage = try await opens(name, .page)
      XCTAssertTrue(opened, name)
      XCTAssertTrue(fromPage, name)
    }
    // A web page takes its own keys; JSON is shown as such a page, so ⇧F leaves both alone, as it did before.
    for name in ["page.html", "notes.json"] {
      let opened = try await opens(name, .window), fromPage = try await opens(name, .page)
      XCTAssertFalse(opened, name)
      XCTAssertFalse(fromPage, name)
    }
    let typingInPage = try await opens("a.md", .pageField)
    XCTAssertFalse(typingInPage, "a field inside the page has the focus")
    let backInList = try await opens("a.md", .window)
    XCTAssertTrue(renderer.pageTyping.isTyping, "the page keeps its focused field")
    XCTAssertTrue(backInList, "the focus back in the list, the keys are the list's again")
    window.makeFirstResponder(renderer.webView)
    _ = try await renderer.webView.evaluateJavaScript("document.getElementById('typed').remove(); true", in: nil,
                                                      contentWorld: .defaultClient)
    try await waitUntil { !renderer.pageTyping.isTyping }
    let afterwards = try await opens("a.md", .page)
    XCTAssertTrue(afterwards, "once the field has gone, the page's keys are the document's again")
    // Last, as a key typed in a field of the window keeps the keys after it the field's until the pointer is pressed.
    for focus in [Focus.field, .findField, .commentField] {
      let typing = try await opens("notes.txt", focus)
      XCTAssertFalse(typing, "\(focus)")
    }
    let image = try await opens("b.png", .window)
    XCTAssertFalse(image)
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
