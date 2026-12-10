import DocumentReview
import PreviewSupport
import RemoteHostContracts
import AssetGrouping
import AppKit
import Combine
import Composition
import Foundation
import HouseStyle
import MarkdownRendering
import UniformTypeIdentifiers
import WebKit

/// A single ephemeral WebKit view. Custom-scheme reads cannot reach arbitrary URLs or app actions.
@MainActor public final class DocumentRenderer: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
  @Published public private(set) var error: String?
  @Published public private(set) var loading = false
  @Published public private(set) var canGoBack = false
  @Published public private(set) var canGoForward = false
  /// Shows Markdown and HTML as their own text instead of rendered. Holds for the renderer's life.
  @Published public private(set) var showsSource = false
  /// The second- and third-level headings of the Markdown page on show, and the one being read.
  @Published public private(set) var outline: [DocumentHeading] = []
  @Published public private(set) var activeHeading: Int?
  @Published public private(set) var hasPageOutline = false
  /// The document WebKit committed and its bytes, for comments; nil while nothing is on show.
  @Published public private(set) var displayedDocument: DisplayedDocument?
  /// Counts the pages that finished loading, so comments are located once a page is complete.
  @Published public private(set) var finishedLoads = 0
  /// Receives a report from the reader's comments script for the page on show. Never called for the page's own world.
  public var commentsReport: (([String: Any]) -> Void)?
  /// Items the reader adds to the top of the page's context menu.
  public var contextMenuItems: (() -> [NSMenuItem])? {
    get { (webView as? ReaderDocumentWebView)?.extraMenuItems }
    set { (webView as? ReaderDocumentWebView)?.extraMenuItems = newValue }
  }
  private var temporarySource = false
  public private(set) lazy var find: DocumentFind = {
    let find = DocumentFind(web: webView)
    find.revealSource = { [weak self] page in
      guard let self, active, path == page.path, location == page.location, !showsSource else { return }
      setShowsSource(true)
      temporarySource = true
    }
    return find
  }()
  private var pendingDocument: DisplayedDocument?
  public private(set) var webView: WKWebView!
  /// Whether a field inside the page on show has the focus, for the reader's key rule (`ReaderKeyRoute`).
  public let pageTyping = PageTyping()
  public var onNavigate: ((String) -> Void)?
  /// Told the notice for a link the reader will not open, such as a wiki link or a tag (Task 109).
  public var onRefusedLink: ((String) -> Void)?
  /// Receives a code block's text from its Copy link; replaceable so tests leave the real pasteboard alone.
  var copyToPasteboard: (String) -> Void = { text in
    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
  }
  private var source: DocumentResources?
  private var location: DocumentLocation?
  private var path: String?
  /// The host of the source in use. Each location gets a new source and so a new host: a page still on show from
  /// the last location keeps its old host, which reaches nothing once the new source is in place.
  private var host: String? { source?.host }
  /// Serves the page and its folder's files to WebKit.
  private lazy var scheme = ReaderDocumentScheme(self)
  private var loadTask: Task<Void, Never>?
  var remoteCommentPath: (() -> String?)?
  /// Starts reading the comments of a file being opened, when comments are kept for it; nil otherwise. A table or
  /// notebook that renders opens in Source when one of its open comments is found only in the file's text.
  var openingComments: ((DocumentLocation, String) -> Task<[ReaderComment]?, Never>?)?
  /// How long a table or notebook being opened waits for its comments once its bytes are read; without them by then
  /// it opens rendered. The page before stays on show meanwhile, as while any page loads.
  var commentsWait: Duration = .milliseconds(400)
  var observeCommentStamp: ((String, String?) async -> Void)?
  var appIsActive = { NSApp?.isActive == true }
  /// False while the reader's window is closed: nobody can see the page, so a remote document is not polled.
  private(set) var windowShown = true
  private var pollTask: Task<Void, Never>?
  private var generation = UUID()
  /// The page WebKit actually committed can lag behind the file selected in the tree.
  @Published private var displayedPage: (location: DocumentLocation, path: String)?
  private var pendingPage: (navigation: WKNavigation, location: DocumentLocation, path: String)?
  public func isDisplaying(path: String, location: DocumentLocation?) -> Bool {
    guard let displayedPage else { return false }
    return displayedPage.path == path && displayedPage.location == location
  }
  /// The committed page once WebKit has drawn it: after its first frame, or when it finishes loading, whichever comes
  /// first. The reader keeps the page before on show until then (Task 119).
  @Published private var shownPage: (location: DocumentLocation, path: String)?
  public func isShowing(path: String, location: DocumentLocation?) -> Bool {
    guard let shownPage else { return false }
    return shownPage.path == path && shownPage.location == location
  }
  /// True when the last load of this document failed, so it has no page to show.
  public func hasFailed(path: String, location: DocumentLocation?) -> Bool {
    guard let failed else { return false }
    return failed.path == path && failed.location == location
  }
  private var failed: (path: String, location: DocumentLocation)?
  private func markShown() {
    guard let displayedPage, !isShowing(path: displayedPage.path, location: displayedPage.location) else { return }
    shownPage = displayedPage
  }

  private var showsMarkdown = false
  private var prepared: (host: String, path: String, data: Data)?
  private var pendingScroll: Double?
  private var refreshing = false
  private var history: [(String, Double)] = []
  private var historyIndex = -1
  private let parser = DocumentParser()
  private let client: (any RemoteDocumentReading)?
  public private(set) var documentLimit = DocumentResources.documentLimit
  /// A notebook or a table on show is tried rendered (Notebook Preview, Table Preview); it reads as text when its bytes
  /// are over `StructuredPreview.limit` or the page refuses them.
  public private(set) var structured = false
  private var work = EffectScope()
  private var retirement: Task<Void, Never>?
  private var active = false
  private var paperObservation: AnyCancellable?
  private var motionObservation: AnyCancellable?

  public init(client: (any RemoteDocumentReading)? = nil) {
    self.client = client
    super.init()
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.setURLSchemeHandler(scheme, forURLScheme: Self.schemePolicy.scheme)
    config.preferences.javaScriptCanOpenWindowsAutomatically = false
    config.mediaTypesRequiringUserActionForPlayback = .all
    // This handler reports a resource failure only; it cannot invoke any file/app command.
    config.userContentController.add(WeakDocumentMessage(self), name: "resourceBlocked")
    config.userContentController.addUserScript(WKUserScript(source: """
    document.addEventListener('securitypolicyviolation',()=>window.webkit.messageHandlers.resourceBlocked.postMessage('blocked'));
    document.addEventListener('DOMContentLoaded',()=>{const used=new Set();document.querySelectorAll('article h1,article h2,article h3,article h4').forEach(h=>{if(!h.id){let s=h.textContent.toLowerCase().replace(/[^\\p{L}\\p{N} _-]/gu,'').replace(/ +/g,'-'),id=s,n=1;while(used.has(id))id=s+'-'+n++;used.add(id);h.id=id;}});});
    """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    // The outline is read by the reader's own script in an isolated world; the page's scripts cannot see it or its
    // message handler, and the page's script and content policies are unchanged.
    config.userContentController.add(WeakDocumentMessage(self), contentWorld: .defaultClient, name: Self.shownMessage)
    config.userContentController.addUserScript(WKUserScript(source: Self.shownScript, injectionTime: .atDocumentEnd,
                                                            forMainFrameOnly: true, in: .defaultClient))
    config.userContentController.add(WeakDocumentMessage(self), contentWorld: .defaultClient, name: Self.outlineMessage)
    config.userContentController.addUserScript(WKUserScript(source: Self.outlineScript, injectionTime: .atDocumentEnd,
                                                            forMainFrameOnly: true, in: .defaultClient))
    for script in [DocumentPageText.script, DocumentFindScript.source] {
      config.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd,
                                                              forMainFrameOnly: true, in: .defaultClient))
    }
    // Comments use the same isolated world: the page never sees a comment, the script or its handler.
    config.userContentController.add(WeakDocumentMessage(self), contentWorld: .defaultClient, name: CommentsScript.message)
    config.userContentController.addUserScript(WKUserScript(source: CommentsScript.source, injectionTime: .atDocumentEnd,
                                                            forMainFrameOnly: true, in: .defaultClient))
    pageTyping.install(in: config)
    webView = ReaderDocumentWebView(frame: .zero, configuration: config)
    webView.navigationDelegate = self; webView.uiDelegate = self
    webView.setValue(false, forKey: "drawsBackground")
    webView.allowsBackForwardNavigationGestures = false
    paperObservation = NotificationCenter.default.publisher(for: HousePalette.didChangeNotification)
      .sink { [weak self] _ in self?.followPaper() }
    motionObservation = NotificationCenter.default.publisher(for: Motion.didChangeNotification)
      .sink { [weak self] _ in self?.followMotion() }
  }

  /// Tells the page's reader scripts whether a scroll they make is smooth and how long a mark fades (`Motion`).
  private func followMotion() {
    webView.evaluateJavaScript(Motion.pageScript, in: nil, in: .defaultClient) { _ in }
  }

  /// A page on show keeps the reader column's paper when the form changes, and a page that finishes loading takes the
  /// paper of the form in use then, even if it was made before a change; a page that brings its own colours is left
  /// alone.
  private func followPaper() {
    let style = DocumentHTML.paperStyle(.current).replacingOccurrences(of: "'", with: "\\'")
    webView.evaluateJavaScript("""
    (()=>{if(!getComputedStyle(document.documentElement).getPropertyValue('--reader-page'))return false;\
    let s=document.getElementById('reader-paper');if(!s){s=document.createElement('style');s.id='reader-paper';\
    (document.head||document.documentElement).appendChild(s)}s.textContent='\(style)';return true})()
    """, in: nil, in: .defaultClient) { _ in }
  }
  public func stop() {
    if temporarySource { showsSource = false; temporarySource = false }
    active = false; generation = UUID(); loading = false
    pendingPage = nil; pendingDocument = nil; displayedDocument = nil
    find.show(nil)
    clearOutline()
    loadTask?.cancel(); loadTask = nil; pollTask?.cancel(); pollTask = nil
    scheme.cancelAll()
    webView.stopLoading()
    let previous = retirement, retired = work, source = source
    work = EffectScope()
    retirement = Task { await previous?.value; await retired.dispose(); await source?.clear() }
  }
  public func finishStopping() async { await retirement?.value }
  public func suspendRemote(_ message: String) {
    guard case .remote = location else { return }
    stop()
    error = message
  }
  public func connectionUnavailable(_ message: String, location: DocumentLocation, path: String) {
    if self.location == location, self.path == path { suspendRemote(message) }
    else { showFailure(message) }
  }
  public func clearPreview() {
    showFailure("Preview is disabled. Enable it in Settings.")
  }
  public func showFailure(_ message: String) {
    stop()
    hasPageOutline = false
    prepared = nil
    displayedPage = nil; shownPage = nil
    webView.loadHTMLString("<style>\(DocumentHTML.theme)</style><article>Preview unavailable</article>", baseURL: nil)
    error = message
  }
  public func show(path: String, location: DocumentLocation, recordHistory: Bool = true,
                   maximumBytes: Int = DocumentResources.documentLimit, structured: Bool = false) {
    error = nil
    // Opening the file, rather than showing the open file again: only then may a table or notebook open in Source.
    let opening = !active || self.path != path || self.location != location
    let changedLimit = documentLimit != maximumBytes || !active || self.structured != structured
    self.structured = structured
    active = true
    documentLimit = min(DocumentResources.documentLimit, max(1, maximumBytes))
    let settling = retirement
    loadTask?.cancel()
    let comments = opening && structured ? openingComments?(location, path) : nil
    guard self.path != path || self.location != location else {
      let needsLoad = changedLimit || loading || prepared?.path != path
      startPolling()
      loadTask = try? work.task {
        await settling?.value
        guard !Task.isCancelled else { return }
        if needsLoad { await self.load(reset: true, comments: comments) } else { await self.refresh() }
      }
      return
    }
    loadTask = try? work.task { [weak self] in
      await settling?.value
      guard !Task.isCancelled else { return }
      guard let self else { return }
      if self.location != location {
        source = DocumentResources(location: location, client: client); self.location = location
        history = []; historyIndex = -1
      } else {
        let position = await scrollPosition()
        guard !Task.isCancelled else { return }
        if let position, history.indices.contains(historyIndex) { history[historyIndex].1 = position }
      }
      if recordHistory {
        history = Array(history.prefix(historyIndex + 1)); history.append((path, 0)); historyIndex = history.count - 1
        if history.count > 256 { history.removeFirst(history.count - 256); historyIndex = history.count - 1 }
        pendingScroll = nil
      }
      if temporarySource { showsSource = false; temporarySource = false }
      self.path = path
      updateHistory()
      await load(reset: true, comments: comments)
      startPolling()
    }
  }
  /// Switches between the rendered page and the file's own text, and shows the current document again.
  public func setShowsSource(_ value: Bool) {
    temporarySource = false
    guard value != showsSource else { return }
    showsSource = value
    clearOutline()
    guard active, path != nil else { return }
    loadTask?.cancel()
    loadTask = try? work.task { [weak self] in await self?.load(reset: false) }
  }
  /// Scrolls the Markdown page so the heading at `index` in `outline` is at the top.
  public func scrollToHeading(_ index: Int) {
    guard outline.indices.contains(index) else { return }
    activeHeading = index
    webView.evaluateJavaScript("window.readerOutlineGo && window.readerOutlineGo(\(index))", in: nil, in: .defaultClient) { _ in }
  }
  private func clearOutline() {
    if !outline.isEmpty { outline = [] }
    if activeHeading != nil { activeHeading = nil }
  }
  public func back() { go(-1) }
  public func forward() { go(1) }
  private func go(_ offset: Int) {
    let next = historyIndex + offset
    guard active, history.indices.contains(next), let location else { return }
    loadTask?.cancel()
    loadTask = try? work.task { [weak self] in
      guard let self else { return }
      let position = await scrollPosition()
      guard !Task.isCancelled else { return }
      if let position, history.indices.contains(historyIndex) { history[historyIndex].1 = position }
      historyIndex = next; path = history[next].0; pendingScroll = history[next].1
      onNavigate?(history[next].0); updateHistory()
      // App navigation acquires a fresh format plugin before displaying the target.
      if onNavigate != nil { return }
      self.location = location
      await load(reset: true)
    }
  }
  private func updateHistory() { canGoBack = historyIndex > 0; canGoForward = historyIndex + 1 < history.count }
  private func scrollPosition() async -> Double? {
    guard !Task.isCancelled, let path, let page = webView.url, page.scheme == Self.schemePolicy.scheme,
          page.host == host, page.path == "/" + path else { return nil }
    // A stopped web process can leave a JavaScript callback unanswered. Scroll history is best effort.
    let (positions, reply) = AsyncStream<Double>.makeStream()
    webView.evaluateJavaScript("window.scrollY", in: nil, in: .defaultClient) { result in
      if case .success(let value as Double) = result { reply.yield(value) }
      reply.finish()
    }
    let deadline = Task {
      try await Task.sleep(for: .milliseconds(250))
      reply.finish()
    }
    defer { deadline.cancel(); reply.finish() }
    var iterator = positions.makeAsyncIterator()
    return await iterator.next()
  }
  public func refresh() async {
    guard active else { return }
    _ = try? await work.run { [weak self] in await self?.refreshContent() }
  }
  private func refreshContent() async {
    guard active, !refreshing, let source, !loading else { return }
    let token = generation
    refreshing = true; defer { refreshing = false }
    do {
      let commentPath = remoteCommentPath?()
      let update = try await source.refresh(commentPath: commentPath)
      guard active, generation == token, !Task.isCancelled else { return }
      if update.changed {
        guard active, generation == token, !Task.isCancelled else { return }
        let position = await scrollPosition()
        guard active, generation == token, !Task.isCancelled else { return }
        if let position { pendingScroll = position }
        await load(reset: false)
      } else if let commentPath, windowShown, appIsActive() {
        await observeCommentStamp?(commentPath, update.commentStamp)
      }
    } catch { if active, generation == token, !Task.isCancelled { self.error = "Connection unavailable. Retry." } }
  }
  public func retry() {
    guard active else { return }
    loadTask?.cancel(); loadTask = try? work.task { [weak self] in await self?.refresh(); await self?.load(reset: false) }
  }
  func pollWhileActive() async {
    if windowShown, appIsActive() { await refresh() }
  }
  /// The window closed: sound and video in the page pause, and polling waits for the window.
  func windowDidClose() {
    windowShown = false
    webView?.pauseAllMediaPlayback(completionHandler: nil)
  }
  /// The window is back: the next poll looks at the remote document again.
  func windowDidShow() { windowShown = true }
  private func startPolling() {
    pollTask?.cancel()
    guard active, case .remote = location else { return }
    pollTask = try? work.task { [weak self] in
      while !Task.isCancelled {
        do { try await Task.sleep(for: .seconds(3)) } catch { return }
        guard let self else { return }
        await pollWhileActive()
      }
    }
  }
  /// `comments`, for a table or notebook being opened: its comments being read, which may open it in Source.
  private func load(reset: Bool, comments: Task<[ReaderComment]?, Never>? = nil) async {
    guard active, !Task.isCancelled, let source, let path, let location else { return }
    let token = UUID(); generation = token
    loading = true
    failed = nil
    clearOutline()
    defer { if generation == token { loading = false } }
    do {
      if reset { scheme.beginPage(); try await source.begin() }
      let data = try await scheme.read(try DocumentResources.normalized(path), limit: documentLimit, from: source)
      guard !data.isEmpty else { throw HostError("File is empty. Retry after saving.") }
      let ext = (path as NSString).pathExtension
      if let comments, structured, !showsSource, let open = await Self.value(of: comments, within: commentsWait),
         open.contains(where: { $0.status == .open }), await parser.opensAsText(data, extension: ext, comments: open) {
        guard generation == token, !Task.isCancelled else { return }
        // Shown as text for this file only, as find's Source is: the next file opens in the view chosen before.
        showsSource = true
        temporarySource = true
      }
      guard generation == token, !Task.isCancelled else { return }
      let page = try await self.parser.page(data, extension: ext, referenceToken: source.host, source: showsSource,
                                            paper: .current, positions: true, structured: structured)
      guard generation == token, !Task.isCancelled else { return }
      hasPageOutline = page.hasOutline
      prepared = (source.host, path, Data(page.html.utf8))
      scheme.cancelAll()
      error = nil
      var url = URLComponents(); url.scheme = Self.schemePolicy.scheme; url.host = source.host; url.path = "/" + path
      guard let navigation = webView.load(URLRequest(url: url.url!)) else { throw HostError("Preview could not open. Retry.") }
      pendingPage = (navigation, location, path)
      pendingDocument = DisplayedDocument(location: location, path: path, data: data, showsSource: showsSource, positioned: page.positionedSource,
                                          formattedJSON: page.formattedJSON,
                                          rendersStructured: page.rendersStructured)
    } catch {
      guard generation == token, !Task.isCancelled else { return }
      failed = (path, location)
      self.error = (error as NSError).domain == NSCocoaErrorDomain && (error as NSError).code == CocoaError.fileReadNoSuchFile.rawValue
        ? "File missing." : error.localizedDescription
      if reset { pendingPage = nil; displayedPage = nil; shownPage = nil; displayedDocument = nil; hasPageOutline = false; webView.loadHTMLString("<style>\(DocumentHTML.theme)</style><article>No preview</article>", baseURL: nil) }
    }
  }
  /// The task's value, or nil when it has none within `limit`.
  private static func value(of task: Task<[ReaderComment]?, Never>, within limit: Duration) async -> [ReaderComment]? {
    final class Once {
      var continuation: CheckedContinuation<[ReaderComment]?, Never>?
      func finish(_ value: [ReaderComment]?) { continuation?.resume(returning: value); continuation = nil }
    }
    let once = Once()
    return await withCheckedContinuation { continuation in
      once.continuation = continuation
      Task { @MainActor in once.finish(await task.value) }
      Task { @MainActor in try? await Task.sleep(for: limit); once.finish(nil) }
    }
  }

  /// The reader's scheme: a page served with its policy both as headers and as an early meta element, which policies
  /// the page wrote cannot relax, and its folder's files within the shared budget.
  nonisolated static let schemePolicy: SchemePolicy = {
    let policy = "default-src 'none'; script-src reader-document: http: https: 'unsafe-inline' 'unsafe-eval'; style-src reader-document: http: https: 'unsafe-inline'; img-src reader-document: http: https: data: blob:; font-src reader-document: http: https: data:; media-src reader-document: http: https: blob:; connect-src reader-document: http: https: ws: wss:; frame-src 'none'; object-src 'none'; worker-src blob:; base-uri 'none'; form-action 'none'"
    return SchemePolicy(scheme: "reader-document", headers: [
      "Content-Security-Policy": policy, "Cache-Control": "no-store", "Access-Control-Allow-Origin": "*",
      "X-Content-Type-Options": "nosniff"
    ], metaPolicy: policy, budget: (PreviewLimits.requests, DocumentResources.sessionLimit))
  }()

  /// The page's source while the renderer shows one.
  fileprivate var schemeSource: DocumentResources? { active ? source : nil }

  /// The work that answers a checked request from the page: the page itself as prepared, another document as a page,
  /// or a file of its folder.
  fileprivate func schemeWork(for url: URL, path: String, from source: any DocumentResourceSource) -> DocumentSchemeHandler.Work {
    let prepared = self.prepared?.host == source.host ? self.prepared : nil
    let parser = self.parser, referenceToken = source.host, paper = DocumentPaper.current
    let documentLimit = self.documentLimit, scheme = self.scheme
    return { [weak self] in
      let isDocument = AssetCompanionNames.isDocument(path) || prepared?.path == path
      let bytes: Data
      if prepared?.path == path { bytes = prepared!.data }
      else {
        let data = try await scheme.read(path, limit: isDocument ? documentLimit : DocumentResources.resourceLimit, from: source)
        if isDocument {
          bytes = Data(try await parser.page(data, extension: (path as NSString).pathExtension, referenceToken: referenceToken,
                                             paper: paper).html.utf8)
        }
        else { bytes = data }
      }
      guard self != nil else { return nil }
      return isDocument ? scheme.servePage(bytes, for: url)
        : scheme.serve(bytes, for: url, mimeType: SchemePolicy.mimeType(forExtension: (path as NSString).pathExtension))
    }
  }

  fileprivate func spawnSchemeWork(_ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never>? {
    try? work.task(operation)
  }

  fileprivate func schemeWorkFailed() { error = "Some resources could not be loaded." }

  public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    guard let url = navigationAction.request.url else { decisionHandler(.cancel); return }
    // The reader owns document history; WebKit's Backspace navigation bypasses file selection.
    if navigationAction.navigationType == .backForward { decisionHandler(.cancel); return }
    if url.absoluteString == "about:blank", navigationAction.targetFrame?.isMainFrame == true { decisionHandler(.allow); return }
    guard active else { decisionHandler(.cancel); return }
    if url.scheme == Self.schemePolicy.scheme, let host, url.host == host {
      if navigationAction.navigationType == .linkActivated, url.path != webView.url?.path {
        let target = String(url.path.dropFirst())
        onNavigate?(target)
        if onNavigate == nil, !AssetCompanionNames.isMedia(target), let location { show(path: target, location: location) }
        decisionHandler(.cancel); return
      }
      decisionHandler(navigationAction.targetFrame?.isMainFrame == true ? .allow : .cancel)
    } else {
      if navigationAction.navigationType == .linkActivated, let host,
         let block = MarkdownRenderer.copiedBlockIndex(from: url, referenceToken: host) { copyCode(block) }
      else if navigationAction.navigationType == .linkActivated, ReaderLinkNotice.externalSchemes.contains(url.scheme ?? "") { ScreenEffects.open(url) }
      else if navigationAction.navigationType == .linkActivated { onRefusedLink?(Self.refusedLinkNotice(url)) }
      decisionHandler(.cancel)
    }
  }
  /// What the notice says for a clicked link the reader does not open: the words the Remote Files window's alerts
  /// used, with the link's own text where the page names it.
  public nonisolated static func refusedLinkNotice(_ url: URL) -> String { ReaderLinkNotice.refused(url) }
  /// Only a Markdown page from this renderer has Copy links; an HTML document that learns the host cannot use one.
  private func copyCode(_ block: Int) {
    // Only a page this renderer loaded as Markdown, which carries no script. An HTML document can
    // run script, read the token from its own address and rewrite that address, so neither is trusted.
    guard showsMarkdown, let page = webView.url else { return }
    let token = generation, figure = "document.querySelectorAll('figure.code')[\(block)]"
    // Copy owns no files. A late WebKit reply can be discarded after navigation or shutdown.
    webView.evaluateJavaScript("\(figure)?.querySelector('pre')?.textContent ?? null", in: nil, in: .defaultClient) { [weak self] result in
      guard let self, active, generation == token, webView.url == page,
            case .success(let text as String) = result else { return }
      copyToPasteboard(text)
      webView.evaluateJavaScript("(()=>{const a=\(figure)?.querySelector('.copy');if(a){clearTimeout(a.doneTimer);a.classList.add('done');a.doneTimer=setTimeout(()=>a.classList.remove('done'),1200)}return true})()", in: nil, in: .defaultClient) { _ in }
    }
  }
  public func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
    find.show(nil)
    followMotion()
    if let page = pendingPage, page.navigation === navigation {
      displayedPage = (page.location, page.path)
      shownPage = nil
      pendingPage = nil
      displayedDocument = pendingDocument; pendingDocument = nil
    } else if webView.url?.path != displayedDocument.map({ "/" + $0.path }) {
      // A link followed inside the page or a page of the document's own making is not the document's text.
      displayedDocument = nil
    }
    // Recorded once per load. The scheme handler renders by this same extension, and a page's
    // script can change the address afterwards only without a new load.
    let page = webView.url
    showsMarkdown = page?.scheme == Self.schemePolicy.scheme && host != nil && page?.host == host
      && PreviewFileTypes.markdown.contains(page?.pathExtension.lowercased() ?? "")
  }
  public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    followPaper()
    markShown()
    if displayedDocument != nil { finishedLoads += 1 }
    if let pendingScroll { webView.evaluateJavaScript("window.scrollTo(0,\(pendingScroll))"); self.pendingScroll = nil }
    find.show(displayedDocument)
  }
  public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
    guard let page = pendingPage, page.navigation === navigation else { return }
    pendingPage = nil
    self.error = error.localizedDescription
  }
  public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    find.show(nil)
    pendingPage = nil; displayedPage = nil; shownPage = nil; pendingDocument = nil; displayedDocument = nil; error = "Preview stopped. Retry."
  }
  public func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
    if message.name == Self.outlineMessage { receiveOutline(message); return }
    if message.name == Self.shownMessage {
      if message.frameInfo.isMainFrame, let path = message.body as? String, path == displayedPage.map({ "/" + $0.path }) { markShown() }
      return
    }
    if message.name == CommentsScript.message { receiveComments(message); return }
    guard message.name == "resourceBlocked", message.frameInfo.isMainFrame else { return }
    error = "Some page content is unavailable."
  }
  /// Accepts the outline only from the reader's isolated world, for the rendered Markdown page on show.
  private func receiveOutline(_ message: WKScriptMessage) {
    guard message.world == .defaultClient, message.frameInfo.isMainFrame, showsMarkdown, !showsSource, let path, let host,
          message.frameInfo.request.url?.host == host, message.frameInfo.request.url?.path == "/" + path,
          let body = message.body as? [String: Any], let items = body["headings"] as? [[Any]] else { return }
    let headings = items.prefix(Self.outlineLimit).compactMap { item -> DocumentHeading? in
      guard item.count == 2, let level = (item[0] as? NSNumber)?.intValue, level == 2 || level == 3,
            let title = item[1] as? String else { return nil }
      return DocumentHeading(level: level, title: String(title.prefix(300)))
    }
    if headings != outline { outline = headings }
    let index = (body["active"] as? NSNumber)?.intValue
    let next = index.flatMap { headings.indices.contains($0) ? $0 : nil }
    if next != activeHeading { activeHeading = next }
  }
  /// Accepts a comments report only from the reader's isolated world, for the document on show.
  private func receiveComments(_ message: WKScriptMessage) {
    guard message.world == .defaultClient, message.frameInfo.isMainFrame, let document = displayedDocument, let host,
          message.frameInfo.request.url?.host == host, message.frameInfo.request.url?.path == "/" + document.path,
          let body = message.body as? [String: Any] else { return }
    commentsReport?(body)
  }
  /// Runs a call into the reader's comments script for the document on show. A reply for an earlier page, or one that
  /// does not come within two seconds, is nil.
  public func callComments(_ body: String, arguments: [String: Any] = [:]) async -> Any? {
    guard let document = displayedDocument else { return nil }
    let sendable = SendableArguments(arguments)
    return await withCheckedContinuation { (continuation: CheckedContinuation<Any?, Never>) in
      let reply = OnceReply(continuation)
      webView.callAsyncJavaScript(body, arguments: sendable.value, in: nil, in: .defaultClient) { [weak self] result in
        guard let self, self.displayedDocument?.id == document.id, case .success(let value) = result else { reply.resume(nil); return }
        reply.resume(value)
      }
      Task { try? await Task.sleep(for: .seconds(2)); reply.resume(nil) }
    }
  }
  static let shownMessage = "readerShown"
  /// Reports, in the reader's own world, that the page has been laid out and is being drawn: at its first animation
  /// frame, the frame WebKit paints it in, or after 50 ms when WebKit holds frames back, as for a view not on screen.
  /// Sends the page's path.
  static let shownScript = """
  (() => {
    let sent = false;
    const done = () => {
      if (sent) return; sent = true;
      let path = location.pathname; try { path = decodeURIComponent(path); } catch (_) {}
      try { window.webkit.messageHandlers.\(shownMessage).postMessage(path); } catch (_) {}
    };
    requestAnimationFrame(done);
    setTimeout(done, 50);
  })();
  """
  static let outlineMessage = "readerOutline"
  static let outlineLimit = 300
  /// Reports the article's h2 and h3 headings and the one being read: the last whose top has passed a quarter
  /// of the way down the view, or at the end of the page the last one visible, or the one just chosen until
  /// the reader scrolls again.
  static let outlineScript = """
  (() => {
    const channel = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(outlineMessage);
    if (!channel) return;
    let chosen = -1, queued = false, last = '';
    const headings = () => Array.from(document.querySelectorAll('article.markdown h2, article.markdown h3')).slice(0, \(outlineLimit));
    const report = () => {
      queued = false;
      const list = headings();
      const line = innerHeight * 0.25;
      let active = list.length ? 0 : -1;
      list.forEach((h, i) => { if (h.getBoundingClientRect().top <= line) active = i; });
      if (list.length && scrollY + innerHeight >= document.documentElement.scrollHeight - 4) {
        list.forEach((h, i) => { if (h.getBoundingClientRect().top < innerHeight) active = Math.max(active, i); });
      }
      if (chosen >= 0 && chosen < list.length) active = chosen;
      const items = list.map(h => [h.tagName === 'H3' ? 3 : 2, (h.textContent || '').trim()]);
      const text = JSON.stringify([items, active]);
      if (text !== last) { last = text; channel.postMessage({ headings: items, active }); }
    };
    // A timer rather than an animation frame, which WebKit holds back while the view is not on screen.
    const schedule = () => { if (!queued) { queued = true; setTimeout(report, 60); } };
    const release = () => { chosen = -1; };
    addEventListener('scroll', schedule, { passive: true });
    addEventListener('resize', schedule);
    addEventListener('load', schedule);
    for (const name of ['wheel', 'keydown', 'mousedown']) addEventListener(name, release, { passive: true, capture: true });
    window.readerOutlineGo = (index) => {
      const target = headings()[index];
      if (!target) return false;
      chosen = index;
      const motion = window.readerMotion || { smooth: false };
      scrollTo({ top: Math.max(0, target.getBoundingClientRect().top + scrollY - 16), behavior: motion.smooth ? 'smooth' : 'auto' });
      schedule();
      return true;
    };
    schedule();
  })();
  """
}

