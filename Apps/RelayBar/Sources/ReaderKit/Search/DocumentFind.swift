import DocumentReview
import Combine
import WebKit

/// RelayBar's find bar: the shared `FindController` on the reader's page, its state belonging to the reader so its
/// field and query survive a reload or a change of document. What stays here is RelayBar's: which viewer has the bar
/// (the page, or another viewer such as a PDF in its place), the library search's marks on the page with the source
/// shown when only the source holds them, WebKit's own find for a page the script cannot count, and focus.
@MainActor public final class DocumentFind: FindController {
  private weak var web: WKWebView?
  /// The page on show as the find bar's viewer (`FindableViewer`).
  private let pageViewer: WebPageFind
  private var page: DisplayedDocument?
  /// A viewer other than the page while it is on show, such as a PDF (Task 118); the find bar drives it through the
  /// same contract, with the same field, keys and wording.
  private var other: (any FindableViewer)?
  var revealSource: ((DisplayedDocument) -> Void)?
  private var lastSourceRequest: UUID?
  private var target: (location: DocumentLocation?, path: String, marks: SearchMarks?, reveal: UUID?)?
  private var marking: Task<Void, Never>?

  /// The bar, for its rule to see which viewer has it.
  private final class Owner { weak var find: DocumentFind? }

  init(web: WKWebView) {
    self.web = web
    let pageViewer = WebPageFind(web: web), owner = Owner()
    self.pageViewer = pageViewer
    super.init(rules: .init(steps: .whileOpenWithMatches, attach: .findsOpenQuery) { [weak web] query, backwards, found in
      // A page the script cannot search: WebKit's own find says whether there is a match. Only the page is searched
      // so: another viewer that cannot count leaves the count as it is, and the page hidden behind it is not searched.
      guard let web, let viewer = owner.find?.viewer, viewer === pageViewer else { return }
      let config = WKFindConfiguration()
      config.backwards = backwards
      config.wraps = true
      web.find(query, configuration: config) { found($0.matchFound) }
    })
    owner.find = self
  }

  public override func close() {
    super.close()
    if let web { web.window?.makeFirstResponder(web) }
  }

  /// The viewer that has the bar: another viewer while one is on show, otherwise the page when there is one.
  private func handOver(asks: Bool) {
    attach(other ?? (page == nil ? nil : pageViewer), literal: other == nil && page?.kind == .text, asks: asks)
  }

  func show(_ document: DisplayedDocument?) {
    marking?.cancel()
    page = document
    handOver(asks: document != nil)
    if document != nil { applyLibraryMarks() }
  }

  /// Hands the find bar to `viewer`, or back to the page with nil. A query in the open bar is found again in it.
  public func show(viewer: (any FindableViewer)?) {
    guard viewer !== other else { return }
    marking?.cancel()
    other = viewer
    handOver(asks: viewer != nil)
  }

  /// Lets go of the viewer on show without handing the bar back to the page, while the next file is read: the bar
  /// keeps its query and counts nothing until the next viewer takes it.
  public func detach() { show(viewer: Detached()) }

  /// A viewer that answers nothing, for the bar while no viewer has it.
  private final class Detached: FindableViewer {
    func find(_ query: String, literal: Bool, reply: @escaping @MainActor (FindReply) -> Void) { reply(.none) }
    func step(_ delta: Int, reply: @escaping @MainActor (FindReply) -> Void) { reply(.none) }
    func markLibrary(words: [String], line: Int, literal: Bool, scroll: Bool) async -> Int? { -1 }
    func clearLibraryMarks() {}
  }

  /// The target includes the library as well as the path. A result can arrive before WebKit commits that file.
  public func mark(_ marks: SearchMarks?, path: String, location: DocumentLocation?, reveal: UUID? = nil) {
    guard target?.marks != marks || target?.path != path || target?.location != location || target?.reveal != reveal else { return }
    target = (location, path, marks, reveal)
    applyLibraryMarks()
  }

  func clearLibraryMarks() {
    marking?.cancel()
    target = nil
    // A suspended renderer can still display its last committed page.
    pageViewer.clearLibraryMarks()
  }

  private func applyLibraryMarks() {
    marking?.cancel()
    guard let page else { return }
    let viewer = pageViewer
    let marks = target?.location == page.location && target?.path == page.path ? target?.marks : nil
    let reveal = marks == nil ? nil : target?.reveal
    marking = Task {
      // Align the rendered Markdown blocks (including rewritten front matter) with the source line off the UI thread;
      // the file, up to 10 MiB, is decoded there too.
      var source: (String, CommentPageKind)?
      if marks != nil, reveal != nil {
        let data = page.data
        source = (await Task.detached { String(decoding: data, as: UTF8.self) }.value, page.kind)
        guard !Task.isCancelled, self.page?.id == page.id else { return }
      }
      let result = await Self.markLibrary(words: marks?.words ?? [], line: marks?.line ?? 1, source: source,
                                          literal: page.kind == .text, scroll: reveal != nil, in: viewer,
                                          stillWanted: { self.page?.id == page.id })
      if !Task.isCancelled, self.page?.id == page.id, let reveal, lastSourceRequest != reveal,
         case .markdown = page.kind, !page.rendersStructured, result == .marked(0) {
        lastSourceRequest = reveal
        revealSource?(page)
      }
    }
  }
}
