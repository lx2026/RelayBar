import AppKit
import Combine
import DocumentReview
import RemoteHostContracts
import WebKit
import XCTest
@testable import ReaderKit

/// Comments on a rendered table or notebook (review of Task 116, finding C). A new comment records the file line of
/// the cell, line of code or line of output it was made on, as on rendered Markdown; and a table or notebook with an
/// open comment that only the file's own text holds opens in Source, for that file only. Everything runs in hidden
/// windows; nothing reaches a panel.
@MainActor
final class StructuredCommentTests: XCTestCase {
  private var root: URL!
  private var composition: ReaderComposition!
  private var window: QuietWindow!
  private var renderer: DocumentRenderer { composition.documentRenderer }
  private var comments: DocumentComments { composition.comments }

  private func start(_ files: [String: String]) async throws {
    QuietWindow.prepareTestProcess()
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderStructuredComments-\(UUID())")
    root = folder.appendingPathComponent("Tables")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
    for (name, text) in files { try Data(text.utf8).write(to: root.appendingPathComponent(name)) }
    composition = ReaderComposition(preferencesURL: folder.appendingPathComponent("preferences.json"))
    try await composition.start()
    comments.featureChanged()
    window = QuietWindow(size: NSSize(width: 900, height: 700), styleMask: [.titled])
    window.contentView = renderer.webView
    addTeardownBlock { @MainActor [self] in
      comments.setTarget(nil); renderer.stop(); await renderer.finishStopping()
      window.contentView = nil; await composition.stop()
    }
  }

  /// Opens `path` as the file view does: the comments follow it first, then the renderer shows it. Answers the views
  /// the page took while it was opened, in order.
  @discardableResult
  private func open(_ path: String) async throws -> [CommentPageKind] {
    var kinds: [CommentPageKind] = []
    let watch = renderer.$displayedDocument.sink { if let page = $0, page.path == path { kinds.append(page.kind) } }
    defer { watch.cancel() }
    comments.setTarget(.init(root: root, rootID: nil, path: path))
    // As the composition asks: a table or notebook is tried rendered, any other file is not.
    let structured = ["csv", "tsv", "ipynb"].contains((path as NSString).pathExtension)
    renderer.show(path: path, location: .local(root), maximumBytes: StructuredPreview.limit, structured: structured)
    try await waitUntil(seconds: 10, failing: "\(path) is drawn") { renderer.isShowing(path: path, location: .local(root)) }
    let count = try written(path).count
    try await waitUntil(seconds: 10, failing: "\(path) is ready for comments") {
      comments.isAvailable && comments.entries.count == count && !comments.entries.contains { $0.placement == .pending }
    }
    return kinds
  }

  /// Selects characters `from..<to` of the text of the `index`th element `selector` matches among those on show.
  private func select(_ selector: String, index: Int = 0, from: Int, to: Int) async throws {
    let done = try await renderer.webView.callAsyncJavaScript("""
      const shown = Array.from(document.querySelectorAll(selector)).filter(e => getComputedStyle(e).display !== 'none'
        && !(e.closest('pre') && getComputedStyle(e.closest('pre')).display === 'none'));
      const root = shown[index]; if (!root) return false;
      const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
      const range = document.createRange(); let seen = 0, started = false;
      for (let node = walker.nextNode(); node; node = walker.nextNode()) {
        const end = seen + node.length;
        if (!started && from < end) { range.setStart(node, from - seen); started = true; }
        if (started && to <= end) { range.setEnd(node, to - seen); break; }
        seen = end;
      }
      const s = getSelection(); s.removeAllRanges(); s.addRange(range); return true;
      """, arguments: ["selector": selector, "index": index, "from": from, "to": to], in: nil, contentWorld: .page) as? Bool
    XCTAssertEqual(done, true, selector)
  }

  /// Comments the passage selected and answers the comment as written in the comments file.
  private func comment(_ path: String, quote: String, body: String) async throws -> ReaderComment {
    try await waitUntil(seconds: 10, failing: "the selection \(quote) is reported, not \(comments.selection?.quote.exact ?? "none")") {
      comments.selection?.quote.exact == quote && comments.canAdd
    }
    comments.beginAdding()
    let saved = await comments.saveDraft(body)
    XCTAssertTrue(saved, comments.message ?? "")
    return try XCTUnwrap(try written(path).first { $0.body == body })
  }

  private func written(_ path: String) throws -> [ReaderComment] {
    let url = root.appendingPathComponent(CommentsFile.path(for: path))
    guard FileManager.default.fileExists(atPath: url.path) else { return [] }
    return try CommentsFile(data: Data(contentsOf: url)).comments
  }

