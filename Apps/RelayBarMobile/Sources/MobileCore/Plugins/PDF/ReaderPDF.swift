import DocumentReview
import Foundation
import HouseStyle
import PDFKit
import MarkdownRendering
import ReaderCore

/// The PDF on show in a reader (Task 118): the shared reader opened from the bytes in the document cache, so a saved
/// copy opens offline, its outline, the page being read and its find. The view that draws it reports the page and
/// draws the marks it is handed.
@MainActor package final class ReaderPDF: PDFController {
  /// Why the file cannot be shown, in the reader's words: locked or damaged.
  @Published package private(set) var failure: String?
  /// True while a PDF is parsed and cleaned away from the main actor.
  package private(set) var isOpening = false
  private var loaded: UUID?
  private var loadedPath: String?
  /// True when the PDF on show is the same file read again after it changed: the view keeps its page and zoom.
  package private(set) var keepsPlace = false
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
    guard loaded == doc.id else { return }
    isOpening = false
    keepsPlace = again
    switch opened {
    case .success(let opened):
      let finder = open(opened.reading, keepingPlace: again, at: again ? page : 0)
      failure = nil
      find.attach(viewer: finder)
    case .failure(let error):
      clear()
      failure = error.localizedDescription
      find.detach()
    }
  }

  /// A PDF opened off the main thread, handed to it once and used only there after.
  private struct Opened: @unchecked Sendable { let reading: PDFReading }

  /// A clicked link in a PDF, taken as a link in a host's page is: a web or email link goes to the system, and any
  /// other is refused with the reader's notice.
  package nonisolated static func link(_ url: URL) -> ReaderLink {
    PDFReading.isExternalLink(url) ? .external(url) : .refused(ReaderLinkNotice.refused(url))
  }

  /// The reader is left: a find under way stops and never answers.
  package func close() {
    finder?.cancel()
    capsule.close()
  }
}
