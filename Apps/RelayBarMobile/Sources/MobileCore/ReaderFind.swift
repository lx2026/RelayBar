import Combine
import DocumentReview
import HouseStyle
import WebKit

@MainActor package final class ReaderFind: ObservableObject {
  @Published package var presented = false
  @Published package var query = "" {
    didSet { applyQuery() }
  }
  @Published package private(set) var count = 0
  @Published package private(set) var position = 0
  /// True from a query until the viewer answers it: the bar counts nothing meanwhile, as RelayBar's does, and a step
  /// asked for meanwhile is passed on for the viewer to apply when it answers.
  @Published package private(set) var searching = false
  private weak var web: WKWebView?
  /// The page on show as the find bar's viewer (`FindableViewer`).
  private var viewer: (any FindableViewer)?
  private var literal = false
  private var revision = 0

  package init() {}

  /// Also tells the page's reader scripts how the app moves (`Motion.pageScript`): read when the page is made.
  package static func install(in configuration: WKWebViewConfiguration) {
    configuration.userContentController.addUserScript(WKUserScript(source: Motion.pageScript, injectionTime: .atDocumentStart,
                                                                   forMainFrameOnly: true, in: .defaultClient))
    for script in [DocumentPageText.script, DocumentFindScript.source] {
      configuration.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd,
                                                                     forMainFrameOnly: true, in: .defaultClient))
    }
  }

  package func attach(_ view: WKWebView, literal: Bool) {
    web = view
    viewer = WebPageFind(web: view)
    self.literal = literal
    applyQuery()
  }

  /// Hands the find bar to a viewer other than a page, such as a PDF (Task 118); the bar, its keys and wording are
  /// the same.
  package func attach(viewer: any FindableViewer) {
    web = nil
    self.viewer = viewer
    literal = false
    applyQuery()
  }

  /// Lets go of the viewer on show, as after a file that could not be shown: the bar keeps its query and counts
  /// nothing.
  package func detach() {
    web = nil
    viewer = nil
    revision += 1
    position = 0
    count = 0
    searching = false
  }

  private func applyQuery() {
    position = 0
    count = 0
    revision += 1
    searching = viewer != nil && !query.isEmpty
    viewer?.find(query, literal: literal, reply: answer(revision))
  }

  package func mark(words: [String], line: Int, document: ReadDocument, in view: WKWebView, literal: Bool) async -> Bool {
    var hint = line
    if !literal, let positioned = document.positionedSource, !words.isEmpty {
      hint = await Task.detached {
        CommentLineMapper(text: document.source, kind: .markdown(positioned: positioned)).pageLine(forFileLine: line) ?? line
      }.value
    }
    guard web === view, !Task.isCancelled else { return true }
    let result = await WebPageFind(web: view).markLibrary(words: words, line: hint, literal: literal, scroll: !words.isEmpty)
    return (result ?? 0) > 0
  }

  package func clearMarks() {
    viewer?.clearLibraryMarks()
  }

  /// The viewer on show, for the tests.
  package var currentViewer: (any FindableViewer)? { viewer }

  package func step(_ delta: Int) {
    guard count > 0 || searching else { return }
    revision += 1
    viewer?.step(delta, reply: answer(revision))
  }

  package func close() {
    presented = false
    query = ""
  }

  /// Takes a reply while it is the latest asked for; a page the script cannot search leaves the count as it is.
  private func answer(_ token: Int) -> @MainActor (FindReply) -> Void {
    { [weak self] reply in
      guard let self, revision == token else { return }
      searching = false
      guard case .tally(let tally) = reply else { return }
      count = tally.count
      position = tally.position
    }
  }
}
