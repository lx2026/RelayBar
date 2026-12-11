import Combine
import WebKit

/// Whether a field inside a page has the page's focus and whether the page's web view has the keyboard, in both apps: an input that takes text, a text area, a list box or any
/// element a person can edit. The reader's keys are never taken while it has (`ReaderKeyRoute`). The script runs in the
/// reader's isolated client world, so the page never sees it or its handler; it says so on every page load, on each
/// change of focus and when the page's elements change, as a focused field taken out of the page sends no focusout.
@MainActor public final class PageTyping: NSObject, ObservableObject, WKScriptMessageHandler {
  public static let message = "readerPageTyping"
  public static let source = #"""
  (() => {
    const kept = ['button', 'checkbox', 'color', 'file', 'hidden', 'image', 'radio', 'range', 'reset', 'submit'];
    const editable = e => !!e && (e.isContentEditable || e.tagName === 'TEXTAREA' || e.tagName === 'SELECT'
      || (e.tagName === 'INPUT' && !kept.includes((e.type || '').toLowerCase())));
    let last;
    const post = () => {
      const now = [editable(document.activeElement), document.hasFocus()];
      if (last && now[0] === last[0] && now[1] === last[1]) return;
      last = now;
      window.webkit.messageHandlers.readerPageTyping.postMessage(now);
    };
    // The web view taking or losing the keyboard, which leaves the page's focused element as it is.
    window.addEventListener('focus', post);
    window.addEventListener('blur', post);
    document.addEventListener('focusin', post, true);
    document.addEventListener('focusout', () => setTimeout(post, 0), true);
    // A focused field taken out of the page loses the focus without a focusout in WebKit.
    new MutationObserver(post).observe(document, { childList: true, subtree: true });
    window.addEventListener('pagehide', () => { last = undefined; window.webkit.messageHandlers.readerPageTyping.postMessage([false, false]); });
    post();
  })();
  """#

  /// A field inside the page has the page's focus; it keeps it when the web view loses the keyboard.
  @Published public private(set) var isTyping = false
  /// The page's web view has the keyboard. The key rule counts the page's typing only while it has (`ReaderKeyRoute`).
  @Published public private(set) var hasFocus = false

  public override init() {}

  /// Puts the script and its handler into `config`, once for each web view.
  public func install(in config: WKWebViewConfiguration) {
    config.userContentController.add(Relay(self), contentWorld: .defaultClient, name: Self.message)
    config.userContentController.addUserScript(WKUserScript(source: Self.source, injectionTime: .atDocumentEnd,
                                                            forMainFrameOnly: true, in: .defaultClient))
  }

  public func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
    guard message.name == Self.message, message.frameInfo.isMainFrame else { return }
    let state = message.body as? [Bool] ?? []
    let typing = state.first == true, focused = state.last == true
    if typing != isTyping { isTyping = typing }
    if focused != hasFocus { hasFocus = focused }
  }

  /// Holds the watcher weakly, as the web view's configuration keeps its handlers for as long as it lives.
  @MainActor private final class Relay: NSObject, WKScriptMessageHandler {
    weak var owner: PageTyping?
    init(_ owner: PageTyping) { self.owner = owner }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
      owner?.userContentController(userContentController, didReceive: message)
    }
  }
}
