import Combine
import DocumentReview
import HouseStyle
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
  private(set) var reattach: Task<Void, Never>?
  private var session: CommentSession?
  private var path: String { page?.document.path ?? "" }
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

  /// A different service invalidates pending page work, even if the reader stays on the same document.
  package func connect(_ files: (any ReviewFiles)?, changed: Bool = false) {
    guard changed || !Self.same(connected, files) else { return }
    if connected != nil { disconnect() }
    connected = files
    guard files != nil, let web, let page else { return }
    let token = revision
    reattach = Task { [weak self, weak web] in
      guard let self, let web, !Task.isCancelled, token == revision else { return }
      await pageReady(web, document: page.document, literal: page.literal)
    }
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

  package func pageReady(_ web: WKWebView, document: ReadDocument, literal: Bool) async {
    revision += 1
    let token = revision
    selection = nil
    draft = nil
    if page?.document.id != document.id {
      entries = []
      chosen = nil
      issue = nil
      unreadable = false
    }
    session = nil
    self.web = web
    url = web.url
    page = (document, literal)
    located = [:]
    changed = []
    guard connected != nil else { return }
    let kind: CommentPageKind = literal ? .text : document.positionedSource.map { .markdown(positioned: $0) } ?? .html
    let prepared = await CommentSession(id: document.id, path: document.path, data: document.file.data,
      source: document.source, kind: kind, shown: literal && document.html != nil ? .source : .rendered,
      modified: document.file.stamp.modified.map { Date(timeIntervalSince1970: Double($0)) })
    guard token == revision, !Task.isCancelled else { return }
    session = prepared
    await refresh()
  }

  package func refresh() async {
    guard let files = connected, session != nil, !saving else { return }
    revision += 1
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
    guard let web, let session else { return }
    let token = revision, comments = entries
    let result = await session.locate(comments, chosen: chosen) { script, arguments in
      try? await web.callAsyncJavaScript(script, arguments: arguments, in: nil, contentWorld: .defaultClient)
    }
    guard token == revision, comments == entries, let result else { return }
    changed = result.changed
    located = result.located
  }

  package func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
    guard connected != nil, session != nil, message.world == .defaultClient, message.name == CommentsScript.message,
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

  private func disconnect() {
    reattach?.cancel()
    reattach = nil
    revision += 1
    let token = revision
    issue = nil
    unreadable = false
    located = [:]
    chosen = nil
    session = nil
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
    guard let draft, let session else { return false }
    let item = session.comment(body, quote: draft.quote, place: draft.place, position: draft.position)
    return await save(.add(item))
  }

  @discardableResult package func save(_ change: CommentChange) async -> Bool {
    guard let files = connected, let session, !saving, !unreadable else { return false }
    saving = true
    revision += 1
    let token = revision
    defer {
      saving = false
      if token != revision, self.session != nil {
        // The new page could not refresh while this write was pending.
        let current = revision
        Task { [weak self] in
          guard let self, current == revision else { return }
          await refresh()
        }
      }
    }
    do {
      let file = try await files.apply(change, for: path, facts: session.facts, lines: located)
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
  private var motion: AnyCancellable?

  package override func didMoveToWindow() {
    super.didMoveToWindow()
    guard window != nil else { motion = nil; return }
    motion = NotificationCenter.default.publisher(for: Motion.didChangeNotification)
      .sink { [weak self] _ in self?.applyPageMotion() }
    if url != nil { applyPageMotion() }
  }

  private func applyPageMotion() {
    evaluateJavaScript(Motion.pageScript, in: nil, in: .defaultClient) { _ in }
  }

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
