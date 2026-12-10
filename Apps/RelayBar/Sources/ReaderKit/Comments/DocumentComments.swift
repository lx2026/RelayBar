import PreviewSupport
import DocumentReview
import AppKit
import Combine
import Foundation
import ReaderCore

/// The comments on the document on show: read from its comments file, located on the page, and changed one at a
/// time. The page's script hears only quotes and line hints; bodies stay here. The Comments plugin's tool on a page.
@MainActor
public final class DocumentComments: ObservableObject, PageTool, Commenting {
  /// The document comments may be shown for: a file in a local library, not in its Archive.
  public struct Target: Equatable, Sendable {
    public let location: DocumentLocation
    public let remote: RemoteReviewLibrary?
    public let modified: Date?
    public let rootID: UUID?
    public let path: String
    public init(root: URL, rootID: UUID?, path: String) { location = .local(root); self.rootID = rootID; self.path = path; remote = nil; modified = nil }
    public init(library: RemoteReviewLibrary, path: String, modified: Date?) {
      location = .remote(library.source, library.path); rootID = nil; self.path = path
      remote = library; self.modified = modified
    }
  }

  public typealias Selection = CommentPageReport.Selection

  /// Whether a comment's passage was found in the document as displayed.
  public enum Placement: Equatable { case pending, found, changed }

  public struct Entry: Identifiable, Equatable {
    public let comment: ReaderComment
    public let placement: Placement
    public var id: String { comment.id }
  }

  /// The editor for a new comment, anchored to its passage.
  public struct Draft: Identifiable, Equatable {
    public let id = UUID()
    public let quote: CommentQuote
    public let place: PagePlace
    public let position: CommentPosition?
    /// Where the passage is on screen now; it follows scrolling.
    public var geometry: CommentPageReport.Geometry
    /// What has been typed, kept for this passage until Cancel or Save.
    public var text: String
    public var rect: CGRect { geometry.rect }
    /// The same passage of the same document gets the same key.
    var key: String { [quote.exact, quote.prefix, quote.suffix, position.map { "\($0.values)" } ?? ""].joined(separator: "\u{1F}") }
  }

  @Published public private(set) var target: Target?
  @Published public private(set) var state: CommentsFileState = .none
  @Published public private(set) var entries: [Entry] = []
  @Published public private(set) var selection: Selection?
  @Published public var draft: Draft?
  /// The comment the person chose in the list; its passage is marked more strongly.
  @Published public private(set) var chosen: String?
  @Published public private(set) var saving = false
  @Published public private(set) var message: String?
  /// True while a comment editor has the keyboard, so Undo undoes typing there and never a Trash.
  @Published public var editorHasFocus = false
  /// False on macOS 14.0 and 14.1, which have no CSS Custom Highlight API: the list works and nothing is marked.
  @Published public private(set) var canMark = true
  /// Asks the list to open, for a click on a marked passage.
  @Published public var listRequested = false

  private let renderer: DocumentRenderer
  private let service: (Target?) -> (any DocumentCommentServing)?
  private func feature() -> (any DocumentCommentServing)? { service(target) }
  private var currentFeature: ObjectIdentifier?
  private var stamp: String?
  private var located: [String: CommentLineRange] = [:]
  private var keys: [Int: String] = [:]
  private var document: (id: UUID, mapper: CommentLineMapper, facts: CommentDocumentFacts)?
  private var observations: Set<AnyCancellable> = []
  private var watch: Task<Void, Never>?
  private var reading: Task<Void, Never>?
  /// Bumped by every write and every new page, so a read that started before it is not applied after it.
  private var revision = 0
  /// Text typed for passages whose editor was closed without Cancel or Save, by document and passage.
  private var unsent: [String: String] = [:]
  /// How often the comments file is looked at for changes made by another program.
  var pollInterval: Duration = .seconds(1)
  /// How long a table or notebook being opened waits for its comments once its bytes are read.
  var openingWait = CommentsTool.openingWait
  private weak var composition: ReaderComposition?

