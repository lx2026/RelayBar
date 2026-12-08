import DocumentReview
import AppKit
import WebKit
import XCTest
@testable import ReaderKit

/// How often the passage a comment marks is the passage that was selected, and the check that it always is.
///
/// Off screen, it loads documents in the real renderer, selects many ranges the way a person's selection reaches the
/// page (a DOM selection in the reader's own script world), lets the reader's script report each one, passes the report
/// through the same path a saved comment takes (the page report, the line mapper, the comments file written and read
/// again), finds each quote again with the script's `locate`, and compares the marked range with the selected one by
/// text position. It then repeats the finding after a reload, after switching Rendered to Source and back, and after
/// edits to the file on disk.
///
/// The whole measurement takes a few minutes and prints a report, so it runs only when asked:
/// `READER_COMMENT_ACCURACY=1 swift test --package-path Apps/RelayBar --filter CommentAccuracyTests`
/// (`READER_COMMENT_ACCURACY_REPORT=<file>` also writes the report there). It asserts that no usable selection is
/// missed in any document or view, and the outcome of each edit to the file on disk. A few selections of each kind
/// that was once missed run every time (`testEachKindOfFormerMissIsMarkedWhereItWasSelected`).
@MainActor
final class CommentAccuracyTests: XCTestCase {
  // MARK: Fixtures

  private struct Target {
    let text: String
    /// Which occurrence of `text` it is among those visible on the rendered page, and among those in the file.
    let page: Int
    let file: Int
  }

  private struct Fixture {
    let name: String
    let text: String
    let hasSource: Bool
    let targets: [Target]
    /// The file with these paragraphs added before its first block.
    let prepend: (String, [String]) -> String
  }

  private static func markdownPrepend(_ text: String, _ blocks: [String]) -> String {
    let added = blocks.joined(separator: "\n\n") + "\n\n"
    guard text.hasPrefix("---\n"), let close = text.range(of: "\n---\n", range: text.index(text.startIndex, offsetBy: 3)..<text.endIndex)
    else { return added + text }
    let rest = String(text[close.upperBound...].drop { $0 == "\n" })
    return String(text[..<close.upperBound]) + "\n" + added + rest
  }

  private static let prose = """
  ---
  title: Quarterly review
  owner: Finance
  ---

  # Quarterly review

  Sales were flat in the first half. In the third quarter revenue grew 40% year over year, and **margins improved** across the *northern region*.

  ## Plan

  1. Open the **new** accounts
  2. Close the `legacy` accounts and archive the old ones
     - keep the audit trail
     - tell the *regional* managers

  - Alpha team ships the parser
  - Beta team ships the renderer
  - Gamma team reviews [the plan](https://example.org/plan) before launch

  > Quoted words from the board: the numbers are fine, the story is not.

  Closing paragraph with some `inline code`, a line break\\
  and a second line after the break, then the phrase the quick brown fox twice: the quick brown fox.

  ### Notes

  The word fox appears here. The word fox appears again. Another fox, and one more fox.

  """

  private static let table = """
  # Figures

  | Region | Q1 | Q2 | Notes |
  | --- | --- | --- | --- |
  | North | 120 | 130 | steady growth |
  | South | 90 | 95 | steady growth |
  | East | 70 | 85 | new stores opened |
  | West | 60 | 55 | steady decline |

  Text after the table with steady growth mentioned again.

  """

  private static let code = #"""
  # Code

  Call `render(page)` before `save(page)`.

  ```swift
  func render(_ page: Page) -> String {
    let title = page.title
    return "<h1>\(title)</h1>"
  }
  ```

  Then the text between blocks.

  ```python
  def render(page):
      title = page.title
      return "<h1>" + title + "</h1>"
  ```

  After the code, the title is read again: page.title

  """#

  private static let maths = #"""
  # Maths

  The area is $A = \pi r^2$ and the volume is $V = \frac{4}{3}\pi r^3$ for a sphere.

  $$
  \int_0^1 x^2 \, dx = \frac{1}{3}
  $$

  After the display formula, the result stands: one third. Then $x_1 + x_2$ closes the paragraph with words after.

  """#

  private static let chinese = """
  # 季度报告

  第一季度销售持平，第二季度收入增长百分之四十。管理层认为利润率有所改善。

  销售持平。上半年销售持平，下半年销售持平。

  本季度的重点是客户。本季度的重点是产品。本季度的重点是客户。

  English words mixed in 季度报告 with 中文 and numbers 2026 年。

  """

  /// Chinese paragraphs indented with the ideographic space, as they usually are.
  private static let indented = """
  # 报告

  　　第一段首行缩进，销售持平。
  　　第二段接着写，销售持平。

  　　第三段首行缩进，销售持平。

