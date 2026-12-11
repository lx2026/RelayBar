import CoreGraphics
import Foundation
import DocumentReview
import MarkdownRendering
import PDFKit
#if canImport(AppKit)
  import AppKit
  public typealias PDFPlatformColor = NSColor
#else
  import UIKit
  public typealias PDFPlatformColor = UIColor
#endif

/// One row of a PDF's outline: its title, its depth from 1, and the place it goes to.
public struct PDFOutlineEntry: Equatable, Sendable {
  public let title: String
  public let level: Int
  /// The page it goes to, from 0.
  public let page: Int
  /// The point on that page, in the page's own space; nil for the top of the page.
  public let point: CGPoint?
  public init(title: String, level: Int, page: Int, point: CGPoint?) {
    self.title = title; self.level = level; self.page = page; self.point = point
  }
}

/// Why a PDF cannot be shown. A locked PDF is named; anything else reads as a damaged file, in the words the reader
/// already uses for an image it cannot show.
public enum PDFReadingFailure: Error, Equatable, LocalizedError, Sendable {
  case locked
  case damaged
  public var errorDescription: String? {
    switch self {
    case .locked: "This PDF is protected by a password."
    case .damaged: "The file may be damaged or unavailable."
    }
  }
}

/// A PDF read for RelayBar's reader and the mobile reader, on PDFKit, the same on both platforms: its pages, outline,
/// a page's text, the first page as a picture, and find. A PDF from a host is untrusted, so opening one takes away
/// every action but a jump within the document and a link to an address, and makes form fields read-only. Each app
/// takes a clicked link as a link in a host's page: an HTTP, HTTPS or email link opens at once in the system's app,
/// without asking, and any other is refused with a notice. Not tied to a thread: one instance is used from one thread at a time.
public final class PDFReading {
  /// At most this many outline rows are read, and no deeper than `outlineDepth`.
  public static let outlineLimit = 2_000
  public static let outlineDepth = 6
  /// At most this many matches are marked in one turn of the main actor, all on one page. The cost of a turn is the
  /// first read of that page's text by PDFKit, about 1.5 ms at most for a full page here; a hundred selections on a
  /// page already read add little to it, and a hundred keeps a page of thousands of matches to a few dozen turns.
  public static let sliceMatches = 100
  public let document: PDFDocument
  public let outline: [PDFOutlineEntry]
  public var pageCount: Int { document.pageCount }
  /// The pages' text, read off the main thread from a copy of the document, for find.
  let text: PDFTextIndex

  /// Every match of the last query, in reading order, and the current one from 1 (0 with none).
  public private(set) var matches: [PDFSelection] = []
  public private(set) var position = 0
  /// Told after each slice of marking, with how many pages and matches it took; for tests.
  @MainActor var sliced: ((_ pages: Int, _ matches: Int) -> Void)?
  public var current: PDFSelection? { position > 0 && position <= matches.count ? matches[position - 1] : nil }

  public convenience init(url: URL) throws {
    guard let document = ReadingDocument(url: url) else { throw PDFReadingFailure.damaged }
    try self.init(document, text: PDFTextIndex(url: url))
  }

  public convenience init(data: Data) throws {
    guard let document = ReadingDocument(data: data) else { throw PDFReadingFailure.damaged }
    try self.init(document, text: PDFTextIndex(data: data))
  }

  private init(_ document: PDFDocument, text: PDFTextIndex) throws {
    if document.isLocked { throw PDFReadingFailure.locked }
    guard document.pageCount > 0 else { throw PDFReadingFailure.damaged }
    Self.neutralize(document)
    self.document = document
    self.text = text
    outline = Self.entries(document)
  }

  /// The text of page `index` (from 0), or "" for a page with none or out of range.
  public func text(page index: Int) -> String {
    guard index >= 0, index < document.pageCount else { return "" }
    return document.page(at: index)?.string ?? ""
  }

  /// True once PDFKit has drawn some of `page` for a view: the page on show is then more than blank paper.
  public func isDrawn(_ page: PDFPage) -> Bool {
    (document as? ReadingDocument)?.drawn.contains(page) ?? true
  }

