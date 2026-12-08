import Combine
import CryptoKit
import DocumentReview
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
                                    within limit: Duration = .milliseconds(400)) async -> Bool {
  guard document.format == .notebook || document.format == .table, document.html != nil, let files else { return false }
  final class Once {
    var continuation: CheckedContinuation<[ReaderComment]?, Never>?
    func finish(_ value: [ReaderComment]?) { continuation?.resume(returning: value); continuation = nil }
  }
  let once = Once(), path = document.path
  let comments = await withCheckedContinuation { continuation in
    once.continuation = continuation
    Task { @MainActor in once.finish((try? await files.comments(for: path))?.comments) }
    Task { @MainActor in try? await Task.sleep(for: limit); once.finish(nil) }
  }
  guard let comments, comments.contains(where: { $0.status == .open }) else { return false }
  let data = document.file.data, text = document.source, ext = (path as NSString).pathExtension
  return await Task.detached { StructuredPreview.opensAsText(data, extension: ext, text: text, comments: comments) }.value
}

@MainActor package final class ReaderComments: NSObject, ObservableObject, WKScriptMessageHandler {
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
      let digest = SHA256.hash(data: document.file.data).map { String(format: "%02x", $0) }.joined()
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

#if os(iOS)
import UIKit

package final class ReviewWebView: WKWebView {
  package weak var comments: ReaderComments?
  package override func buildMenu(with builder: any UIMenuBuilder) {
    super.buildMenu(with: builder)
    guard let comments, comments.selection != nil, !comments.unreadable else { return }
    let action = UIAction(title: "Comment", image: UIImage(systemName: "text.bubble")) { [weak comments] _ in
      comments?.begin()
    }
    builder.insertSibling(UIMenu(options: .displayInline, children: [action]), afterMenu: .standardEdit)
  }
}
#endif
