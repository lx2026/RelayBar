import AppKit
import CompositionFixtures
import DocumentReview
import HouseStyle
import MarkdownRendering
import PDFKit
import PreviewSupport
import ReaderCore
import RemoteHostContracts
import SwiftData
import SwiftUI
import WebKit
import XCTest
@testable import ReaderViews
@testable import ReaderKit

/// A PDF in RelayBar's reader (Task 118): its own format and viewer, its pages and outline through the shared reader,
/// the find bar stepping through its matches, a host's PDF through the download of originals up to 100 MiB, a lock and
/// a damaged file said plainly, its text in file search and its first page as a tile on this Mac, and links that go
/// no further than a host page's links do. Everything runs in hidden windows.
@MainActor
final class PDFViewerTests: XCTestCase {
  private func openLibrary(_ files: [String: Data]) async throws -> (LibraryStore, ModelContainer) {
    let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let root = temporary.appendingPathComponent("Harbour")
    addTeardownBlock { try? FileManager.default.removeItem(at: temporary) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    for (index, (name, data)) in files.sorted(by: { $0.key < $1.key }).enumerated() {
      let url = root.appendingPathComponent(name)
      try data.write(to: url)
      try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000 + Double(index))],
                                            ofItemAtPath: url.path)
    }
    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    addTeardownBlock { withExtendedLifetime(model) {} }
    let id = UUID()
    let bookmark = try root.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    model.mainContext.insert(LibraryRootRecord(id: id, displayName: root.lastPathComponent, bookmarkData: bookmark))
    try model.mainContext.save()
    let suite = "ReaderPDF.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let store = LibraryStore(defaults: defaults, previews: ReaderComposition().startingWith(subfolders: false))
    await store.start(modelContext: model.mainContext)
    addTeardownBlock { await store.shutdown() }
    await store.openRecent(id)
    return (store, model)
  }

  private func photo(_ name: String, in store: LibraryStore) throws -> PhotoItem {
    try XCTUnwrap(store.visiblePhotos.first { $0.name == name }, "no \(name) among \(store.visiblePhotos.map(\.name))")
  }

  func testAPDFIsAFormatOfItsOwnAndStaysAmongTheOtherFiles() async throws {
    let facts = BuiltInKinds.catalog.facts(forExtension: "PDF")
    XCTAssertEqual(facts.id, "pdf")
    XCTAssertNil(PhotoFormat(pathExtension: "pdf"), "a PDF is never paired with companions as media are")
    XCTAssertEqual(facts.viewer, .pdf)
    XCTAssertEqual(facts.symbol, "doc.richtext")
    XCTAssertTrue(FileTypeFilter.other.includes(facts))
    XCTAssertFalse(FileTypeFilter.documents.includes(facts))
    let (store, _) = try await openLibrary(["Report.pdf": PDFFixtures.make(), "Report.json": Data("{}".utf8)])
    let pdf = try photo("Report.pdf", in: store)
    XCTAssertNotNil(store.visiblePhotos.first { $0.name == "Report.json" }, "the JSON beside it is still its own file")
    XCTAssertEqual(pdf.kind, "pdf")
    XCTAssertEqual(pdf.typeName, "PDF")
    XCTAssertEqual(pdf.kindChip, "PDF")
    XCTAssertEqual(pdf.kindDescription, "PDF file")
    XCTAssertEqual(store.previews.kind(for: pdf), "pdf")
    XCTAssertTrue(store.previews.showsOwnKind(pdf))
    XCTAssertFalse(store.hasNoPreview(pdf))
    XCTAssertTrue(ReaderComposition.descriptors.contains { $0.id == "pdf" && $0.title == "PDF" && $0.maximumBytes == 100 << 20 })
    // With PDF off in Settings, a PDF is another file, as it was before it had a viewer.
    try await store.previews.setEnabled("pdf", false)
    XCTAssertEqual(store.previews.kind(for: pdf), "file")
    XCTAssertFalse(store.previews.showsOwnKind(pdf))
    XCTAssertTrue(store.hasNoPreview(pdf))
  }

  func testALocalPDFOpensWithItsPagesAndOutline() async throws {
    let (store, _) = try await openLibrary(["Report.pdf": PDFFixtures.make()])
    let session = try await store.previews.open(try photo("Report.pdf", in: store))
    let reading = try XCTUnwrap(session.content.opened as? PDFReading)
    XCTAssertEqual(reading.pageCount, 3)
    XCTAssertEqual(reading.outline.map(\.title), ["Harbour report", "Tides", "Weather"])
    await session.close()
  }

  func testALockedOrDamagedPDFSaysWhy() async throws {
    let (store, _) = try await openLibrary(["Locked.pdf": PDFFixtures.make(password: "fixture-secret"),
                                            "Broken.pdf": Data("%PDF-1.4 broken".utf8)])
    do { _ = try await store.previews.open(try photo("Locked.pdf", in: store)); XCTFail("a locked PDF opened") }
    catch { XCTAssertEqual(error.localizedDescription, "This PDF is protected by a password.") }
    do { _ = try await store.previews.open(try photo("Broken.pdf", in: store)); XCTFail("a damaged PDF opened") }
    catch { XCTAssertEqual(error.localizedDescription, "The file may be damaged or unavailable.") }
  }

  func testAPDFOverItsLimitIsRefusedBeforeItIsRead() async throws {
    let (store, _) = try await openLibrary(["Chart.pdf": PDFFixtures.large(2 << 20)])
    try await store.previews.setMaximumBytes("pdf", 1 << 20)
    do { _ = try await store.previews.open(try photo("Chart.pdf", in: store)); XCTFail("a PDF over the limit opened") }
    catch { XCTAssertEqual(error.localizedDescription, "This file exceeds the PDF preview limit.") }
  }

  /// The find bar's own controller, with its own wording, steps through a PDF's matches once the PDF is on show.
  func testTheFindBarStepsThroughAPDFsMatches() async throws {
    QuietWindow.prepareTestProcess()
    let (store, catalog) = try await openLibrary(["Report.pdf": PDFFixtures.make(), "Notes.md": Data("# Notes\n\nharbour\n".utf8)])
    let host = NSHostingView(rootView: ReaderRootView(store: store, modelContainer: catalog))
    let window = QuietWindow(size: NSSize(width: 1100, height: 680), styleMask: [.titled, .fullSizeContentView])
    window.contentView = host
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    store.showFile(try photo("Report.pdf", in: store))
    let find = store.documentRenderer.find
    find.open()
    find.setQuery("harbour")
    try await waitUntil(seconds: 10, failing: "the PDF's matches are counted") { find.count == 5 }
    XCTAssertEqual(find.status, "1 of 5")
    find.step(1)
    XCTAssertEqual(find.status, "2 of 5")
    find.step(-1); find.step(-1)
    XCTAssertEqual(find.status, "5 of 5", "stepping back from the first wraps")
    let view = try XCTUnwrap(pdfView(in: host))
    XCTAssertEqual(view.highlightedSelections?.count, 5, "every match is marked")
    XCTAssertEqual(view.document?.index(for: try XCTUnwrap(view.currentSelection?.pages.first)), 2, "the last is on the third page")
    // Back on a page, the bar drives the page again, with the query kept.
    store.showFile(try photo("Notes.md", in: store))
    try await waitUntil(seconds: 10, failing: "the page's match is counted") { find.count == 1 }
  }

  /// Return pressed while the find bar's search of a long PDF runs is not lost: when the search answers, the first match
  /// is current and the bar counts; Shift-Return goes to the last. The bar counts nothing while the search runs, as for
  /// a page.
  func testReturnWhileAPDFSearchRunsGoesToTheFirstMatchAndCounts() async throws {
    let reading = try PDFReading(data: PDFFixtures.long(400))
    let find = DocumentFind(web: WKWebView())
    find.open()
    find.show(viewer: PDFFind(reading: reading))
    for (delta, position) in [(1, 1), (-1, 111)] {
      find.setQuery("")
      find.setQuery("page 1")
      XCTAssertEqual(find.status, "", "nothing is counted while the search runs")
      find.step(delta)
      try await waitUntil(seconds: 30, failing: "the bar counts after Return (\(delta))") { find.count != nil }
      XCTAssertEqual(find.count, 111)
      XCTAssertEqual(find.position, position)
    }
  }

  /// A change elsewhere in the folder, or Refresh, leaves an open PDF as it is: not read again, on the same page and
  /// match. A change to the PDF itself reads it again, keeping the page, the zoom and the match where they still exist.
  func testAnOpenPDFIsReadAgainOnlyWhenItChangesAndKeepsItsPlace() async throws {
    QuietWindow.prepareTestProcess()
    let (store, catalog) = try await openLibrary(["Report.pdf": PDFFixtures.make()])
    let host = NSHostingView(rootView: ReaderRootView(store: store, modelContainer: catalog))
    let window = QuietWindow(size: NSSize(width: 1100, height: 680), styleMask: [.titled, .fullSizeContentView])
    window.contentView = host
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    let report = try photo("Report.pdf", in: store)
    store.showFile(report)
    try await waitUntil(seconds: 10, failing: "the PDF is shown") { self.pdfView(in: host)?.document != nil }
    let view = try XCTUnwrap(pdfView(in: host))
    let first = try XCTUnwrap(view.document)
    let find = store.documentRenderer.find
    find.open()
    find.setQuery("harbour")
    try await waitUntil(seconds: 10, failing: "the PDF's matches are counted") { find.count == 5 }
    find.step(1); find.step(1); find.step(1)
    try await waitUntil(seconds: 10, failing: "the fourth match is current") { find.position == 4 }
    view.scaleFactor = view.scaleFactor * 1.5
    let zoom = view.scaleFactor
    view.go(to: try XCTUnwrap(first.page(at: 1)))
    try await waitUntil(seconds: 5, failing: "the second page is on show") { view.currentPage.map(first.index(for:)) == 1 }
    // Another file in the folder, then Refresh: the PDF is not read again and stays where it is.
    try Data("# Notes\n".utf8).write(to: report.url.deletingLastPathComponent().appendingPathComponent("Notes.md"))
    let revision = store.documentRevision
    store.refresh()
    try await waitUntil(seconds: 10, failing: "the folder is read again") {
      store.documentRevision > revision && store.visiblePhotos.contains { $0.name == "Notes.md" }
    }
    try await Task.sleep(for: .milliseconds(400))
    XCTAssertTrue(view.document === first, "an unchanged PDF is not read again")
    XCTAssertEqual(view.currentPage.map(first.index(for:)), 1, "the page on show stays")
    XCTAssertEqual(find.status, "4 of 5", "the match stays")
    // The PDF itself changes: it is read again, on the same page, at the same zoom, with the match kept.
    var pages = PDFFixtures.report
    pages.append(PDFFixtures.Page(["Appendix", "", "One more harbour."]))
    try PDFFixtures.make(pages).write(to: report.url)
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_800_000_000)], ofItemAtPath: report.url.path)
    store.refresh()
    try await waitUntil(seconds: 10, failing: "the changed PDF is read again") { view.document !== first && view.document?.pageCount == 4 }
    let second = try XCTUnwrap(view.document)
    try await waitUntil(seconds: 5, failing: "the match is found again") { find.count == 6 }
    XCTAssertEqual(find.status, "4 of 6", "the match is kept where it still exists")
    XCTAssertEqual(view.scaleFactor, zoom, accuracy: 0.01, "the zoom is kept")
    XCTAssertEqual(view.currentPage.map(second.index(for:)), 1, "the page is kept")
  }

  /// A local PDF that failed for a passing reason is tried again by Refresh, and Retry is offered for it as the page
  /// viewer offers it for a local Markdown file; an unchanged PDF on show is still not read again by Refresh.
  func testRefreshTriesAFailedLocalPDFAgain() async throws {
    QuietWindow.prepareTestProcess()
    let (store, catalog) = try await openLibrary(["Report.pdf": PDFFixtures.make()])
    let host = NSHostingView(rootView: ReaderRootView(store: store, modelContainer: catalog))
    let window = QuietWindow(size: NSSize(width: 1100, height: 680), styleMask: [.titled, .fullSizeContentView])
    window.contentView = host
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    let report = try photo("Report.pdf", in: store)
    // Unreadable for a while: its listing, date and size stay as they were.
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: report.url.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: report.url.path) }
    store.showFile(report)
    try await waitUntil(seconds: 10, failing: "the unreadable PDF fails") { self.pdfView(in: host)?.model?.failure != nil }
    XCTAssertNil(pdfView(in: host)?.document)
    XCTAssertTrue(PDFReader.offersRetry, "Retry is offered for a local PDF, as the page viewer offers it for a local Markdown file")
    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: report.url.path)
    store.refresh()
    try await waitUntil(seconds: 10, failing: "Refresh reads the failed PDF again") { self.pdfView(in: host)?.document != nil }
    let shown = try XCTUnwrap(pdfView(in: host)?.document)
    let revision = store.documentRevision
    store.refresh()
    try await waitUntil(seconds: 10, failing: "the folder is read again") { store.documentRevision > revision }
    try await Task.sleep(for: .milliseconds(400))
    XCTAssertTrue(pdfView(in: host)?.document === shown, "an unchanged PDF on show is not read again")
  }

  /// A locked PDF is not offered Retry, since reading it again cannot help; one that failed for another reason is.
  func testALockedPDFIsNotOfferedRetry() async throws {
    QuietWindow.prepareTestProcess()
    let (store, catalog) = try await openLibrary(["Locked.pdf": PDFFixtures.make(password: "fixture-secret"),
                                                  "Broken.pdf": Data("not a PDF".utf8)])
    let host = NSHostingView(rootView: ReaderRootView(store: store, modelContainer: catalog))
    let window = QuietWindow(size: NSSize(width: 1100, height: 680), styleMask: [.titled, .fullSizeContentView])
    window.contentView = host
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    let locked = try photo("Locked.pdf", in: store), broken = try photo("Broken.pdf", in: store)
    store.showFile(locked)
    try await waitUntil(seconds: 10, failing: "the locked PDF fails") {
      self.pdfView(in: host)?.model?.failure != nil && self.pdfView(in: host)?.model?.loaded == locked.fileStamp
    }
    XCTAssertEqual(pdfView(in: host)?.model?.failureIsLocked, true)
    store.showFile(broken)
    try await waitUntil(seconds: 10, failing: "the damaged PDF fails") {
      self.pdfView(in: host)?.model?.failure != nil && self.pdfView(in: host)?.model?.loaded == broken.fileStamp
    }
    XCTAssertEqual(pdfView(in: host)?.model?.failureIsLocked, false)
  }

  /// One PDF replacing another from a slow host, as the page viewer replaces a page: the PDF before becomes a picture
  /// that takes no clicks or keys, find lets go of it, the spinner comes after the wait, then the next PDF is on show.
  func testAPDFReplacingAPDFFromASlowHostIsHeldAsAPictureThenTheSpinner() async throws {
    QuietWindow.prepareTestProcess()
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderPDFSwap-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    let fixture = DocumentBrokerFixture(root: root)
    await fixture.put("First.pdf", PDFFixtures.make())
    await fixture.put("Second.pdf", PDFFixtures.make(PDFFixtures.report.reversed()))
    let features = ReaderComposition(host: fixture.host)
    _ = try await features.client.catalog()
    let source = HostSource(id: String(repeating: "d", count: 64), name: "Documents")
    let listing = try await features.client.list(source: source, path: "/project")
    let first = try XCTUnwrap(listing.files.first { $0.name == "First.pdf" })
    let second = try XCTUnwrap(listing.files.first { $0.name == "Second.pdf" })
    let model = PDFReaderModel()
    let window = QuietWindow(size: NSSize(width: 600, height: 800))
    window.contentView = model.view
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    let find = DocumentFind(web: WKWebView())
    find.open()
    find.setQuery("harbour")
    await model.load(first, previews: features, find: find)
    XCTAssertEqual(model.shownFile, first.id)
    try await waitUntil(seconds: 5, failing: "the matches are counted") { find.count != nil }
    XCTAssertEqual(find.count, 5)
    let before = try XCTUnwrap(model.view.document)
    await fixture.setFetchDelay(.milliseconds(900))
    let loading = Task { await model.load(second, previews: features, find: find) }
    try await waitUntil(seconds: 2, failing: "the PDF before is let go") { model.shownFile == nil }
    XCTAssertNotNil(model.outgoing, "the PDF before is held as a picture")
    XCTAssertNil(model.view.document, "the PDF before is no longer live under the next file's name")
    XCTAssertTrue(model.swap.isHolding)
    XCTAssertNil(find.count, "find has let go of the PDF before")
    find.step(1)
    XCTAssertEqual(find.status, "", "a step reaches nothing")
    XCTAssertNotEqual(model.view.document, before)
    try await waitUntil(seconds: 2, failing: "the spinner comes after the wait") { model.swap.phase == .waiting }
    XCTAssertFalse(model.swap.isHolding, "the picture goes when the spinner comes")
    await loading.value
    XCTAssertEqual(model.shownFile, second.id)
    XCTAssertEqual(model.swap.phase, .shown)
    let shownPage = try XCTUnwrap(model.view.currentPage)
    XCTAssertEqual(model.reading?.isDrawn(shownPage), true, "ready only once the page on show is drawn")
    try await waitUntil(seconds: 5, failing: "the next PDF's matches are counted") { find.count != nil }
    XCTAssertEqual(find.count, 5, "find takes the next PDF with the query kept")
    XCTAssertEqual(model.view.document?.page(at: 0)?.string?.hasPrefix("Weather"), true)
    model.close(find: find)
    await features.stop()
  }

  /// Moving on while the next PDF waits for its page to be drawn lets go of the PDF before it: after A, then B left
  /// during its wait, then C, only C is open; after A, then B left during its wait, then a Markdown file, none is.
  func testALoadCutShortLetsGoOfEveryPDFNoLongerOnShow() async throws {
    let (store, _) = try await openLibrary(["A.pdf": PDFFixtures.pages(5), "B.pdf": PDFFixtures.pages(3),
                                            "C.pdf": PDFFixtures.pages(2)])
    let previews = store.previews
    let open = { previews.registry.openSessions(kind: "pdf") }
    for ending in ["C", "Markdown"] {
      // Out of a window nothing is drawn, so each load waits the whole draw wait, long enough to move on within it.
      let model = PDFReaderModel()
      let find = DocumentFind(web: WKWebView())
      await model.load(try photo("A.pdf", in: store), previews: previews, find: find)
      XCTAssertEqual(open(), 1)
      let b = try photo("B.pdf", in: store)
      let loading = Task { await model.load(b, previews: previews, find: find) }
      try await waitUntil(seconds: 5, failing: "B is in its draw wait") { model.view.document?.pageCount == 3 }
      loading.cancel()
      await loading.value
      XCTAssertNotEqual(model.swap.phase, .shown, "B was left during its draw wait")
      try await waitUntil(seconds: 5, failing: "A is let go once B is in the view, \(open()) are open") { open() == 1 }
      if ending == "C" {
        await model.load(try photo("C.pdf", in: store), previews: previews, find: find)
        try await waitUntil(seconds: 5, failing: "only C is open, \(open()) are") { open() == 1 }
        XCTAssertEqual(model.view.document?.pageCount, 2)
        model.close(find: find)
      } else {
        model.close(find: find)
      }
      try await waitUntil(seconds: 5, failing: "none is open after \(ending), \(open()) are") { open() == 0 }
    }
  }

  /// A PDF shows the details it showed before it had a viewer, its type and file size among them, and its outline
  /// above them when it has one and there is room, as a Markdown file's "On this page" has its headings above where it
  /// is and when it changed. Shown until Hide Details, which hides both.
  func testAPDFShowsItsDetailsAndItsOutlineWithThem() async throws {
    QuietWindow.prepareTestProcess()
    let (store, catalog) = try await openLibrary(["Report.pdf": PDFFixtures.make(), "Plain.pdf": PDFFixtures.pages(2)])
    let host = NSHostingView(rootView: ReaderRootView(store: store, modelContainer: catalog))
    let window = QuietWindow(size: NSSize(width: 1400, height: 760), styleMask: [.titled, .fullSizeContentView])
    window.contentView = host
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    store.showFile(try photo("Plain.pdf", in: store))
    try await waitUntil(seconds: 10, failing: "the PDF's details are read") {
      store.metadata.identity.contains { $0.label == "File size" }
    }
    XCTAssertTrue(store.showsInfo, "a PDF's details show until Hide Details, as a Markdown file's outline does")
    XCTAssertTrue(store.metadata.identity.contains { $0.label == "Type" })
    let room = DocumentReader.outlineRoom
    XCTAssertEqual(PDFReader.rail(showsRail: true, outline: false, shown: true, width: room), .details,
                   "a PDF with no outline shows its details")
    XCTAssertEqual(PDFReader.rail(showsRail: true, outline: true, shown: true, width: room), .outline,
                   "a PDF with an outline shows it with its details under it")
    XCTAssertEqual(PDFReader.rail(showsRail: true, outline: true, shown: true, width: room - 1), .details,
                   "with no room for the outline, the details alone")
    XCTAssertEqual(PDFReader.rail(showsRail: true, outline: true, shown: false, width: room), .details,
                   "while it is read, its details")
    XCTAssertEqual(PDFReader.rail(showsRail: false, outline: true, shown: true, width: room), PDFRail.none)
    store.toggleInfo()
    XCTAssertFalse(store.showsInfo, "Hide Details hides both")
  }

  /// The picture held while the viewer changes is of what was on screen: behind the message for a PDF that can no
  /// longer be read, the pages of the PDF before are not drawn into it.
  func testTheHeldPictureOfAPDFIsOfWhatWasOnScreen() async throws {
    QuietWindow.prepareTestProcess()
    let (store, catalog) = try await openLibrary(["Report.pdf": PDFFixtures.make()])
    let host = NSHostingView(rootView: ReaderRootView(store: store, modelContainer: catalog))
    let window = QuietWindow(size: NSSize(width: 1100, height: 680), styleMask: [.titled, .fullSizeContentView])
    window.contentView = host
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    let report = try photo("Report.pdf", in: store)
    store.showFile(report)
    try await waitUntil(seconds: 10, failing: "readable pages are pictured") {
      host.layoutSubtreeIfNeeded()
      return self.pdfView(in: host)?.document != nil && PDFViewerSession.pages(in: host) != nil
    }
    try Data("%PDF-1.4 damaged".utf8).write(to: report.url)
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_800_000_000)], ofItemAtPath: report.url.path)
    store.refresh()
    try await waitUntil(seconds: 10, failing: "the damaged PDF's pages are not pictured behind its message") {
      host.layoutSubtreeIfNeeded()
      return PDFViewerSession.pages(in: host) == nil
    }
  }

  /// Arrowing from A to B to C before B is drawn: the picture held for C, and the one the window takes on leaving the
  /// PDF viewer, is still A, which is what the person last saw, never B, which was under A's picture all along.
  func testAPDFLeftWhileTheOneBeforeWasHeldOverItIsNeverPictured() async throws {
    QuietWindow.prepareTestProcess()
    let (store, _) = try await openLibrary(["A.pdf": PDFFixtures.pages(5), "B.pdf": PDFFixtures.pages(3),
                                            "C.pdf": PDFFixtures.pages(2)])
    // Long waits, so B stays under A's picture until C is chosen however busy the Mac is.
    let model = PDFReaderModel(drawWait: .seconds(600), swapDelay: 600)
    let find = DocumentFind(web: WKWebView())
    let window = QuietWindow(size: NSSize(width: 600, height: 800))
    window.contentView = model.view
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    let (pa, pb, pc) = (try photo("A.pdf", in: store), try photo("B.pdf", in: store), try photo("C.pdf", in: store))
    await model.load(pa, previews: store.previews, find: find)
    XCTAssertEqual(model.swap.phase, .shown)
    // Out of the window and with no room, nothing more is drawn: B waits under A's picture. Out of the window alone is
    // not enough: PDFKit's tile pool still draws a page it has laid out, off the main thread. The room goes once A's
    // picture is taken, as B starts to load, and before B's pages are in the view.
    window.contentView = nil
    let b = Task { await model.load(pb, previews: store.previews, find: find) }
    for _ in 0..<100_000 where model.outgoing == nil { await Task.yield() }
    XCTAssertNotNil(model.outgoing, "A's picture is taken as B starts to load")
    XCTAssertNil(model.view.document, "B's pages are not in the view yet")
    model.view.frame = .zero
    try await waitUntil(seconds: 10, failing: "B is in the view") { model.view.document?.pageCount == 3 }
    let pictureOfA = try XCTUnwrap(model.outgoing)
    XCTAssertTrue(model.covered, "B is under A's picture")
    XCTAssertFalse(model.view.seen, "B's pages are not what the person sees")
    XCTAssertNil(PDFViewerSession.pages(in: model.view), "the window does not picture B")
    b.cancel()
    let c = Task { await model.load(pc, previews: store.previews, find: find) }
    try await waitUntil(seconds: 10, failing: "C is in the view") { model.view.document?.pageCount == 2 }
    XCTAssertTrue(model.outgoing === pictureOfA, "the picture held is still A's")
    c.cancel()
    await b.value; await c.value
    model.close(find: find)
  }

  /// With scrollers always shown, PDFKit's scroll view still hides its vertical scroller when the pages fit, and a
  /// fit to the width it leaves made the pages taller than the view, so each layout flipped the scroller and the fit.
  /// Across the heights where the fitted pages are about as tall as the view, the fit holds still from one layout to
  /// the next and the pages never stand taller than the view with no scroller.
  func testAnAlwaysShownScrollerNeverMakesTheFitFlipBackAndForth() async throws {
    QuietWindow.prepareTestProcess()
    let view = ReaderPDFView(frame: NSRect(x: 0, y: 0, width: 600, height: 700))
    let window = QuietWindow(size: NSSize(width: 600, height: 700))
    window.contentView = view
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    view.document = try XCTUnwrap(PDFDocument(data: PDFFixtures.pages(1)))
    window.layoutIfNeeded()
    let scroll = try XCTUnwrap(view.documentView?.enclosingScrollView)
    scroll.scrollerStyle = .legacy
    view.needsLayout = true
    window.layoutIfNeeded()
    for height in stride(from: 700.0, through: 900.0, by: 1.0) {
      window.setContentSize(NSSize(width: 600, height: height))
      window.layoutIfNeeded()
      let scale = view.scaleFactor, fits = view.fits
      for _ in 0..<3 { view.needsLayout = true; window.layoutIfNeeded() }
      XCTAssertEqual(view.scaleFactor, scale, "the fit holds at \(height) points")
      XCTAssertEqual(view.fits, fits, "no fit again at \(height) points")
      // PDFKit's scroll view magnifies its document view, which keeps the pages' own size.
      let documentHeight = try XCTUnwrap(view.documentView).frame.height * scroll.magnification
      if documentHeight > scroll.contentSize.height + 0.5 {
        XCTAssertFalse(scroll.verticalScroller?.isHidden ?? true, "pages taller than the view have a scroller at \(height) points: \(documentHeight) in \(scroll.contentSize) has \(scroll.hasVerticalScroller)")
      }
    }
  }

  func testAHostPDFOf11MiBOpensAndOneOver100MiBIsRefusedUnread() async throws {
    QuietWindow.prepareTestProcess()
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderPDFHost-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    let fixture = DocumentBrokerFixture(root: root)
    let big = PDFFixtures.large(11 << 20)
    XCTAssertGreaterThan(big.count, 11 << 20)
    await fixture.put("Chart.pdf", big)
    await fixture.put("Atlas.pdf", Data(count: (100 << 20) + 1))
    let features = ReaderComposition(host: fixture.host)
    _ = try await features.client.catalog()
    let source = HostSource(id: String(repeating: "d", count: 64), name: "Documents")
    let listing = try await features.client.list(source: source, path: "/project")
    let chart = try XCTUnwrap(listing.files.first { $0.name == "Chart.pdf" })
    let atlas = try XCTUnwrap(listing.files.first { $0.name == "Atlas.pdf" })
    XCTAssertEqual(chart.kind, "pdf")
    XCTAssertFalse(ReaderPDFText.reads(chart.searchFile), "a host's PDF is not read for search")
    XCTAssertFalse(ReaderDocumentText.reads(chart.searchFile))
    let session = try await features.open(chart)
    XCTAssertEqual((session.content.opened as? PDFReading)?.pageCount, 1)
    XCTAssertTrue((session.content.opened as? PDFReading)?.text(page: 0).contains("A large harbour chart") == true)
    await session.close()
    do { _ = try await features.open(atlas); XCTFail("a PDF over 100 MiB opened") }
    catch { XCTAssertEqual(error.localizedDescription, "This file exceeds the PDF preview limit.") }
    let fetched = await fixture.fetches
    XCTAssertEqual(fetched, ["Chart.pdf"], "the PDF over the limit is never fetched")
    // A tile of a host's PDF is not its first page: that would fetch the whole file.
    do { _ = try await features.image(chart, pixels: 256); XCTFail("a host PDF's first page was made") } catch {}
    await features.stop()
  }

  /// A PDF on this Mac is read by its real bytes, not the size it was listed with: one that grew past the limit after
  /// it was listed is refused with the limit's message. Leaving it while it is read stops the read at the next chunk.
  func testALocalPDFIsReadByItsRealBytesAndLeavingStopsTheRead() async throws {
    let (store, _) = try await openLibrary(["Grown.pdf": PDFFixtures.make(), "Large.pdf": PDFFixtures.large(6 << 20)])
    try await store.previews.setMaximumBytes("pdf", 1 << 20)
    let grown = try photo("Grown.pdf", in: store)
    XCTAssertLessThan(grown.fileSize, 1 << 20)
    try PDFFixtures.large(2 << 20).write(to: grown.url)
    do { _ = try await store.previews.open(grown); XCTFail("a PDF that grew past the limit opened") }
    catch { XCTAssertEqual(error.localizedDescription, "This file exceeds the PDF preview limit.") }
    // The read stops at the next megabyte once the person has moved on.
    let large = try photo("Large.pdf", in: store)
    let left = Task { () throws -> Data in
      withUnsafeCurrentTask { $0?.cancel() }
      return try PDFFileRead.read(large.url, limit: 100 << 20, title: "PDF")
    }
    do { _ = try await left.value; XCTFail("a read left behind went on") } catch { XCTAssertTrue(error is CancellationError) }
    let whole = try PDFFileRead.read(large.url, limit: 100 << 20, title: "PDF")
    XCTAssertEqual(whole.count, Int(large.fileSize))
  }

  /// Both reads of a PDF on this Mac, the viewer's and file search's, open the file as a Markdown file's read does:
  /// a symbolic link at the file's name or in a folder above it, and a FIFO, are refused with the Markdown read's own
  /// message, and the FIFO never holds a thread.
  func testBothPDFReadsOpenTheFileAsTheMarkdownReadDoes() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderPDFOpen-\(UUID())")
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    let real = root.appendingPathComponent("real")
    try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
    try PDFFixtures.make().write(to: real.appendingPathComponent("Report.pdf"))
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("Link.pdf"),
                                               withDestinationURL: real.appendingPathComponent("Report.pdf"))
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("linked"), withDestinationURL: real)
    XCTAssertEqual(mkfifo(root.appendingPathComponent("Pipe.pdf").path, 0o600), 0)
    let markdown = DocumentResources(location: .local(root))
    XCTAssertEqual(try PDFFileRead.read(root: root, path: "real/Report.pdf", limit: 1 << 20, title: "PDF"),
                   try Data(contentsOf: real.appendingPathComponent("Report.pdf")), "a plain file is read")
    XCTAssertEqual(try ReaderPDFText.text(root: root, path: "real/Report.pdf")?.text.contains("End of report."), true)
    for path in ["Link.pdf", "linked/Report.pdf", "Pipe.pdf"] {
      var expected: String?
      do { _ = try await markdown.data(at: path, limit: 1 << 20); XCTFail("the Markdown read opened \(path)") }
      catch { expected = error.localizedDescription }
      let viewer: @Sendable () throws -> Data = { try PDFFileRead.read(root: root, path: path, limit: 1 << 20, title: "PDF") }
      let search: @Sendable () throws -> Data = {
        try ReaderPDFText.text(root: root, path: path).map { Data($0.text.utf8) } ?? Data()
      }
      for (read, name) in [(viewer, "viewer"), (search, "search")] {
        let attempt = Task.detached { () -> String? in
          do { _ = try read(); return nil } catch { return error.localizedDescription }
        }
        // A read blocked on the FIFO is let go after a while by opening it for writing, so the test never hangs.
        let pipe = root.appendingPathComponent("Pipe.pdf").path
        let rescue = Task.detached { () -> Bool in
          try await Task.sleep(for: .seconds(10))
          close(open(pipe, O_RDWR))
          return true
        }
        let refused = await attempt.value
        rescue.cancel()
        if (try? await rescue.value) == true { XCTFail("the \(name) read of \(path) blocked"); continue }
        XCTAssertEqual(refused, expected, "the \(name) read of \(path) is refused as the Markdown read refuses it")
      }
    }
  }

  /// A PDF's first page as a tile is made as an image's is: kept in the thumbnail cache, and made again when the file
  /// changes.
  func testAPDFsFirstPageIsKeptAsAnImagesIsAndRedoneWhenTheFileChanges() async throws {
    let (store, _) = try await openLibrary(["Report.pdf": PDFFixtures.make()])
    let pdf = try photo("Report.pdf", in: store)
    let before = ImageRepository.residentBytes
    let first = try await store.previews.image(pdf, pixels: 256)
    let picture = try XCTUnwrap(first.content.image)
    await first.close()
    XCTAssertGreaterThan(ImageRepository.residentBytes, before, "the first page is kept in the thumbnail cache")
    let again = try await store.previews.image(pdf, pixels: 256)
    XCTAssertTrue(again.content.image === picture, "the same first page comes from the cache")
    await again.close()
    try PDFFixtures.make(dark: true).write(to: pdf.url)
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_800_000_000)], ofItemAtPath: pdf.url.path)
    store.refresh()
    try await waitUntil(seconds: 10, failing: "the folder is read again") {
      store.visiblePhotos.first { $0.name == "Report.pdf" }?.modifiedAt != pdf.modifiedAt
    }
    let changed = try await store.previews.image(try photo("Report.pdf", in: store), pixels: 256)
    XCTAssertFalse(changed.content.image === picture, "a changed file's first page is made again")
    await changed.close()
  }

  func testSearchReadsAPDFsTextOnThisMacAndItsFirstPageMakesItsTile() async throws {
    let (store, _) = try await openLibrary(["Report.pdf": PDFFixtures.make()])
    let pdf = try photo("Report.pdf", in: store)
    XCTAssertTrue(ReaderPDFText.reads(pdf.searchFile))
    let text = try XCTUnwrap(try pdfText(pdf)).text
    XCTAssertTrue(text.contains("Boats returned to the harbour each evening."))
    let session = try await store.previews.image(pdf, pixels: 256)
    XCTAssertEqual(session.content.image?.height, 256)
    await session.close()
    try await store.previews.setEnabled("pdf", false)
    do { _ = try await store.previews.image(pdf, pixels: 256); XCTFail("a first page with PDF off") } catch {}
  }

  /// With PDF switched off in Settings a PDF is not searched by its text, as before it had a viewer; on, it is. Its
  /// text is read only while it is unlocked and whole, up to the page and character caps.
  func testFileSearchReadsAPDFsTextOnlyWhilePDFIsOn() async throws {
    let (store, _) = try await openLibrary(["Report.pdf": PDFFixtures.make(), "Locked.pdf": PDFFixtures.make(password: "fixture-secret")])
    try await searchAndSettle(store, "boats returned")
    XCTAssertEqual(store.searchResults.map(\.photo.name), ["Report.pdf"], "on, a PDF is found by its text")
    store.setSearchQuery("")
    try await store.previews.setEnabled("pdf", false)
    try await searchAndSettle(store, "evening")
    XCTAssertEqual(store.searchResults.map(\.photo.name), [], "off, a PDF is not searched by its text")
    store.setSearchQuery("")
    try await store.previews.setEnabled("pdf", true)
    try await searchAndSettle(store, "evening")
    XCTAssertEqual(store.searchResults.map(\.photo.name), ["Report.pdf"])
    store.setSearchQuery("")
    try await waitUntil(seconds: 10, failing: "the folder is listed again") { store.visiblePhotos.count == 2 }
    XCTAssertNil(try pdfText(try photo("Locked.pdf", in: store)), "a locked PDF gives no text")
    let capped = try XCTUnwrap(try PDFReading.searchText(data: Data(contentsOf: try photo("Report.pdf", in: store).url), maximumCharacters: 1_000, maximumPages: 1))
    XCTAssertTrue(capped.contains("Boats returned") && !capped.contains("Tides at"), "reading stops at the page cap")
  }

  func testAPDFsLinksGoNoFurtherThanAHostPagesLinks() {
    let view = ReaderPDFView(frame: .zero)
    var refused: [String] = []
    view.refuse = { refused.append($0) }
    XCTAssertTrue(view.delegate === view.links)
    view.links.pdfViewWillClick(onLink: view, with: URL(fileURLWithPath: "/etc/hosts"))
    view.links.pdfViewWillClick(onLink: view, with: URL(string: "ftp://example.com/file")!)
    XCTAssertEqual(refused, [ReaderLinkNotice.refused(URL(fileURLWithPath: "/etc/hosts")),
                             "Link Not Opened: RelayBar only opens absolute HTTP, HTTPS, and email links."])
    XCTAssertFalse(view.acceptsDraggedFiles)
  }

  func testAPreferenceDocumentFromTheBuildBeforeLoadsWithPDFOn() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("prefs-\(UUID()).json")
    addTeardownBlock { try? FileManager.default.removeItem(at: url) }
    let display = String(decoding: try JSONEncoder().encode(ReaderPreferenceValues()), as: UTF8.self)
    let document = #"{"recentFiles":{},"display":\#(display),"previews":{"text":{"enabled":false,"maximumBytes":1048576}},"importedDocumentLayouts":true}"#
    try Data(#"{"version":1,"preferences":\#(document)}"#.utf8).write(to: url)
    let settings = ReaderPreferences(url: url)
    try settings.load()
    XCTAssertFalse(settings.isEnabled("text"))
    XCTAssertEqual(settings.maximumBytes("text"), 1 << 20)
    XCTAssertTrue(settings.isEnabled("pdf"))
    XCTAssertEqual(settings.maximumBytes("pdf"), 100 << 20)
  }

  /// "Page 3 of 12" over the pages: shown once as a PDF of several pages opens, again when the page on show changes by
  /// a scroll or an outline row, never for a single page; it is the pages' value for VoiceOver.
  func testThePageOnShowIsNamedOverThePagesWhenItChanges() async throws {
    QuietWindow.prepareTestProcess()
    let (store, _) = try await openLibrary(["Long.pdf": PDFFixtures.pages(12), "One.pdf": PDFFixtures.pages(1)])
    let model = PDFReaderModel(capsule: PageCapsule(wait: { _ in try await Task.sleep(for: .seconds(600)) }))
    let window = QuietWindow(size: NSSize(width: 700, height: 600))
    window.contentView = model.view
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    let find = DocumentFind(web: WKWebView())
    await model.load(try photo("Long.pdf", in: store), previews: store.previews, find: find)
    XCTAssertEqual(model.capsule.shown, "Page 1 of 12", "shown once as it opens")
    let third = try XCTUnwrap(model.view.document?.page(at: 2))
    model.view.go(to: third)
    try await waitUntil(seconds: 2, failing: "a scroll to page 3 names it") { model.capsule.shown == "Page 3 of 12" }
    XCTAssertEqual(model.capsule.value, "Page 3 of 12")

    await model.load(try photo("One.pdf", in: store), previews: store.previews, find: find)
    XCTAssertNil(model.capsule.shown, "never for a single page")
    XCTAssertEqual(model.capsule.value, "Page 1 of 1")
    model.close(find: find)
  }

  // PDFKit converts the page through window-sized coordinates. Allow one rounding step at that scale
  // so a margin exactly on the boundary doesn't miss it after subtraction.
  private func marginAccuracy(for size: NSSize, points: CGFloat = 1) -> CGFloat {
    points + max(size.width, size.height).ulp
  }

  func testMarginAccuracyAllowsCoordinateRoundoffButRejectsASmallerMargin() {
    let accuracy = marginAccuracy(for: NSSize(width: 1400, height: 760))
    XCTAssertEqual(CGFloat(18.99999999999998), 20, accuracy: accuracy, "19 points after PDFKit conversion")
    XCTAssertGreaterThan(20 - CGFloat(18.999), accuracy, "even a thousandth of a point outside the limit fails")
  }

  /// In the reader's window, a PDF just opened shows the paper above its first page and 20 points at its sides, once
  /// the column has settled its width, at two window sizes.
  func testAPDFOpenedInTheReaderShowsTheTopOfItsFirstPage() async throws {
    QuietWindow.prepareTestProcess()
    let (store, catalog) = try await openLibrary(["Report.pdf": PDFFixtures.make(), "Other.pdf": PDFFixtures.pages(4)])
    let host = NSHostingView(rootView: ReaderRootView(store: store, modelContainer: catalog))
    let window = QuietWindow(size: NSSize(width: 1400, height: 760), styleMask: [.titled, .fullSizeContentView])
    window.contentView = host
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    // PDFKit before macOS 27 sets a wide page a little over a point from where macOS 27 does (17.2 and 19.0 measured
    // on macOS 15), which nobody could tell apart.
    let tolerance: CGFloat = if #available(macOS 27, *) { 1 } else { 2 }
    for (name, size) in [("Report.pdf", NSSize(width: 1400, height: 760)), ("Other.pdf", NSSize(width: 1000, height: 700))] {
      let near = marginAccuracy(for: size, points: tolerance)
      window.setContentSize(size)
      store.showFile(try photo(name, in: store))
      try await waitUntil(seconds: 10, failing: "\(name) is shown") { self.pdfView(in: host)?.document?.pageCount ?? 0 > 0 }
      // The column settles its width and the pages are fitted again some turns after the file is shown; how many
      // depends on the machine, so the page is read once it is in place, or after ten seconds as it then stands.
      let settled = ContinuousClock.now + .seconds(10)
      while ContinuousClock.now < settled {
        host.layoutSubtreeIfNeeded()
        if let view = pdfView(in: host), view.document?.page(at: 0) != nil, let frame = try? pageFrame(0, in: view),
           abs(frame.minY - 16) <= near, abs(frame.minX - 20) <= near, abs(view.columnWidth - frame.maxX - 20) <= near { break }
        try await Task.sleep(for: .milliseconds(20))
      }
      let view = try XCTUnwrap(pdfView(in: host))
      let first = try pageFrame(0, in: view)
      XCTAssertEqual(first.minY, 16, accuracy: near, "\(name): the paper above page 1")
      XCTAssertEqual(first.minX, 20, accuracy: near, "\(name): the left side")
      XCTAssertEqual(view.columnWidth - first.maxX, 20, accuracy: near, "\(name): the right side")
    }
  }

  // MARK: Fit and margins

  /// A page's frame in the PDF view, measured from the view's top left, in points on screen.
  private func pageFrame(_ index: Int, in view: PDFView) throws -> NSRect {
    let document = try XCTUnwrap(view.document)
    let page = try XCTUnwrap(document.page(at: index))
    let frame = view.convert(page.bounds(for: view.displayBox), from: page)
    return NSRect(x: frame.minX, y: view.bounds.height - frame.maxY, width: frame.width, height: frame.height)
  }

  /// A PDF view alone in a window that stays off screen, `size` large, with `document` set before the view has its
  /// size or after.
  private func openPages(_ document: PDFDocument, size: NSSize, sizedFirst: Bool,
                         appearance: NSAppearance.Name = .aqua) -> (ReaderPDFView, QuietWindow) {
    let view = ReaderPDFView(frame: sizedFirst ? NSRect(origin: .zero, size: size) : .zero)
    if !sizedFirst { view.document = document }
    let window = QuietWindow(size: size)
    window.appearance = NSAppearance(named: appearance)
    window.contentView = view
    window.orderInOffscreen()
    if sizedFirst { view.document = document }
    window.contentView?.layoutSubtreeIfNeeded()
    return (view, window)
  }

  /// Each PDF opens fitted to the width of its column, whatever the one before was zoomed to; a narrower or wider
  /// column fits it again until the person zooms it, and zoom runs from a quarter of the fit to eight times actual size.
  func testEachPDFOpensFittedToTheWidthAndIsFittedAgainUntilZoomed() async throws {
    QuietWindow.prepareTestProcess()
    let first = try XCTUnwrap(PDFDocument(data: PDFFixtures.make()))
    let (view, window) = openPages(first, size: NSSize(width: 800, height: 600), sizedFirst: true)
    defer { window.orderOut(nil); window.contentView = nil }
    let fitted = view.scaleFactor
    XCTAssertEqual(fitted, (view.columnWidth - 40) / 612, accuracy: 0.001, "fitted to the column less its sides")
    XCTAssertEqual(view.minScaleFactor, fitted / 4, accuracy: 0.0001, "the smallest is a quarter of the fit")
    XCTAssertEqual(view.maxScaleFactor, 8, accuracy: 0.0001, "the largest is eight times actual size")

    view.scaleFactor = fitted * 2
    view.document = try XCTUnwrap(PDFDocument(data: PDFFixtures.make()))
    window.contentView?.layoutSubtreeIfNeeded()
    XCTAssertEqual(view.scaleFactor, fitted, accuracy: 0.001, "the next PDF opens fitted, not at the zoom before")
    XCTAssertFalse(view.fit.isZoomed(view))

    window.setContentSize(NSSize(width: 1000, height: 600))
    window.contentView?.layoutSubtreeIfNeeded()
    XCTAssertEqual(view.scaleFactor, (view.columnWidth - 40) / 612, accuracy: 0.001, "a wider column fits it again")

    view.zoomIn(nil)
    let zoomed = view.scaleFactor
    XCTAssertTrue(view.fit.isZoomed(view))
    window.setContentSize(NSSize(width: 700, height: 600))
    window.contentView?.layoutSubtreeIfNeeded()
    XCTAssertEqual(view.scaleFactor, zoomed, accuracy: 0.001, "once zoomed, a change of width leaves the zoom")
  }

  /// RelayBar's paper around a PDF's pages: 20 points at the sides and between pages, 16 above the first page, in
  /// both appearances; and a newly opened PDF shows the top of its first page, whether the view had its size first.
  func testAPDFsPagesHaveTheReadersMarginsAndOpenAtTheTopOfTheFirstPage() async throws {
    QuietWindow.prepareTestProcess()
    for size in [NSSize(width: 800, height: 600), NSSize(width: 1240, height: 900)] {
      let near = marginAccuracy(for: size)
      for sizedFirst in [true, false] {
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
          let document = try XCTUnwrap(PDFDocument(data: PDFFixtures.long(6)))
          let (view, window) = openPages(document, size: size, sizedFirst: sizedFirst, appearance: appearance)
          defer { window.orderOut(nil); window.contentView = nil }
          let label = "\(Int(size.width))×\(Int(size.height)), \(sizedFirst ? "sized first" : "sized after"), \(appearance.rawValue)"
          let one = try pageFrame(0, in: view)
          let two = try pageFrame(1, in: view)
          XCTAssertEqual(one.minX, 20, accuracy: near, "left side, \(label)")
          XCTAssertEqual(view.columnWidth - one.maxX, 20, accuracy: near, "right side, \(label)")
          XCTAssertEqual(one.minY, 16, accuracy: near, "above page 1, \(label)")
          XCTAssertEqual(two.minY - one.maxY, 20, accuracy: near, "between pages, \(label)")
          XCTAssertGreaterThanOrEqual(one.minY, 0, "the top of page 1 is on show, \(label)")
        }
      }
    }
  }

  /// Copies back, from `captured` into `bitmap`, the page-number capsule over the pages, where it stands: 13-point
  /// text padded 12 by 6, 16 points above the bottom of the pages, centred. Only the capsule's own shape is copied.
  private static func restoreCapsule(from captured: NSBitmapImageRep, into bitmap: NSBitmapImageRep, pages: NSRect, in host: NSView) {
    guard let view = pages.isEmpty ? nil : pdfViewStatic(in: host), let text = view.capsule?.shown else { return }
    let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
    let size = (text as NSString).size(withAttributes: [.font: font])
    let width = ceil(size.width) + 24, height = ceil(size.height) + 12
    let scale = CGFloat(captured.pixelsWide) / host.bounds.width
    let bottom = host.isFlipped ? pages.maxY - 16 : host.bounds.height - pages.minY - 16
    let box = NSRect(x: pages.midX - width / 2 - 1, y: bottom - height - 1, width: width + 2, height: height + 2)
    let radius = box.height / 2
    for y in Int(box.minY * scale)..<min(Int(box.maxY * scale), captured.pixelsHigh) {
      for x in Int(box.minX * scale)..<min(Int(box.maxX * scale), captured.pixelsWide) {
        let point = CGPoint(x: CGFloat(x) / scale, y: CGFloat(y) / scale)
        let centre = CGPoint(x: min(max(point.x, box.minX + radius), box.maxX - radius), y: box.midY)
        guard hypot(point.x - centre.x, point.y - centre.y) <= radius, let color = captured.colorAt(x: x, y: y) else { continue }
        bitmap.setColor(color, atX: x, y: y)
      }
    }
  }

  private static func pdfViewStatic(in view: NSView) -> ReaderPDFView? {
    (view as? ReaderPDFView) ?? view.subviews.lazy.compactMap(pdfViewStatic).first
  }

  private func pdfView(in view: NSView) -> ReaderPDFView? {
    (view as? ReaderPDFView) ?? view.subviews.lazy.compactMap(pdfView).first
  }

  // MARK: Pictures

  /// Pictures of a PDF in the reader's window, light and dark: several pages with the outline, find with a match
  /// marked, a locked PDF, one over the limit, and the full-screen viewer with find. Opted in with
  /// `READER_SNAPSHOT_DIR`; drawn in a hidden window.
  func testPictureAPDF() async throws {
    guard let path = ProcessInfo.processInfo.environment["READER_SNAPSHOT_DIR"], !path.isEmpty else {
      throw XCTSkip("Set READER_SNAPSHOT_DIR to picture a PDF.")
    }
    QuietWindow.prepareTestProcess()
    let directory = URL(fileURLWithPath: path, isDirectory: true).appendingPathComponent("pdf")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let (store, catalog) = try await openLibrary(["Report.pdf": PDFFixtures.make(), "Locked.pdf": PDFFixtures.make(password: "fixture-secret"),
                                                  "Chart.pdf": PDFFixtures.large(2 << 20)])
    try await store.previews.setMaximumBytes("pdf", 1 << 20)
    let host = NSHostingView(rootView: ReaderRootView(store: store, modelContainer: catalog))
    let window = QuietWindow(size: NSSize(width: 1400, height: 760), styleMask: [.titled, .fullSizeContentView])
    window.contentView = host
    window.orderInOffscreen()
    defer { window.orderOut(nil); window.contentView = nil }
    func settle() async throws {
      for _ in 0..<12 { host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(60)) }
    }
    func record(_ name: String, pages showsPages: Bool = true) throws {
      host.layoutSubtreeIfNeeded()
      host.displayIfNeeded()
      let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      // PDFKit draws its pages into tiled layers, which a view's cached display leaves out; the visible part of its
      // pages, as PDFKit prints it, is drawn over the same place. Behind a message the pages are hidden, and not drawn.
      if showsPages, let pages = pdfView(in: host), let document = pages.documentView, !pages.isHiddenOrHasHiddenAncestor,
         let image = NSImage(data: document.dataWithPDF(inside: document.visibleRect)),
         let captured = bitmap.copy() as? NSBitmapImageRep,
         let context = NSGraphicsContext(bitmapImageRep: bitmap) {
        let frame = pages.convert(pages.bounds, to: host)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: frame.minX, y: host.isFlipped ? host.bounds.height - frame.maxY : frame.minY,
                              width: frame.width, height: frame.height))
        NSGraphicsContext.restoreGraphicsState()
        // The page-number capsule floats over the pages: it is put back from the window's own drawing.
        Self.restoreCapsule(from: captured, into: bitmap, pages: frame, in: host)
      }
      try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: directory.appendingPathComponent("\(name).png"))
    }
    let find = store.documentRenderer.find
    for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      window.appearance = NSAppearance(named: appearance)
      store.showFile(try photo("Report.pdf", in: store))
      try await waitUntil(seconds: 10, failing: "the PDF is shown") { self.pdfView(in: host)?.document != nil }
      try await settle()
      try record("pages-outline-\(suffix)")
      find.open()
      find.setQuery("tides")
      try await waitUntil(seconds: 10, failing: "find counts") { find.count == 2 }
      find.step(1)
      try await settle()
      // The marks are PDFKit's own and are left out of the picture; they are checked on the view.
      XCTAssertEqual(self.pdfView(in: host)?.highlightedSelections?.count, 2)
      XCTAssertEqual(self.pdfView(in: host)?.currentSelection?.string?.lowercased(), "tides")
      try record("find-\(suffix)")
      find.close()
      store.showFile(try photo("Locked.pdf", in: store))
      try await settle()
      try record("locked-\(suffix)", pages: false)
      store.showFile(try photo("Chart.pdf", in: store))
      try await settle()
      try record("over-limit-\(suffix)", pages: false)
    }
    // The full-screen viewer, as it lays out when the window is full screen, with find working.
    window.appearance = NSAppearance(named: .aqua)
    store.showFile(try photo("Report.pdf", in: store))
    store.beginFocusMode(watching: window)
    NotificationCenter.default.post(name: NSWindow.didEnterFullScreenNotification, object: window)
    find.open()
    find.setQuery("weather")
    try await waitUntil(seconds: 10, failing: "find counts in full screen") { find.count == 2 }
    try await settle()
    try record("full-screen-find-light")
    store.fullScreenDidChange(false)
  }
}

/// A PDF's search text as the PDF source reads it, below the folder its path within the library names.
private func pdfText(_ photo: PhotoItem) throws -> SearchTextResult? {
  let place = photo.libraryPlace
  return try ReaderPDFText.text(root: place.root, path: place.path)
}