  /// Waits until PDFKit has drawn some of `page` for a view, or `timeout` has passed; true when it was drawn. A viewer
  /// calls itself ready only then, so the file before never gives way to blank paper (Task 119). A draw counts only
  /// while `onScreen` holds: PDFKit may draw a page for a view that has left its window, which nobody sees.
  @MainActor public func waitUntilDrawn(_ page: PDFPage, timeout: Duration,
                                        onScreen: @MainActor () -> Bool = { true }) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while !(onScreen() && isDrawn(page)) {
      guard ContinuousClock.now < deadline, !Task.isCancelled else { return false }
      try? await Task.sleep(for: .milliseconds(4))
    }
    return true
  }

  /// The first page drawn on white, its longer side at most `maxPixels`.
  public func firstPage(maxPixels: Int) -> CGImage? {
    guard let page = document.page(at: 0) else { return nil }
    return Self.picture(page, maxPixels: maxPixels)
  }

  // MARK: Find

  /// Finds `query` from the top, ignoring case and accents as the page find does; the first match is current, or the
  /// match at `position` (from 1) while there are that many, else the last. The pages are searched off the main thread
  /// and the search stops at the find's limit; it throws `CancellationError` when the task is cancelled, leaving the
  /// matches before it as they were.
  @MainActor public func find(_ query: String, at position: Int? = nil) async throws -> FindTally {
    var found: [PDFSelection] = []
    if !query.isEmpty {
      let ranges = try await text.matches(query, limit: FindTally.limit)
      found.reserveCapacity(ranges.count)
      // The marks are made on the document on show, where PDFKit reads a page's text the first time a selection is
      // made on it: one page and at most `sliceMatches` of its matches per turn of the main actor.
      var start = ranges.startIndex
      while start < ranges.endIndex {
        let page = ranges[start].page
        var end = start
        while end < ranges.endIndex, ranges[end].page == page, end - start < Self.sliceMatches { end += 1 }
        if let shown = document.page(at: page) {
          for match in ranges[start..<end] { if let selection = shown.selection(for: match.range) { found.append(selection) } }
        }
        sliced?(1, end - start)
        start = end
        if start < ranges.endIndex { await Task.yield(); try Task.checkCancellation() }
      }
    }
    try Task.checkCancellation()
    matches = found
    self.position = matches.isEmpty ? 0 : min(max(1, position ?? 1), matches.count)
    return tally
  }

  /// Moves to the next (`1`) or previous (`-1`) match, wrapping.
  public func step(_ delta: Int) -> FindTally {
    guard !matches.isEmpty else { return tally }
    position = ((position - 1 + (delta < 0 ? -1 : 1)) % matches.count + matches.count) % matches.count + 1
    return tally
  }

  /// Makes the first match current for a step forward (`1`), the last for a step back (`-1`): a step taken before the
  /// matches were known, as Return or Shift-Return pressed while the search ran.
  public func stepFromStart(_ delta: Int) -> FindTally {
    guard !matches.isEmpty else { return tally }
    position = delta < 0 ? matches.count : 1
    return tally
  }

  public func clearFind() { matches = []; position = 0 }

  public var tally: FindTally { FindTally(count: matches.count, position: position) }

  // MARK: Reading without a view

  /// Up to `maximumCharacters` of a PDF's text from at most `maximumPages` pages, page by page, for file search; nil
  /// when it cannot be read or is locked. Throws `CancellationError` between pages once the task is cancelled. Each
  /// page's text is let go of before the next is read.
  public static func searchText(data: Data, maximumCharacters: Int, maximumPages: Int = .max) throws -> String? {
    guard let document = PDFDocument(data: data), !document.isLocked else { return nil }
    var text = "", remaining = maximumCharacters
    for index in 0..<min(document.pageCount, maximumPages) where remaining > 0 {
      try Task.checkCancellation()
      autoreleasepool {
        guard let page = document.page(at: index)?.string, !page.isEmpty else { return }
        let part = String(page.prefix(remaining))
        text += (text.isEmpty ? "" : "\n") + part
        remaining -= part.count
      }
    }
    return text
  }

  /// The first page of the PDF at `url` drawn on white, for a tile; nil when it cannot be read or is locked.
  public static func firstPage(url: URL, maxPixels: Int) -> CGImage? {
    guard let document = PDFDocument(url: url), !document.isLocked, let page = document.page(at: 0) else { return nil }
    return picture(page, maxPixels: maxPixels)
  }

  /// A page drawn on white, its longer side `maxPixels` long.
  public static func picture(_ page: PDFPage, maxPixels: Int) -> CGImage? {
    let bounds = page.bounds(for: .cropBox)
    let rotated = page.rotation % 180 != 0
    let size = rotated ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
    guard size.width > 0, size.height > 0, maxPixels > 0 else { return nil }
    let scale = CGFloat(maxPixels) / max(size.width, size.height)
    let width = max(1, Int((size.width * scale).rounded())), height = max(1, Int((size.height * scale).rounded()))
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.scaleBy(x: CGFloat(width) / size.width, y: CGFloat(height) / size.height)
    page.draw(with: .cropBox, to: context)
    return context.makeImage()
  }

  // MARK: Untrusted content

  /// True when `point`, in `page`'s own space, is on a link: an annotation of the Link kind, or one carrying an address
  /// or an action. A view refuses its own long press there, so only a tap, which the app's link rule takes, follows it.
  public static func isLink(at point: CGPoint, on page: PDFPage) -> Bool {
    guard let annotation = page.annotation(at: point) else { return false }
    return annotation.type == PDFAnnotationSubtype.link.rawValue.replacingOccurrences(of: "/", with: "")
      || annotation.url != nil || annotation.action != nil
  }

  /// Leaves a link within the document and a link to an address, which each app opens at once only for HTTP, HTTPS and
  /// email; turns a link to another file into a plain link, which each app refuses, or drops it when PDFKit gives no
  /// file URL; drops every other action, a Launch PDFKit presents as a URL action with no URL among them (named actions other than
  /// moving between pages, form resets, launching, scripts); and makes every form field read-only.
  static func neutralize(_ document: PDFDocument) {
    let moves: Set<PDFActionNamedName> = [.nextPage, .previousPage, .firstPage, .lastPage, .goBack, .goForward]
    for index in 0..<document.pageCount {
      guard let page = document.page(at: index) else { continue }
      for annotation in page.annotations {
        if annotation.type == PDFAnnotationSubtype.widget.rawValue.replacingOccurrences(of: "/", with: "") {
          annotation.isReadOnly = true
        }
        guard let action = annotation.action else { continue }
        switch action {
        case is PDFActionGoTo: break
        // A Launch action comes as a URL action with no URL: only a URI action with an address stays.
        case let link as PDFActionURL where link.type == "URI" && link.url != nil: break
        // A link to a relative file has no file URL, though Swift's `url` says it always has one: read it as optional.
        case let remote as PDFActionRemoteGoTo:
          annotation.action = (remote.value(forKey: "URL") as? URL).map { PDFActionURL(url: $0) }
        case let named as PDFActionNamed where moves.contains(named.name): break
        default: annotation.action = nil
        }
      }
    }
  }

  static func entries(_ document: PDFDocument) -> [PDFOutlineEntry] {
    guard let root = document.outlineRoot else { return [] }
    var result: [PDFOutlineEntry] = []
    func walk(_ node: PDFOutline, level: Int) {
      for index in 0..<node.numberOfChildren {
        guard result.count < outlineLimit, let child = node.child(at: index) else { return }
        let destination = child.destination ?? (child.action as? PDFActionGoTo)?.destination
        if let destination, let page = destination.page {
          let pageIndex = document.index(for: page)
          let title = (child.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
          if pageIndex >= 0, pageIndex < document.pageCount, !title.isEmpty {
            let point = destination.point
            let usable = point.x.isFinite && point.y.isFinite && point.y != kPDFDestinationUnspecifiedValue
            result.append(PDFOutlineEntry(title: title, level: level, page: pageIndex, point: usable ? point : nil))
          }
        }
        if level < outlineDepth { walk(child, level: level + 1) }
      }
    }
    walk(root, level: 1)
    return result
  }
}

