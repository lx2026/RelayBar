import CompositionFixtures
import ReaderCore
import WebKit
import XCTest
@testable import DocumentReview

/// A field inside a page with the focus is typing, for the reader's key rule in both apps; a check box or the page's
/// text is not. The page is a real web view in a window that never appears.
@MainActor
final class PageTypingTests: XCTestCase {
  private final class Loaded: NSObject, WKNavigationDelegate {
    var done: CheckedContinuation<Void, Never>?
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
  }

  func testAFieldInsideAPageIsTypingAndTheReaderKeysAreNotTaken() async throws {
    let typing = PageTyping()
    let configuration = WKWebViewConfiguration()
    typing.install(in: configuration)
    let window = QuietWindow(size: NSSize(width: 600, height: 400))
    let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 400), configuration: configuration)
    window.contentView = web
    let loaded = Loaded()
    web.navigationDelegate = loaded
    await withCheckedContinuation { done in
      loaded.done = done
      web.loadHTMLString("""
        <p id=text tabindex=0>A page.</p><input id=field><textarea id=area></textarea><input id=box type=checkbox>
        <div id=edit contenteditable>Edit</div>
        """, baseURL: nil)
    }
    XCTAssertFalse(typing.isTyping)

    for (id, typed) in [("field", true), ("box", false), ("area", true), ("text", false), ("edit", true)] {
      _ = try await web.evaluateJavaScript("document.getElementById('\(id)').focus(); true")
      for await now in typing.$isTyping.values where now == typed { break }
      let route = ReaderKeyRoute(showing: .document, typing: false, pageTyping: typing.isTyping, pageFocused: true)
      XCTAssertEqual(route.reaches(.document), !typed, id)
      XCTAssertEqual(route.shortcutsReach, !typed, id)
      // The focus moved out of the page, which keeps its focused field: the keys work again.
      let away = ReaderKeyRoute(showing: .document, typing: false, pageTyping: typing.isTyping, pageFocused: false)
      XCTAssertTrue(away.reaches(.document) && away.shortcutsReach, id)
    }
    // A focused field taken out of the page, which WebKit lets go of without a focusout.
    _ = try await web.evaluateJavaScript("document.getElementById('field').focus(); true")
    for await now in typing.$isTyping.values where now { break }
    _ = try await web.evaluateJavaScript("document.getElementById('field').remove(); true")
    for await now in typing.$isTyping.values where !now { break }
    _ = try await web.evaluateJavaScript("document.getElementById('area').focus(); true")
    for await now in typing.$isTyping.values where now { break }
    _ = try await web.evaluateJavaScript("document.activeElement.blur(); true")
    for await now in typing.$isTyping.values where !now { break }
    XCTAssertTrue(ReaderKeyRoute(showing: .document, typing: typing.isTyping).reaches(.document), "nothing has the focus")
    window.contentView = nil
  }
}
