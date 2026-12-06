import DocumentReview
import Combine
import WebKit

/// Find state belongs to the reader, so its field and query survive a reload or a change of document.
@MainActor public final class DocumentFind: ObservableObject {
  @Published public private(set) var isOpen = false
  @Published public private(set) var focusRequest = 0
  @Published public private(set) var query = ""
  @Published public private(set) var count: Int?
  @Published public private(set) var position = 0
  public var canStep: Bool { isOpen && !query.isEmpty && count != 0 }
  public var status: String {
    guard !query.isEmpty, let count else { return "" }
    if count == 0 { return "No matches" }
    let total = count == 5000 ? "5,000+" : count.formatted()
    return "\(position.formatted()) of \(total)"
  }

  private weak var web: WKWebView?
  private var page: DisplayedDocument?
  var revealSource: ((DisplayedDocument) -> Void)?
  private var lastSourceRequest: UUID?
  private var request = 0
  private var target: (location: DocumentLocation?, path: String, marks: SearchMarks?, reveal: UUID?)?
  private var marking: Task<Void, Never>?

  init(web: WKWebView) { self.web = web }

  public func open() {
    isOpen = true
    focusRequest += 1
  }

  public func close() {
    isOpen = false
    setQuery("")
    if let web { web.window?.makeFirstResponder(web) }
  }

  public func setQuery(_ value: String) {
    guard value != query else { return }
    query = value
    count = nil
    position = 0
    perform(step: nil)
  }

  public func step(_ delta: Int) {
    guard canStep else { return }
    perform(step: delta < 0 ? -1 : 1)
  }

  func show(_ document: DisplayedDocument?) {
    marking?.cancel()
    request += 1
    page = document
    count = nil
    position = 0
    if document != nil {
      applyLibraryMarks()
      if isOpen && !query.isEmpty { perform(step: nil) }
    }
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
    web?.evaluateJavaScript("window.CSS?.highlights?.delete('reader-library-hit')",
                            in: nil, in: .defaultClient) { _ in }
  }

  private func applyLibraryMarks() {
    marking?.cancel()
    guard let web, let page else { return }
    let marks = target?.location == page.location && target?.path == page.path ? target?.marks : nil
    let reveal = marks == nil ? nil : target?.reveal
    marking = Task {
      var hint = marks?.line ?? 1
      if let marks, reveal != nil {
        // Align the rendered Markdown blocks (including rewritten front matter) with the source line off the UI thread.
        hint = await Task.detached {
          let mapper = CommentLineMapper(text: String(decoding: page.data, as: UTF8.self), kind: page.kind)
          return mapper.pageLine(forFileLine: marks.line) ?? marks.line
        }.value
      }
      guard !Task.isCancelled, self.page?.id == page.id else { return }
      let result = try? await web.callAsyncJavaScript("return window.readerFind?.library(words, hint, literal, scroll)",
        arguments: ["words": marks?.words ?? [], "hint": hint, "literal": page.kind == .text, "scroll": reveal != nil],
        in: nil, contentWorld: .defaultClient)
      if !Task.isCancelled, self.page?.id == page.id, let reveal, lastSourceRequest != reveal,
         case .markdown = page.kind, result as? Int == 0 {
        lastSourceRequest = reveal
        revealSource?(page)
      }
    }
  }

  private func perform(step: Int?) {
    guard let web, let page else { return }
    request += 1
    let token = request
    let script = step == nil ? "return window.readerFind?.query(text, literal)" : "return window.readerFind?.step(delta)"
    let arguments: [String: Any] = step.map { ["delta": $0] } ?? ["text": query, "literal": page.kind == .text]
    web.callAsyncJavaScript(script, arguments: arguments, in: nil, in: .defaultClient) { [weak self] result in
      guard let self, self.page?.id == page.id, self.request == token,
            case .success(let reply) = result, let values = reply as? [Int], values.count == 2 else { return }
      if values[0] < 0 {
        let config = WKFindConfiguration()
        config.backwards = (step ?? 1) < 0
        config.wraps = true
        web.find(self.query, configuration: config) { [weak self] result in
          guard let self, self.request == token, self.page?.id == page.id else { return }
          self.count = result.matchFound || self.query.isEmpty ? nil : 0
        }
      } else {
        self.count = values[0]
        self.position = values[1]
      }
    }
  }
}