/// A PDF document whose pages say when PDFKit first draws them for a view, which it does off the main thread in tiles.
final class ReadingDocument: PDFDocument, PDFDocumentDelegate {
  let drawn = DrawnPages()

  override init() { super.init(); delegate = self }
  override init?(data: Data) { super.init(data: data); delegate = self }
  override init?(url: URL) { super.init(url: url); delegate = self }

  func classForPage() -> AnyClass { ReportingPage.self }
}

/// A page that notes the first time it is drawn.
final class ReportingPage: PDFPage {
  override func draw(with box: PDFDisplayBox, to context: CGContext) {
    super.draw(with: box, to: context)
    (document as? ReadingDocument)?.drawn.insert(self)
  }
}

/// The pages drawn so far, by identity, from whichever thread PDFKit draws on.
final class DrawnPages: @unchecked Sendable {
  private let lock = NSLock()
  private var pages = Set<ObjectIdentifier>()
  func insert(_ page: PDFPage) { lock.withLock { _ = pages.insert(ObjectIdentifier(page)) } }
  func contains(_ page: PDFPage) -> Bool { lock.withLock { pages.contains(ObjectIdentifier(page)) } }
}

/// A count read from any thread.
final class ReadCount: @unchecked Sendable {
  private let lock = NSLock()
  private var count = 0
  func add() { lock.withLock { count += 1 } }
  var value: Int { lock.withLock { count } }
}