  private func lines(_ start: Int, _ end: Int? = nil) -> CommentLineRange { CommentLineRange(start: start, end: end ?? start) }

  // MARK: Part 1: a new comment on a rendered table or notebook records its line

  func testACommentOnARenderedTableRecordsTheLineOfItsCell() async throws {
    let csv = "n,flag\n0,True\n0,True\n0,True\n\"a\nb\nc\",x\n"
    try await start(["rows.csv": csv, "other.csv": "x\n1\n"])
    let kinds = try await open("rows.csv")
    XCTAssertEqual(kinds.last, .markdown(positioned: csv))
    // The last 0 of the column of zeros.
    try await select("td", index: 4, from: 0, to: 1)
    let last = try await comment("rows.csv", quote: "0", body: "The last zero.")
    XCTAssertEqual(last.lines, lines(4))
    XCTAssertEqual(last.view, .rendered)
    // Across the two cells of the second row of data.
    try await select("tr:nth-child(3)", from: 0, to: 5)
    let across = try await comment("rows.csv", quote: "0 True", body: "A whole row.")
    XCTAssertEqual(across.lines, lines(3))
    // Inside a quoted field that runs over three lines.
    try await select("td", index: 6, from: 2, to: 3)
    let inside = try await comment("rows.csv", quote: "b", body: "The middle line.")
    XCTAssertEqual(inside.lines, lines(6))
    // Each is found again with its line once the page is reloaded.
    try await open("other.csv")
    try await open("rows.csv")
    XCTAssertEqual(comments.entries.map(\.placement), [.found, .found, .found])
    XCTAssertEqual([last.id, across.id, inside.id].map { comments.lines(of: $0) }, [lines(4), lines(3), lines(6)])

    // The text view records the same line for the same passage.
    renderer.setShowsSource(true)
    try await waitUntil(seconds: 10, failing: "the source is drawn") { renderer.displayedDocument?.kind == .text && comments.isAvailable }
    let offset = (csv as NSString).range(of: "0,True\n\"a").location
    try await select("article > pre", from: offset, to: offset + 1)
    let text = try await comment("rows.csv", quote: "0", body: "The last zero, in Source.")
    XCTAssertEqual(text.lines, last.lines)
    XCTAssertEqual(text.quote.exact, last.quote.exact)
    renderer.setShowsSource(false)
  }

  static let notebook = """
    {"cells": [
      {"cell_type": "markdown", "metadata": {}, "source": [
        "# Zeros\\n",
        "\\n",
        "One paragraph."
      ]},
      {"cell_type": "code", "metadata": {}, "source": [
        "x = 0\\n",
        "y = 0"
      ], "outputs": [
        {"output_type": "stream", "name": "stdout", "text": [
          "\\n",
          "0\\n",
          "0\\n"
        ]}
      ]},
      {"cell_type": "raw", "metadata": {}, "source": "raw text"}
    ], "metadata": {"language_info": {"name": "python"}}, "nbformat": 4, "nbformat_minor": 5}
    """

  func testACommentOnARenderedNotebookRecordsTheLineOfItsCodeOrOutput() async throws {
    try await start(["cells.ipynb": Self.notebook])
    try await open("cells.ipynb")
    // The output's text is what it was: its first, empty line is dropped as before.
    let outputs = try await renderer.webView.evaluateJavaScript(
      "Array.from(document.querySelectorAll('article > pre')).map(p => p.textContent).join('|')") as? String
    XCTAssertEqual(outputs, "0\n0\n|raw text")
    let code = try await renderer.webView.evaluateJavaScript(
      "Array.from(document.querySelectorAll('figure pre')).map(p => p.textContent).join('|')") as? String
    XCTAssertEqual(code, "x = 0\ny = 0|x = 0\ny = 0")
    // The second 0 of the code, and the second 0 of the output.
    try await select("figure pre", from: 10, to: 11)
    let inCode = try await comment("cells.ipynb", quote: "0", body: "The second zero of the code.")
    XCTAssertEqual(inCode.lines, lines(9))
    try await select("article > pre", from: 2, to: 3)
    let inOutput = try await comment("cells.ipynb", quote: "0", body: "The second zero of the output.")
    XCTAssertEqual(inOutput.lines, lines(14))
    try await select("h1", from: 0, to: 5)
    let heading = try await comment("cells.ipynb", quote: "Zeros", body: "The heading.")
    XCTAssertEqual(heading.lines, lines(3))
  }

  // MARK: Part 2: a table or notebook opens in Source for a comment only its text holds

