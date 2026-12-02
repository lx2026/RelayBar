import Combine
import DocumentReview
import WebKit

@MainActor package final class ReaderFind: ObservableObject {
  @Published package var presented = false
  @Published package private(set) var query = ""
  @Published package private(set) var count = 0
  @Published package private(set) var position = 0
  private weak var web: WKWebView?
  private var literal = false
  private var revision = 0

  package init() {}

  package static func install(in configuration: WKWebViewConfiguration) {
    for script in [DocumentPageText.script, DocumentFindScript.source] {
      configuration.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd,
                                                                     forMainFrameOnly: true, in: .defaultClient))
    }
  }

  package func attach(_ view: WKWebView, literal: Bool) {
    web = view
    self.literal = literal
    search(query)
  }

  package func search(_ value: String) {
    query = value
    position = 0
    count = 0
    run("return window.frameFind.query(text, literal)", ["text": value, "literal": literal])
  }

  package func mark(words: [String], line: Int, document: ReadDocument, in view: WKWebView, literal: Bool) async -> Bool {
    var hint = line
    if !literal, let positioned = document.positionedSource, !words.isEmpty {
      hint = await Task.detached {
        CommentLineMapper(text: document.source, kind: .markdown(positioned: positioned)).pageLine(forFileLine: line) ?? line
      }.value
    }
    guard web === view, !Task.isCancelled else { return true }
    let result = try? await view.callAsyncJavaScript("return window.frameFind.library(words, hint, literal, scroll)",
      arguments: ["words": words, "hint": hint, "literal": literal, "scroll": !words.isEmpty],
      in: nil, contentWorld: .defaultClient)
    return (result as? Int ?? 0) > 0
  }

  package func clearMarks() {
    web?.evaluateJavaScript("CSS.highlights.delete('frame-library-hit')", in: nil, in: .defaultClient) { _ in }
  }

  package func step(_ delta: Int) {
    guard count > 0 else { return }
    run("return window.frameFind.step(delta)", ["delta": delta])
  }

  package func close() {
    presented = false
    search("")
  }

  private func run(_ script: String, _ arguments: [String: Any]) {
    revision += 1
    let token = revision
    web?.callAsyncJavaScript(script, arguments: arguments, in: nil, in: .defaultClient) { [weak self] result in
      guard let self, revision == token, case .success(let reply) = result,
            let pair = reply as? [Int], pair.count == 2, (0...5000).contains(pair[0]),
            (0...pair[0]).contains(pair[1]) else { return }
      count = pair[0]
      position = pair[1]
    }
  }
}
