enum HeadingTracking {
  // Binary search the generated article using the current coordinates:
  // text size, images and folding can change the geometry between two scrolls.
  static let script = """
    function firstAfter(items, edge, threshold) {
      let lo = 0, hi = items.length;
      while (lo < hi) {
        const mid = (lo + hi) >>> 1;
        if (items[mid].getBoundingClientRect()[edge] <= threshold) lo = mid + 1;
        else hi = mid;
      }
      return lo;
    }
    const nodes = document.querySelectorAll('h1,h2,h3,h4,h5,h6');
    const index = firstAfter(nodes, 'top', 1) - 1;
    const node = nodes[index];
    """
  static let excerpt = """
    const paragraphs = document.querySelectorAll('article p');
    const first = paragraphs[firstAfter(paragraphs, 'bottom', 0)];
    const paragraph = first && first.getBoundingClientRect().top < innerHeight ? first : null;
    """
}

#if os(iOS)
  import DocumentReview
  import HouseStyle
  import MarkdownRendering
  import MobileCore
  import ReaderCore
  import SwiftUI
  import UniformTypeIdentifiers
  import WebKit

  struct MarkdownView: UIViewRepresentable {
    var find: ReaderFind? = nil
    var comments: ReaderComments?
    /// Learns whether a field inside the page has the focus, for the reader's keys.
    var typing: PageTyping? = nil
    var literal = false
    var onReady: (WKWebView) async -> Void = { _ in }
    let html: @MainActor () -> String
    let id: UUID
    let path: String
    let files: (any RemoteFiles)?
    let position: ReadingPosition
    let token: String
    let blocks: [String]
    @Binding var headings: [OutlineHeading]
    @Binding var jump: Int?
    var onLink: (ReaderLink) -> Void = { _ in }
    var track: (Int?, Double) -> Void = { _, _ in }
    /// Told once the page is on show at its reading position.
    var onShown: () -> Void = {}
    let save: (ReadingPosition, String?) -> Void

    @Environment(\.dynamicTypeSize) var typeSize

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> WKWebView {
      let config = ReaderPage.configuration(typing: typing, comments: comments, scripts: false)
      config.setURLSchemeHandler(context.coordinator.handler, forURLScheme: "relay-document")
      let view = ReviewWebView(frame: .zero, configuration: config)
      view.comments = comments
      view.navigationDelegate = context.coordinator
      view.scrollView.delegate = context.coordinator
      view.isOpaque = false
      view.backgroundColor = .clear
      // Hidden until the page is at its reading position, so its top is never shown first (Task 119).
      view.alpha = 0
      return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
      let coordinator = context.coordinator
      coordinator.parent = self
      coordinator.readingPan.attach(view, state: context.environment.readingScroll)
      coordinator.handler.files = files
      let zoom = UIFontMetrics(forTextStyle: .body).scaledValue(for: 16) / 16
      if view.pageZoom != zoom { view.pageZoom = zoom }
      if coordinator.loaded != id {
        coordinator.handler.html = pageHTML
        coordinator.loaded = id
        coordinator.restored = false
        view.load(URLRequest(url: coordinator.mainURL))
      } else if let index = jump {
        Task { @MainActor in
          jump = nil
          _ = try? await view.callAsyncJavaScript(
            "document.querySelectorAll('h1,h2,h3,h4,h5,h6')[index]?.scrollIntoView({behavior: (window.readerMotion || {}).smooth ? 'smooth' : 'auto'})",
            arguments: ["index": index], in: nil, contentWorld: .defaultClient)
        }
      }
    }
    private var pageHTML: String {
      let policy =
        "default-src 'none'; img-src relay-document: data:; style-src relay-document: 'unsafe-inline'; font-src relay-document:; media-src relay-document:; base-uri 'none'; form-action 'none'"
      return """
        <!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="\(policy)">
        """ + html()
    }
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
      coordinator.readingPan.detach()
    }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate, UIScrollViewDelegate {
      let readingPan = WebReadingPan()
      var parent: MarkdownView
      var loaded: UUID?
      var restored = false
      let handler: MobileCore.DocumentSchemeHandler
      var mainURL: URL { handler.scheme.mainURL }
      var nextCapture = ContinuousClock.now
      weak var web: WKWebView?
      init(_ parent: MarkdownView) {
        self.parent = parent
        handler = MobileCore.DocumentSchemeHandler(
          path: parent.path, html: "", files: parent.files)
      }

      func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async
        -> WKNavigationActionPolicy
      {
        if action.navigationType == .linkActivated, let url = action.request.url {
          let link = ReaderLink.classify(url, page: mainURL, token: parent.token)
          switch link {
          case .copy(let index):
            if parent.blocks.indices.contains(index) { UIPasteboard.general.string = parent.blocks[index] }
          case .anchor(let fragment):
            _ = try? await webView.callAsyncJavaScript(
              ReaderLink.scrollScript, arguments: ["fragment": fragment], in: nil, contentWorld: .defaultClient)
          default: parent.onLink(link)
          }
          return .cancel
        }
        return action.request.url == mainURL && action.navigationType == .other
          && action.targetFrame?.isMainFrame == true ? .allow : .cancel
      }

      func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        web = webView
        let position = parent.position
        let page = loaded
        Task {
          let result = try? await webView.callAsyncJavaScript(
            """
            const nodes = Array.from(document.querySelectorAll('h1,h2,h3,h4,h5,h6'));
            const target = nodes.find(e => e.textContent === heading);
            scrollTo(0, target ? target.getBoundingClientRect().top + scrollY + offset : absolute);
            return nodes.map(e => ({text: e.textContent, level: Number(e.tagName.slice(1))}))
            """,
            arguments: [
              "heading": position.heading ?? "", "offset": position.offset,
              "absolute": position.absoluteOffset,
            ],
            in: nil, contentWorld: .defaultClient)
          guard !Task.isCancelled, webView === web, loaded == page else { return }
          parent.headings = (result as? [[String: Any]] ?? []).compactMap { values in
            guard let text = values["text"] as? String, let level = values["level"] as? Int else {
              return nil
            }
            return OutlineHeading(text: text, level: level)
          }
          parent.find?.attach(webView, literal: parent.literal)
          await parent.onReady(webView)
          guard !Task.isCancelled, loaded == page else { return }
          restored = true
          reveal(webView)
          capture()
        }
      }
      func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { reveal(webView) }
      func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        reveal(webView)
      }
      /// Fades the page in where it will be read.
      func reveal(_ webView: WKWebView) {
        guard webView.alpha < 1 else { return }
        UIView.animate(withDuration: Motion.fadeDuration(Motion.content), delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
          webView.alpha = 1
        }
        parent.onShown()
      }
      func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard ContinuousClock.now >= nextCapture, restored else { return }
        nextCapture = .now + .milliseconds(500)
        capture()
      }
      func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { capture() }
      func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { capture() }
      }
      func capture() {
        guard restored, let web, let page = loaded else { return }
        Task {
          let result = try? await web.callAsyncJavaScript(
            """
            \(HeadingTracking.script)
            \(HeadingTracking.excerpt)
            return {index, progress: scrollY / Math.max(1, document.documentElement.scrollHeight - innerHeight), excerpt: paragraph?.textContent.slice(0, 200) ?? null, heading: node?.textContent ?? null, offset: node ? -node.getBoundingClientRect().top : 0, absolute: scrollY}
            """, in: nil, contentWorld: .defaultClient)
          guard restored, page == loaded else { return }
          if let dict = result as? [String: Any], let absolute = dict["absolute"] as? Double {
            parent.track(max(0, dict["index"] as? Int ?? 0), dict["progress"] as? Double ?? 0)
            parent.save(
              .init(
                heading: dict["heading"] as? String, offset: dict["offset"] as? Double ?? 0,
                absoluteOffset: absolute), dict["excerpt"] as? String)
          }
        }
      }
    }
  }
#endif