  /// A comment made in text view across two cells, as before Task 116 every table comment was.
  private func commentInSource(_ path: String, _ quote: String, body: String) async throws -> ReaderComment {
    renderer.setShowsSource(true)
    try await waitUntil(seconds: 10, failing: "the source is drawn") { renderer.displayedDocument?.kind == .text && comments.isAvailable }
    let text = try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    let offset = (text as NSString).range(of: quote).location
    try await select("article > pre", from: offset, to: offset + (quote as NSString).length)
    let made = try await comment(path, quote: quote, body: body)
    XCTAssertEqual(made.view, .source)
    renderer.setShowsSource(false)
    try await waitUntil(seconds: 10, failing: "the rendered page is back") { renderer.displayedDocument?.kind != .text }
    return made
  }

  func testATableWithACommentOnlyItsTextHoldsOpensInSource() async throws {
    let csv = "name,count\nalpha,1\nbeta,2\n"
    try await start(["rows.csv": csv, "plain.csv": "a,b\n1,2\n"])
    try await open("rows.csv")
    let made = try await commentInSource("rows.csv", "alpha,1", body: "Across two cells.")
    XCTAssertEqual(made.lines, lines(2))
    try await waitUntil(seconds: 10, failing: "in Rendered it reads Passage changed") { comments.entries.first?.placement == .changed }

    try await open("plain.csv")
    XCTAssertFalse(renderer.showsSource)
    let kinds = try await open("rows.csv")
    XCTAssertEqual(kinds, [.text], "the first page drawn is the text: no rendered page before it")
    XCTAssertTrue(renderer.showsSource)
    XCTAssertEqual(renderer.displayedDocument?.rendersStructured, true, "the switch is there, on Source")
    XCTAssertEqual(comments.entries.map(\.placement), [.found])
    XCTAssertEqual(comments.lines(of: made.id), lines(2))
    let marked = try await renderer.webView.evaluateJavaScript("CSS.highlights.get('reader-comment')?.size ?? 0",
                                                              in: nil, contentWorld: .defaultClient) as? Int
    XCTAssertEqual(marked, 1)

    // Another file opens in the view chosen before.
    try await open("plain.csv")
    XCTAssertFalse(renderer.showsSource)
    XCTAssertEqual(renderer.displayedDocument?.kind, .markdown(positioned: "a,b\n1,2\n"))

    // Rendered by hand stays Rendered, through a refresh, and the comment reads Passage changed there.
    try await open("rows.csv")
    XCTAssertTrue(renderer.showsSource)
    renderer.setShowsSource(false)
    try await waitUntil(seconds: 10, failing: "the rendered page is drawn") {
      renderer.displayedDocument?.kind == .markdown(positioned: csv) && comments.entries.first?.placement == .changed
    }
    try Data((csv + "gamma,3\n").utf8).write(to: root.appendingPathComponent("rows.csv"))
    await renderer.refresh()
    try await waitUntil(seconds: 10, failing: "the changed table is drawn") {
      renderer.displayedDocument?.kind == .markdown(positioned: csv + "gamma,3\n")
    }
    try await Task.sleep(for: .milliseconds(300))
    XCTAssertFalse(renderer.showsSource)

    // Resolved, it changes nothing: the table opens rendered.
    let resolved = await comments.resolve(made.id)
    XCTAssertTrue(resolved)
    try await open("plain.csv")
    let after = try await open("rows.csv")
    XCTAssertFalse(after.contains(.text))
    XCTAssertFalse(renderer.showsSource)
  }

  func testATableWhoseCommentsTheRenderedPageHoldsOpensRendered() async throws {
    let csv = "name,count\nalpha,1\nbeta,2\n"
    try await start(["rows.csv": csv, "plain.csv": "a,b\n1,2\n"])
    try await open("rows.csv")
    try await select("td", index: 2, from: 0, to: 4)
    _ = try await comment("rows.csv", quote: "beta", body: "Made on the rendered page.")
    // Made in Source on one cell's words: the rendered page finds them too.
    _ = try await commentInSource("rows.csv", "alpha", body: "One word, in Source.")
    // A passage that is in neither view changes nothing either.
    var file = try CommentsFile(data: Data(contentsOf: root.appendingPathComponent(CommentsFile.path(for: "rows.csv"))))
    try file.apply(.add(ReaderComment(body: "Gone.", quote: CommentQuote(exact: "delta,4"), lines: lines(4), view: .source)))
    try file.encoded().write(to: root.appendingPathComponent(CommentsFile.path(for: "rows.csv")))
    try await open("plain.csv")
    let kinds = try await open("rows.csv")
    XCTAssertEqual(kinds, [.markdown(positioned: csv)])
    XCTAssertFalse(renderer.showsSource)
    XCTAssertEqual(comments.entries.map(\.placement), [.found, .found, .changed])
  }

