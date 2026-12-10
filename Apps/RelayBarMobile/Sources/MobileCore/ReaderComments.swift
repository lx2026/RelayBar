import PreviewSupport
import Combine
import DocumentReview
import ReaderCore
import WebKit

package protocol ReviewFiles: Sendable {
  func comments(for path: String) async throws -> CommentsFile?
  func apply(_ change: CommentChange, for path: String, facts: CommentDocumentFacts,
             lines: [String: CommentLineRange]) async throws -> CommentsFile
}

/// True when a rendered table or notebook should open in Source: one of its open comments is found in the file's text
/// but not on the rendered page (`StructuredPreview.opensAsText`). Its comments are waited for at most `limit`; without
/// them by then it opens rendered.
@MainActor package func opensAsText(_ document: ReadDocument, files: (any ReviewFiles)?,
                                    within limit: Duration = CommentsTool.openingWait) async -> Bool {
  guard document.rendersStructured, let files else { return false }
  let path = document.path
  return await CommentsTool.opening(within: limit) { (try? await files.comments(for: path))?.comments }(
    document.file.data, (path as NSString).pathExtension, document.source)
}

extension ReadDocument {
  /// A table or notebook drawn rendered, which a tool on the page may wish to open as its text.
  package var rendersStructured: Bool { (format == .notebook || format == .table) && html != nil }
}

/// A tool on a page as the mobile reader holds it: it keeps what it adds in the host's files and works in each page as
/// the page is drawn.
@MainActor package protocol ReaderPageTool: PageTool {
  /// The host's files, or nil while they cannot be reached.
  func connect(_ files: (any ReviewFiles)?)
  /// The host's connection changed: the tool lets go of the page it worked in.
  func disconnect()
  /// A page of the file on show is drawn; `literal` when it shows the file's own text.
  func pageReady(_ web: WKWebView, document: ReadDocument, literal: Bool) async
}

/// The comments on the page on show: the Comments plugin's tool on a page on mobile, kept in the host's files.
@MainActor package final class ReaderComments: NSObject, ObservableObject, WKScriptMessageHandler, ReaderPageTool, Commenting {
  @Published package private(set) var entries: [ReaderComment] = []
  @Published package private(set) var changed: Set<String> = []
  @Published package private(set) var selection: CommentPageReport.Selection?
  @Published package var draft: CommentPageReport.Selection?
  @Published package var listed = false
  @Published package var chosen: String?
  @Published package private(set) var issue: String?
  @Published package private(set) var unreadable = false
  @Published package private(set) var saving = false
  private weak var web: WKWebView?
  private var url: URL?
  private var mapper: CommentLineMapper?
  private var files: (any ReviewFiles)?
  private var path = ""
  private var facts = CommentDocumentFacts(name: "")
  private var source = false
  private var revision = 0
  @Published package private(set) var located: [String: CommentLineRange] = [:]
  /// Where the host keeps comments while its files are reachable: the Comments button shows then.
  @Published package private(set) var connected: (any ReviewFiles)?
  private var shownPath: String?

  /// The host's files, or nil while they cannot be reached.
  package func connect(_ files: (any ReviewFiles)?) { connected = files }
  package func pageReady(_ web: WKWebView, document: ReadDocument, literal: Bool) async {
    await attach(web, document: document, literal: literal, files: connected)
  }

  package func show(_ file: ViewerFile?) {
    if case .host(_, let path)? = file?.place { shownPath = path } else { shownPath = nil }
  }

  /// For a table or notebook being opened, its comments read for whether it opens as text.
  package func opening() -> (@MainActor @Sendable (Data, String, String) async -> Bool)? {
    guard let files = connected, let path = shownPath else { return nil }
    return CommentsTool.opening { (try? await files.comments(for: path))?.comments }
  }

  package var contextMenu: [ToolMenuItem] {
    guard selection != nil, !unreadable else { return [] }
    return [ToolMenuItem(id: "comment", title: "Comment", symbol: "text.bubble", enabled: true) { [weak self] in self?.begin() }]
  }
  package var isTyping: Bool { draft != nil }
  package var hasNotice: Bool { issue != nil }
  package func offersComment(_ context: FileActionContext) -> Bool { selection != nil }
  package func canComment(_ context: FileActionContext) -> Bool { true }
  package func comment(_ context: FileActionContext) { begin() }

  package func install(in config: WKWebViewConfiguration) {
    config.userContentController.add(self, contentWorld: .defaultClient, name: CommentsScript.message)
    config.userContentController.addUserScript(WKUserScript(source: CommentsScript.source, injectionTime: .atDocumentEnd,
                                                            forMainFrameOnly: true, in: .defaultClient))
  }

  package func attach(_ web: WKWebView, document: ReadDocument, literal: Bool, files: (any ReviewFiles)?) async {
    revision += 1
    let token = revision
    selection = nil
    draft = nil
    mapper = nil
    self.web = web
    url = web.url
    self.files = files
    path = document.path
    source = literal && document.html != nil
    guard files != nil else { entries = []; changed = []; return }
    let prepared = await Task.detached {
      let kind: CommentPageKind = literal ? .text : document.positionedSource.map { .markdown(positioned: $0) } ?? .html
      let digest = ContentDigest.sha256Hex(document.file.data)
      return (CommentLineMapper(text: document.source, kind: kind), CommentDocumentFacts(
        name: (document.path as NSString).lastPathComponent, sha256: digest,
        modified: document.file.stamp.modified.map { Date(timeIntervalSince1970: Double($0)) }))
    }.value
    guard token == revision else { return }
    (mapper, facts) = prepared
    await refresh()
  }

  package func refresh() async {
    guard let files, mapper != nil, !saving else { return }
    let token = revision
    do {
      let file = try await files.comments(for: path)
      guard revision == token else { return }
      unreadable = false
      issue = nil
      entries = file?.comments ?? []
      await locate()
    } catch {
      guard revision == token else { return }
      unreadable = error as? CommentsError == .unreadable
      issue = error.localizedDescription
      if unreadable { entries = []; await locate() }
    }
  }

  private func locate() async {
    guard let web, let mapper else { return }
    let token = revision, comments = entries
    let shown: CommentView = source ? .source : .rendered
    let anchors: [[String: Any]] = comments.enumerated().map { index, comment in
      CommentPageReport.anchor(key: index, comment: comment, shown: shown,
                               hint: comment.lines.flatMap { mapper.pageLine(forFileLine: $0.start) })
    }
    let reply = try? await web.callAsyncJavaScript("return window.readerComments.locate(anchors)",
      arguments: ["anchors": anchors], in: nil, contentWorld: .defaultClient)
    guard token == revision, comments == entries, let results = reply as? [[String: Any]] else { return }
    var missing = Set<String>(), lines: [String: CommentLineRange] = [:]
    for result in results {
      guard let index = result["k"] as? Int, entries.indices.contains(index) else { continue }
      let comment = entries[index]
      if result["found"] as? Bool == true {
        lines[comment.id] = mapper.lines(for: CommentPageReport.place(result), quote: comment.quote.exact)
      } else { missing.insert(comment.id) }
    }
    changed = missing
    located = lines
  }

  package func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
    guard files != nil, message.world == .defaultClient, message.name == CommentsScript.message,
          message.webView === web, message.frameInfo.isMainFrame, let url, message.frameInfo.request.url == url,
          let body = message.body as? [String: Any] else { return }
    receive(body)
  }

  package func receive(_ body: [String: Any]) {
    switch body["type"] as? String {
    case "selection": selection = CommentPageReport.selection(body)
    case "open":
      guard let k = body["k"] as? Int, entries.indices.contains(k) else { return }
      chosen = entries[k].id
      listed = true
    default: break
    }
  }

  package func disconnect() {
    revision += 1
    files = nil
    mapper = nil
    draft = nil
    selection = nil
    entries = []
    changed = []
    listed = false
  }

  package func begin() {
    guard !unreadable, let selection else { return }
    if selection.tooLong { issue = "A passage can be at most 2,000 characters." }
    else { draft = selection }
  }
  package func add(_ body: String) async -> Bool {
    guard let draft else { return false }
    let item = ReaderComment(body: body, quote: draft.quote, lines: mapper?.lines(for: draft.place, quote: draft.quote.exact),
                            view: source ? .source : .rendered, position: draft.position)
    return await save(.add(item))
  }

  @discardableResult package func save(_ change: CommentChange) async -> Bool {
    guard let files, !saving, !unreadable else { return false }
    saving = true
    revision += 1
    let token = revision
    defer { saving = false }
    do {
      let file = try await files.apply(change, for: path, facts: facts, lines: located)
      guard revision == token else { return true }
      entries = file.comments
      draft = nil
      issue = nil
      await locate()
      return true
    } catch {
      guard token == revision else { return false }
      unreadable = error as? CommentsError == .unreadable
      issue = error.localizedDescription
      return false
    }
  }
  package var markdown: String {
    CommentPageReport.markdown(documentPath: path, comments: entries, changed: changed, located: located)
  }
}

