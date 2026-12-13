#if os(macOS)
import Combine
import DocumentReview
import Foundation
import ReaderCore
import Testing
import WebKit
@testable import MobileCore

/// Comments on a rendered table or notebook in the mobile app (review of Task 116, finding C): a new comment records
/// the file line of its cell, line of code or line of output, as in RelayBar; and a table or notebook with an open
/// comment only its text holds opens as text. The page is a hidden web view with the reader's scripts, outside any
/// window; the comments go to the in-process demo host.
@MainActor struct StructuredCommentTests {
  private func document(_ path: String, _ text: String) async throws -> ReadDocument {
    let format: Format = path.hasSuffix(".ipynb") ? .notebook : .table
    let data = Data(text.utf8)
    return try await format.render(path: path, file: CachedFile(stamp: FileStamp(size: UInt64(data.count), modified: 1, directory: false),
                                                                data: data, date: Date()))
  }

  /// The rendered page, ready for comments on `files`.
  private func page(_ doc: ReadDocument, files: DemoHost) async throws -> (HTMLPreview, ReaderComments) {
    let model = ReaderComments()
    let preview = try await HTMLPreview(path: doc.path, html: try #require(doc.html), files: nil, scripts: false, internet: false,
                                        comments: model)
    var ready = false
    model.connect(files)
    preview.onReady = { web in await model.pageReady(web, document: doc, literal: false); ready = true }
    try await preview.load()
    let deadline = SuspendingClock.now + .seconds(10)
    while !ready {
      guard .now < deadline else { throw URLError(.timedOut) }
      try await Task.sleep(for: .milliseconds(20))
    }
    return (preview, model)
  }

  /// Selects characters `from..<to` of the `index`th shown element `selector` matches, and comments it.
  private func comment(_ preview: HTMLPreview, _ model: ReaderComments, _ selector: String, index: Int = 0, from: Int, to: Int,
                       quote: String, files: DemoHost, path: String) async throws -> ReaderComment {
    let deadline = SuspendingClock.now + .seconds(10)
    // The last passage's selection goes first, so a passage with the same words is reported anew.
    while model.selection != nil {
      _ = try? await preview.web.callAsyncJavaScript(
        "getSelection().removeAllRanges(); document.dispatchEvent(new Event('contextmenu'));", in: nil, contentWorld: .defaultClient)
      guard .now < deadline else { throw URLError(.timedOut) }
      try await Task.sleep(for: .milliseconds(80))
    }
    while model.selection?.quote.exact != quote {
      _ = try? await preview.web.callAsyncJavaScript("""
        const shown = Array.from(document.querySelectorAll(selector)).filter(e => !(e.closest('pre')
          && getComputedStyle(e.closest('pre')).display === 'none'));
        const root = shown[index];
        const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
        const range = document.createRange(); let seen = 0, started = false;
        for (let node = walker.nextNode(); node; node = walker.nextNode()) {
          const end = seen + node.length;
          if (!started && from < end) { range.setStart(node, from - seen); started = true; }
          if (started && to <= end) { range.setEnd(node, to - seen); break; }
          seen = end;
        }
        getSelection().removeAllRanges(); getSelection().addRange(range);
        document.dispatchEvent(new Event('contextmenu'));
        """, arguments: ["selector": selector, "index": index, "from": from, "to": to], in: nil, contentWorld: .defaultClient)
      guard .now < deadline else { throw URLError(.timedOut) }
      try await Task.sleep(for: .milliseconds(80))
    }
    model.begin()
    let body = "Note \(UUID())"
    #expect(await model.add(body))
    return try #require(try await files.comments(for: path)?.comments.first { $0.body == body })
  }

