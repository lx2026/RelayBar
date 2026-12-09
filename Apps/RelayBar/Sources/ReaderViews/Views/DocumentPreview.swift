import AppKit
import HouseStyle
import ReaderKit
import PreviewSupport
import SwiftUI
import WebKit

/// A document in the reader, by where it is read from.
struct DocumentKey: Hashable {
  let path: String
  let location: DocumentLocation?
}

struct DocumentPreview: View {
  let photo: PhotoItem
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  @EnvironmentObject private var transfers: Transfers
  @ObservedObject private var renderer: DocumentRenderer
  @ObservedObject private var comments: DocumentComments
  /// Keeps the page before on show while the next loads, as a picture of it over the web view (Task 119).
  @ObservedObject private var swap: ContentSwap<DocumentKey>
  @State private var outgoing: (image: NSImage, id: Int)?
  @State private var pictures = 0
  /// Told when the page is drawn or has failed, for a picture of a viewer of the other kind held over it.
  @Environment(\.contentSwap) private var contentSwap
  init(photo: PhotoItem, store: LibraryStore, swap: ContentSwap<DocumentKey>) {
    self.photo = photo; self.store = store; renderer = store.documentRenderer; comments = store.previews.comments
    self.swap = swap
  }
  private var key: DocumentKey { DocumentKey(path: store.documentPath(photo), location: store.documentLocation) }
  var body: some View {
    VStack(spacing: 0) {
      DocumentFindBar(find: renderer.find)
      // Back and Forward live in the top row above (DocumentNavigation); only a failure takes a row here.
      if let error = renderer.error {
        HStack(spacing: 12) {
          Text(error).font(.subheadline).foregroundStyle(ReaderPalette.muted).lineLimit(1).help(error)
          Spacer(minLength: 0)
          Button("Retry") { if photo.remote == nil { renderer.retry() } else { show() } }
          if store.exceedsViewingLimit(photo) {
            Button("Export Exact Copy…", action: transfers.exportSelected).disabled(!transfers.canExport)
          }
          Button("Open in Default App", action: store.openSelectedInDefaultApp).disabled(!store.canOpenSelectedInDefaultApp)
        }.buttonStyle(.plain).padding(.horizontal, ReaderMetrics.readerLeading).frame(height: ReaderMetrics.barHeight)
          .background(ReaderPalette.panel)
          .transition(.move(edge: .top).combined(with: .opacity))
      }
      CommentsUnreadableRow(comments: comments)
      // A page brings its own layout and colours, so it is framed as a card; Markdown and text read on the paper.
      let card = photo.format == .html && !renderer.showsSource
      let current = swap.wanted == key
      // The selected page once drawn; until then the page before stays, as a picture, then the spinner after the wait.
      let showingSelection = current && swap.phase == .shown
      let holding = !showingSelection && swap.phase != .waiting && swap.shown != nil && swap.shown != key
      let waiting = current && swap.phase == .waiting
      DocumentWebView(renderer: renderer, card: card)
        .modifier(CommentsOnPage(comments: comments, shown: showingSelection))
        .overlay {
          if card {
            UnevenRoundedRectangle(topLeadingRadius: 10, topTrailingRadius: 10, style: .continuous)
              .strokeBorder(ReaderPalette.line, lineWidth: 1).padding(.bottom, -1).allowsHitTesting(false)
          }
        }
        .overlay {
          if let outgoing {
            // Drawn at its own size from the top, so a column that changes width does not stretch it.
            Image(nsImage: outgoing.image)
              .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
              .background(card ? Color.white : ReaderPalette.paper)
              .clipShape(UnevenRoundedRectangle(topLeadingRadius: card ? 10 : 0, topTrailingRadius: card ? 10 : 0, style: .continuous))
              .opacity(holding ? 1 : 0)
              .allowsHitTesting(false).accessibilityHidden(true)
          }
        }
        .opacity(showingSelection || holding ? 1 : 0)
        .allowsHitTesting(showingSelection)
        .accessibilityHidden(!showingSelection)
        .overlay {
          if waiting, renderer.error == nil {
            VStack(spacing: 8) {
              ProgressView().accessibilityLabel("Loading document")
              // A large document fetched from a host says how far it has got (Task 109).
              FetchProgressLine(transfers: store.previews.transfers, id: photo.id)
            }
            .transition(Motion.appearing)
          }
        }
        .animation(Motion.fade(Motion.content, .arrive), value: swap.phase)
        .zIndex(-1)
        .padding(.top, card ? 4 : 0)
        .padding(.leading, card ? ReaderMetrics.readerLeading : 0)
        .padding(.trailing, card ? ReaderMetrics.readerTrailing : 0)
    }
    // The find bar and the error strip take their room sliding down from the top row, and the page makes room with them.
    .animation(Motion.movement(Motion.space), value: renderer.find.isOpen)
    .animation(Motion.movement(Motion.space), value: renderer.error != nil)
    .animation(Motion.movement(Motion.space), value: comments.isUnreadable)
    .clipped()
    .onAppear { show() }
    .onChange(of: searchState.searchRevealRequest) { _, _ in markSearchResult() }
    .onChange(of: searchState.searchMarks) { _, _ in markSearchResult() }
    .onChange(of: store.remoteFolders?.reviewLibrary) { _, _ in show() }
    .onChange(of: photo.id) { _, _ in show() }
    .onChange(of: store.previews.settingsID(for: photo)) { _, _ in
      if store.previews.enabledKinds.contains(store.previews.kind(for: photo)),
         photo.remote == nil || store.previews.link.isConnected { show() }
    }
    .onChange(of: store.documentRevision) { _, _ in
      Task {
        await renderer.refresh()
        if !store.isRemote { await comments.checkForChanges() }
      }
    }
    .onChange(of: photo.contentID) { _, _ in Task { await renderer.refresh() } }
    .onChange(of: renderer.isShowing(path: key.path, location: key.location)) { _, drawn in if drawn { swap.ready(key) } }
    .onChange(of: renderer.error) { _, error in if error != nil { swap.abandon(); contentSwap.ready() } }
    .onChange(of: swap.phase) { _, phase in if phase == .shown { dropOutgoing(); contentSwap.ready() } }
    .onDisappear { store.previews.stopDocument(); comments.setTarget(nil) }
  }