extension PageTools {
  /// The page tools of a screen whose comments are `comments`, as the screen gallery and the tests draw them.
  package convenience init(comments: ReaderComments) {
    self.init([PageToolDefinition(id: CommentsTool.id, script: CommentsTool.script) { _ in comments }])
  }

  /// Installs the tools' scripts in a page's configuration, each with its tool as its message handler.
  package func install(in config: WKWebViewConfiguration) {
    for made in made {
      guard let script = made.definition.script, let handler = made.tool as? WKScriptMessageHandler else { continue }
      config.userContentController.add(handler, contentWorld: .defaultClient, name: script.message)
      config.userContentController.addUserScript(WKUserScript(source: script.source, injectionTime: .atDocumentEnd,
                                                              forMainFrameOnly: true, in: .defaultClient))
    }
  }
  /// The host's files, or nil while they cannot be reached; `changed` when the host's connection changed, so the tools
  /// let go of the page they worked in.
  package func connect(_ files: (any ReviewFiles)?, changed: Bool = false) {
    for made in made {
      guard let tool = made.tool as? any ReaderPageTool else { continue }
      if changed { tool.disconnect() }
      tool.connect(files)
    }
  }
  package func pageReady(_ web: WKWebView, document: ReadDocument, literal: Bool) async {
    for made in made { await (made.tool as? any ReaderPageTool)?.pageReady(web, document: document, literal: literal) }
  }
}

#if os(iOS)
import UIKit

/// The reader's web view: its selection menu carries the tools' items, such as Comment.
package final class ReviewWebView: WKWebView {
  package weak var tools: PageTools?
  package override func buildMenu(with builder: any UIMenuBuilder) {
    super.buildMenu(with: builder)
    let items = tools?.contextMenu ?? []
    guard !items.isEmpty else { return }
    let actions = items.map { item in
      UIAction(title: item.title, image: item.symbol.map { UIImage(systemName: $0) } ?? nil) { _ in item.perform() }
    }
    builder.insertSibling(UIMenu(options: .displayInline, children: actions), afterMenu: .standardEdit)
  }
}
#endif