  """

  private static let repeats: String = {
    let phrase = "the same phrase"
    var text = "# Repeats\n\n"
    text += "Para A: " + [String](repeating: phrase, count: 20).joined(separator: ", ") + " end.\n\n"
    text += "Para B: " + (1...20).map { "\(phrase) \($0)" }.joined(separator: "; ") + ".\n\n"
    text += (1...20).map { "- Item \($0) says \(phrase) again.\n" }.joined() + "\n"
    text += (1...20).map { "Block \($0) says \(phrase) here.\n\n" }.joined()
    return text
  }()

  /// Several thousand lines: 4,000 paragraphs from a small vocabulary, a phrase every 25th paragraph.
  private static let long: String = {
    let vocabulary = ["the", "service", "level", "of", "a", "report", "and", "review", "plan", "with", "team", "release", "to", "customer",
                      "owner", "budget", "risk", "scope", "in", "for", "quarter", "metric", "latency", "error", "rate", "is", "on", "track"]
    var state: UInt64 = 12_345
    func next(_ bound: Int) -> Int {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return Int((state >> 33) % UInt64(bound))
    }
    var text = "# Long document\n\n"
    for index in 0..<4_000 {
      var words = (0..<(10 + next(8))).map { _ in vocabulary[next(vocabulary.count)] }
      if index % 25 == 0 { words.insert(contentsOf: ["service", "level", "objective"], at: next(words.count)) }
      text += "Paragraph \(index): " + words.joined(separator: " ") + ".\n\n"
    }
    return text
  }()

  private static let page = """
  <!doctype html>
  <html><head><meta charset="utf-8"><title>The quick brown fox page</title>
  <style>
   body { font: 16px sans-serif; margin: 2em }
   .cols { column-count: 2; column-gap: 2em }
   .hidden { display: none }
   .note::before { content: "Note: " }
   .shy { visibility: hidden }
  </style>
  <style>/* The quick brown fox jumps over the lazy dog */</style></head>
  <body>
  <h1>Layout page</h1>
  <div class="cols"><p>The quick brown fox jumps over the lazy dog. The quick brown fox again.</p>
  <p>Second column paragraph with the quick brown fox and more words to fill the column so it wraps over the page edge.</p>
  <p>Third paragraph, short.</p><p>Fourth paragraph about a lazy dog and a quick fox, long enough to wrap in the narrow column.</p></div>
  <div class="hidden">The quick brown fox jumps over the lazy dog.</div>
  <p>line one<br>line two<br>line three with the quick brown fox</p>
  <p><em>open</em> <b>the</b> page and <i>nested <u>deep <b>inline</b></u> text</i> end</p>
  <ul><li>First item the quick brown fox</li><li>Second item</li><li>Third item with <a href="#">a link</a> inside</li></ul>
  <pre>preformatted   text
    with   spacing
  the quick brown fox</pre>
  <script>var sentence = "The quick brown fox jumps over the lazy dog";</script>
  <p class="note">Styled note text the quick brown fox.</p>
  <p class="shy">The quick brown fox hidden by visibility.</p>
  <table><tr><th>Name</th><th>Value</th></tr><tr><td>alpha</td><td>one two</td></tr><tr><td>beta</td><td>three four</td></tr></table>
  </body></html>
  """

  private static let json = """
  {
    "name": "Quarterly review",
    "region": "northern region",
    "figures": [120, 130, 140],
    "notes": ["steady growth", "steady growth", "new stores opened"],
    "nested": { "label": "the same label", "again": "the same label" }
  }
  """

  private static let meeting = "Meeting notes\n\nAttendees: Ana, Bo, Chen\nDate:\t2026-12-08 (a tab before this)\n\n"
    + "* The launch moves to Friday.\n* The launch moves to Friday, pending review.\n  Indented line with   several    spaces inside it.\n"
    + "Non\u{00A0}breaking space here: a\u{00A0}b and a thin space: a\u{2009}b and a wide space: a\u{3000}b.\n"
    + "Emoji line \u{1F642} with the launch \u{1F680} and text after the rocket.\n"
    + "Caf\u{00E9} cr\u{00E8}me br\u{00FB}l\u{00E9}e and cafe\u{0301} with a combining accent.\n\nLast line: the launch is final.\n"

  private static let fixtures: [Fixture] = [
    Fixture(name: "prose.md", text: prose, hasSource: true,
            targets: [Target(text: "revenue grew 40% year over year", page: 0, file: 0), Target(text: "Beta team ships the renderer", page: 0, file: 0),
                      Target(text: "the quick brown fox", page: 1, file: 1)], prepend: markdownPrepend),
    Fixture(name: "table.md", text: table, hasSource: true,
            targets: [Target(text: "new stores opened", page: 0, file: 0), Target(text: "steady growth", page: 1, file: 1)], prepend: markdownPrepend),
    Fixture(name: "code.md", text: code, hasSource: true,
            targets: [Target(text: "let title = page.title", page: 0, file: 0), Target(text: "the title is read again", page: 0, file: 0)],
            prepend: markdownPrepend),
    Fixture(name: "maths.md", text: maths, hasSource: true,
            targets: [Target(text: "the result stands: one third", page: 0, file: 0)], prepend: markdownPrepend),
    Fixture(name: "chinese.md", text: chinese, hasSource: true,
            targets: [Target(text: "销售持平", page: 3, file: 3), Target(text: "本季度的重点是客户", page: 1, file: 1)], prepend: markdownPrepend),
    Fixture(name: "indented.md", text: indented, hasSource: true,
            targets: [Target(text: "销售持平", page: 2, file: 2)], prepend: markdownPrepend),
    Fixture(name: "repeats.md", text: repeats, hasSource: true,
            targets: [Target(text: "the same phrase", page: 0, file: 0), Target(text: "the same phrase", page: 9, file: 9),
                      Target(text: "the same phrase", page: 19, file: 19), Target(text: "the same phrase", page: 30, file: 30),
                      Target(text: "the same phrase", page: 45, file: 45)], prepend: markdownPrepend),
    Fixture(name: "long.md", text: long, hasSource: true,
            targets: [Target(text: "service level objective", page: 4, file: 4), Target(text: "Paragraph 3000:", page: 0, file: 0)],
            prepend: markdownPrepend),
    Fixture(name: "page.html", text: page, hasSource: true,
            targets: [Target(text: "The quick brown fox jumps over the lazy dog", page: 0, file: 1), Target(text: "Second item", page: 0, file: 0),
                      Target(text: "line two", page: 0, file: 0)],
            prepend: { text, blocks in
              text.replacingOccurrences(of: "<body>", with: "<body>\n" + blocks.map { "<p>\($0)</p>" }.joined(separator: "\n") + "\n")
            }),
    Fixture(name: "data.json", text: json, hasSource: false,
            targets: [Target(text: "steady growth", page: 1, file: 1), Target(text: "new stores opened", page: 0, file: 0)],
            prepend: { text, blocks in
              text.replacingOccurrences(of: "{", with: "{" + blocks.enumerated().map { "\"added\($0.offset)\": \"\($0.element)\"," }.joined(), options: [], range: text.startIndex..<text.index(after: text.startIndex))
            }),
    Fixture(name: "notes.txt", text: meeting, hasSource: false,
            targets: [Target(text: "The launch moves to Friday", page: 1, file: 1), Target(text: "text after the rocket", page: 0, file: 0)],
            prepend: { text, blocks in blocks.joined(separator: "\n\n") + "\n\n" + text }),
  ]

  private static let kinds = ["word", "part", "inline", "cross", "multi", "ws", "block", "triple", "random"]
  private static let statuses = ["exact", "exactRects", "place", "length", "notfound"]
  private static let randomSelections = 300

  // MARK: Results

  private struct Row {
    let page: String
    let pass: String
    let kind: String
    let detail: String
    let status: String
    var cause = ""
  }

  private struct Example {
    let page: String
    let pass: String
    let detail: String
    let selected: String
    let reported: String
    let marked: String
  }

  private var rows: [Row] = []
  private var examples: [String: [Example]] = [:]
  private var editLines: [String] = []
  /// Each edit case that did not end as stated: text added before, or the same phrase added earlier, leaves the mark
  /// on the original passage; a passage reworded or removed is listed as changed and nothing else is marked.
  private var editFailures: [String] = []
  private var remarks: [String] = []

  // MARK: Test

  func testCommentPassagesAreMarkedWhereTheyWereSelected() async throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["READER_COMMENT_ACCURACY"] == "1",
                      "A measurement: set READER_COMMENT_ACCURACY=1 to run it.")
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderCommentAccuracy-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    for fixture in Self.fixtures { try Data(fixture.text.utf8).write(to: root.appendingPathComponent(fixture.name)) }
    let session = Session(root: root)
    defer { session.close() }

    let only = ProcessInfo.processInfo.environment["READER_COMMENT_ACCURACY_ONLY"].map { Set($0.split(separator: ",").map(String.init)) }
    for fixture in Self.fixtures where only?.contains(fixture.name) ?? true {
      var variants = [false]
      if fixture.hasSource { variants.append(true) }
      for source in variants {
        let started = ContinuousClock.now
        // The page's process now and then goes away under the test (WebKit reports a view removed from its container):
        // that attempt is discarded and the document measured again in a new view.
        for attempt in 1...3 {
          let saved = (rows.count, editLines.count, examples, editFailures.count)
          // An attempt stopped during the edit cases may have left an edited file behind.
          if attempt > 1 { try session.write(fixture.text, to: fixture.name) }
          do { try await measure(fixture, source: source, in: session); break }
          catch is CancellationError { throw CancellationError() }
          catch {
            (rows, editLines, examples) = (Array(rows.prefix(saved.0)), Array(editLines.prefix(saved.1)), saved.2)
            editFailures = Array(editFailures.prefix(saved.3))
            remarks.append("\(fixture.name) \(source ? "source" : "rendered"): attempt \(attempt) stopped (\(String(describing: error).replacingOccurrences(of: "\n", with: " "))); measured again in a new view")
            session.rebuild()
            if attempt == 3 { throw error }
          }
        }
        print("measured \(fixture.name) \(source ? "source" : "rendered") in \(started.duration(to: .now))")
      }
    }
    let report = makeReport()
    print(report)
    if let path = ProcessInfo.processInfo.environment["READER_COMMENT_ACCURACY_REPORT"] {
      try report.write(toFile: path, atomically: true, encoding: .utf8)
    }
    XCTAssertFalse(rows.isEmpty)
    let misses = rows.filter { ["place", "length", "notfound"].contains($0.status) }
    for (key, group) in Dictionary(grouping: misses, by: { "\($0.page) · \($0.pass) · \($0.status)" }).sorted(by: { $0.key < $1.key }) {
      XCTFail("\(group.count) selections missed: \(key)")
    }
    XCTAssertEqual(misses.count, 0, "Every usable selection is marked where it was selected, in every document, view and pass")
    XCTAssertTrue(rows.allSatisfy { $0.status != "noReport" }, "Every real selection is reported")
    for failure in editFailures { XCTFail(failure) }
    XCTAssertFalse(editLines.isEmpty)
  }

  /// A few selections of each kind the measurement once found missed, on every test run: a word past its 500th
  /// occurrence, places whose surroundings are identical, U+3000 and thin spaces inside and at the edge of a passage, a
  /// selection ending inside an emoji, and the four edits to the file on disk.
  func testEachKindOfFormerMissIsMarkedWhereItWasSelected() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderCommentKinds-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    let many = "# Many\n\n" + (0..<620).map { "Line \($0) has the fox in it.\n\n" }.joined()
    let same = "# Same\n\nPara A: " + [String](repeating: "the same phrase", count: 20).joined(separator: ", ") + " end.\n"
    let spaces = "# Spaces\n\n\u{3000}\u{3000}第一段首行缩进，销售持平。\n\n\u{3000}\u{3000}第二段首行缩进，销售持平。\n\n"
      + "Thin a\u{2009}b and wide a\u{3000}b here.\n\nEmoji \u{1F642} with the launch \u{1F680} and text after the rocket.\n"
    let edits = "# Edits\n\nThe phrase the quick brown fox twice: the quick brown fox.\n\n" + same.dropFirst(8)
    let cases: [(String, String, [(text: String, nth: Int, endDelta: Int)])] = [
      ("many.md", many, [("fox", 0, 0), ("fox", 550, 0), ("fox", 619, 0), ("the fox", 510, 0)]),
      ("same.md", same, [("same", 6, 0), ("same", 9, 0), ("the same phrase", 12, 0), ("phrase, the", 10, 0)]),
      ("spaces.md", spaces, [("\u{3000}\u{3000}第一段", 0, 0), ("销售持平", 1, 0), ("a\u{2009}b", 0, 0), ("wide a\u{3000}b", 0, 0),
                             ("launch \u{1F680}", 0, -1), ("\u{1F642} with", 0, 0)]),
    ]
    for (name, text, _) in cases { try Data(text.utf8).write(to: root.appendingPathComponent(name)) }
    try Data(edits.utf8).write(to: root.appendingPathComponent("edits.md"))
    let session = Session(root: root)
    defer { session.close() }
    for (name, _, picks) in cases {
      for source in [false, true] {
        let renderer = session.renderer
        if source { try await session.load(name, path: name) { renderer.setShowsSource(true) } }
        else { try await session.load(name, path: name) { renderer.setShowsSource(false); renderer.show(path: name, location: .local(root)) } }
        let specs = try await session.dicts("""
          window.__acc.specs = picks.map(p => { const s = window.__acc.specFor(p.text, p.nth); if (s) s.e[1] += p.endDelta; return s; });
          return window.__acc.specs.map(s => ({ ok: !!s }));
          """, ["picks": picks.map { ["text": $0.text, "nth": $0.nth, "endDelta": $0.endDelta] }])
        XCTAssertTrue(specs.allSatisfy { $0["ok"] as? Bool == true }, "\(name): every passage is on the page")
        let reports = try await session.dicts("return window.__acc.reportAll()")
        let (mapper, page) = try session.mapper()
        var file = CommentsFile(document: CommentDocumentFacts(name: name))
        for (k, report) in reports.enumerated() {
          let body = try XCTUnwrap(report["body"] as? [String: Any], "\(name) \(picks[k].text) is reported")
          let selection = try XCTUnwrap(CommentPageReport.selection(body))
          XCTAssertNotNil(selection.position)
          try file.apply(.add(ReaderComment(id: "c\(k)", created: nil, body: "note", quote: selection.quote,
                                            lines: mapper.lines(for: selection.place, quote: selection.quote.exact), view: page.view,
                                            position: selection.position)))
        }
        let saved = try CommentsFile(data: file.encoded()).comments
        let anchors = saved.enumerated().map { k, comment in
          CommentPageReport.anchor(key: k, comment: comment, shown: page.view, hint: comment.lines.flatMap { mapper.pageLine(forFileLine: $0.start) })
        }
        let results = try await session.dicts("return window.__acc.compare(anchors)", ["anchors": anchors])
        for (k, result) in results.enumerated() {
          XCTAssertEqual(result["status"] as? String, "exact", "\(name) \(source ? "source" : "rendered") «\(picks[k].text)» \(picks[k].nth): "
                         + "selected \(result["selected"] ?? ""), marked \(result["marked"] ?? "")")
        }
      }
    }
    let fixture = Fixture(name: "edits.md", text: edits, hasSource: true,
                          targets: [Target(text: "the quick brown fox", page: 1, file: 1), Target(text: "the same phrase", page: 9, file: 9)],
                          prepend: Self.markdownPrepend)
    for source in [false, true] {
      let renderer = session.renderer
      if source { try await session.load("edits", path: fixture.name) { renderer.setShowsSource(true) } }
      else { try await session.load("edits", path: fixture.name) { renderer.setShowsSource(false); renderer.show(path: fixture.name, location: .local(root)) } }
      try await editCases(fixture, source: source, label: "edits.md \(source ? "source" : "rendered")", session: session)
    }
    XCTAssertEqual(editLines.count, 2 * 2 * Edit.allCases.count, editLines.joined(separator: "\n"))
    for failure in editFailures { XCTFail(failure) }
  }

  // MARK: Session

  @MainActor private final class Session {
    private(set) var renderer = DocumentRenderer()
    private var window: QuietWindow?
    let root: URL
    var edits = 0
    init(root: URL) { self.root = root; attach() }

    private func attach() {
      let window = QuietWindow(size: NSSize(width: 900, height: 700), styleMask: [.titled])
      window.contentView = renderer.webView
      window.orderInOffscreen()
      self.window = window
    }

    func close() { renderer.stop(); window?.contentView = nil; window = nil }

    func rebuild() { close(); renderer = DocumentRenderer(); attach() }

    func js(_ body: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
      try await renderer.webView.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: .defaultClient)
    }

    func dicts(_ body: String, _ arguments: [String: Any] = [:]) async throws -> [[String: Any]] {
      guard let value = try await js(body, arguments) as? [[String: Any]] else { XCTFail("No list came back from the page for: \(body.prefix(60))"); throw CancellationError() }
      return value
    }

    func ints(_ body: String, _ arguments: [String: Any] = [:]) async throws -> [Int] {
      guard let value = try await js(body, arguments) as? [Int] else { XCTFail("No numbers came back from the page"); throw CancellationError() }
      return value
    }

    func waitFor(_ what: String, seconds: Double = 90, _ condition: () async throws -> Bool) async throws {
      let deadline = ContinuousClock.now + .milliseconds(Int(seconds * 1_000))
      while try await !condition() {
        guard ContinuousClock.now < deadline else { XCTFail("Timed out waiting for \(what)"); throw CancellationError() }
        try await Task.sleep(for: .milliseconds(20))
      }
    }

    /// Runs `action`, waits for the page it starts to finish, and installs the measuring driver in it.
    func load(_ what: String, path: String, _ action: () -> Void) async throws {
      let before = renderer.finishedLoads, previous = renderer.displayedDocument?.id
      action()
      try await waitFor("the page for \(what)") {
        self.renderer.finishedLoads > before && self.renderer.displayedDocument?.id != previous
          && self.renderer.displayedDocument?.path == path && !self.renderer.loading
      }
      try await waitFor("the reader's script in \(what)") { (try? await self.js("return typeof window.readerComments === 'object' && typeof window.readerPageText === 'object'")) as? Bool == true }
      let ready = try await js(CommentAccuracyTests.driver + "\nreturn window.__acc.build();") as? Bool
      guard ready == true else {
        XCTFail("The measuring driver could not take the reader's message channel (\(what)); the measurement needs a test hook.")
        throw CancellationError()
      }
    }

    func mapper() throws -> (CommentLineMapper, DisplayedDocument) {
      let page = try XCTUnwrap(renderer.displayedDocument)
      return (CommentLineMapper(text: String(decoding: page.data, as: UTF8.self), kind: page.kind), page)
    }

    func write(_ text: String, to name: String) throws {
      let url = root.appendingPathComponent(name)
      try Data(text.utf8).write(to: url)
      edits += 1
      try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(Double(edits) * 2)], ofItemAtPath: url.path)
    }

    /// Loads the page again; the file is unchanged, so `retry` loads it once.
    func reload(_ what: String, path: String) async throws { try await load(what, path: path) { renderer.retry() } }

    /// Loads the page after the file changed on disk. `refresh` sees the change and loads it once; `retry` would load
    /// it twice, and the measuring driver could be installed on the first page and lost with it.
    func reloadChanged(_ what: String, path: String) async throws {
      try await load(what, path: path) { let renderer = renderer; Task { await renderer.refresh() } }
    }
  }

  // MARK: One document in one view

  /// A comment as it is stored: the quote after the file round trip and the lines it was saved with.
  private struct Stored {
    let k: Int
    let comment: ReaderComment
    let reported: String
  }

  private func measure(_ fixture: Fixture, source: Bool, in session: Session) async throws {
    let renderer = session.renderer
    let label = "\(fixture.name) [\(fixture.hasSource ? (source ? "source" : "rendered") : "as shown")]"
    if source {
      try await session.load(label, path: fixture.name) { renderer.setShowsSource(true) }
      XCTAssertTrue(renderer.showsSource)
    } else {
      try await session.load(label, path: fixture.name) {
        renderer.setShowsSource(false)
        renderer.show(path: fixture.name, location: .local(session.root))
      }
    }
    var seed: UInt32 = 2_166_136_261
    for byte in label.utf8 { seed = (seed ^ UInt32(byte)) &* 16_777_619 }
    let specs = try await session.dicts("return window.__acc.generate(seed, count)", ["seed": Int(seed), "count": Self.randomSelections])
    let reports = try await session.dicts("return window.__acc.reportAll()")

    // The selections as the reader receives them, saved and read back.
    let (mapper, page) = try session.mapper()
    var stored: [Stored] = []
    var chunk: [(Int, ReaderComment)] = []
    func flush() throws {
      guard !chunk.isEmpty else { return }
      var file = CommentsFile(document: CommentDocumentFacts(name: fixture.name))
      for (_, comment) in chunk { try file.apply(.add(comment)) }
      let reread = try CommentsFile(data: file.encoded())
      XCTAssertEqual(reread.comments.count, chunk.count)
      for ((k, original), saved) in zip(chunk, reread.comments) {
        XCTAssertEqual(saved.id, original.id)
        XCTAssertEqual(saved.position, original.position)
        stored.append(Stored(k: k, comment: saved, reported: describe(reports[k]["body"] as? [String: Any], saved.lines)))
      }
      chunk = []
    }
    for (k, report) in reports.enumerated() {
      let kind = specs[k]["kind"] as? String ?? "?", detail = specs[k]["detail"] as? String ?? ""
      if report["empty"] as? Bool == true {
        record(label, "first load", kind, detail, "noSelection", selected: report["ctx"] as? String, reported: "nothing was selected", marked: "")
        continue
      }
      guard let body = report["body"] as? [String: Any], body["exact"] != nil || body["tooLong"] != nil else {
        record(label, "first load", kind, detail, "noReport", selected: report["ctx"] as? String, reported: "no report", marked: "")
        continue
      }
      guard let selection = CommentPageReport.selection(body) else {
        record(label, "first load", kind, detail, "noReport", selected: report["ctx"] as? String, reported: describe(body, nil), marked: "")
        continue
      }
      if selection.tooLong {
        record(label, "first load", kind, detail, "tooLong", selected: report["ctx"] as? String, reported: "too long", marked: "")
        continue
      }
      let lines = mapper.lines(for: selection.place, quote: selection.quote.exact)
      chunk.append((k, ReaderComment(id: "c\(k)", created: nil, body: "note", quote: selection.quote, lines: lines, view: page.view,
                                     position: selection.position)))
      if chunk.count == 100 { try flush() }
    }
    try flush()

    try await locate(stored, specs: specs, session: session, label: label, pass: "first load")
    try await session.reload(label, path: fixture.name)
    try await locate(stored, specs: specs, session: session, label: label, pass: "after reload")
    if fixture.hasSource {
      try await session.load(label, path: fixture.name) { renderer.setShowsSource(!source) }
      try await session.load(label, path: fixture.name) { renderer.setShowsSource(source) }
      try await locate(stored, specs: specs, session: session, label: label, pass: "after switching views")
    }
    if !fixture.targets.isEmpty { try await editCases(fixture, source: source, label: label, session: session) }
  }

  /// Finds the stored comments again in the page on show and compares each marked range with its selection.
  private func locate(_ stored: [Stored], specs: [[String: Any]], session: Session, label: String, pass: String) async throws {
    let (mapper, page) = try session.mapper()
    _ = try await session.js("window.__acc.specs = specs; return true", ["specs": specs])
    for start in stride(from: 0, to: stored.count, by: 100) {
      let part = Array(stored[start..<min(stored.count, start + 100)])
      var anchors: [[String: Any]] = []
      for item in part {
        // As the reader asks for it: the comment's quote, position and lines, for the view on show.
        var anchor = CommentPageReport.anchor(key: item.k, comment: item.comment, shown: page.view,
                                              hint: item.comment.lines.flatMap { mapper.pageLine(forFileLine: $0.start) })
        anchor["mark"] = true
        anchors.append(anchor)
      }
      let results = try await session.dicts("return window.__acc.compare(anchors)", ["anchors": anchors])
      XCTAssertEqual(results.count, part.count)
      for (item, result) in zip(part, results) {
        let k = item.k, status = result["status"] as? String ?? "?"
        var cause = ""
        if status != "exact", status != "exactRects" {
          let total = (result["occTotal"] as? Int) ?? 0, index = (result["occIndex"] as? Int) ?? -1
          if result["exotic"] as? Bool == true { cause = "the passage holds white space other than the six kinds the script knows (U+3000, thin space, …)" }
          else if result["lone"] as? Bool == true { cause = "the selection ends inside a character outside the BMP (half an emoji)" }
          else if total > 1 && index >= 500 { cause = "the same text occurs more than 500 times and this is past the 500th" }
          else if total > 1 { cause = "the same text occurs several times and another place was chosen" }
          else if result["astral"] as? Bool == true { cause = "unclassified, passage holds a character outside the BMP (emoji)" }
          else { cause = "unclassified" }
        }
        record(label, pass, specs[k]["kind"] as? String ?? "?", specs[k]["detail"] as? String ?? "", status,
               selected: result["selected"] as? String, reported: item.reported, marked: result["marked"] as? String ?? "(nothing)", cause: cause)
      }
    }
  }

  private func record(_ page: String, _ pass: String, _ kind: String, _ detail: String, _ status: String,
                      selected: String?, reported: String, marked: String, cause: String = "") {
    rows.append(Row(page: page, pass: pass, kind: kind, detail: detail, status: status, cause: cause))
    guard status != "exact", status != "exactRects", pass == "first load" else { return }
    examples["\(status)|\(kind)", default: []].append(Example(page: page, pass: pass, detail: detail, selected: selected ?? "", reported: reported, marked: marked))
  }

  private func describe(_ body: [String: Any]?, _ lines: CommentLineRange?) -> String {
    guard let body else { return "no report" }
    func clip(_ text: String?, _ limit: Int, tail: Bool = false) -> String {
      let value = (text ?? "").replacingOccurrences(of: "\n", with: "\\n")
      guard value.count > limit else { return value }
      return tail ? "…" + value.suffix(limit) : value.prefix(limit) + "…"
    }
    var text = "exact «\(clip(body["exact"] as? String, 70))», prefix «\(clip(body["prefix"] as? String, 24, tail: true))», suffix «\(clip(body["suffix"] as? String, 24))»"
    if let start = body["start"] as? String { text += ", block \(start)" }
    if let lines = body["lines"] as? [NSNumber], lines.count == 2 { text += ", text lines \(lines[0])–\(lines[1])" }
    if let lines { text += ", saved file lines \(lines.start)–\(lines.end)" }
    return text
  }

  // MARK: Edits to the document on disk

  private enum Edit: String, CaseIterable {
    case addedBefore = "text added before the passage"
    case phraseEarlier = "the same phrase added earlier"
    case reworded = "the passage reworded"
    case removed = "the passage removed"
  }

  private func editCases(_ fixture: Fixture, source: Bool, label: String, session: Session) async throws {
    let targets = fixture.targets
    func index(_ target: Target) -> Int { source ? target.file : target.page }
    // The passages are selected on the page as it is, reported and saved.
    let specs = try await session.dicts("""
      window.__acc.specs = targets.map(t => window.__acc.specFor(t.text, t.nth)).filter(s => s);
      return window.__acc.specs;
      """, ["targets": targets.map { ["text": $0.text, "nth": index($0)] }])
    guard specs.count == targets.count else {
      editLines.append("\(label): a passage to comment on was not found on the page (\(specs.count) of \(targets.count)); edit cases skipped")
      return
    }
    let reports = try await session.dicts("return window.__acc.reportAll()")
    let (mapper, page) = try session.mapper()
    var file = CommentsFile(document: CommentDocumentFacts(name: fixture.name))
    for (k, report) in reports.enumerated() {
      guard let body = report["body"] as? [String: Any], let selection = CommentPageReport.selection(body), !selection.tooLong else {
        editLines.append("\(label): the passage «\(targets[k].text)» gave no report; edit cases skipped"); return
      }
      try file.apply(.add(ReaderComment(id: "t\(k)", created: nil, body: "note", quote: selection.quote,
                                        lines: mapper.lines(for: selection.place, quote: selection.quote.exact), view: page.view,
                                        position: selection.position)))
    }
    let saved = try CommentsFile(data: file.encoded()).comments
    let totals = try await session.ints("return targets.map(t => window.__acc.occurrences(t).length)",
                                        ["targets": targets.map(\.text)])
    for edit in Edit.allCases {
      let edited = Self.apply(edit, to: fixture, targets: targets, source: source)
      try session.write(edited, to: fixture.name)
      try await session.reloadChanged("\(label) \(edit.rawValue)", path: fixture.name)
      let (newMapper, newPage) = try session.mapper()
      var asked: [[String: Any]] = []
      for (k, comment) in saved.enumerated() {
        var anchor = CommentPageReport.anchor(key: k, comment: comment, shown: newPage.view,
                                              hint: comment.lines.flatMap { newMapper.pageLine(forFileLine: $0.start) })
        anchor["mark"] = true
        anchor["text"] = targets[k].text
        asked.append(anchor)
      }
      let results = try await session.dicts("return window.__acc.locateEdit(anchors)", ["anchors": asked])
      for (k, result) in results.enumerated() {
        let target = targets[k], same = targets.filter { $0.text == target.text }
        var outcome: String
        if (result["found"] as? Bool) != true { outcome = "not found: listed as changed" }
        else {
          let marked = result["ctx"] as? String ?? "", occurrence = (result["occ"] as? Int) ?? -1
          let original: String?
          switch edit {
          case .addedBefore: original = occurrence >= 0 ? "\(occurrence)" : nil
          case .phraseEarlier:
            original = occurrence < 0 ? nil : occurrence < same.count ? "inserted copy \(occurrence)" : "\(occurrence - same.count)"
          case .reworded, .removed:
            let gone = Set(same.map(index)), alive = (0..<totals[k]).filter { !gone.contains($0) }
            original = occurrence >= 0 && occurrence < alive.count ? "\(alive[occurrence])" : nil
          }
          if let original, original == "\(index(target))" { outcome = "marked the original passage (occurrence \(original)): \(marked)" }
          else if let original { outcome = "marked a different place (\(original.hasPrefix("inserted") ? original : "occurrence " + original)): \(marked)" }
          else { outcome = "marked text that is not an occurrence of the quote: \(marked)" }
        }
        let line = "\(label) · \(edit.rawValue) · «\(target.text)» occurrence \(index(target)): \(outcome)"
        editLines.append(line)
        let kept = outcome.hasPrefix("marked the original passage"), listed = outcome.hasPrefix("not found")
        if (edit == .addedBefore || edit == .phraseEarlier) ? !kept : !listed { editFailures.append(line) }
      }
    }
    try session.write(fixture.text, to: fixture.name)
    try await session.reloadChanged("\(label) restored", path: fixture.name)
  }

  /// The file's text after an edit to each target, applied from the last to the first so places stay valid.
  private static func apply(_ edit: Edit, to fixture: Fixture, targets: [Target], source: Bool) -> String {
    switch edit {
    case .addedBefore: return fixture.prepend(fixture.text, ["Zeta omega notice added above everything."])
    case .phraseEarlier: return fixture.prepend(fixture.text, targets.map { $0.text })
    case .reworded, .removed:
      var text = fixture.text
      var found: [(Range<String.Index>, String)] = []
      for target in targets {
        var from = text.startIndex, seen = 0
        while let range = text.range(of: target.text, range: from..<text.endIndex) {
          if seen == target.file { found.append((range, target.text)); break }
          seen += 1; from = range.upperBound
        }
      }
      for (range, original) in found.sorted(by: { $0.0.lowerBound > $1.0.lowerBound }) {
        text.replaceSubrange(range, with: edit == .removed ? "" : reword(original))
      }
      return text
    }
  }

  private static func reword(_ text: String) -> String {
    if text.unicodeScalars.first?.isASCII == true, let space = text.firstIndex(of: " ") { return "Altered" + text[space...] }
    return "某" + text.dropFirst()
  }

  // MARK: Report

  private func makeReport() -> String {
    func percent(_ part: Int, _ whole: Int) -> String { whole == 0 ? "–" : String(format: "%.1f%%", Double(part) * 100 / Double(whole)) }
    func exact(_ rows: [Row]) -> Int { rows.filter { $0.status == "exact" || $0.status == "exactRects" }.count }
    func line(_ title: String, _ rows: [Row]) -> String {
      let counts = Dictionary(grouping: rows, by: \.status).mapValues(\.count)
      let usable = rows.filter { !["noReport", "tooLong", "noSelection"].contains($0.status) }
      return "\(title): exact \(exact(rows)) of \(usable.count) (\(percent(exact(rows), usable.count)))"
        + " · different place \(counts["place"] ?? 0) · different length \(counts["length"] ?? 0) · not found \(counts["notfound"] ?? 0)"
        + " · exact by rectangles only \(counts["exactRects"] ?? 0)"
        + " · no report \(counts["noReport"] ?? 0) · too long \(counts["tooLong"] ?? 0) · nothing selected \(counts["noSelection"] ?? 0)"
    }
    var out = "COMMENT ACCURACY REPORT\n\n"
    out += "Method: DOM selections in the reader's script world → the script's own report (contextmenu dispatched at the window) → CommentPageReport → CommentLineMapper → comments file written and read → locate → compared by text position.\n"
    out += "'exact' means the marked range starts and ends at the same text positions as the selection once white space at the edges is ignored.\n"
    out += "'nothing selected' are specs the page left empty (only white space, or collapsed by the page); 'no report' are real selections the script reports nothing for; 'too long' are above 2,000 characters; all three are left out of the shares.\n\n"
    out += "== Totals ==\n" + line("all passes", rows) + "\n"
    for pass in ["first load", "after reload", "after switching views"] { out += line(pass, rows.filter { $0.pass == pass }) + "\n" }
    out += "\n== By document and pass (exact of usable) ==\n"
    for page in Array(Set(rows.map(\.page))).sorted() {
      out += page + "\n"
      for pass in ["first load", "after reload", "after switching views"] {
        let part = rows.filter { $0.page == page && $0.pass == pass }
        if !part.isEmpty { out += "    " + line(pass, part) + "\n" }
      }
    }
    out += "\n== By kind of selection, first load, per document (exact of usable) ==\n"
    out += "document".padding(toLength: 28, withPad: " ", startingAt: 0) + Self.kinds.map { $0.padding(toLength: 11, withPad: " ", startingAt: 0) }.joined() + "\n"
    for page in Array(Set(rows.map(\.page))).sorted() {
      var cells = page.padding(toLength: 28, withPad: " ", startingAt: 0)
      for kind in Self.kinds {
        let part = rows.filter { $0.page == page && $0.pass == "first load" && $0.kind == kind && !["noReport", "tooLong", "noSelection"].contains($0.status) }
        cells += (part.isEmpty ? "–" : "\(exact(part))/\(part.count)").padding(toLength: 11, withPad: " ", startingAt: 0)
      }
      out += cells + "\n"
    }
    out += "\n== By kind of selection, all documents and passes ==\n"
    for kind in Self.kinds { out += line(kind, rows.filter { $0.kind == kind }) + "\n" }
    out += "\n== Crossing blocks, first load, by the blocks crossed (exact of usable) ==\n"
    let crossing = rows.filter { $0.kind == "cross" && $0.pass == "first load" }
    for detail in Array(Set(crossing.map(\.detail))).sorted() {
      let part = crossing.filter { $0.detail == detail && !["noReport", "tooLong", "noSelection"].contains($0.status) }
      if !part.isEmpty { out += "\(detail): \(exact(part))/\(part.count)\n" }
    }
    out += "\n== Repeated words, first load: every occurrence of a word that repeats ==\n"
    let repeated = rows.filter { $0.kind == "word" && $0.detail.hasPrefix("repeat:") && $0.pass == "first load" }
    for page in Array(Set(repeated.map(\.page))).sorted() {
      let part = repeated.filter { $0.page == page }
      out += "\(page): \(exact(part))/\(part.count)\n"
    }

    out += "\n== Reading of each miss on first load (script-side facts: white space, repeat count) ==\n"
    let misses = rows.filter { $0.pass == "first load" && ["place", "length", "notfound"].contains($0.status) }
    for status in ["place", "length", "notfound"] {
      let part = misses.filter { $0.status == status }
      guard !part.isEmpty else { continue }
      out += "\(status == "place" ? "different place" : status == "length" ? "different length" : "not found"): \(part.count)\n"
      for (cause, group) in Dictionary(grouping: part, by: \.cause).sorted(by: { $0.value.count > $1.value.count }) {
        let docs = Dictionary(grouping: group, by: \.page).map { "\($0.key) \($0.value.count)" }.sorted().joined(separator: ", ")
        out += "    \(group.count) · \(cause) — \(docs)\n"
      }
    }
    out += "\n== Misses: three examples for each kind of miss ==\n"
    for status in ["place", "length", "notfound", "noReport", "tooLong"] {
      for kind in Self.kinds {
        let list = examples["\(status)|\(kind)"] ?? []
        guard !list.isEmpty else { continue }
        let total = rows.filter { $0.status == status && $0.kind == kind && $0.pass == "first load" }.count
        out += "\n[\(status == "place" ? "different place" : status == "length" ? "different length" : status == "notfound" ? "not found" : status == "tooLong" ? "too long" : "no report")] kind \(kind): \(total) on first load\n"
        var chosen: [Example] = [], pages = Set<String>()
        for item in list where chosen.count < 3 && pages.insert(item.page).inserted { chosen.append(item) }
        for item in list where chosen.count < 3 && !chosen.contains(where: { $0.selected == item.selected && $0.page == item.page }) { chosen.append(item) }
        for item in chosen {
          out += "  \(item.page) · \(item.pass) · \(item.detail)\n    selected: \(item.selected)\n    reported: \(item.reported)\n    marked:   \(item.marked)\n"
        }
      }
    }
    let kept = editLines.filter { $0.contains(": marked the original passage") }.count
    let listed = editLines.filter { $0.contains(": not found: listed as changed") }.count
    out += "\n== Edits to the document on disk ==\n"
    out += "\(editLines.count) cases: original passage marked \(kept) · listed as changed \(listed) · another place marked \(editLines.count - kept - listed) · not as stated \(editFailures.count)\n"
    out += editLines.joined(separator: "\n") + "\n"
    if !remarks.isEmpty { out += "\n== Notes ==\n" + remarks.joined(separator: "\n") + "\n" }
    return out
  }

  // MARK: The driver, run in the reader's script world

  /// Selects ranges, makes the reader's script report them, and compares what `locate` marks with what was selected. It
  /// reads the page's text in its own way (text nodes that are shown, in order), not through the reader's index, and it
  /// replaces the message channel's `postMessage` in that world only so that the report can be read; it adds nothing to
  /// the reader's code.
  private static let driver = #"""
  if (!window.__acc) (() => {
    const SKIP = new Set(['SCRIPT', 'STYLE', 'NOSCRIPT', 'TEMPLATE', 'TEXTAREA', 'SELECT', 'OPTION', 'IFRAME', 'OBJECT', 'HEAD', 'TITLE']);
    const BLOCK = new Set(['ADDRESS', 'ARTICLE', 'ASIDE', 'BLOCKQUOTE', 'BODY', 'CAPTION', 'DD', 'DETAILS', 'DIV', 'DL', 'DT',
      'FIELDSET', 'FIGCAPTION', 'FIGURE', 'FOOTER', 'FORM', 'H1', 'H2', 'H3', 'H4', 'H5', 'H6', 'HEADER', 'HR', 'HTML', 'LI',
      'MAIN', 'NAV', 'OL', 'P', 'PRE', 'SECTION', 'SUMMARY', 'TABLE', 'TBODY', 'TD', 'TFOOT', 'TH', 'THEAD', 'TR', 'UL']);
    const ws = c => c === ' ' || c === '\n' || c === '\t' || c === '\f' || c === '\r' || c === ' ';
    const A = window.__acc = { captured: [], specs: [] };
    const channel = window.webkit.messageHandlers.readerComments;
    try { channel.postMessage = body => { A.captured.push(body); }; } catch (_) {}
    A.hooked = channel.postMessage !== Object.getPrototypeOf(channel).postMessage;

    A.build = () => {
      const cache = new Map();
      const shown = el => {
        if (!el) return true;
        if (cache.has(el)) return cache.get(el);
        const value = !SKIP.has(el.tagName) && getComputedStyle(el).display !== 'none' && shown(el.parentElement);
        cache.set(el, value);
        return value;
      };
      const vis = [], blockOf = [], start = [], idx = new Map();
      let F = '', lastBlock = null;
      const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
      for (let n = walker.nextNode(); n; n = walker.nextNode()) {
        const el = n.parentElement;
        if (!n.data.length || !shown(el) || getComputedStyle(el).visibility !== 'visible') continue;
        let block = el; while (block && !BLOCK.has(block.tagName)) block = block.parentElement;
        if (block !== lastBlock && F.length && !ws(F[F.length - 1])) F += ' ';
        lastBlock = block;
        idx.set(n, vis.length); start.push(F.length); vis.push(n); blockOf.push(block); F += n.data;
      }
      Object.assign(A, { vis, blockOf, start, idx, F, blocks: [...new Set(blockOf.filter(b => b))] });
      return A.hooked && window.readerComments.canMark;
    };

    // A point in the page as a position in F: a text position, whatever kind of node the point is in.
    A.pos = (container, offset) => {
      const i = A.idx.get(container);
      if (i !== undefined) return A.start[i] + offset;
      const p = document.createRange(); p.setStart(container, offset); p.collapse(true);
      let low = 0, high = A.vis.length;
      while (low < high) { const m = (low + high) >> 1; if (p.comparePoint(A.vis[m], 0) >= 0) high = m; else low = m + 1; }
      return low < A.vis.length ? A.start[low] : A.F.length;
    };
    // A range as the text positions it covers, with white space at its ends left out.
    A.norm = range => {
      let a = A.pos(range.startContainer, range.startOffset), b = A.pos(range.endContainer, range.endOffset);
      while (a < b && ws(A.F[a])) a++;
      while (b > a && ws(A.F[b - 1])) b--;
      // A selection that ends inside a character outside the BMP covers that whole character.
      const hi = c => c >= 0xD800 && c <= 0xDBFF, lo = c => c >= 0xDC00 && c <= 0xDFFF;
      if (a > 0 && lo(A.F.charCodeAt(a)) && hi(A.F.charCodeAt(a - 1))) a--;
      if (b > a && b < A.F.length && hi(A.F.charCodeAt(b - 1)) && lo(A.F.charCodeAt(b))) b++;
      return [a, b];
    };
    const flat = s => s.replace(/[ \n\t\f\r ]+/g, ' ');
    A.ctx = (a, b, pos) => {
      let mid = flat(A.F.slice(a, b));
      if (mid.length > 110) mid = mid.slice(0, 55) + ' … ' + mid.slice(-50);
      return (pos ? '@' + a + '–' + b + ' ' : '') + flat(A.F.slice(Math.max(0, a - 20), a)) + '⟦' + mid + '⟧' + flat(A.F.slice(b, b + 20));
    };
    A.occurrences = text => { const at = []; for (let p = A.F.indexOf(text); p >= 0; p = A.F.indexOf(text, p + 1)) at.push(p); return at; };
    const locatePoint = q => {
      let low = 0, high = A.start.length;
      while (low < high) { const m = (low + high) >> 1; if (A.start[m] <= q) low = m + 1; else high = m; }
      const i = low - 1; return [i, q - A.start[i]];
    };
    A.specFor = (text, nth) => {
      const at = A.occurrences(text)[nth];
      if (at === undefined) return null;
      const s = locatePoint(at), e = locatePoint(at + text.length - 1); e[1] += 1;
      return { t: 'pts', kind: 'target', detail: text, s, e };
    };

    const rng = seed => { let t = seed >>> 0; return () => { t = (t + 0x6D2B79F5) >>> 0; let r = Math.imul(t ^ (t >>> 15), 1 | t); r = (r + Math.imul(r ^ (r >>> 7), 61 | r)) ^ r; return ((r ^ (r >>> 14)) >>> 0) / 4294967296; }; };
    A.generate = (seed, randomCount) => {
      const R = rng(seed), pick = n => Math.floor(R() * n), vis = A.vis, N = vis.length, specs = [];
      if (!N) return specs;
      const add = (kind, detail, s, e) => specs.push({ t: 'pts', kind, detail, s, e });
      const tag = i => A.blockOf[i] ? A.blockOf[i].tagName : 'none';
      const mathImages = [...document.querySelectorAll('img.math')];
      // Words, and every occurrence of the words that repeat.
      const words = [], byWord = new Map();
      for (let i = 0; i < N; i++) {
        for (const m of vis[i].data.matchAll(/[\p{L}\p{N}][\p{L}\p{N}'’_-]*/gu)) {
          const w = [i, m.index, m.index + m[0].length, m[0].toLowerCase()];
          words.push(w);
          if (!byWord.has(w[3])) byWord.set(w[3], []);
          byWord.get(w[3]).push(w);
        }
      }
      const reps = [...byWord.entries()].filter(([k, v]) => v.length >= 2 && k.length >= 2);
      reps.sort((x, y) => y[1].length - x[1].length || (x[0] < y[0] ? -1 : 1));
      const chosen = reps.length ? [reps[0]] : [], rest = reps.slice(1);
      for (let n = 0; n < 3 && rest.length; n++) chosen.push(rest.splice(pick(rest.length), 1)[0]);
      for (const [word, list] of chosen) {
        const step = Math.max(1, list.length / 120);
        for (let x = 0; Math.floor(x) < list.length; x += step) { const w = list[Math.floor(x)]; add('word', 'repeat:' + word, [w[0], w[1]], [w[0], w[2]]); }
      }
      for (let n = 0; n < 60 && words.length; n++) { const w = words[pick(words.length)]; add('word', 'single', [w[0], w[1]], [w[0], w[2]]); }
      // Parts of words.
      const longWords = words.filter(w => w[2] - w[1] >= 3);
      for (let n = 0; n < 60 && longWords.length; n++) {
        const w = longWords[pick(longWords.length)], a = w[1] + pick(w[2] - w[1] - 1), b = a + 1 + pick(w[2] - a);
        if (a === w[1] && b === w[2]) continue;
        add('part', 'inside a word', [w[0], a], [w[0], b]);
      }
      // Phrases across inline element boundaries.
      const inline = [];
      for (let i = 0; i + 1 < N; i++) if (A.blockOf[i] === A.blockOf[i + 1] && vis[i].parentElement !== vis[i + 1].parentElement) inline.push(i);
      for (let n = 0; n < 60 && inline.length; n++) {
        const i = inline.splice(pick(inline.length), 1)[0];
        const j = (R() < 0.3 && i + 2 < N && A.blockOf[i + 2] === A.blockOf[i]) ? i + 2 : i + 1;
        add('inline', tag(i) + ' inline', [i, pick(vis[i].data.length)], [j, 1 + pick(vis[j].data.length)]);
      }
      // Across blocks, grouped by the pair of blocks crossed.
      const groups = new Map();
      for (let i = 0; i + 1 < N; i++) {
        if (A.blockOf[i] === A.blockOf[i + 1]) continue;
        const r = document.createRange(); r.setStart(vis[i], 0); r.setEnd(vis[i + 1], vis[i + 1].length);
        const key = (mathImages.some(img => r.intersectsNode(img)) ? 'math ' : '') + tag(i) + '>' + tag(i + 1);
        if (!groups.has(key)) groups.set(key, []);
        groups.get(key).push(i);
      }
      for (const [key, list] of [...groups.entries()].slice(0, 30)) {
        for (let n = 0; n < 10 && list.length; n++) {
          const i = list.splice(pick(list.length), 1)[0];
          add('cross', key, [i, pick(vis[i].data.length)], [i + 1, 1 + pick(vis[i + 1].data.length)]);
        }
      }
      for (let n = 0; n < 40 && N > 8; n++) {
        const i = pick(N - 7), j = i + 2 + pick(5);
        add('multi', 'three to seven nodes', [i, pick(vis[i].data.length)], [j, 1 + pick(vis[j].data.length)]);
      }
      // Selections that start or end in white space.
      const spaced = [];
      for (let i = 0; i < N; i++) if (/[ \t\n ]/.test(vis[i].data) && vis[i].data.length > 3) spaced.push(i);
      for (let n = 0; n < 45 && spaced.length; n++) {
        const i = spaced[pick(spaced.length)], d = vis[i].data, holes = [];
        for (let k = 0; k < d.length; k++) if (/[ \t\n ]/.test(d[k])) holes.push(k);
        const k = holes[pick(holes.length)], word = /^[^ \t\n ]*/.exec(d.slice(k + 1))[0].length;
        if (n % 3 === 0) add('ws', 'starts in white space', [i, k], [i, Math.min(d.length, k + 1 + Math.max(1, word))]);
        else if (n % 3 === 1) add('ws', 'ends in white space', [i, Math.max(0, k - 4)], [i, k + 1]);
        else add('ws', 'only white space', [i, k], [i, k + 1]);
      }
      // Whole blocks, and a triple click (a block up to the start of the next).
      const blocks = A.blocks.map((b, n) => n);
      const firstOf = new Map();
      A.blockOf.forEach((b, i) => { if (b && !firstOf.has(b)) firstOf.set(b, i); });
      for (let n = 0; n < 40 && blocks.length; n++) specs.push({ t: 'contents', kind: 'block', detail: 'selectAllChildren', b: blocks[pick(blocks.length)] });
      for (let n = 0; n < 40 && blocks.length; n++) {
        const b = A.blocks[blocks[pick(blocks.length)]], i = firstOf.get(b);
        let j = i; while (j < N && A.blockOf[j] === b) j++;
        add('triple', 'to the start of the next block', [i, 0], j < N ? [j, 0] : [N - 1, vis[N - 1].data.length]);
      }
      // Random ranges.
      for (let n = 0; n < randomCount; n++) {
        const i = pick(N), j = R() < 0.65 ? i : Math.min(N - 1, i + 1 + pick(6));
        let a = pick(vis[i].data.length + 1), b = pick(vis[j].data.length + 1);
        if (j === i) { if (a === b) b = Math.min(vis[i].data.length, a + 1 + pick(12)); if (b < a) [a, b] = [b, a]; if (a === b) continue; }
        add('random', j === i ? 'one node' : 'several nodes', [i, a], [j, b]);
      }
      A.specs = specs;
      return specs;
    };

    A.apply = spec => {
      const sel = getSelection(); sel.removeAllRanges();
      if (spec.t === 'contents') sel.selectAllChildren(A.blocks[spec.b]);
      else sel.setBaseAndExtent(A.vis[spec.s[0]], spec.s[1], A.vis[spec.e[0]], spec.e[1]);
      return sel.rangeCount ? sel.getRangeAt(0).cloneRange() : null;
    };

    // Why a spec left nothing selected: the node it starts in, and how the page lets it be selected.
    A.why = (spec, range) => {
      if (spec.t !== 'pts') return 'block selection';
      const node = A.vis[spec.s[0]], el = node.parentElement, cs = getComputedStyle(el);
      return (range ? 'collapsed or white space only' : 'the page kept no selection') + ' · start «' + node.data.slice(0, 24) + '» in <' + el.tagName + '> user-select ' + (cs.webkitUserSelect || cs.userSelect);
    };

    // Selects each spec and lets the reader's script report it, as it does for a selection a person made.
    A.reportAll = () => {
      const out = [];
      for (let k = 0; k < A.specs.length; k++) {
        getSelection().removeAllRanges(); window.dispatchEvent(new Event('contextmenu'));
        const range = A.apply(A.specs[k]);
        A.captured = [];
        window.dispatchEvent(new Event('contextmenu'));
        const body = A.captured.length ? A.captured[A.captured.length - 1] : null;
        const sel = range && !range.collapsed ? A.norm(range) : null;
        out.push({ k, body, empty: !(sel && sel[1] > sel[0]), ctx: sel && sel[1] > sel[0] ? A.ctx(sel[0], sel[1]) : '(nothing selected: ' + A.why(A.specs[k], range) + ')' });
      }
      getSelection().removeAllRanges();
      return out;
    };

    // For a miss: does the passage hold white space the script does not treat as white space, and how many times does
    // the same text occur in the script's own text, and which of them is this one.
    A.cause = (range, sel) => {
      const ix = window.readerPageText.current(), found = window.readerPageText.span(ix, range);
      const raw = A.F.slice(sel[0], sel[1]);
      const out = { exotic: /[^\S \n\t\f\r\u00a0]/.test(raw), astral: /[\ud800-\udfff]/.test(raw), lone: /[\ud800-\udbff](?![\udc00-\udfff])|(?<![\ud800-\udbff])[\udc00-\udfff]/.test(raw), occIndex: -1, occTotal: 0 };
      if (found) {
        const text = ix.text.slice(found[0], found[1]);
        let n = 0;
        for (let at = ix.text.indexOf(text); at >= 0 && n < 100000; at = ix.text.indexOf(text, at + 1), n++) if (at === found[0]) out.occIndex = n;
        out.occTotal = n;
      }
      return out;
    };
    const rects = range => [...range.getClientRects()].map(r => [r.left, r.top, r.right, r.bottom]);
    const sameRects = (x, y) => x.length > 0 && x.length === y.length && x.every((r, i) => r.every((v, n) => Math.abs(v - y[i][n]) < 0.5));
    // Locates the anchors (k is the spec's number) and compares each marked range with its selection.
    A.compare = anchors => {
      const results = window.readerComments.locate(anchors);
      const ranges = [...(CSS.highlights.get('reader-comment') || [])];
      let next = 0;
      const out = results.map(res => {
        const range = A.apply(A.specs[res.k]);
        const sel = range ? A.norm(range) : [0, 0];
        const item = { k: res.k, selected: A.ctx(sel[0], sel[1], true) };
        const marked = res.found ? ranges[next++] : null;
        if (!marked) return Object.assign(item, { status: 'notfound', marked: '(nothing marked)' }, A.cause(range, sel));
        const loc = A.norm(marked);
        item.marked = A.ctx(loc[0], loc[1], true);
        if (loc[0] === sel[0] && loc[1] === sel[1]) item.status = 'exact';
        else if (sameRects(rects(range), rects(marked))) item.status = 'exactRects';
        else item.status = flat(A.F.slice(sel[0], sel[1])) === flat(A.F.slice(loc[0], loc[1])) ? 'place' : 'length';
        if (item.status !== 'exact' && item.status !== 'exactRects') Object.assign(item, A.cause(range, sel));
        return item;
      });
      getSelection().removeAllRanges();
      return out;
    };

    A.locateEdit = anchors => {
      const results = window.readerComments.locate(anchors);
      const ranges = [...(CSS.highlights.get('reader-comment') || [])];
      let next = 0;
      return results.map((res, i) => {
        const at = A.occurrences(anchors[i].text);
        if (!res.found) return { k: res.k, found: false, total: at.length };
        const marked = ranges[next++], loc = A.norm(marked);
        return { k: res.k, found: true, occ: at.indexOf(loc[0]), total: at.length, ctx: A.ctx(loc[0], loc[1]) };
      });
    };
  })();
  """#
}