  /// Starts showing `key`: takes a picture of the page on show to keep in its place, unless the page wanted is drawn
  /// already. WebKit answers the picture before the next page's load, which this call precedes.
  private func beginSwap() {
    let key = key
    guard swap.wanted != key else { return }
    let drawn = renderer.isShowing(path: key.path, location: key.location)
    if !drawn, swap.phase == .shown, let old = swap.shown, renderer.isShowing(path: old.path, location: old.location),
       renderer.error == nil {
      pictures += 1
      let id = pictures
      outgoing = nil
      renderer.webView.takeSnapshot(with: nil) { image, _ in
        guard let image, pictures == id, swap.wanted == key, swap.isHolding else { return }
        outgoing = (image, id)
      }
    } else {
      outgoing = nil
    }
    swap.show(key, ready: drawn)
    if drawn { contentSwap.ready() }
  }

  /// The picture stays while the new page fades in over it, then goes.
  private func dropOutgoing() {
    guard let id = outgoing?.id else { return }
    pictures += 1
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(Motion.content))
      if outgoing?.id == id { outgoing = nil }
    }
  }
  private func markSearchResult() {
    renderer.find.mark(searchState.searchMarks, path: store.documentPath(photo), location: store.documentLocation, reveal: searchState.searchRevealRequest)
  }

  private func show() {
    beginSwap()
    markSearchResult()
    guard let location = store.documentLocation else { return }
    // The host grants comment access for the opened library. Archives and companion files have no remote editor.
    if case .local(let root) = location, photo.remote == nil, photo.archiveID == nil {
      comments.setTarget(.init(root: root, rootID: photo.rootID, path: store.documentPath(photo)))
    } else if let library = store.remoteFolders?.reviewLibrary,
              photo.archiveID == nil, photo.companionOwnerID == nil, photo.remote != nil,
              PreviewFileTypes.commentDocuments.contains((photo.name as NSString).pathExtension.lowercased()) {
      comments.setTarget(.init(library: library, path: store.documentPath(photo), modified: photo.modifiedAt))
    } else { comments.setTarget(nil) }
    renderer.onNavigate = { store.openDocumentLink($0) }
    renderer.onRefusedLink = { store.refuseLink($0) }
    store.previews.showDocument(photo, path: store.documentPath(photo), location: location)
  }
}

