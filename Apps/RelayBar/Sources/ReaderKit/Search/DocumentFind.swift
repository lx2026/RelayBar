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
  /// The page on show as the find bar's viewer (`FindableViewer`).
  private let viewer: WebPageFind
  private var page: DisplayedDocument?
  /// A viewer other than the page while it is on show, such as a PDF (Task 118), with a mark of which one it is; the
  /// find bar drives it through the same contract, with the same field, keys and wording.
  private var other: (viewer: any FindableViewer, id: UUID)?
  var revealSource: ((DisplayedDocument) -> Void)?
  private var lastSourceRequest: UUID?
  private var request = 0
  private var target: (location: DocumentLocation?, path: String, marks: SearchMarks?, reveal: UUID?)?
  private var marking: Task<Void, Never>?

  init(web: WKWebView) { self.web = web; viewer = WebPageFind(web: web) }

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

  /// Hands the find bar to `viewer`, or back to the page with nil. A query in the open bar is found again in it.
  public func show(viewer: (any FindableViewer)?) {
    guard viewer !== other?.viewer else { return }
    marking?.cancel()
    request += 1
    other = viewer.map { ($0, UUID()) }
    count = nil
    position = 0
    if viewer != nil, isOpen, !query.isEmpty { perform(step: nil) }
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
    viewer.clearLibraryMarks()
  }

  private func applyLibraryMarks() {
    marking?.cancel()
    guard let page else { return }
    let viewer = viewer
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
      let result = await viewer.markLibrary(words: marks?.words ?? [], line: hint, literal: page.kind == .text,
                                            scroll: reveal != nil)
      if !Task.isCancelled, self.page?.id == page.id, let reveal, lastSourceRequest != reveal,
         case .markdown = page.kind, !page.rendersStructured, result == 0 {
        lastSourceRequest = reveal
        revealSource?(page)
      }
    }
  }

  private func perform(step: Int?) {
    if let other {
      request += 1
      let token = request, id = other.id
      let answer: @MainActor (FindReply) -> Void = { [weak self] reply in
        guard let self, self.other?.id == id, self.request == token, case .tally(let tally) = reply else { return }
        self.count = tally.count
        self.position = tally.position
      }
      if let step { other.viewer.step(step, reply: answer) } else { other.viewer.find(query, literal: false, reply: answer) }
      return
    }
    guard let web, let page else { return }
    request += 1
    let token = request
    let answer: @MainActor (FindReply) -> Void = { [weak self] reply in
      guard let self, self.page?.id == page.id, self.request == token else { return }
      switch reply {
      case .uncounted:
        // A page the script cannot search: WebKit's own find says whether there is a match.
        let config = WKFindConfiguration()
        config.backwards = (step ?? 1) < 0
        config.wraps = true
        web.find(self.query, configuration: config) { [weak self] result in
          guard let self, self.request == token, self.page?.id == page.id else { return }
          self.count = result.matchFound || self.query.isEmpty ? nil : 0
        }
      case .tally(let tally):
        self.count = tally.count
        self.position = tally.position
      case .none: break
      }
    }
    if let step { viewer.step(step, reply: answer) } else { viewer.find(query, literal: page.kind == .text, reply: answer) }
  }
}
