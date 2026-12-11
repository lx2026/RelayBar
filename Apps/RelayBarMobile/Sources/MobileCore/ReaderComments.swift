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

extension ReadDocument {
  /// A table or notebook drawn rendered, which a tool on the page may wish to open as its text.
  package var rendersStructured: Bool { (format == .notebook || format == .table) && html != nil }
}

/// The comments on the page on show: kept in the host's files while the Comments plugin is enabled for the host.
@MainActor package final class ReaderComments: NSObject, ObservableObject, WKScriptMessageHandler, Commenting {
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
  private var page: (document: ReadDocument, literal: Bool)?
  private var reattach: Task<Void, Never>?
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

  private static func same(_ lhs: (any ReviewFiles)?, _ rhs: (any ReviewFiles)?) -> Bool {
    switch (lhs, rhs) {
    case (nil, nil): true
    case (let a?, let b?) where type(of: a) is AnyClass: (a as AnyObject) === (b as AnyObject)
    default: false
    }
  }

  /// The host's files, or nil while they cannot be reached; `changed` drops the page when the host connection changed.
  /// Re-attaches the already-loaded page when access arrives after `pageReady` or changes identity.
  package func connect(_ files: (any ReviewFiles)?, changed: Bool = false) {
    if Self.same(connected, files) && !changed { return }
    if files == nil {
      if connected != nil || self.files != nil { disconnect() }
      if connected != nil { connected = nil }
      return
    }
    if changed { disconnect() }
    connected = files
    if let files, let web, let page {
      reattach?.cancel()
      reattach = Task { [weak self, weak web] in
        guard let self, let web else { return }
        await self.attach(web, document: page.document, literal: page.literal, files: files)
      }
    }
  }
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

  package var canContextComment: Bool { connected != nil && selection != nil && !unreadable }
  package var isTyping: Bool { draft != nil }
  package var hasNotice: Bool { issue != nil }
  package func offersComment(_ context: FileActionContext) -> Bool { connected != nil && selection != nil }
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
    page = (document, literal)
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
    let anchors = CommentPageReport.anchors(for: comments, shown: shown, mapper: mapper)
    let reply = try? await web.callAsyncJavaScript("return window.readerComments.locate(anchors)",
      arguments: ["anchors": anchors], in: nil, contentWorld: .defaultClient)
    guard token == revision, comments == entries, let results = reply as? [[String: Any]] else { return }
    let parsed = CommentPageReport.locateResults(results, comments: comments, mapper: mapper)
    changed = Set(comments.map(\.id)).subtracting(parsed.found)
    located = parsed.located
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
    reattach?.cancel()
    reattach = nil
    revision += 1
    let token = revision
    files = nil
    mapper = nil
    draft = nil
    selection = nil
    entries = []
    changed = []
    listed = false
    if let web {
      Task { [weak self, weak web] in
        guard self?.revision == token, let web else { return }
        _ = try? await web.callAsyncJavaScript(
          "window.readerComments?.draft(null, false); return window.readerComments?.locate([])",
          arguments: [:], in: nil, contentWorld: .defaultClient)
      }
    }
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

#if os(iOS)
import UIKit

/// The reader's web view: its selection menu carries Comment while comments are active on the host.
package final class ReviewWebView: WKWebView {
  package weak var comments: ReaderComments?
  package override func buildMenu(with builder: any UIMenuBuilder) {
    super.buildMenu(with: builder)
    guard let comments, comments.canContextComment else { return }
    let action = UIAction(title: "Comment", image: UIImage(systemName: "text.bubble")) { [weak comments] _ in
      comments?.begin()
    }
    builder.insertSibling(UIMenu(options: .displayInline, children: [action]), afterMenu: .standardEdit)
  }
}
#endif
