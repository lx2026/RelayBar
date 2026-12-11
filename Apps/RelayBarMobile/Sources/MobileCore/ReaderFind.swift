import Combine
import DocumentReview
import HouseStyle
import WebKit

/// The mobile reader's find bar: the shared `FindController` with the mobile rules, a step taken whenever there are
/// matches or a search is under way and a viewer asked whenever it takes the bar. What stays here is the mobile app's:
/// the scripts a page is made with, taking a page in WebKit, and marking a search hit in it.
package typealias ReaderFind = FindController

extension FindController {
  /// Also tells the page's reader scripts how the app moves (`Motion.pageScript`): read when the page is made. `typing`
  /// learns whether a field inside the page has the focus, for the reader's keys (`ReaderKeyRoute`).
  package static func install(in configuration: WKWebViewConfiguration, typing: PageTyping? = nil) {
    typing?.install(in: configuration)
    configuration.userContentController.addUserScript(WKUserScript(source: Motion.pageScript, injectionTime: .atDocumentStart,
                                                                   forMainFrameOnly: true, in: .defaultClient))
    for script in [DocumentPageText.script, DocumentFindScript.source] {
      configuration.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd,
                                                                     forMainFrameOnly: true, in: .defaultClient))
    }
  }

  /// Hands the bar to a page in WebKit; `literal` for a plain text page.
  package func attach(_ view: WKWebView, literal: Bool) { attach(WebPageFind(web: view), literal: literal) }

  /// Hands the find bar to a viewer other than a page, such as a PDF (Task 118); the bar, its keys and wording are
  /// the same.
  package func attach(viewer: any FindableViewer) { attach(viewer, literal: false) }

  /// Lets go of the viewer on show, as after a file that could not be shown: the bar keeps its query and counts
  /// nothing.
  package func detach() { attach(nil) }

  /// Marks a search hit's words in `view`, nearest the file's `line`, and scrolls to them; true when it marked any, or
  /// the page was left first.
  package func mark(words: [String], line: Int, document: ReadDocument, in view: WKWebView, literal: Bool) async -> Bool {
    let source = !literal && !words.isEmpty ? document.positionedSource.map { (document.source, CommentPageKind.markdown(positioned: $0)) } : nil
    let result = await Self.markLibrary(words: words, line: line, source: source, literal: literal, scroll: !words.isEmpty,
                                        in: WebPageFind(web: view), stillWanted: { [weak self] in self?.page === view })
    guard case .marked(let marked) = result else { return true }
    return (marked ?? 0) > 0
  }

  package func clearMarks() { viewer?.clearLibraryMarks() }

  /// The viewer on show, for the tests.
  package var currentViewer: (any FindableViewer)? { viewer }

  /// The page in WebKit that has the bar, if a page has it.
  private var page: WKWebView? { (viewer as? WebPageFind)?.web }
}