  func testANotebookWithACommentOnItsJSONOpensInSource() async throws {
    try await start(["cells.ipynb": Self.notebook, "plain.csv": "a,b\n1,2\n"])
    try await open("cells.ipynb")
    let made = try await commentInSource("cells.ipynb", #""x = 0\n","#, body: "On the JSON.")
    XCTAssertEqual(made.lines, lines(8))
    try await open("plain.csv")
    let kinds = try await open("cells.ipynb")
    XCTAssertEqual(kinds, [.text])
    XCTAssertEqual(comments.entries.map(\.placement), [.found])
    XCTAssertEqual(comments.lines(of: made.id), lines(8))
  }

  /// Markdown and HTML are not touched by the rule, and a table with no comments file is not held back.
  func testMarkdownAndATableWithoutCommentsOpenAsBefore() async throws {
    try await start(["notes.md": "Some **bold** words.\n", "plain.csv": "a,b\n1,2\n"])
    try await open("notes.md")
    _ = try await commentInSource("notes.md", "**bold**", body: "Marks only Source shows.")
    try await open("plain.csv")
    comments.openingWait = .seconds(120)
    let started = ContinuousClock.now
    let kinds = try await open("notes.md")
    XCTAssertFalse(kinds.contains(.text), "Markdown opens rendered as before")
    XCTAssertEqual(comments.entries.map(\.placement), [.changed])
    try await open("plain.csv")
    // Half the wait it must not sit out: the bound tells the two apart, however slow the machine.
    XCTAssertLessThan(ContinuousClock.now - started, .seconds(60), "no wait for a file with no comments file")
  }

  // MARK: Through the host fixture

  func testAHostTableWithACommentOnlyItsTextHoldsOpensInSource() async throws {
    QuietWindow.prepareTestProcess()
    let folder = try makeSearchLibrary(self, [:])
    let csv = "name,count\nalpha,1\nbeta,2\n"
    let comment = ReaderComment(body: "Across two cells.", quote: CommentQuote(exact: "alpha,1", prefix: "name,count ", suffix: " beta,2 "),
                                lines: lines(2), view: .source, position: CommentPosition(start: 11, end: 18))
    let peer = TablePeer(csv: csv, comment: comment)
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: peer.host, cacheRoot: folder.appendingPathComponent("cache"))
    let composition = ReaderComposition(preferencesURL: folder.appendingPathComponent("prefs.json"), remoteSession: SessionDoubles(client))
    let (store, _) = try await openSearchStore(self, folder, composition: composition)
    await store.openRemote(RemoteSearchTests.source, path: "/docs")
    try await waitUntil(seconds: 10, failing: "the host folder opens") { store.remoteFolders?.reviewLibrary != nil && !store.scans.isScanning }
    let library = try XCTUnwrap(store.remoteFolders?.reviewLibrary)
    let renderer = store.documentRenderer, comments = composition.comments
    let window = QuietWindow(size: NSSize(width: 900, height: 700), styleMask: [.titled])
    window.contentView = renderer.webView
    defer { window.contentView = nil }
    func open(_ name: String) async throws -> [CommentPageKind] {
      let photo = try XCTUnwrap(store.visiblePhotos.first { $0.name == name }, "\(store.visiblePhotos.map(\.name))")
      var kinds: [CommentPageKind] = []
      let path = store.documentPath(photo)
      let watch = renderer.$displayedDocument.sink { if let page = $0, page.path == path { kinds.append(page.kind) } }
      defer { watch.cancel() }
      store.showFile(photo)
      let location = try XCTUnwrap(store.documentLocation)
      comments.setTarget(.init(library: library, path: path, modified: photo.modifiedAt))
      store.previews.showDocument(photo, path: path, location: location)
      try await waitUntil(seconds: 10, failing: "\(name) is drawn: \(renderer.error ?? "")") { renderer.isShowing(path: path, location: location) }
      let count = name == "rows.csv" ? 1 : 0
      try await waitUntil(seconds: 10, failing: "\(name) is ready for comments") {
        comments.isAvailable && comments.entries.count == count && !comments.entries.contains { $0.placement == .pending }
      }
      return kinds
    }
    let kinds = try await open("rows.csv")
    XCTAssertEqual(kinds, [.text])
    XCTAssertTrue(renderer.showsSource)
    XCTAssertEqual(comments.entries.map(\.placement), [.found])
    XCTAssertEqual(comments.lines(of: comment.id), lines(2))
    _ = try await open("plain.csv")
    XCTAssertFalse(renderer.showsSource, "the next file opens in the view chosen before")
    let reads = await peer.reads
    XCTAssertGreaterThanOrEqual(reads, 2)
  }