/// One match of a find: its page from 0 and its place in that page's text.
struct PDFTextRange: Sendable, Equatable {
  let page: Int
  let range: NSRange
}

/// The text of a PDF's pages for find, read from its own copy of the document, on no thread in particular and never
/// the main one, so a long PDF never holds up typing. A search checks between pages whether it was cancelled. Each
/// page's text is read once and kept for the next query, even when the query that read it was cancelled by the next
/// keystroke, up to `keeps` UTF-16 units in all; pages past that are read again by each search. It goes with the
/// `PDFReading` that owns it, and the copy of the document goes once every page is kept.
actor PDFTextIndex {
  /// 16 Mi UTF-16 units, 32 MiB: the text of several thousand full pages.
  static let keptUnits = 16 << 20
  private enum Source { case data(Data), url(URL) }
  private let source: Source
  private let keeps: Int
  private var document: PDFDocument?
  private var opened = false
  private var count = 0
  private var pages: [NSString] = []
  private var kept = 0
  /// How many times a page's text has been read from the copy, for tests; readable while a search runs.
  nonisolated let reads = ReadCount()

  init(data: Data, keeps: Int = keptUnits) { source = .data(data); self.keeps = keeps }
  init(url: URL, keeps: Int = keptUnits) { source = .url(url); self.keeps = keeps }

  /// Every match of `query` in reading order, ignoring case and accents, up to `limit`.
  func matches(_ query: String, limit: Int) throws -> [PDFTextRange] {
    open()
    var found: [PDFTextRange] = []
    let options: NSString.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    for index in 0..<count {
      try Task.checkCancellation()
      let page = text(index)
      var from = 0
      while from < page.length, found.count < limit {
        let range = page.range(of: query, options: options, range: NSRange(location: from, length: page.length - from))
        guard range.location != NSNotFound, range.length > 0 else { break }
        found.append(PDFTextRange(page: index, range: range))
        from = range.location + range.length
      }
      if found.count >= limit { break }
    }
    return found
  }

  /// The text kept so far, in UTF-16 units, for tests.
  var keptLength: Int { kept }
  /// How many pages' text is kept, for tests.
  var keptPages: Int { pages.count }

  private func open() {
    guard !opened else { return }
    opened = true
    switch source {
    case .data(let data): document = PDFDocument(data: data)
    case .url(let url): document = PDFDocument(url: url)
    }
    count = document?.pageCount ?? 0
  }

  private func text(_ index: Int) -> NSString {
    if index < pages.count { return pages[index] }
    let read = autoreleasepool { (document?.page(at: index)?.string ?? "") as NSString }
    reads.add()
    if index == pages.count, kept + read.length <= keeps {
      pages.append(read)
      kept += read.length
      if pages.count == count { document = nil }
    }
    return read
  }
}

/// A PDF as the find bar's viewer (`FindableViewer`): the query and steps are answered by `PDFReading`, and `show`
/// tells the view to mark every match and bring the current one into view. A search runs off the main thread; the
/// next query, or `cancel` when the file is left, cancels the one before, which then never answers. A PDF cannot
/// carry a library search's marks.
@MainActor public final class PDFFind: FindableViewer {
  public let reading: PDFReading
  /// Called with the current match (nil with none), every match, and whether to bring the current one into view,
  /// whenever they change.
  public var show: (@MainActor (PDFSelection?, [PDFSelection], Bool) -> Void)?
  /// The match to make current at the next find, from 1, when the same file is read again; that find marks the
  /// matches without moving the page, which keeps its own place.
  public var resume: Int?
  public init(reading: PDFReading) { self.reading = reading }

  private var search: Task<Void, Never>?
  /// A step asked for while the search ran, applied when it answers, and the reply that step waits for.
  private var pending: (delta: Int, reply: @MainActor (FindReply) -> Void)?

