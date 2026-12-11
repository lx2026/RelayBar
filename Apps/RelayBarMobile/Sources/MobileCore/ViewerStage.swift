import Combine
import Foundation
import ReaderCore

/// A viewer's session as the mobile reader screen holds it: handed the document on show, read whole by the reader.
@MainActor package protocol ReaderViewerSession: ViewerSession {
  var document: ReadDocument? { get }
  func show(_ doc: ReadDocument)
  /// Opens the document shown ahead of its view, as the screen gallery and the checks draw it: a PDF is read by the
  /// shared reader. Nothing for a document read whole.
  func prepare(find: ReaderFind) async
}

extension ReaderViewerSession {
  package func prepare(find: ReaderFind) async {}
}

/// A heading of the page on show, as the page reports it.
package struct OutlineHeading: Sendable {
  package let text: String
  package let level: Int
  package init(text: String, level: Int) { self.text = text; self.level = level }
}

/// The session of a document the reader read whole, for the page, image and video viewers and any viewer whose own
/// session is not one: Rendered or Source while the document has a rendered page, its headings, the heading being read
/// and how far.
@MainActor package final class DocumentSession: ObservableObject, ReaderViewerSession, OutlineModel, SourceToggle {
  package let viewer: ViewerID
  package private(set) var document: ReadDocument?
  @Published package var source = false
  @Published package var headings: [OutlineHeading] = []
  /// The heading to go to, which the page takes and clears.
  @Published package var jump: Int?
  @Published package var currentHeading: Int?
  @Published package var progress = 0.0
  package init(_ viewer: ViewerID) { self.viewer = viewer }
  package var changes: AnyPublisher<Void, Never> { objectWillChange.map { _ in }.eraseToAnyPublisher() }
  package func show(_ doc: ReadDocument) { document = doc }

  /// Rendered or Source, while the page has a rendered form.
  package var sourceToggle: (any SourceToggle)? { document?.html != nil ? self : nil }
  package var showsSource: Bool { source }
  package func setShowsSource(_ value: Bool) { source = value }

  /// "On this page", for a rendered page that is not the file's own web page.
  package var outline: (any OutlineModel)? {
    guard let document, document.html != nil, !document.isHTML else { return nil }
    return self
  }
  package var entries: [OutlineEntry] { headings.map { OutlineEntry(title: $0.text, level: $0.level) } }
  package var active: Int? { currentHeading }
  package var label: String? {
    "\(max(0, Int(ceil(Double(document?.wordCount ?? 0) * (1 - min(1, max(0, progress))) / 220)))) min left"
  }
  package func go(_ index: Int) {
    source = false
    jump = index
  }

  /// The file's own web page, rendered, takes its own keys.
  package var takesOwnKeys: Bool { document?.isHTML == true && !source }
}

/// The viewer on show in a reader screen: made from the definition of the document's viewer when the viewer changes,
/// and kept while it does not, so a page keeps Source and its place when the file is read again.
@MainActor package final class ViewerStage: ObservableObject {
  package private(set) var session: (any ReaderViewerSession)?
  private var watch: AnyCancellable?
  package init() {}

  /// The session showing `doc`, made when the viewer on show is another.
  package func session(for doc: ReadDocument) -> any ReaderViewerSession {
    if let session, session.viewer == doc.viewerDefinition.id {
      if session.document?.id != doc.id { session.show(doc) }
      return session
    }
    session?.close()
    let made = Self.session(for: doc)
    session = made
    watch = made.changes.sink { [weak self] in self?.objectWillChange.send() }
    return made
  }

  /// A new session of `doc`'s viewer, showing it.
  package static func session(for doc: ReadDocument) -> any ReaderViewerSession {
    let definition = doc.viewerDefinition
    let made = definition.makeSession(ViewerContext()) as? any ReaderViewerSession ?? DocumentSession(definition.id)
    made.show(doc)
    return made
  }

  package func close() {
    session?.close()
    session = nil
    watch = nil
  }
}