  // MARK: Pictures

  /// Off-screen pictures, light and dark, of a table opened in Source with its comment marked, and of a rendered table
  /// with a new comment marked on a repeated value. Taken only with `READER_SNAPSHOT_DIR`.
  func testPictureCommentsOnATable() async throws {
    guard let path = ProcessInfo.processInfo.environment["READER_SNAPSHOT_DIR"], !path.isEmpty else {
      throw XCTSkip("Set READER_SNAPSHOT_DIR to picture comments on a table.")
    }
    let directory = URL(fileURLWithPath: path, isDirectory: true).appendingPathComponent("structured-comments")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try await start(["rows.csv": "name,count\nalpha,1\nbeta,2\n", "zeros.csv": "n,flag\n0,True\n0,True\n0,True\n",
                     "plain.csv": "a,b\n1,2\n"])
    try await open("rows.csv")
    _ = try await commentInSource("rows.csv", "alpha,1", body: "Across two cells.")
    try await open("zeros.csv")
    try await select("td", index: 4, from: 0, to: 1)
    _ = try await comment("zeros.csv", quote: "0", body: "The last zero.")
    func record(_ name: String) async throws {
      try await Task.sleep(for: .milliseconds(300))
      let picture: NSImage? = await withCheckedContinuation { done in
        renderer.webView.takeSnapshot(with: nil) { image, _ in done.resume(returning: image) }
      }
      let image = try XCTUnwrap(picture)
      let bitmap = try XCTUnwrap(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
      try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: directory.appendingPathComponent(name + ".png"))
    }
    for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      window.appearance = NSAppearance(named: appearance)
      try await open("plain.csv")
      try await open("rows.csv")
      XCTAssertTrue(renderer.showsSource)
      try await record("source-comment-\(suffix)")
      try await open("zeros.csv")
      XCTAssertFalse(renderer.showsSource)
      try await record("repeated-value-comment-\(suffix)")
    }
  }
}

/// A host with one folder holding a table, a second table, and a comments file for the first.
private actor TablePeer {
  let csv: String
  let grant = UUID()
  var file: CommentsFile
  var reads = 0
  init(csv: String, comment: ReaderComment) {
    self.csv = csv
    var file = CommentsFile(document: CommentDocumentFacts(name: "rows.csv"))
    try? file.apply(.add(comment))
    self.file = file
  }
  nonisolated var host: RemoteHost {
    HostDoubleSet(catalog: CatalogDouble(catalog: {
      .fixture([RemoteSearchTests.source], locations: [HostLocation(id: "docs", source: RemoteSearchTests.source, path: "/docs")])
    }), browsing: BrowsingDouble(list: { _, path, openLibrary, _ in await self.list(path, openLibrary) }, stats: { _, paths in await self.stats(paths) }), transfers: TransferDouble(fetch: { _, name, _, directory, _ in
      let url = directory.appendingPathComponent(name)
      try Data((name.hasPrefix("plain") ? "a,b\n1,2\n" : self.csv).utf8).write(to: url)
      return url
    }), review: ReviewDouble(comments: { try await self.comments($0, $1, $2, $3) }))
  }
  private var entries: [HostEntry] {
    [HostEntry(name: "rows.csv", path: "/docs/rows.csv", directory: false, size: Int64(csv.utf8.count), modified: "2026-12-01T12:00:00Z",
               fingerprint: "rows"),
     HostEntry(name: "plain.csv", path: "/docs/plain.csv", directory: false, size: 8, modified: "2026-12-01T12:00:00Z", fingerprint: "plain")]
  }
  private func list(_ path: String, _ openLibrary: Bool) -> HostListing {
    HostListing(id: UUID(), entries: entries, libraryID: openLibrary ? grant : nil)
  }
  private func stats(_ paths: [String]) -> [HostEntry] { entries.filter { paths.contains($0.path) } }
  private func comments(_ library: UUID, _ document: String, _ text: String?, _ expected: String?) throws -> HostComments {
    var reply = HostComments()
    guard text == nil else { throw HostError("No save expected.") }
    reads += 1
    if document == "/docs/rows.csv" {
      reply.text = String(decoding: try file.encoded(), as: UTF8.self)
      reply.fingerprint = String(repeating: "1", count: 64)
    }
    return reply
  }
}