  public func find(_ query: String, literal: Bool, reply: @escaping @MainActor (FindReply) -> Void) {
    let resume = resume
    self.resume = nil
    search?.cancel()
    pending = nil
    let reading = reading
    // The bar counts nothing while the search runs, as for a page; the marks of the query before go with the count.
    if !reading.matches.isEmpty {
      reading.clearFind()
      show?(nil, [], false)
    }
    search = Task { @MainActor [weak self] in
      guard var tally = try? await reading.find(query, at: resume), !Task.isCancelled, let self else { return }
      self.search = nil
      let pending = self.pending
      self.pending = nil
      // Return while the search ran goes to the first match, Shift-Return to the last, as on a page.
      if let pending { tally = reading.stepFromStart(pending.delta) }
      self.show?(reading.current, reading.matches, resume == nil || pending != nil)
      reply(.tally(tally))
      pending?.reply(.tally(tally))
    }
  }

  /// Stops a search under way, as when the file is left; it never answers.
  public func cancel() {
    search?.cancel()
    search = nil
    pending = nil
  }

  public func step(_ delta: Int, reply: @escaping @MainActor (FindReply) -> Void) {
    // While a search is under way the matches before it are not the ones the bar counts: the step waits for it.
    guard search == nil else { pending = (delta, reply); return }
    let tally = reading.step(delta)
    show?(reading.current, reading.matches, true)
    reply(.tally(tally))
  }

  public func markLibrary(words: [String], line: Int, literal: Bool, scroll: Bool) async -> Int? { -1 }

  public func clearLibraryMarks() {}
}

/// Where a PDF view is in its document: the page and the point at the top of the view, and the zoom when the person
/// set one. Taken before the same file is read again and given back after, where the page still exists.
public struct PDFPlace: Equatable, Sendable {
  public let page: Int
  public let point: CGPoint?
  /// The scale the person zoomed to; nil while the pages fit the view.
  public let scale: CGFloat?
  public init(page: Int, point: CGPoint?, scale: CGFloat?) { self.page = page; self.point = point; self.scale = scale }

  /// The place `view` shows, or nil with no document. The zoom is kept when `fit` says the person zoomed, or, with no
  /// fit, whenever the view does not scale itself.
  @MainActor public init?(_ view: PDFView, fit: PDFFit? = nil) {
    guard let document = view.document, let destination = view.currentDestination, let page = destination.page else { return nil }
    let index = document.index(for: page)
    guard index >= 0, index < document.pageCount else { return nil }
    let point = destination.point
    self.init(page: index, point: point.x.isFinite && point.y.isFinite ? point : nil,
              scale: (fit.map { $0.isZoomed(view) } ?? !view.autoScales) ? view.scaleFactor : nil)
  }

  /// Shows this place in `view`'s document, on its last page if this one's page is gone.
  @MainActor public func restore(in view: PDFView) {
    guard let document = view.document, document.pageCount > 0 else { return }
    if let scale { view.autoScales = false; view.scaleFactor = scale }
    guard let page = document.page(at: min(self.page, document.pageCount - 1)) else { return }
    if let point, self.page < document.pageCount { view.go(to: PDFDestination(page: page, at: point)) } else { view.go(to: page) }
  }
}

public extension Array where Element == PDFOutlineEntry {
  /// The outline row of `page`: the last that starts on it or before it.
  func activeIndex(for page: Int) -> Int? { lastIndex { $0.page <= page } }
}

public extension PDFReading {
  /// Whether a link clicked inside a PDF opens directly in the system app (HTTP, HTTPS, or mailto).
  static func isExternalLink(_ url: URL) -> Bool {
    ReaderLinkNotice.externalSchemes.contains(url.scheme?.lowercased() ?? "")
  }
}

@MainActor public extension PDFView {
  /// Continuous vertical single-page column with page breaks, shared by both apps.
  func configureReaderDefaults() {
    displayMode = .singlePageContinuous
    displayDirection = .vertical
    displaysPageBreaks = true
  }

  /// Navigates to an outline entry's page and optional destination point.
  func go(to entry: PDFOutlineEntry) {
    guard let page = document?.page(at: entry.page) else { return }
    if let point = entry.point { go(to: PDFDestination(page: page, at: point)) } else { go(to: page) }
  }

  /// Highlights find matches and optionally scrolls to the current match while preserving scroll position otherwise.
  func applyFindMarks(current: PDFSelection?, matches: [PDFSelection], reveal: Bool, fit: PDFFit?,
                      highlightColor: PDFPlatformColor) {
    for match in matches { match.color = highlightColor }
    let place = reveal ? nil : PDFPlace(self, fit: fit)
    highlightedSelections = matches.isEmpty ? nil : matches
    setCurrentSelection(current, animate: false)
    if let current, reveal { go(to: current) }
    place?.restore(in: self)
  }
}
