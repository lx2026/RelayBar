import DocumentReview
import Foundation
import HouseStyle
import PDFKit
import MarkdownRendering
import ReaderCore

/// The PDF on show in a reader (Task 118): the shared reader opened from the bytes in the document cache, so a saved
/// copy opens offline, its outline, the page being read and its find. The view that draws it reports the page and
/// draws the marks it is handed.
@MainActor package final class ReaderPDF: ObservableObject {
  @Published package private(set) var reading: PDFReading?
  /// Why the file cannot be shown, in the reader's words: locked or damaged.
  @Published package private(set) var failure: String?
  /// The page being read, from zero.
  @Published package var page = 0 { didSet { capsule.turn(to: page) } }
  /// "Page 3 of 12" over the pages while the page on show changes, as in RelayBar.
  package let capsule = PageCapsule()
  package private(set) var finder: PDFFind?
  /// True while a PDF is parsed and cleaned away from the main actor.
  package private(set) var isOpening = false
  private var loaded: UUID?
  private var loadedPath: String?
  /// True when the PDF on show is the same file read again after it changed: the view keeps its page and zoom.
  package private(set) var keepsPlace = false
  /// Draws the current match and every match, and brings the current one into view when asked; set by the view.
  package var marks: ((PDFSelection?, [PDFSelection], Bool) -> Void)?
  /// Goes to an outline entry; set by the view.
  package var jump: ((PDFOutlineEntry) -> Void)?

  package init() {}

  package var outline: [PDFOutlineEntry] { reading?.outline ?? [] }
  package var pageCount: Int { reading?.pageCount ?? 0 }
  /// "Page N of M", where the reader shows how far a page has been read.
  package var pageLabel: String { "Page \(page + 1) of \(pageCount)" }
  /// The outline row of the page being read: the last that starts on it or before it.
  package var activeEntry: Int? { outline.lastIndex { $0.page <= page } }

  /// Opens the document once per read, off the main thread as RelayBar does: PDFKit parses it and its untrusted actions
  /// are taken away there. A failure is kept to show in place of the pages, and find lets go of the PDF before.
  package func load(_ doc: ReadDocument, find: ReaderFind) async {
    guard loaded != doc.id else { return }
    loaded = doc.id
    // The same file read again after it changed keeps its page, zoom and match where they still exist.
    let again = loadedPath == doc.path && reading != nil
    loadedPath = doc.path
    finder?.cancel()
    let data = doc.file.data
    isOpening = true
    let opened = await Task.detached(priority: .userInitiated) { () -> Result<Opened, Error> in
      Result { Opened(reading: try PDFReading(data: data)) }
    }.value
    isOpening = false
    guard loaded == doc.id else { return }
    keepsPlace = again
    if !again {
      capsule.close()
      page = 0
    }
    switch opened {
    case .success(let opened):
      let reading = opened.reading
      let finder = PDFFind(reading: reading)
      finder.show = { [weak self] current, matches, reveal in self?.marks?(current, matches, reveal) }
      if again, let position = self.finder?.reading.position, position > 0 { finder.resume = position }
      self.reading = reading
      self.finder = finder
      failure = nil
      capsule.open(page: page, count: reading.pageCount, quietly: again)
      find.attach(viewer: finder)
    case .failure(let error):
      reading = nil
      finder = nil
      failure = error.localizedDescription
      capsule.close()
      find.detach()
    }
  }

  /// A PDF opened off the main thread, handed to it once and used only there after.
  private struct Opened: @unchecked Sendable { let reading: PDFReading }

  /// A clicked link in a PDF, taken as a link in a host's page is: a web or email link goes to the system, and any
  /// other is refused with the reader's notice.
  package nonisolated static func link(_ url: URL) -> ReaderLink {
    ReaderLinkNotice.externalSchemes.contains(url.scheme?.lowercased() ?? "")
      ? .external(url) : .refused(ReaderLinkNotice.refused(url))
  }

  /// A PDF from its bytes as the reader opens it, for the screen gallery.
  package nonisolated static func document(path: String, data: Data, kinds: KindCatalog) -> ReadDocument {
    ReadDocument(
      path: path, format: .pdf, file: CachedFile(stamp: FileStamp(size: UInt64(data.count), directory: false), data: data, date: Date()),
      title: (path as NSString).lastPathComponent, kinds: kinds)
  }

  /// The reader is left: a find under way stops and never answers.
  package func close() {
    finder?.cancel()
    capsule.close()
  }

  /// Draws the find's marks again without moving the page, for a view that has just taken the document.
  package func remark() {
    guard let reading, !reading.matches.isEmpty else { return }
    marks?(reading.current, reading.matches, false)
  }

  package func go(_ index: Int) {
    guard outline.indices.contains(index) else { return }
    page = outline[index].page
    jump?(outline[index])
  }
}