  @Test func aCommentOnARenderedTableRecordsTheLineOfItsCell() async throws {
    let demo = try DemoHost()
    let path = "/made-up/rows.csv"
    let doc = try await document(path, "n,flag\n0,True\n0,True\n0,True\n\"a\nb\nc\",x\n")
    #expect(doc.positionedSource == doc.source)
    let (preview, model) = try await page(doc, files: demo)
    let last = try await comment(preview, model, "td", index: 4, from: 0, to: 1, quote: "0", files: demo, path: path)
    #expect(last.lines == CommentLineRange(start: 4, end: 4))
    let across = try await comment(preview, model, "tr", index: 2, from: 0, to: 5, quote: "0 True", files: demo, path: path)
    #expect(across.lines == CommentLineRange(start: 3, end: 3))
    let inside = try await comment(preview, model, "td", index: 6, from: 2, to: 3, quote: "b", files: demo, path: path)
    #expect(inside.lines == CommentLineRange(start: 6, end: 6))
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

  @Test func aCommentOnARenderedNotebookRecordsTheLineOfItsCodeOrOutput() async throws {
    let demo = try DemoHost()
    let path = "/made-up/cells.ipynb"
    let doc = try await document(path, Self.notebook)
    let (preview, model) = try await page(doc, files: demo)
    let code = try await comment(preview, model, "figure pre", from: 10, to: 11, quote: "0", files: demo, path: path)
    #expect(code.lines == CommentLineRange(start: 9, end: 9))
    let output = try await comment(preview, model, "article > pre", from: 2, to: 3, quote: "0", files: demo, path: path)
    #expect(output.lines == CommentLineRange(start: 14, end: 14))
  }

  @Test func aTableOrNotebookWithACommentOnlyItsTextHoldsOpensAsText() async throws {
    let demo = try DemoHost()
    let csv = "name,count\nalpha,1\nbeta,2\n"
    let rows = try await document("/made-up/rows.csv", csv)
    func add(_ comment: ReaderComment, to path: String) async throws {
      _ = try await demo.apply(.add(comment), for: path, facts: CommentDocumentFacts(name: (path as NSString).lastPathComponent), lines: [:])
    }
    #expect(!(await opensAsText(rows, files: demo)), "no comments: rendered")
    let across = ReaderComment(id: "across", body: "Across two cells.", quote: CommentQuote(exact: "alpha,1", prefix: "name,count ", suffix: " beta,2 "),
                               lines: CommentLineRange(start: 2, end: 2), view: .source, position: CommentPosition(start: 11, end: 18))
    try await add(across, to: rows.path)
    #expect(await opensAsText(rows, files: demo))
    _ = try await demo.apply(.setStatus(id: "across", .resolved), for: rows.path, facts: CommentDocumentFacts(name: "rows.csv"), lines: [:])
    #expect(!(await opensAsText(rows, files: demo)), "resolved: rendered")
    try await add(ReaderComment(body: "One cell.", quote: CommentQuote(exact: "beta", prefix: "name count alpha 1 ", suffix: " 2"),
                                view: .rendered), to: rows.path)
    #expect(!(await opensAsText(rows, files: demo)), "found on the rendered page: rendered")

    let cells = try await document("/made-up/cells.ipynb", Self.notebook)
    try await add(ReaderComment(body: "On the JSON.", quote: CommentQuote(exact: #""x = 0\n","#), lines: CommentLineRange(start: 8, end: 8),
                                view: .source), to: cells.path)
    #expect(await opensAsText(cells, files: demo))
    // A Markdown file is not touched by the rule.
    let notes = try await Format.markdown.render(path: "/made-up/notes.md", file: CachedFile(
      stamp: FileStamp(size: 10, modified: 1, directory: false), data: Data("Some **bold** words.\n".utf8), date: Date()))
    try await add(ReaderComment(body: "Marks.", quote: CommentQuote(exact: "**bold**"), view: .source), to: notes.path)
    #expect(!(await opensAsText(notes, files: demo)))
  }

  @Test func switchingOffCancelsPendingAttachmentAndClearsReadFailures() async throws {
    let doc = try await document("/rows.csv", "name,value\na,1")
    let review = FailingReview()
    let comments = ReaderComments()
    let web = WKWebView()
    let access = ReviewAccess(review)
    comments.connect(access)
    await comments.pageReady(web, document: doc, literal: false)
    #expect(comments.unreadable && comments.hasNotice)
    comments.connect(nil)
    #expect(!comments.unreadable && !comments.hasNotice)

    comments.connect(access)
    let pending = try #require(comments.reattach)
    comments.connect(nil)
    await pending.value
    await comments.refresh()
    #expect(await review.reads == 1)
    #expect(comments.connected == nil && !comments.hasNotice)
    withExtendedLifetime(web) {}
  }

  @Test func connectRecoversAfterToggleAndSkipsDuplicatePublishes() async throws {
    let demo = try DemoHost()
    let doc = try await Format.markdown.render(
      path: "/made-up/toggle.md",
      file: CachedFile(stamp: FileStamp(size: 18, modified: 1, directory: false),
                       data: Data("Alpha beta gamma.\n".utf8), date: Date()))
    _ = try await demo.apply(.add(ReaderComment(body: "Keep me.", quote: CommentQuote(exact: "beta"), view: .rendered)),
                             for: doc.path, facts: CommentDocumentFacts(name: "toggle.md"), lines: [:])
    let comments = ReaderComments()
    let web = WKWebView()
    await comments.pageReady(web, document: doc, literal: false)
    #expect(comments.entries.isEmpty)

    var publishes = 0
    let sub = comments.objectWillChange.sink { publishes += 1 }
    defer { sub.cancel() }

    comments.connect(nil)
    comments.connect(nil)
    #expect(publishes == 0)

    let access1 = ReviewAccess(demo)
    comments.connect(access1)
    let until1 = ContinuousClock.now + .seconds(5)
    while comments.entries.isEmpty, ContinuousClock.now < until1 { try await Task.sleep(for: .milliseconds(10)) }
    #expect(comments.entries.map(\.body) == ["Keep me."])
    let saved = await comments.save(.add(ReaderComment(body: "Added.", quote: CommentQuote(exact: "gamma"), view: .rendered)))
    #expect(saved)
    #expect(comments.entries.count == 2)

    let afterSave = publishes
    comments.connect(access1)
    comments.connect(access1)
    #expect(publishes == afterSave)

    comments.connect(nil)
    #expect(comments.entries.isEmpty)
    let afterOff = publishes
    comments.connect(nil)
    #expect(publishes == afterOff)

    let access2 = ReviewAccess(demo)
    comments.connect(access2)
    let until2 = ContinuousClock.now + .seconds(5)
    while comments.entries.count < 2, ContinuousClock.now < until2 { try await Task.sleep(for: .milliseconds(10)) }
    #expect(comments.entries.map(\.body) == ["Keep me.", "Added."])
  }
}

private actor FailingReview: ReviewFiles {
    private(set) var reads = 0
    func comments(for path: String) async throws -> CommentsFile? {
        reads += 1
        throw CommentsError.unreadable
    }
    func apply(_ change: CommentChange, for path: String, facts: CommentDocumentFacts, lines: [String: CommentLineRange]) async throws -> CommentsFile {
        throw CommentsError.unreadable
    }
}
#endif

/// Whether `document` opens as text for its comments in `files`, as the reader screen asks the Comments tool.
@MainActor private func opensAsText(_ document: ReadDocument, files: DemoHost) async -> Bool {
  guard document.rendersStructured else { return false }
  let comments = ReaderComments()
  comments.connect(files)
  comments.show(ViewerFile(id: document.path, name: "", kind: .file, place: .host(source: "", path: document.path), size: 0,
                           modified: nil, stamp: ""))
  guard let wish = comments.opening() else { return false }
  return await wish(document.file.data, (document.path as NSString).pathExtension, document.source)
}
