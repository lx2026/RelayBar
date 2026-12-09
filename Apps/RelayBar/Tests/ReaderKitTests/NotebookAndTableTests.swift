import ReaderCore
import AppKit
import Composition
import CompositionFixtures
import CompositionUI
import DocumentReview
import PreviewSupport
import SwiftData
import WebKit
import XCTest
@testable import ReaderKit

/// RelayBar shows a notebook and a CSV or TSV table rendered, as the mobile app does, through Notebook Preview and
/// Table Preview; with a plugin off, or a file over the limit, the file reads as text as before (Task 116).
@MainActor
final class NotebookAndTableTests: XCTestCase {
  /// The folder the last `openLibrary` opened.
  private var root: URL!

  private func openLibrary(_ files: [String: Data], plugins: [Plugin] = ReaderTestHost.plugins) async throws -> LibraryStore {
    let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let root = temporary.appendingPathComponent("Tables")
    addTeardownBlock { try? FileManager.default.removeItem(at: temporary) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    self.root = root
    for (name, data) in files { try data.write(to: root.appendingPathComponent(name)) }
    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    addTeardownBlock { withExtendedLifetime(model) {} }
    let id = UUID()
    let bookmark = try root.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    model.mainContext.insert(LibraryRootRecord(id: id, displayName: root.lastPathComponent, bookmarkData: bookmark))
    try model.mainContext.save()
    let suite = "ReaderTables.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let store = LibraryStore(defaults: defaults, previews: ReaderComposition(plugins: plugins).startingWith(subfolders: false))
    await store.start(modelContext: model.mainContext)
    addTeardownBlock { await store.shutdown() }
    await store.openRecent(id)
    return store
  }

  private static let csv = Data("name,count\nalpha,1\n\"beta, two\",2\n".utf8)
  /// How a rendered table or notebook of `text` is read for comments: its cells carry the lines of the file's own text
  /// (review of Task 116, finding C; before, `.html`).
  private static func rendered(_ text: String) -> CommentPageKind { .markdown(positioned: text) }
  private static let renderedCSV = rendered(String(decoding: csv, as: UTF8.self))

  /// Shows `name` in the page viewer and answers `script` once the page is drawn.
  private func show(_ name: String, in store: LibraryStore, answering script: String) async throws -> Any? {
    let photo = try XCTUnwrap(store.visiblePhotos.first { $0.name == name })
    let renderer = store.documentRenderer
    let window = QuietWindow(size: NSSize(width: 700, height: 500), styleMask: [.titled])
    window.contentView = renderer.webView
    defer { window.contentView = nil }
    store.showFile(photo)
    store.previews.showDocument(photo, path: store.documentPath(photo), location: try XCTUnwrap(store.documentLocation))
    let path = store.documentPath(photo), location = store.documentLocation
    try await waitUntil(seconds: 10, failing: "\(name) is drawn") { renderer.isShowing(path: path, location: location) }
    return try await renderer.webView.evaluateJavaScript(script)
  }

  /// Each file keeps the kind it had before Task 116, a table text and a notebook another file, and is tried
  /// rendered while its plugin is on; the bytes decide whether it renders (review of Task 116, findings A and B).
  func testEachFileKeepsItsKindAndIsTriedRenderedWhileItsPluginIsOn() async throws {
    let store = try await openLibrary([
      "Rows.csv": Self.csv, "Rows.tsv": Data("a\tb\n1\t2\n".utf8),
      "Cells.ipynb": Data(##"{"cells":[{"cell_type":"markdown","source":"# Heading"}]}"##.utf8),
      "Big.csv": Data(("a,b\n" + String(repeating: "1,2\n", count: StructuredPreview.limit / 4 + 1)).utf8),
      "Notes.txt": Data("plain".utf8)
    ])
    let previews = store.previews
    func photo(_ name: String) throws -> PhotoItem { try XCTUnwrap(store.visiblePhotos.first { $0.name == name }) }
    func kind(_ name: String) throws -> String { previews.kind(for: try photo(name)) }
    func tried(_ name: String) throws -> Bool { previews.mayRenderStructured(try photo(name)) }
    XCTAssertEqual(try kind("Rows.csv"), "text")
    XCTAssertEqual(try kind("Rows.tsv"), "text")
    XCTAssertEqual(try kind("Cells.ipynb"), "file")
    XCTAssertEqual(try kind("Big.csv"), "text", "over 2 MiB a table reads as text, as before")
    XCTAssertEqual(try kind("Notes.txt"), "text")
    XCTAssertTrue(try tried("Rows.csv") && tried("Rows.tsv") && tried("Cells.ipynb") && tried("Big.csv"))
    XCTAssertFalse(try tried("Notes.txt"))
    XCTAssertFalse(previews.enabledKinds.contains("notebook") || previews.enabledKinds.contains("table"))

    try await previews.setPlugin(PreviewPlugins.table, enabled: false)
    XCTAssertEqual(try kind("Rows.csv"), "text", "with Table Preview off a table reads as text")
    XCTAssertFalse(try tried("Rows.csv"))
    XCTAssertTrue(try tried("Cells.ipynb"))
    try await previews.setPlugin(PreviewPlugins.notebook, enabled: false)
    XCTAssertEqual(try kind("Cells.ipynb"), "file", "with Notebook Preview off a notebook reads as text")
    XCTAssertFalse(try tried("Cells.ipynb"))
  }

  func testATableAndANotebookShowRenderedAndAsTextWithThePluginOff() async throws {
    let notebook = #"""
      {"cells": [{"cell_type": "markdown", "source": ["# Tide table"]},
       {"cell_type": "code", "source": "max([1, 3])", "outputs": [{"output_type": "execute_result", "data": {"text/plain": "3"}}]}],
       "metadata": {"language_info": {"name": "python"}}}
      """#
    let store = try await openLibrary(["Rows.csv": Self.csv, "Cells.ipynb": Data(notebook.utf8)])
    let cells = try await show("Rows.csv", in: store,
      answering: "Array.from(document.querySelectorAll('th, td')).map(c => c.textContent).join('|')") as? String
    XCTAssertEqual(cells, "name|count|alpha|1|beta, two|2")
    XCTAssertEqual(store.documentRenderer.displayedDocument?.kind, Self.renderedCSV, "a comment is placed by its cell's file lines")
    let book = try await show("Cells.ipynb", in: store,
      answering: "[document.querySelector('h1')?.textContent, document.querySelectorAll('pre').length > 0, document.body.innerText.includes('3')].join('|')") as? String
    XCTAssertEqual(book, "Tide table|true|true")

    // Source shows the file's own text, and Rendered the table again.
    store.setShowsDocumentSource(true)
    let renderer = store.documentRenderer
    try await waitUntil(seconds: 10, failing: "the source is drawn") { renderer.displayedDocument?.kind == .text }
    XCTAssertEqual(renderer.displayedDocument?.rendersStructured, true, "Source keeps the switch to go back")
    store.setShowsDocumentSource(false)
    try await waitUntil(seconds: 10, failing: "the notebook is drawn again") { renderer.displayedDocument?.kind == Self.rendered(notebook) }

    try await store.previews.setPlugin(PreviewPlugins.table, enabled: false)
    let text = try await show("Rows.csv", in: store, answering: "document.querySelector('article pre')?.textContent") as? String
    XCTAssertEqual(text, String(decoding: Self.csv, as: UTF8.self), "with the plugin off the file reads as text")
    XCTAssertEqual(renderer.displayedDocument?.kind, .text)
  }

  func testFindCountsAndStepsInARenderedTable() async throws {
    let store = try await openLibrary(["Rows.csv": Data("word,other\nneedle,x\nhay,needle\nneedle,needle\n".utf8)])
    _ = try await show("Rows.csv", in: store, answering: "1")
    let find = store.documentRenderer.find
    find.open()
    find.setQuery("needle")
    try await waitUntil(seconds: 10, failing: "find counts the cells") { find.count == 4 }
    try await waitUntil(seconds: 5, failing: "find is at the first") { find.position == 1 }
    find.step(1)
    try await waitUntil(seconds: 5, failing: "find steps") { find.position == 2 }
    XCTAssertEqual(find.status, "2 of 4")
  }

  /// A comment on a cell of a rendered table is saved beside the file and found again when the table is reopened,
  /// placed by its words as on any rendered page.
  func testACommentOnARenderedTableIsSavedAndFoundAgain() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderTableComments-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    try Self.csv.write(to: root.appendingPathComponent("rows.csv"))
    func open() async throws -> (ReaderComposition, DocumentComments, QuietWindow) {
      let preferences = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderTablePrefs-\(UUID())")
      addTeardownBlock { try? FileManager.default.removeItem(at: preferences) }
      let composition = ReaderComposition(preferencesURL: preferences.appendingPathComponent("preferences.json"))
      try await composition.start()
      let renderer = composition.documentRenderer, comments = composition.comments
      comments.featureChanged()
      let window = QuietWindow(size: NSSize(width: 900, height: 700), styleMask: [.titled])
      window.contentView = renderer.webView
      renderer.show(path: "rows.csv", location: .local(root), maximumBytes: StructuredPreview.limit, structured: true)
      comments.setTarget(.init(root: root, rootID: nil, path: "rows.csv"))
      try await waitUntil(seconds: 10, failing: "the table is ready for comments") { comments.isAvailable }
      return (composition, comments, window)
    }
    var (composition, comments, window) = try await open()
    XCTAssertEqual(composition.documentRenderer.displayedDocument?.kind, Self.renderedCSV)
    let found = try await composition.documentRenderer.webView.callAsyncJavaScript("""
      const cell = Array.from(document.querySelectorAll('td')).find(c => c.textContent === 'beta, two');
      const r = document.createRange(); r.selectNodeContents(cell);
      const s = getSelection(); s.removeAllRanges(); s.addRange(r); return true;
      """, arguments: [:], in: nil, contentWorld: .page) as? Bool
    XCTAssertEqual(found, true)
    try await waitUntil(seconds: 10, failing: "the selection is reported") { comments.selection?.quote.exact == "beta, two" }
    comments.beginAdding()
    let didSave = await comments.saveDraft("Two names in one cell.")
    XCTAssertTrue(didSave)
    let saved = try Data(contentsOf: root.appendingPathComponent(CommentsFile.path(for: "rows.csv")))
    XCTAssertTrue(String(decoding: saved, as: UTF8.self).contains("Two names in one cell."))
    comments.setTarget(nil); composition.documentRenderer.stop(); await composition.documentRenderer.finishStopping()
    window.contentView = nil; await composition.stop()

    (composition, comments, window) = try await open()
    try await waitUntil(seconds: 10, failing: "the comment is found again") { comments.entries.first?.placement == .found }
    comments.setTarget(nil); composition.documentRenderer.stop(); await composition.documentRenderer.finishStopping()
    window.contentView = nil; await composition.stop()
  }

  // MARK: Review of Task 116, items 1 to 3

  private func photo(_ name: String, in store: LibraryStore) throws -> PhotoItem {
    try XCTUnwrap(store.visiblePhotos.first { $0.name == name })
  }

  /// Shows `photo` as the file view does and waits until its page is drawn, failing with the reader's error if it is
  /// not; answers the error and the text of the page's `article pre`, nil for a page that has none.
  private func showSettled(_ photo: PhotoItem, in store: LibraryStore) async throws -> (error: String?, text: String?) {
    let renderer = store.documentRenderer
    let window = QuietWindow(size: NSSize(width: 700, height: 500), styleMask: [.titled])
    window.contentView = renderer.webView
    defer { window.contentView = nil }
    store.showFile(photo)
    let path = store.documentPath(photo), location = store.documentLocation
    store.previews.showDocument(photo, path: path, location: try XCTUnwrap(location))
    try await waitUntil(seconds: 10, failing: "\(photo.name) is drawn: \(renderer.error ?? "no error")") {
      renderer.isShowing(path: path, location: location)
    }
    let text = try await renderer.webView.evaluateJavaScript("document.querySelector('article pre')?.textContent ?? null") as? String
    return (renderer.error, text)
  }

  /// Finding A: a table or notebook within 2 MiB that the shared page refuses reads as text exactly as before Task
  /// 116, with no error; a valid one renders.
  func testAFileTheRenderedPageRefusesReadsAsTextWithNoError() async throws {
    let many = String(repeating: Array(repeating: "0", count: 100).joined(separator: ",") + "\n", count: 2_000)
    let long = #"{"nbformat": 4, "nbformat_minor": 5, "metadata": {}, "cells": ["#
      + Array(repeating: #"{"cell_type": "code", "source": "1", "outputs": []}"#, count: 2_100).joined(separator: ", ") + "]}"
    let refused: [String: String] = [
      "Many.csv": many,
      "Screen.csv": "size,label\n\"5\" screen,small\n",
      "Notes.csv": "\"Draft\" by the team, read before Friday\n",
      "Old.ipynb": ##"{"nbformat": 3, "nbformat_minor": 0, "metadata": {}, "worksheets": [{"cells": [{"cell_type": "markdown", "source": ["# Old"]}]}]}"##,
      "Long.ipynb": long
    ]
    XCTAssertLessThan(many.utf8.count, StructuredPreview.limit)
    var files = refused.mapValues { Data($0.utf8) }
    files["Rows.csv"] = Self.csv
    let store = try await openLibrary(files)
    for name in refused.keys.sorted() {
      guard let shown = try? await showSettled(try photo(name, in: store), in: store) else { continue }
      XCTAssertNil(shown.error, name)
      XCTAssertEqual(shown.text, refused[name], "\(name) reads as text, as before")
      XCTAssertEqual(store.documentRenderer.displayedDocument?.kind, .text, name)
      XCTAssertEqual(store.documentRenderer.displayedDocument?.rendersStructured, false, "\(name) offers no Rendered/Source switch")
    }
    let shown = try await showSettled(try photo("Rows.csv", in: store), in: store)
    XCTAssertNil(shown.error)
    XCTAssertNil(shown.text, "a valid table renders")
    XCTAssertEqual(store.documentRenderer.displayedDocument?.kind, Self.renderedCSV)
    XCTAssertEqual(store.documentRenderer.displayedDocument?.rendersStructured, true)
  }

  /// Finding B: a table listed under 2 MiB whose bytes are over it when read reads as text, with no error.
  func testATableThatGrewPastTheRenderedLimitReadsAsText() async throws {
    let store = try await openLibrary(["Grown.csv": Self.csv])
    let grown = try photo("Grown.csv", in: store)
    let big = "a,b\n" + String(repeating: "1,2\n", count: StructuredPreview.limit / 4 + 1)
    try Data(big.utf8).write(to: root.appendingPathComponent("Grown.csv"))
    let shown = try await showSettled(grown, in: store)
    XCTAssertNil(shown.error)
    XCTAssertEqual(shown.text?.utf8.count, big.utf8.count)
    XCTAssertEqual(store.documentRenderer.displayedDocument?.rendersStructured, false)
    XCTAssertEqual(store.documentRenderer.documentLimit, PreviewLimits.document, "a table is read up to the text limit")
  }

  /// Finding D: switching Table Preview or Notebook Preview leaves an open text file alone, and changes an open table
  /// or notebook between rendered and text.
  func testSwitchingEitherPluginLeavesAnOpenTextFileAlone() async throws {
    let store = try await openLibrary([
      "Log.txt": Data((1...400).map { "line \($0)" }.joined(separator: "\n").utf8),
      "Rows.csv": Self.csv,
      "Cells.ipynb": Data(##"{"cells":[{"cell_type":"markdown","source":"# Heading"}]}"##.utf8)
    ])
    let previews = store.previews, renderer = store.documentRenderer
    let log = try photo("Log.txt", in: store), rows = try photo("Rows.csv", in: store), cells = try photo("Cells.ipynb", in: store)
    let window = QuietWindow(size: NSSize(width: 700, height: 500), styleMask: [.titled])
    window.contentView = renderer.webView
    defer { window.contentView = nil }
    store.showFile(log)
    let path = store.documentPath(log), location = try XCTUnwrap(store.documentLocation)
    previews.showDocument(log, path: path, location: location)
    try await waitUntil(seconds: 10, failing: "the log is drawn") { renderer.isShowing(path: path, location: location) }
    _ = try await renderer.webView.evaluateJavaScript("window.scrollTo(0, 600); 1")
    let loads = renderer.finishedLoads
    var shownID = previews.settingsID(for: log)
    /// What the file view does when the format serving the file on show changes: it shows the file again.
    func viewFollows() {
      let id = previews.settingsID(for: log)
      if id != shownID, previews.enabledKinds.contains(previews.kind(for: log)) {
        shownID = id
        previews.showDocument(log, path: path, location: location)
      }
    }
    let ids = (rows: previews.settingsID(for: rows), cells: previews.settingsID(for: cells))
    try await previews.setPlugin(PreviewPlugins.table, enabled: false)
    viewFollows()
    XCTAssertNotEqual(previews.settingsID(for: rows), ids.rows, "an open table goes to text")
    XCTAssertEqual(previews.settingsID(for: cells), ids.cells)
    try await previews.setPlugin(PreviewPlugins.notebook, enabled: false)
    viewFollows()
    XCTAssertNotEqual(previews.settingsID(for: cells), ids.cells, "an open notebook goes to text")
    try await previews.setPlugin(PreviewPlugins.table, enabled: true)
    viewFollows()
    try await previews.setPlugin(PreviewPlugins.notebook, enabled: true)
    viewFollows()
    XCTAssertEqual(previews.settingsID(for: rows), ids.rows)
    XCTAssertEqual(previews.settingsID(for: cells), ids.cells)
    try await Task.sleep(for: .milliseconds(300))
    XCTAssertEqual(renderer.finishedLoads, loads, "the text file was not loaded again")
    let scrolled = try await renderer.webView.evaluateJavaScript("window.scrollY") as? Double
    XCTAssertEqual(scrolled ?? 0, 600, accuracy: 1, "the text file keeps its place")

    // An open table goes to text when Table Preview is switched off and back when it is on, as the file view shows
    // it again on the change.
    store.showFile(rows)
    let rowsPath = store.documentPath(rows)
    previews.showDocument(rows, path: rowsPath, location: location)
    try await waitUntil(seconds: 10, failing: "the table is drawn") {
      renderer.isShowing(path: rowsPath, location: location) && renderer.displayedDocument?.kind == Self.renderedCSV
    }
    for (enabled, kind) in [(false, CommentPageKind.text), (true, Self.renderedCSV)] {
      let before = previews.settingsID(for: rows)
      try await previews.setPlugin(PreviewPlugins.table, enabled: enabled)
      XCTAssertNotEqual(previews.settingsID(for: rows), before)
      previews.showDocument(rows, path: rowsPath, location: location)
      try await waitUntil(seconds: 10, failing: "the table is drawn as \(kind)") {
        renderer.displayedDocument?.path == rowsPath && renderer.displayedDocument?.kind == kind
      }
    }
  }

  /// Finding F: a double click on a notebook that renders behaves as on any page that renders; one that reads as text
  /// offers Export Exact Copy… as before Task 116.
  func testADoubleClickOnANotebookOffersAnExportOnlyWhenItReadsAsText() async throws {
    let store = try await openLibrary([
      "Cells.ipynb": Data(##"{"cells":[{"cell_type":"markdown","source":"# Heading"}]}"##.utf8),
      "Old.ipynb": Data(#"{"nbformat": 3, "worksheets": []}"#.utf8)
    ])
    let cells = try photo("Cells.ipynb", in: store), old = try photo("Old.ipynb", in: store)
    _ = try await showSettled(cells, in: store)
    XCTAssertFalse(store.hasNoPreview(cells), "a notebook that renders")
    _ = try await showSettled(old, in: store)
    XCTAssertTrue(store.hasNoPreview(old), "a notebook read as text, as before")

    // A double click, as on a row of the file tree, decides once the notebook's page is drawn. (The export itself
    // opens a save panel for a file of this Mac, so the test asks only for the decision.)
    for (photo, offered) in [(cells, false), (old, true)] {
      store.showFile(photo)
      store.previews.showDocument(photo, path: store.documentPath(photo), location: try XCTUnwrap(store.documentLocation))
      let renderer = store.documentRenderer
      let window = QuietWindow(size: NSSize(width: 700, height: 500), styleMask: [.titled])
      window.contentView = renderer.webView
      let decided = await store.hasNoPreviewOnceShown(photo)
      window.contentView = nil
      XCTAssertEqual(decided, offered, photo.name)
    }

    try await store.previews.setPlugin(PreviewPlugins.notebook, enabled: false)
    _ = try await showSettled(cells, in: store)
    XCTAssertTrue(store.hasNoPreview(cells), "with Notebook Preview off, as before")
    let decided = await store.hasNoPreviewOnceShown(cells)
    XCTAssertTrue(decided, "with Notebook Preview off the offer is made, as before")
  }

  /// Finding G: a table renders only while Text files is on and a notebook only while Other files is on; with that
  /// Q1 of the fourth review: Notebook Preview or Table Preview on, with the node that renders failed. Its file still
  /// lists as its kind and is still tried rendered, as the declaration places it; with no node to render it the file
  /// reads as text with no error, as at 8e6d4d5. The Plugins window reports the rendering as not working until fixed
  /// and nothing as still in effect, through the same composer the window draws from.
  func testAPreviewPluginWhoseNodeFailedReadsItsFilesAsTextAndIsReportedNotWorking() async throws {
    let cases: [(PluginDescriptor, String, String, Data, String)] = [
      (PreviewPlugins.notebook, "preview.notebook", "Cells.ipynb",
       Data(##"{"cells":[{"cell_type":"markdown","source":"# Heading"}]}"##.utf8), "Renders .ipynb files"),
      (PreviewPlugins.table, "preview.table", "Rows.csv", Self.csv, "Renders .csv files"),
    ]
    let reason = "Failed for this check."
    for (plugin, node, name, data, effect) in cases {
      let store = try await openLibrary([name: data], plugins: ReaderTestHost.plugins.failing(plugin, node: node, reason: reason))
      let previews = store.previews
      await previews.runtime.settled()
      let composer = PluginComposer(runtime: previews.runtime, isEnabled: { _ in true }, setEnabled: { _, _ in })
      let report = composer.report(of: plugin)
      XCTAssertTrue(report.failing.map(\.id).contains(node), "\(report.failing)")
      XCTAssertNil(report.stillInEffect, plugin.title)
      let blocked = PreviewFileTypes.notebook.contains((name as NSString).pathExtension) ? [effect]
        : PreviewFileTypes.table.sorted().map { "Renders .\($0) files" }
      XCTAssertEqual(report.notWorking, "Not working until fixed: "
        + blocked.map { $0 + " (Failed: \(reason))" }.joined(separator: ", "), plugin.title)
      XCTAssertTrue(report.notWorking?.contains(effect) == true)
      let photo = try photo(name, in: store)
      XCTAssertTrue(previews.mayRenderStructured(photo), "\(name) is still tried rendered")
      let shown = try await showSettled(photo, in: store)
      XCTAssertNil(shown.error, name)
      XCTAssertEqual(shown.text, String(decoding: data, as: UTF8.self), "\(name) reads as text")
      XCTAssertEqual(store.documentRenderer.displayedDocument?.rendersStructured, false, name)
    }
  }

  /// kind off the file has no preview, as before Task 116.
  func testATableNeedsTextFilesAndANotebookNeedsOtherFiles() async throws {
    let store = try await openLibrary([
      "Rows.csv": Self.csv,
      "Cells.ipynb": Data(##"{"cells":[{"cell_type":"markdown","source":"# Heading"}]}"##.utf8)
    ])
    let previews = store.previews
    let rows = try photo("Rows.csv", in: store), cells = try photo("Cells.ipynb", in: store)
    try await previews.setEnabled("text", false)
    XCTAssertFalse(previews.enabledKinds.contains(previews.kind(for: rows)), "Text files off: no preview of a table")
    XCTAssertFalse(previews.mayRenderStructured(rows))
    XCTAssertTrue(previews.enabledKinds.contains(previews.kind(for: cells)))
    try await previews.setEnabled("text", true)
    try await previews.setEnabled("file", false)
    XCTAssertFalse(previews.enabledKinds.contains(previews.kind(for: cells)), "Other files off: no preview of a notebook")
    XCTAssertFalse(previews.mayRenderStructured(cells))
    XCTAssertTrue(previews.enabledKinds.contains(previews.kind(for: rows)))
  }
}