/// The Comment button by a selection, and the editor beside the passage: in the margin level with its first line, or
/// below it in a page too narrow for a margin (`CommentPlacement`).
private struct CommentsOnPage: ViewModifier {
  @ObservedObject var comments: DocumentComments
  let shown: Bool
  @State private var editorSize = CGSize(width: CommentEditor.width, height: 120)
  func body(content: Content) -> some View {
    content
      .overlay(alignment: .topLeading) {
        GeometryReader { geometry in
          if shown, comments.isAvailable, !comments.isUnreadable {
            if let draft = comments.draft {
              let spot = CommentPlacement.spot(for: editorSize, beside: draft.geometry, in: geometry.size, alignment: .topOfFirstLine)
              CommentEditor(comments: comments)
                .fixedSize(horizontal: false, vertical: true)
                .background(GeometryReader { box in
                  Color.clear.onAppear { editorSize = box.size }.onChange(of: box.size) { _, size in editorSize = size }
                })
                .offset(x: spot.origin.x, y: spot.origin.y)
                // Its place follows the page, so it only fades (Task 119).
                .transition(Motion.appearing)
            } else if let selection = comments.selection {
              let size = CGSize(width: selection.tooLong ? 210 : 104, height: 26)
              let spot = CommentPlacement.spot(for: size, beside: selection.geometry, in: geometry.size, alignment: .centredOnFirstLine)
              CommentSelectionButton(comments: comments).offset(x: spot.origin.x, y: spot.origin.y)
                .transition(Motion.appearing)
            }
          }
        }
        .clipped()
      }
      .onChange(of: comments.draft == nil) { _, closed in if closed { comments.returnFocusToDocument() } }
  }
}

/// How far an original being fetched from a host has got: "n% · x of y", or nothing.
struct FetchProgressLine: View {
  @ObservedObject var transfers: RemoteTransferState
  let id: String
  var body: some View {
    if let message = transfers.messages[id] {
      Text(message).font(.caption.monospacedDigit()).foregroundStyle(ReaderPalette.muted)
    }
  }
}

/// Back and Forward through the documents shown, in the top row's More menu.
struct DocumentHistoryItems: View {
  @ObservedObject var renderer: DocumentRenderer
  var body: some View {
    Button("Back", action: renderer.back).disabled(!renderer.canGoBack)
    Button("Forward", action: renderer.forward).disabled(!renderer.canGoForward)
  }
}

/// A small spinner for a refresh of the page already on display.
struct DocumentProgress: View {
  @ObservedObject var renderer: DocumentRenderer
  let path: String
  let location: DocumentLocation?
  var body: some View {
    if renderer.loading, renderer.isDisplaying(path: path, location: location) {
      ProgressView().controlSize(.mini).padding(.leading, 4)
    }
  }
}

/// The renderer's one web view, inside a container that gives a page its card corners.
private struct DocumentWebView: NSViewRepresentable {
  let renderer: DocumentRenderer
  let card: Bool
  func makeNSView(context: Context) -> DocumentContainer { DocumentContainer() }
  func updateNSView(_ view: DocumentContainer, context: Context) { view.show(renderer.webView, card: card) }
}

final class DocumentContainer: NSView {
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
    layer?.cornerCurve = .continuous
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
  private var card = false
  func show(_ web: WKWebView, card: Bool) {
    if web.superview !== self {
      web.removeFromSuperview()
      web.frame = bounds
      web.autoresizingMask = [.width, .height]
      addSubview(web)
    }
    self.card = card
    layer?.cornerRadius = card ? 10 : 0
    layer?.masksToBounds = card
    needsDisplay = true
    updateLayer()
  }
  override var wantsUpdateLayer: Bool { true }
  override func updateLayer() {
    layer?.backgroundColor = card ? NSColor.white.cgColor : NSColor.clear.cgColor
  }
}