  /// The tool of the reader `composition`: its comments are kept by the place's Comments node, this Mac's at the root
  /// and a host's in the remote realm.
  convenience init(_ composition: ReaderComposition) {
    self.init(renderer: composition.documentRenderer) { [weak composition] target in
      guard let composition else { return nil }
      return composition.runtime.contributions(ReaderServices.CommentStores.self,
                                               realm: target?.remote != nil ? composition.remoteRealm : nil).entries.first
    }
    self.composition = composition
    // It follows its feature as the plugin is switched or reloaded.
    composition.runtime.$statuses.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.featureChanged() }
      .store(in: &observations)
  }

  init(renderer: DocumentRenderer, feature: @escaping (Target?) -> (any DocumentCommentServing)?) {
    self.renderer = renderer; self.service = feature
    renderer.watchedPath = { [weak self] in
      guard let self, let target, target.remote != nil, isAvailable else { return nil }
      return CommentsFile.path(for: target.path)
    }
    renderer.watchedStampChanged = { [weak self] path, stamp in
      guard let self, let target, target.remote != nil, path == CommentsFile.path(for: target.path),
            self.stamp != stamp, !saving else { return }
      await checkForChanges()
    }
    renderer.$finishedLoads.dropFirst().sink { [weak self] _ in
      Task { @MainActor in self?.pageFinished() }
    }.store(in: &observations)
    renderer.$displayedDocument.sink { [weak self] document in
      guard let self, document?.id != self.document?.id else { return }
      if document == nil { self.pageLeft() }
    }.store(in: &observations)
  }

  public var isEnabled: Bool { feature()?.isActive == true }
  /// True when comments can be shown for the document on show.
  public var isAvailable: Bool { isEnabled && target != nil && document != nil }
  public var isUnreadable: Bool { isAvailable && state == .unreadable }
  public var openCount: Int { entries.filter { $0.comment.status == .open }.count }
  public var canAdd: Bool { isAvailable && !isUnreadable && !saving && selection.map { !$0.tooLong } == true }

  // MARK: Following the document

  /// The file on show, from the reader's page viewer: a file of a local library, not in its Archive, or a document a
  /// host keeps comments for, not an archived or companion file, which the host's helper does not reach.
  public func show(_ file: ViewerFile?) {
    guard let file, let store = composition?.libraryStore, let photo = store.libraryPhoto(file.id),
          let location = store.documentLocation else { return setTarget(nil) }
    if case .local(let root) = location, photo.remote == nil, photo.archiveID == nil {
      setTarget(.init(root: root, rootID: photo.rootID, path: store.documentPath(photo)))
    } else if let library = store.remoteFolders?.reviewLibrary, photo.archiveID == nil, photo.companionOwnerID == nil,
              photo.remote != nil, CommentsTool.takesComments(path: photo.name) {
      setTarget(.init(library: library, path: store.documentPath(photo), modified: photo.modifiedAt))
    } else { setTarget(nil) }
  }

  /// Comments another program wrote beside a document of this Mac are read again; a host's are followed by the page's
  /// own polling.
  public func refresh() async {
    guard target?.remote == nil else { return }
    await checkForChanges()
  }

  public func offersComment(_ context: FileActionContext) -> Bool { isEnabled }
  public func canComment(_ context: FileActionContext) -> Bool { canAdd }
  public func comment(_ context: FileActionContext) { beginAdding() }

  public var mayLeave: Bool { draft == nil && !editorHasFocus && !saving }
  public var isTyping: Bool { editorHasFocus }
  public var hasNotice: Bool { isUnreadable }

  /// Called by the view whenever the document on show changes; nil for a document comments are not kept for.
  public func setTarget(_ target: Target?) {
    guard target != self.target else { return }
    self.target = target
    currentFeature = feature().map(ObjectIdentifier.init)
    reset()
    if target != nil { pageFinished() }
  }

  /// The plugin was switched on or off, or reloaded.
  public func featureChanged() {
    let next = feature().map(ObjectIdentifier.init)
    guard next != currentFeature else { return }
    currentFeature = next
    reset()
    if next != nil { pageFinished() } else { Task { _ = await renderer.callScript("return window.readerComments ? window.readerComments.clear() : false") } }
  }

  private func reset() {
    keepDraftText()
    revision += 1
    watch?.cancel(); watch = nil; reading?.cancel(); reading = nil
    state = .none; entries = []; selection = nil; draft = nil; chosen = nil; message = nil; stamp = nil
    located = [:]; keys = [:]; document = nil; listRequested = false
    objectWillChange.send()
  }

  private func pageLeft() {
    keepDraftText()
    document = nil; selection = nil; draft = nil
    objectWillChange.send()
  }

  private func matches(_ page: DisplayedDocument) -> Bool { matches(location: page.location, path: page.path) }

  private func matches(location: DocumentLocation, path: String) -> Bool {
    guard let target, path == target.path else { return false }
    if case .local(let root) = location, case .local(let expected) = target.location {
      return root.standardizedFileURL == expected.standardizedFileURL
    }
    return location == target.location
  }

  /// For the file being opened, its comments read for its choice of Rendered or Source; nil when comments are not kept
  /// for it. An unreadable comments file has none.
  public func opening() -> (@MainActor @Sendable (Data, String, String) async -> Bool)? {
    guard let target, let feature = feature(), feature.isActive else { return nil }
    return CommentsTool.opening(within: openingWait) { (try? await feature.read(target, ifChangedSince: nil))?.state.comments }
  }

  /// A page finished loading: the first load of a document or a reload after it changed. Comments are read
  /// and located again; that alone never writes the file.
  private func pageFinished() {
    guard let target, let feature = feature(), feature.isActive, let page = renderer.displayedDocument, matches(page) else { return }
    revision += 1
    let token = revision, id = page.id
    reading?.cancel()
    reading = Task { [weak self] in
      guard let self else { return }
      if document?.id != id {
        let aligned = await Task.detached {
          let mapper = CommentLineMapper(text: String(decoding: page.data, as: UTF8.self), kind: page.kind)
          let facts = CommentDocumentFacts(name: (target.path as NSString).lastPathComponent, sha256: ContentDigest.sha256Hex(page.data))
          return (id, mapper, facts)
        }.value
        guard !Task.isCancelled, revision == token, self.target == target, renderer.displayedDocument?.id == id else { return }
        document = aligned
        selection = nil
        located = [:]
        objectWillChange.send()
      }
      let modified = try? await feature.modified(target)
      let snapshot = try? await feature.read(target, ifChangedSince: nil)
      guard !Task.isCancelled, revision == token, self.target == target, document?.id == id else { return }
      if let modified { document?.facts.modified = modified }
      if let snapshot { apply(snapshot) }
      else { state = .unreadable; draft = nil }
      await locate()
      startWatching()
    }
  }

  private func apply(_ snapshot: CommentsSnapshot) {
    stamp = snapshot.stamp
    if snapshot.state != state { state = snapshot.state }
    if state == .unreadable { draft = nil }
  }

  /// Looks at the comments file every second while the document is on show, for changes another program made.
  private func startWatching() {
    guard watch == nil, let target, target.remote == nil else { return }
    let interval = pollInterval
    watch = Task { [weak self] in
      while !Task.isCancelled {
        do { try await Task.sleep(for: interval) } catch { return }
        guard let self, self.target == target else { return }
        await self.checkForChanges()
      }
    }
  }

  /// Reads the comments file again if it changed since it was read.
  public func checkForChanges() async {
    guard let target, let feature = feature(), feature.isActive, document != nil else { return }
    let token = revision
    let prior = state == .unreadable && stamp == nil ? nil : CommentsSnapshot(state: state, stamp: stamp)
    guard let snapshot = try? await feature.read(target, ifChangedSince: prior),
          revision == token, self.target == target else { return }
    let changed = snapshot.state != state
    apply(snapshot)
    if changed { await locate() }
  }

  /// Finds each comment's passage on the page and marks the open ones.
  private func locate() async {
    let comments = state.comments
    guard let mapper = document?.mapper, let id = document?.id else { entries = []; return }
    keys = [:]
    let shown = renderer.displayedDocument?.view ?? .rendered
    var anchors: [[String: Any]] = []
    for (k, comment) in comments.enumerated() {
      keys[k] = comment.id
      anchors.append(CommentPageReport.anchor(key: k, comment: comment, shown: shown,
                                              hint: comment.lines.flatMap { mapper.pageLine(forFileLine: $0.start) }))
    }
    if entries.map(\.comment) != comments {
      entries = comments.map { comment in Entry(comment: comment, placement: entries.first { $0.id == comment.id }?.placement ?? .pending) }
    }
    let active = chosen.flatMap { id in keys.first { $0.value == id }?.key }
    let reply = await renderer.callScript(
      "if (!window.readerComments) return null; return { canMark: window.readerComments.canMark, results: window.readerComments.locate(anchors, active === null ? undefined : active) };",
      arguments: ["anchors": anchors, "active": active.map { $0 as Any } ?? NSNull()])
    guard document?.id == id, state.comments == comments else { return }
    guard let reply = reply as? [String: Any], let results = reply["results"] as? [[String: Any]] else {
      entries = comments.map { Entry(comment: $0, placement: .pending) }; return
    }
    canMark = (reply["canMark"] as? Bool) ?? false
    var found: Set<String> = []
    located = [:]
    for result in results.prefix(CommentsFile.maximumComments) {
      guard let k = (result["k"] as? NSNumber)?.intValue, let id = keys[k], (result["found"] as? Bool) == true,
            let comment = comments.first(where: { $0.id == id }) else { continue }
      found.insert(id)
      if let lines = mapper.lines(for: Self.place(result), quote: comment.quote.exact) { located[id] = lines }
    }
    entries = comments.map { Entry(comment: $0, placement: found.contains($0.id) ? .found : .changed) }
    await showDraft()
  }

  /// Marks the draft's passage on the page as it will be marked once saved, in place of the selection.
  private func showDraft(restoringSelection: Bool = false) async {
    let anchor: Any
    if let draft {
      let shown = renderer.displayedDocument?.view ?? .rendered
      anchor = CommentPageReport.anchor(key: -1, quote: draft.quote, position: draft.position, made: shown, shown: shown,
                                        hint: nil, mark: true)
    } else { anchor = NSNull() }
    let id = draft?.id
    let reply = await renderer.callScript("return window.readerComments ? window.readerComments.draft(anchor, restore) : null",
                                            arguments: ["anchor": anchor, "restore": restoringSelection])
    if let id, draft?.id == id, let body = reply as? [String: Any], let geometry = CommentPageReport.geometry(body) {
      draft?.geometry = geometry
    }
  }

  private func keepDraftText() {
    guard let draft, let path = target?.path else { return }
    let key = path + "\u{1E}" + draft.key
    if draft.text.isEmpty { unsent[key] = nil } else { unsent[key] = draft.text }
  }

  private func forgetDraftText(_ draft: Draft) {
    guard let path = target?.path else { return }
    unsent[path + "\u{1E}" + draft.key] = nil
  }

  // MARK: The page's reports

  public func receive(_ body: [String: Any]) {
    guard isAvailable, let type = body["type"] as? String else { return }
    switch type {
    case "selection": selection = Self.selection(body)
    case "draft":
      if draft != nil, let geometry = CommentPageReport.geometry(body) { draft?.geometry = geometry }
    case "away":
      // A click on the page closes the editor; what was typed comes back with Comment on the same passage.
      guard draft != nil else { return }
      keepDraftText()
      draft = nil
      Task { await showDraft() }
    case "open":
      guard let k = (body["k"] as? NSNumber)?.intValue, let id = keys[k] else { return }
      choose(id, reveal: false)
      listRequested = true
    default: return
    }
  }

  static let selection = CommentPageReport.selection
  static let place = CommentPageReport.place

  // MARK: Changes

  /// Opens the editor for the passage selected on the page.
  /// Opens the editor for the passage selected on the page. Text typed earlier for the same passage comes back; an
  /// editor already open for another passage keeps its text for later.
  public func beginAdding() {
    guard canAdd, let selection else { return }
    message = nil
    keepDraftText()
    var next = Draft(quote: selection.quote, place: selection.place, position: selection.position, geometry: selection.geometry, text: "")
    if let path = target?.path { next.text = unsent[path + "\u{1E}" + next.key] ?? "" }
    draft = next
    Task { await showDraft() }
  }

  /// Closes the editor and drops what was typed; the passage is selected again.
  public func cancelDraft() {
    if let draft { forgetDraftText(draft) }
    draft = nil
    Task { await showDraft(restoringSelection: true) }
    returnFocusToDocument()
  }

  /// Saves the draft as a new comment. Returns whether it was saved.
  @discardableResult public func saveDraft(_ body: String) async -> Bool {
    guard let draft, let document else { return false }
    let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return false }
    let comment = ReaderComment(body: text, quote: draft.quote, lines: document.mapper.lines(for: draft.place, quote: draft.quote.exact),
                               view: renderer.displayedDocument?.view ?? .rendered, position: draft.position)
    let saved = await change(.add(comment), adding: comment)
    // The passage now has its comment: the selection is gone, and the new mark shows in the chosen tint, then settles.
    if saved {
      forgetDraftText(draft)
      if self.draft?.id == draft.id { self.draft = nil }
      selection = nil
      await showDraft()
      if let k = keys.first(where: { $0.value == comment.id })?.key {
        _ = await renderer.callScript("return window.readerComments ? window.readerComments.flash(k, 1200) : false", arguments: ["k": k])
      }
      returnFocusToDocument()
    }
    return saved
  }

  @discardableResult public func edit(_ id: String, body: String) async -> Bool {
    let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return false }
    return await change(.edit(id: id, body: text))
  }
  @discardableResult public func resolve(_ id: String) async -> Bool { await change(.setStatus(id: id, .resolved)) }
  @discardableResult public func reopen(_ id: String) async -> Bool { await change(.setStatus(id: id, .open)) }
  @discardableResult public func delete(_ id: String) async -> Bool {
    if chosen == id { chosen = nil }
    return await change(.delete(id: id))
  }

  private func change(_ change: CommentChange, adding: ReaderComment? = nil) async -> Bool {
    guard let target, let feature = feature(), feature.isActive, let document, state != .unreadable, !saving else { return false }
    saving = true; message = nil
    defer { saving = false }
    revision += 1
    var lines = located
    if let adding, let range = adding.lines { lines[adding.id] = range }
    do {
      let snapshot = try await feature.apply(change, to: target,
                                             document: document.facts, lines: lines)
      guard self.target == target else { return true }
      revision += 1
      apply(snapshot)
      await locate()
      startWatching()
      return true
    } catch CommentsError.unreadable {
      guard self.target == target else { return false }
      state = .unreadable; draft = nil
      message = CommentsFile.unreadableMessage
    } catch {
      guard self.target == target else { return false }
      message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
      // The file may have changed under the edit; show what is there now.
      await checkForChanges()
    }
    return false
  }

  // MARK: Reading

  /// Scrolls to a comment's passage and marks it as the one chosen.
  public func choose(_ id: String?, reveal: Bool = true) {
    chosen = id
    let k = id.flatMap { id in keys.first { $0.value == id }?.key }
    Task {
      if reveal, let k { _ = await renderer.callScript("return window.readerComments ? window.readerComments.reveal(k) : false", arguments: ["k": k]) }
      else { _ = await renderer.callScript("return window.readerComments ? window.readerComments.setActive(k === null ? undefined : k) : false",
                                             arguments: ["k": k.map { $0 as Any } ?? NSNull()]) }
    }
  }

  /// The open comments as Markdown: the document's path, then each passage with its lines and its comment.
  public func markdown(documentPath: String) -> String {
    CommentPageReport.markdown(documentPath: documentPath, comments: entries.map(\.comment),
                               changed: Set(entries.filter { $0.placement == .changed }.map(\.id)), located: located)
  }

  /// Puts the open comments on the clipboard.
  public func copyAll(documentPath: String, to pasteboard: NSPasteboard = .general) {
    pasteboard.clearContents()
    pasteboard.setString(markdown(documentPath: documentPath), forType: .string)
  }

  /// The lines a comment was last found on, or those it was saved with.
  public func lines(of id: String) -> CommentLineRange? { located[id] ?? entries.first { $0.id == id }?.comment.lines }

  public var contextMenu: [ToolMenuItem] {
    guard isAvailable, !isUnreadable, let selection else { return [] }
    return [ToolMenuItem(id: "add-comment", title: selection.tooLong ? "Selection Too Long to Comment" : "Add Comment",
                         enabled: !selection.tooLong) { [weak self] in self?.beginAdding() }]
  }

  /// Gives the keyboard back to the page once an editor closes.
  public func returnFocusToDocument() {
    if editorHasFocus { editorHasFocus = false }
    guard let window = renderer.webView.window else { return }
    window.makeFirstResponder(renderer.webView)
  }
}