/// Resumes its continuation once: with WebKit's reply or, if that never comes, the timeout.
@MainActor private final class OnceReply {
  private var continuation: CheckedContinuation<Any?, Never>?
  init(_ continuation: CheckedContinuation<Any?, Never>) { self.continuation = continuation }
  func resume(_ value: Any?) { continuation?.resume(returning: value); continuation = nil }
}

private struct SendableArguments: @unchecked Sendable {
  let value: [String: Any]
  init(_ value: [String: Any]) { self.value = value }
}

/// The renderer's scheme handler, which holds the renderer weakly: a request after it has gone is left unanswered.
@MainActor private final class ReaderDocumentScheme: DocumentSchemeHandler {
  weak var owner: DocumentRenderer?
  init(_ owner: DocumentRenderer) { self.owner = owner; super.init(policy: DocumentRenderer.schemePolicy) }
  override var source: (any DocumentResourceSource)? { owner?.schemeSource }
  override func accept(_ request: URLRequest) throws -> Work {
    guard owner != nil else { return { nil } }
    return try super.accept(request)
  }
  override func work(for url: URL, path: String, from source: any DocumentResourceSource) throws -> Work {
    guard let owner else { return { nil } }
    return owner.schemeWork(for: url, path: path, from: source)
  }
  override func spawn(_ work: @escaping @MainActor () async -> Void) -> Task<Void, Never>? { owner?.spawnSchemeWork(work) }
  override func failed(_ error: any Error) { owner?.schemeWorkFailed() }
}

@MainActor private final class WeakDocumentMessage: NSObject, WKScriptMessageHandler {
  weak var owner: DocumentRenderer?
  init(_ owner: DocumentRenderer) { self.owner = owner }
  func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
    owner?.userContentController(userContentController, didReceive: message)
  }
}

/// One entry of a Markdown page's outline.
public struct DocumentHeading: Equatable, Sendable {
  public let level: Int
  public let title: String
  public init(level: Int, title: String) {
    self.level = level
    self.title = title
  }
}
