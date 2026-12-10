import DocumentReview
import AppKit
import Composition
import CryptoKit
import SwiftUI
import WebKit
import XCTest
@testable import ReaderKit
@testable import ReaderViews

/// Comments on a page in the real document renderer: choosing a passage, saving, finding it again after a reopen
/// and after edits, another program's edits, the isolated world and the plugin switch.
@MainActor
final class CommentsPageTests: XCTestCase {
  /// Runs the reader's shutdown before the process may end, as the app that hosts the reader does, while keeping
  /// process-wide temp cleanup out of the test runner, which shares the installed app’s system temporary directory.
  private final class ProbeDelegate: NSObject, NSApplicationDelegate {
    let shutdown: ReaderShutdown
    private var ready = false
    init(_ shutdown: ReaderShutdown) { self.shutdown = shutdown }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
      if ready { return .terminateNow }
      shutdown.request { [self] in ready = true; sender.terminate(nil) }
      return .terminateCancel
    }
  }

  private let report = """
  ---
  title: Report
  owner: Finance
  ---

  # Quarterly report

  Sales were flat in the first half.

  In the third quarter revenue grew 40% year over year.

  Closing words.

  """
  private let sentence = "In the third quarter revenue grew 40% year over year."

  private struct Session {
    let composition: ReaderComposition
    let renderer: DocumentRenderer
    let comments: DocumentComments
    let window: QuietWindow
  }

  private func library(_ files: [String: String]) throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderCommentsPage-\(UUID())")
    for (name, text) in files {
      let url = root.appendingPathComponent(name)
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(text.utf8).write(to: url)
    }
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    return root
  }

  private func open(_ root: URL, _ path: String) async throws -> Session {
    let preferences = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderCommentsPrefs-\(UUID())")
    addTeardownBlock { try? FileManager.default.removeItem(at: preferences) }
    let composition = ReaderComposition(preferencesURL: preferences.appendingPathComponent("preferences.json"))
    try await composition.start()
    let renderer = composition.documentRenderer, comments = composition.comments
    comments.pollInterval = .milliseconds(150)
    comments.featureChanged()
    let window = QuietWindow(size: NSSize(width: 900, height: 700), styleMask: [.titled])
    window.contentView = renderer.webView
    renderer.show(path: path, location: .local(root))
    comments.setTarget(.init(root: root, rootID: nil, path: path))
    try await waitFor("the document is ready for comments") { comments.isAvailable }
    return Session(composition: composition, renderer: renderer, comments: comments, window: window)
  }

  private func close(_ session: Session) async {
    session.comments.setTarget(nil)
    session.renderer.stop()
    await session.renderer.finishStopping()
    session.window.contentView = nil
    await session.composition.stop()
  }

  private func waitFor(_ what: String, _ condition: () -> Bool) async throws {
    try await waitUntil(seconds: 10, every: .milliseconds(25), failing: "Timed out waiting until \(what)", condition)
  }

  /// Selects the `nth` occurrence of `text` from the page's own world, as a person dragging over it would.
  private func select(_ text: String, nth: Int = 0, in session: Session) async throws {
    let found = try await session.renderer.webView.callAsyncJavaScript("""
      const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
      let seen = 0;
      for (let n = walker.nextNode(); n; n = walker.nextNode()) {
        for (let at = n.data.indexOf(needle); at >= 0; at = n.data.indexOf(needle, at + 1)) {
          if (seen++ === nth) {
            const r = document.createRange(); r.setStart(n, at); r.setEnd(n, at + needle.length);
            const s = getSelection(); s.removeAllRanges(); s.addRange(r); return true;
          }
        }
      }
      return false;
      """, arguments: ["needle": text, "nth": nth], in: nil, contentWorld: .page) as? Bool
    XCTAssertEqual(found, true, "\(text) is on the page")
    // The page reports what it reads: runs of white space as one space.
    let read = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    try await waitFor("the selection is reported") { session.comments.selection?.quote.exact == read }
  }

  private func marks(_ session: Session) async throws -> Int {
    try await session.renderer.webView.evaluateJavaScript(
      "CSS.highlights.has('reader-comment') ? CSS.highlights.get('reader-comment').size + CSS.highlights.get('reader-comment-active').size : 0",
      in: nil, contentWorld: .defaultClient) as? Int ?? -1
  }

  private func saved(_ root: URL, _ path: String) throws -> [String: Any] {
    let url = root.appendingPathComponent(CommentsFile.path(for: path))
    return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
  }

  private func line(of text: String, in document: String) -> Int {
    document.components(separatedBy: "\n").firstIndex { $0.contains(text) }! + 1
  }

  func testQuitFinishesWithEachReaderSurfaceActive() async throws {
    let root = try library(["report.md": report])
    for surface in ["palette", "find", "editor", "list"] {
      let page = try await open(root, "report.md")
      let store = LibraryStore(previews: page.composition)
      let panel = QuietWindow(size: NSSize(width: 640, height: 450))
      switch surface {
      case "palette":
        store.showsOpenChooser = true
        panel.contentView = NSHostingView(rootView: QuickOpenPalette(store: store).observingParts(of: store))
      case "find":
        page.renderer.find.open()
        XCTAssertTrue(page.renderer.find.isOpen)
        panel.contentView = NSHostingView(rootView: DocumentFindBar(find: page.renderer.find, store: store))
      case "editor":
        try await select(sentence, in: page)
        page.comments.beginAdding()
        XCTAssertNotNil(page.comments.draft)
        panel.contentView = NSHostingView(rootView: CommentEditor(comments: page.comments))
      default:
        panel.contentView = NSHostingView(rootView: CommentsList(comments: page.comments, documentPath: "report.md"))
      }
      panel.orderInOffscreen()
      panel.contentView?.layoutSubtreeIfNeeded()
      // A deadline that never comes in the test: a reply can only mean the cleanup finished.
      let delegate = ReaderShutdown(store: store, deadline: .seconds(3_600))
      // A standalone invocation can measure process exit using the real AppKit termination reply.
      if surface == "editor", ProcessInfo.processInfo.environment["READER_QUIT_PROCESS_PROBE"] == "1" {
        // Only the explicit standalone invocation enters the process-termination path.
        let temp = try XCTUnwrap(ProcessInfo.processInfo.environment["TMPDIR"])
        let isolated = URL(fileURLWithPath: temp).resolvingSymlinksInPath()
        guard isolated.lastPathComponent.hasPrefix("ReaderQuitProbe-") else {
          return XCTFail("A process quit probe needs its own temporary directory.")
        }
        let probe = ProbeDelegate(delegate)
        defer { withExtendedLifetime(probe) {} }
        NSApplication.shared.delegate = probe
        try Data().write(to: isolated.appendingPathComponent("quit-requested"))
        NSApplication.shared.terminate(nil)
        try await Task.sleep(for: .seconds(10))
        XCTFail("Process remained alive after quit")
      }
      var replies = 0
      delegate.request { replies += 1 }
      delegate.request { replies += 1 }
      try await waitFor("a single quit reply with " + surface) { replies == 1 }
      panel.close()
      page.window.contentView = nil
    }
  }

  func testACommentIsSavedBesideTheDocumentAndFoundAgainAfterReopenAndEdits() async throws {
    let root = try library(["notes/report.md": report])
    var session = try await open(root, "notes/report.md")
    try await select(sentence, in: session)
    session.comments.beginAdding()
    XCTAssertEqual(session.comments.draft?.quote.exact, sentence)
    let didSave = await session.comments.saveDraft("This figure disagrees with table 2.")
    XCTAssertTrue(didSave)
    XCTAssertNil(session.comments.draft)

    // The file beside the document holds the quote, the comment and the sentence's line below the front matter.
    var json = try saved(root, "notes/report.md")
    let comment = try XCTUnwrap((json["comments"] as? [[String: Any]])?.first)
    XCTAssertEqual(comment["body"] as? String, "This figure disagrees with table 2.")
    let quote = try XCTUnwrap(comment["quote"] as? [String: Any])
    XCTAssertEqual(quote["exact"] as? String, sentence)
    // The text before it as read on the page, up to 64 characters.
    XCTAssertTrue((quote["prefix"] as? String)?.hasSuffix("Quarterly report Sales were flat in the first half. ") == true)
    XCTAssertEqual((quote["suffix"] as? String)?.trimmingCharacters(in: .whitespaces), "Closing words.")
    XCTAssertEqual((comment["lines"] as? [String: Int]), ["start": line(of: "revenue grew", in: report), "end": line(of: "revenue grew", in: report)])
    let digest = SHA256.hash(data: Data(report.utf8)).map { String(format: "%02x", $0) }.joined()
    XCTAssertEqual((json["document"] as? [String: Any])?["sha256"] as? String, digest)
    let id = try XCTUnwrap(comment["id"] as? String)
    let copy = session.comments.markdown(documentPath: "notes/report.md")
    XCTAssertTrue(copy.hasPrefix("`notes/.relaybar/comments/report.md.json`\n\n" + CommentsFile.answerInstructions))
    XCTAssertTrue(copy.contains("### Line \(line(of: "revenue grew", in: report)) · `\(id)`"))
    try await waitFor("the passage is marked") { session.comments.entries.first?.placement == .found }
    let marked = try await marks(session)
    XCTAssertEqual(marked, 1)
    await close(session)

    // Quit and reopen: the passage is marked and the comment listed.
    session = try await open(root, "notes/report.md")
    try await waitFor("the comment is found again") { session.comments.entries.first?.placement == .found }
    XCTAssertEqual(session.comments.entries.map(\.id), [id])
    let reopened = try await marks(session)
    XCTAssertEqual(reopened, 1)

    // Another program moves the passage: it stays marked, at its new line, and nothing is written.
    let fileURL = root.appendingPathComponent(CommentsFile.path(for: "notes/report.md"))
    let bytes = try Data(contentsOf: fileURL)
    let moved = report.replacingOccurrences(of: "Sales were flat", with: "A new opening paragraph.\n\nSales were flat")
    try Data(moved.utf8).write(to: root.appendingPathComponent("notes/report.md"))
    await session.renderer.refresh()
    try await waitFor("the moved passage is found at its new line") { session.comments.lines(of: id)?.start == self.line(of: "revenue grew", in: moved) }
    XCTAssertEqual(session.comments.entries.first?.placement, .found)
    XCTAssertEqual(try Data(contentsOf: fileURL), bytes, "locating comments again never writes the file")

    // The passage is rewritten: the comment is kept and listed as changed.
    let rewritten = moved.replacingOccurrences(of: "revenue grew 40%", with: "revenue fell slightly")
    try Data(rewritten.utf8).write(to: root.appendingPathComponent("notes/report.md"))
    await session.renderer.refresh()
    try await waitFor("the passage is listed as changed") { session.comments.entries.first?.placement == .changed }
    let none = try await marks(session)
    XCTAssertEqual(none, 0)
    XCTAssertEqual(try Data(contentsOf: fileURL), bytes)
    XCTAssertTrue(session.comments.markdown(documentPath: "notes/report.md").contains("### Passage changed"))
    json = try saved(root, "notes/report.md")
    XCTAssertEqual((json["comments"] as? [[String: Any]])?.count, 1)
    await close(session)
  }

  /// The editor's passage carries its mark in place of the selection; text typed stays with its passage when the
  /// person turns to another one and comes back; Cancel drops it and selects the passage again; Save clears the
  /// selection, records where the passage was, and shows the new mark in the chosen tint before it settles. The field
  /// grows with its text from two lines to eight.
  func testTheEditorMarksItsPassageKeepsItsTextAndSaveClearsTheSelection() async throws {
    let root = try library(["notes/report.md": report])
    let session = try await open(root, "notes/report.md")
    func page(_ script: String) async throws -> Any? {
      try await session.renderer.webView.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .defaultClient)
    }
    func highlights() async throws -> [Int] {
      try await page("return ['reader-comment', 'reader-comment-active'].map(n => CSS.highlights.has(n) ? CSS.highlights.get(n).size : 0)") as? [Int] ?? []
    }
    func marked() async throws -> String? {
      try await page("const h = CSS.highlights.get('reader-comment'); return h && h.size ? [...h][0].toString() : null") as? String
    }
    let comments = session.comments

    try await select(sentence, in: session)
    comments.beginAdding()
    let first = try XCTUnwrap(comments.draft)
    XCTAssertNotNil(first.position)
    try await waitFor("the passage is marked in place of the selection") { comments.selection == nil }
    var lit = try await highlights()
    XCTAssertEqual(lit, [1, 0])
    var markedText = try await marked()
    XCTAssertEqual(markedText, sentence)
    let collapsed = try await page("return getSelection().isCollapsed") as? Bool
    XCTAssertEqual(collapsed, true)
    XCTAssertGreaterThan(comments.draft?.geometry.first.height ?? 0, 0)
    XCTAssertNotNil(comments.draft?.geometry.edge)
    comments.draft?.text = "First thoughts"

    // A click on the page puts the editor away and keeps the text; the person comments on another passage, then
    // comes back to the first, and its text is there.
    _ = try await session.renderer.webView.callAsyncJavaScript("document.body.dispatchEvent(new MouseEvent('mousedown', { bubbles: true })); return true",
                                                              arguments: [:], in: nil, contentWorld: .page)
    try await waitFor("the editor is put away") { comments.draft == nil }
    lit = try await highlights()
    XCTAssertEqual(lit, [0, 0])
    try await select("Closing words.", in: session)
    comments.beginAdding()
    XCTAssertEqual(comments.draft?.quote.exact, "Closing words.")
    XCTAssertEqual(comments.draft?.text, "")
    try await waitFor("the second passage is marked in place of the selection") { comments.selection == nil }
    try await select(sentence, in: session)
    comments.beginAdding()
    XCTAssertEqual(comments.draft?.text, "First thoughts")
    try await waitFor("the first passage is marked again") { comments.selection == nil }

    // The field grows from two lines to eight.
    let window = QuietWindow(size: NSSize(width: 400, height: 400))
    let host = NSHostingView(rootView: CommentEditor(comments: comments))
    window.contentView = host
    func height(_ text: String) async throws -> CGFloat {
      comments.draft?.text = text
      for _ in 0..<20 { try await Task.sleep(for: .milliseconds(20)); host.layoutSubtreeIfNeeded() }
      return host.fittingSize.height
    }
    let one = try await height("One line"), four = try await height("1\n2\n3\n4"), many = try await height((1...30).map(String.init).joined(separator: "\n"))
    let line = CommentEditorBox.lineHeight
    XCTAssertEqual(four - one, 2 * line, accuracy: 2, "four lines are two lines taller than the two-line minimum")
    XCTAssertEqual(many - one, 6 * line, accuracy: 2, "thirty lines stop at eight")
    window.contentView = nil
    comments.draft?.text = "First thoughts"

    // Cancel drops the text and selects the passage again.
    comments.cancelDraft()
    XCTAssertNil(comments.draft)
    try await waitFor("the passage is selected again") { comments.selection?.quote.exact == sentence }
    lit = try await highlights()
    XCTAssertEqual(lit, [0, 0])
    comments.beginAdding()
    XCTAssertEqual(comments.draft?.text, "", "Cancel forgets what was typed")
    try await waitFor("the passage is marked before saving") { comments.selection == nil }

    // Save: the selection is gone, the new mark shows in the chosen tint, then settles. The tint is read as the flash
    // starts, as it may be over by the time the test could look on a slow machine.
    _ = try await page("""
      const flash = readerComments.flash;
      readerComments.flash = (k, ms) => {
        const shown = flash(k, ms);
        window.litOnFlash = ['reader-comment', 'reader-comment-active'].map(n => CSS.highlights.get(n).size);
        return shown;
      };
      """)
    let didSave = await comments.saveDraft("Checked against table 2.")
    XCTAssertTrue(didSave)
    XCTAssertNil(comments.draft)
    XCTAssertNil(comments.selection)
    let cleared = try await page("return getSelection().isCollapsed") as? Bool
    XCTAssertEqual(cleared, true)
    lit = try await page("return window.litOnFlash") as? [Int] ?? []
    XCTAssertEqual(lit, [0, 1])
    try await waitUntil(seconds: 10, failing: "the new mark never settled") { try await highlights() == [1, 0] }
    markedText = try await marked()
    XCTAssertEqual(markedText, sentence)
    let saved = try XCTUnwrap((try saved(root, "notes/report.md")["comments"] as? [[String: Any]])?.first)
    let position = try XCTUnwrap(saved["position"] as? [String: Int])
    XCTAssertEqual(position["end"].flatMap { end in position["start"].map { end - $0 } }, sentence.utf16.count)
    XCTAssertEqual(position["matches"], 1)
    await close(session)
  }

  func testAnotherProgramsReplyAndResolutionAppearAndSurviveTheReadersNextSave() async throws {
    let root = try library(["report.md": report])
    var file = CommentsFile(document: CommentDocumentFacts(name: "report.md"))
    try file.apply(.add(ReaderComment(id: "first", body: "Check the figure.", quote: CommentQuote(exact: "revenue grew 40%"))))
    let url = root.appendingPathComponent(CommentsFile.path(for: "report.md"))
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try file.encoded().write(to: url)
    let session = try await open(root, "report.md")
    try await waitFor("the comment is marked") { session.comments.entries.first?.placement == .found }
    XCTAssertEqual(session.comments.openCount, 1)

    var json = try saved(root, "report.md")
    var comments = try XCTUnwrap(json["comments"] as? [[String: Any]])
    comments[0]["status"] = "resolved"
    comments[0]["replies"] = [["author": "agent", "created": "2026-11-24T21:02:00Z", "body": "Corrected to 34%."]]
    json["comments"] = comments
    try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted]).write(to: url)
    try await waitFor("the reply appears without a restart") {
      session.comments.entries.first?.comment.replies.first?.body == "Corrected to 34%." && session.comments.openCount == 0
    }
    let resolvedMarks = try await marks(session)
    XCTAssertEqual(resolvedMarks, 0, "a resolved comment is not marked")

    try await select("Closing words.", in: session)
    session.comments.beginAdding()
    let didSave = await session.comments.saveDraft("Shorter, please.")
    XCTAssertTrue(didSave)
    let after = try XCTUnwrap(try saved(root, "report.md")["comments"] as? [[String: Any]])
    XCTAssertEqual(after.count, 2)
    XCTAssertEqual(after[0]["status"] as? String, "resolved")
    XCTAssertEqual((after[0]["replies"] as? [[String: Any]])?.first?["body"] as? String, "Corrected to 34%.")
    await close(session)
  }

  func testThePageWorldSeesNoBodyAndNothingReaderAdded() async throws {
    let page = """
    <!doctype html><html><head><title>Page</title>
    <script>
    document.addEventListener('DOMContentLoaded', () => { window.initialHTML = document.documentElement.outerHTML; });
    </script></head><body><main><p>The bridge opened in 1932 after six years of work.</p><p>Another paragraph.</p></main></body></html>
    """
    let root = try library(["page.html": page])
    var file = CommentsFile(document: CommentDocumentFacts(name: "page.html"))
    try file.apply(.add(ReaderComment(id: "one", body: "SECRET-BODY-TEXT should stay with the reader.",
                                     quote: CommentQuote(exact: "opened in 1932", prefix: "The bridge ", suffix: " after"))))
    let url = root.appendingPathComponent(CommentsFile.path(for: "page.html"))
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try file.encoded().write(to: url)
    let session = try await open(root, "page.html")
    try await waitFor("the passage is marked") { session.comments.entries.first?.placement == .found }
    XCTAssertEqual(session.comments.lines(of: "one"), CommentLineRange(start: 4, end: 4), "found once in the file's text")
    let marked = try await marks(session)
    XCTAssertEqual(marked, 1)
    let seen = try await session.renderer.webView.evaluateJavaScript("""
      [typeof window.readerComments,
       typeof (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.readerComments),
       document.documentElement.outerHTML === window.initialHTML,
       document.documentElement.outerHTML.includes('SECRET-BODY'),
       Array.from(document.querySelectorAll('*')).some(e => Array.from(e.attributes).some(a => /frame|comment/i.test(a.name))),
       document.querySelectorAll('style').length]
      """) as? [Any]
    XCTAssertEqual(seen?[0] as? String, "undefined")
    XCTAssertEqual(seen?[1] as? String, "undefined")
    XCTAssertEqual(seen?[2] as? Bool, true, "no element or attribute was added")
    XCTAssertEqual(seen?[3] as? Bool, false)
    XCTAssertEqual(seen?[4] as? Bool, false)
    XCTAssertEqual(seen?[5] as? Int, 0)

    // A click on the marked passage opens its comment.
    _ = try await session.renderer.webView.evaluateJavaScript("""
      (() => { const t = document.querySelector('main p').firstChild, r = document.createRange();
        r.setStart(t, t.data.indexOf('1932')); r.setEnd(t, t.data.indexOf('1932') + 4);
        const b = r.getBoundingClientRect();
        document.querySelector('main p').dispatchEvent(new MouseEvent('click', { bubbles: true, clientX: b.left + 2, clientY: b.top + 2 }));
        return true; })()
      """)
    try await waitFor("the comment opens") { session.comments.listRequested && session.comments.chosen == "one" }
    await close(session)
  }

  func testRepeatsAreToldApartByTheirContextThenTheirLine() async throws {
    let text = """
    # Notes

    Alpha says the same phrase here.

    Beta says the same phrase here.

    Gamma says the same phrase here.

    """
    let root = try library(["notes.md": text])
    var file = CommentsFile(document: CommentDocumentFacts(name: "notes.md"))
    try file.apply(.add(ReaderComment(id: "context", body: "b", quote: CommentQuote(exact: "the same phrase", prefix: "Beta says ", suffix: " here."))))
    try file.apply(.add(ReaderComment(id: "line", body: "c", quote: CommentQuote(exact: "the same phrase"), lines: CommentLineRange(start: 7, end: 7))))
    try file.apply(.add(ReaderComment(id: "gone", body: "d", quote: CommentQuote(exact: "a phrase nobody wrote"))))
    let url = root.appendingPathComponent(CommentsFile.path(for: "notes.md"))
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try file.encoded().write(to: url)
    let session = try await open(root, "notes.md")
    try await waitFor("comments are located") { session.comments.entries.allSatisfy { $0.placement != .pending } && !session.comments.entries.isEmpty }
    XCTAssertEqual(session.comments.lines(of: "context"), CommentLineRange(start: 5, end: 5))
    XCTAssertEqual(session.comments.lines(of: "line"), CommentLineRange(start: 7, end: 7))
    XCTAssertEqual(session.comments.entries.first { $0.id == "gone" }?.placement, .changed)
    let marked = try await marks(session)
    XCTAssertEqual(marked, 2)

    // In Source the same quotes are found in the file's own text, at the same lines.
    session.renderer.setShowsSource(true)
    try await waitFor("the source page is located") {
      session.renderer.displayedDocument?.kind == .text && session.comments.lines(of: "context")?.start == 5
        && session.comments.entries.allSatisfy { $0.placement != .pending }
    }
    XCTAssertEqual(session.comments.lines(of: "line"), CommentLineRange(start: 7, end: 7))
    // A comment made in Source records Source and the exact lines.
    try await select("Alpha says the same phrase here.\n\nBeta", in: session)
    session.comments.beginAdding()
    let didSave = await session.comments.saveDraft("Two lines.")
    XCTAssertTrue(didSave)
    let added = try XCTUnwrap((try saved(root, "notes.md")["comments"] as? [[String: Any]])?.last)
    XCTAssertEqual(added["view"] as? String, "source")
    XCTAssertEqual(added["lines"] as? [String: Int], ["start": 3, "end": 5])
    await close(session)
  }

  func testSwitchingThePluginOffRemovesMarksAndKeepsTheFile() async throws {
    let root = try library(["report.md": report])
    var file = CommentsFile(document: CommentDocumentFacts(name: "report.md"))
    try file.apply(.add(ReaderComment(id: "first", body: "Check.", quote: CommentQuote(exact: "revenue grew 40%"))))
    let url = root.appendingPathComponent(CommentsFile.path(for: "report.md"))
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try file.encoded().write(to: url)
    let bytes = try Data(contentsOf: url)
    let session = try await open(root, "report.md")
    try await waitFor("the comment is marked") { session.comments.entries.first?.placement == .found }
    try await session.composition.setPlugin(ReaderPlugins.comments, enabled: false)
    session.comments.featureChanged()
    XCTAssertFalse(session.comments.isEnabled)
    XCTAssertFalse(session.comments.isAvailable)
    XCTAssertTrue(session.comments.entries.isEmpty)
    try await waitUntil(seconds: 10, failing: "the marks stayed on the page") { try await marks(session) == 0 }
    XCTAssertEqual(try Data(contentsOf: url), bytes)
    try await session.composition.setPlugin(ReaderPlugins.comments, enabled: true)
    session.comments.featureChanged()
    try await waitFor("the comment is marked again") { session.comments.entries.first?.placement == .found }
    await close(session)
  }

  func testAnUnreadableFileOffersNoEditingAndIsLeftAsItIs() async throws {
    let root = try library(["report.md": report])
    let url = root.appendingPathComponent(CommentsFile.path(for: "report.md"))
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let bytes = Data(#"{"format": "relaybar-comments", "version": 2, "comments": []}"#.utf8)
    try bytes.write(to: url)
    let session = try await open(root, "report.md")
    try await waitFor("the file is read") { session.comments.isUnreadable }
    try await select(sentence, in: session)
    XCTAssertFalse(session.comments.canAdd)
    session.comments.beginAdding()
    XCTAssertNil(session.comments.draft)
    XCTAssertEqual(try Data(contentsOf: url), bytes)
    await close(session)
  }
}
