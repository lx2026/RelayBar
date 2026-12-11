import DocumentReview
import AppKit
import HouseStyle
import ReaderCore
import ReaderKit
import SwiftUI

/// The Comments plugin's views in the reader's window: its button with the list, the Comment button and the editor
/// over the page, and the row that says the comments file cannot be read.
enum CommentsViews {
  static let contribution = PageToolViewContribution(
    id: CommentsTool.id,
    button: { AnyView(CommentsButton(comments: $0 as! DocumentComments)) },
    overlay: { AnyView(CommentsOnPage(comments: $0 as! DocumentComments)) },
    notice: { AnyView(CommentsUnreadableRow(comments: $0 as! DocumentComments)) })
}

/// The Comment button by a selection, and the editor beside the passage: in the margin level with its first line, or
/// below it in a page too narrow for a margin (`CommentPlacement`). Drawn while the page is shown.
private struct CommentsOnPage: View {
  @ObservedObject var comments: DocumentComments
  @Environment(\.pageShown) private var shown
  @State private var editorSize = CGSize(width: CommentEditor.width, height: 120)
  var body: some View {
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
    .onChange(of: comments.draft == nil) { _, closed in if closed { comments.returnFocusToDocument() } }
  }
}

/// The multi-line field a comment is typed in.
struct CommentField: NSViewRepresentable {
  @Binding var text: String
  let comments: DocumentComments
  var focusOnAppear = true
  /// Set to the height the text needs, for a field that grows with it.
  var contentHeight: Binding<CGFloat>?
  let onSave: () -> Void
  let onCancel: () -> Void

  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeNSView(context: Context) -> NSScrollView {
    let (scroll, view) = CommentTextView.make()
    view.string = text
    view.delegate = context.coordinator
    context.coordinator.view = view
    configure(view)
    view.postsFrameChangedNotifications = true
    NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.sizeChanged),
                                           name: NSView.frameDidChangeNotification, object: view)
    context.coordinator.measure()
    if focusOnAppear {
      DispatchQueue.main.async { [weak view] in
        guard let view, let window = view.window else { return }
        window.makeFirstResponder(view)
      }
    }
    return scroll
  }
  func updateNSView(_ scroll: NSScrollView, context: Context) {
    context.coordinator.parent = self
    guard let view = scroll.documentView as? CommentTextView else { return }
    if view.string != text { view.string = text; context.coordinator.measure() }
    configure(view)
  }
  private func configure(_ view: CommentTextView) {
    view.onSave = onSave
    view.onCancel = onCancel
    view.onFocus = { [weak comments] focused in
      // AppKit can change first responder during a SwiftUI update.
      DispatchQueue.main.async { if comments?.editorHasFocus != focused { comments?.editorHasFocus = focused } }
    }
  }
  static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
    NotificationCenter.default.removeObserver(coordinator)
    if let view = scroll.documentView as? CommentTextView, view.window?.firstResponder === view {
      view.onFocus?(false)
    }
  }

  final class Coordinator: NSObject, NSTextViewDelegate {
    var parent: CommentField
    weak var view: CommentTextView?
    init(_ parent: CommentField) { self.parent = parent }
    func textDidChange(_ notification: Notification) {
      guard let view = notification.object as? NSTextView else { return }
      parent.text = view.string
      measure()
    }
    @objc func sizeChanged() { measure() }
    /// The height the text takes at the field's width, with the field's insets.
    func measure() {
      guard let binding = parent.contentHeight, let view else { return }
      var used: CGFloat = 0
      if let layout = view.textLayoutManager {
        layout.ensureLayout(for: layout.documentRange)
        used = layout.usageBoundsForTextContainer.height
      } else if let manager = view.layoutManager, let container = view.textContainer {
        manager.ensureLayout(for: container)
        used = manager.usedRect(for: container).height
      }
      let height = ceil(used + view.textContainerInset.height * 2)
      if abs(binding.wrappedValue - height) > 0.5 { DispatchQueue.main.async { binding.wrappedValue = height } }
    }
  }
}

/// The quoted passage, as the list and the editor show it.
struct CommentQuoteView: View {
  let text: String
  var lines = 3
  var body: some View {
    Text(text)
      .font(.system(size: 12)).italic()
      .foregroundStyle(ReaderPalette.muted)
      .lineLimit(lines).truncationMode(.tail)
      .padding(.leading, 8)
      .frame(maxWidth: .infinity, alignment: .leading)
      .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 1).fill(ReaderPalette.amber.opacity(0.7)).frame(width: 2) }
      .accessibilityLabel("Passage: \(text)")
  }
}

/// The editor a new comment is written in: a small card beside its passage, with the quote on one line and a field
/// that grows from two lines to eight. What is typed stays with the passage until Cancel or Save.
struct CommentEditor: View {
  static let width: CGFloat = 260
  @ObservedObject var comments: DocumentComments
  var body: some View {
    let text = Binding(get: { comments.draft?.text ?? "" }, set: { value in if comments.draft?.text != value { comments.draft?.text = value } })
    VStack(alignment: .leading, spacing: 8) {
      CommentQuoteView(text: comments.draft?.quote.exact ?? "", lines: 1)
      CommentEditorBox(text: text, comments: comments, save: save, cancel: comments.cancelDraft, lines: 2...8)
      if let message = comments.message {
        Text(message).font(.system(size: 11)).foregroundStyle(ReaderPalette.red).fixedSize(horizontal: false, vertical: true)
      }
      HStack(spacing: 6) {
        if text.wrappedValue.count > CommentsFile.maximumBody - 500 {
          Text("\(text.wrappedValue.count) of 10,000").font(.system(size: 11).monospacedDigit())
            .foregroundStyle(text.wrappedValue.count > CommentsFile.maximumBody ? ReaderPalette.red : ReaderPalette.muted)
        }
        Spacer(minLength: 0)
        Button("Cancel", action: comments.cancelDraft).buttonStyle(FilledButtonStyle(prominent: false))
          .help("Cancel (Escape)")
        Button("Save", action: save).buttonStyle(FilledButtonStyle())
          .disabled(!canSave).help("Save (⌘↩)")
      }
    }
    .padding(10).frame(width: Self.width)
    .background(ReaderPalette.paper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(ReaderPalette.line))
    .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
  }
  private var canSave: Bool {
    let text = comments.draft?.text ?? ""
    return !comments.saving && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.count <= CommentsFile.maximumBody
  }
  private func save() {
    guard canSave, let body = comments.draft?.text else { return }
    Task { await comments.saveDraft(body) }
  }
}

/// The bordered field, shared by the editor and an edit in the list. With `lines` it is as tall as its text, between
/// those numbers of lines, and scrolls beyond them.
struct CommentEditorBox: View {
  @Binding var text: String
  let comments: DocumentComments
  let save: () -> Void
  let cancel: () -> Void
  var lines: ClosedRange<Int>?
  @State private var contentHeight: CGFloat = 0
  var body: some View {
    let field = CommentField(text: $text, comments: comments, contentHeight: lines == nil ? nil : $contentHeight, onSave: save, onCancel: cancel)
    Group {
      if let lines {
        field.frame(height: Self.height(for: contentHeight, lines: lines))
      } else {
        field.frame(minHeight: 84, maxHeight: 200)
      }
    }
    .background(ReaderPalette.card, in: RoundedRectangle(cornerRadius: ReaderMetrics.radius, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: ReaderMetrics.radius, style: .continuous).strokeBorder(ReaderPalette.line))
  }
  /// One line of the field's 13-point text, and the space above and below the text.
  static let lineHeight = ceil(NSLayoutManager().defaultLineHeight(for: .systemFont(ofSize: 13)))
  static let insets: CGFloat = 12
  static func height(for content: CGFloat, lines: ClosedRange<Int>) -> CGFloat {
    let low = CGFloat(lines.lowerBound) * lineHeight + insets, high = CGFloat(lines.upperBound) * lineHeight + insets
    return min(max(content, low), high)
  }
}

/// The Comment button beside a selection on the page.
struct CommentSelectionButton: View {
  @ObservedObject var comments: DocumentComments
  var body: some View {
    let tooLong = comments.selection?.tooLong == true
    Button(action: comments.beginAdding) {
      Label(tooLong ? "Selection too long to comment" : "Comment", systemImage: tooLong ? "exclamationmark.bubble" : "text.bubble")
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 10).frame(height: 26)
        .foregroundStyle(tooLong ? ReaderPalette.muted : ReaderPalette.buttonText)
        .background(tooLong ? ReaderPalette.card : ReaderPalette.button, in: Capsule())
        .overlay(Capsule().strokeBorder(ReaderPalette.line))
        .shadow(color: .black.opacity(0.12), radius: 4, y: 1)
        .fixedSize()
    }
    .buttonStyle(.plain)
    .disabled(tooLong || !comments.canAdd)
    .help(tooLong ? "A passage can be at most 2,000 characters." : "Add a comment to the selected passage (⌥⌘M)")
  }
}

/// The reader's top-row button: the number of open comments, and the list behind it.
struct CommentsButton: View {
  @ObservedObject var comments: DocumentComments
  private var documentPath: String { comments.target?.path ?? "" }
  @State private var showsList = false
  var body: some View {
    if comments.isAvailable, comments.isUnreadable || !comments.entries.isEmpty {
      Button { showsList.toggle() } label: {
        HStack(spacing: 4) {
          Image(systemName: CommentsTool.symbol(unreadable: comments.isUnreadable))
          if !comments.isUnreadable, comments.openCount > 0 {
            Text("\(comments.openCount)").font(.system(size: 12, weight: .medium).monospacedDigit())
          }
        }
        .font(.system(size: 14)).foregroundStyle(comments.isUnreadable ? ReaderPalette.red : ReaderPalette.muted)
        .padding(.horizontal, 7).frame(minWidth: 28, minHeight: 28)
        .background(showsList ? ReaderPalette.fill : .clear, in: RoundedRectangle(cornerRadius: ReaderMetrics.radius, style: .continuous))
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .help(comments.isUnreadable ? CommentsFile.unreadableMessage : "Comments")
      .accessibilityLabel(CommentsTool.label(open: comments.openCount, unreadable: comments.isUnreadable))
      .popover(isPresented: $showsList, arrowEdge: .bottom) {
        CommentsList(comments: comments, documentPath: documentPath)
      }
      .onChange(of: comments.listRequested) { _, requested in
        if requested { showsList = true; comments.listRequested = false }
      }
      .onChange(of: showsList) { _, shown in if !shown { comments.returnFocusToDocument() } }
    }
  }
}

/// Every comment on the document: open ones first, resolved ones under one disclosure.
struct CommentsList: View {
  @ObservedObject var comments: DocumentComments
  let documentPath: String
  @State private var showsResolved = false
  @State private var editing: String?
  @State private var copied = false
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text("Comments").font(.system(size: 13, weight: .semibold))
        Spacer(minLength: 0)
        Button(copied ? "Copied" : "Copy All") {
          comments.copyAll(documentPath: documentPath); copied = true
        }
        .buttonStyle(TextButtonStyle()).disabled(comments.openCount == 0 || comments.isUnreadable)
        .help("Copy the open comments as Markdown, with the passages and their lines")
      }
      .padding(.horizontal, 16).frame(height: 40)
      Hairline()
      if comments.isUnreadable {
        Text("\(CommentsFile.unreadableMessage). The file is left as it is, and editing is off until it is fixed.")
          .font(.system(size: 12)).foregroundStyle(ReaderPalette.muted).padding(16)
          .fixedSize(horizontal: false, vertical: true)
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: 0) {
            let open = comments.entries.filter { $0.comment.status == .open }
            let resolved = comments.entries.filter { $0.comment.status == .resolved }
            if open.isEmpty {
              Text("No open comments").font(.system(size: 12)).foregroundStyle(ReaderPalette.muted).padding(16)
            }
            ForEach(open) { entry in row(entry); Hairline().padding(.leading, 16) }
            if !resolved.isEmpty {
              DisclosureGroup(isExpanded: $showsResolved) {
                ForEach(resolved) { entry in row(entry); Hairline().padding(.leading, 16) }
              } label: {
                Text("Resolved (\(resolved.count))").font(.system(size: 12, weight: .medium)).foregroundStyle(ReaderPalette.muted)
              }
              .padding(.horizontal, 16).padding(.vertical, 10)
            }
          }
        }
        .frame(maxHeight: 460)
        if let message = comments.message {
          Text(message).font(.system(size: 11)).foregroundStyle(ReaderPalette.red).padding(.horizontal, 16).padding(.bottom, 10)
        }
      }
    }
    .frame(width: 360)
    .background(ReaderPalette.paper)
    .onChange(of: comments.entries.map(\.id)) { _, ids in if let editing, !ids.contains(editing) { self.editing = nil } }
  }

  @ViewBuilder private func row(_ entry: DocumentComments.Entry) -> some View {
    CommentRow(comments: comments, entry: entry, editing: Binding(
      get: { editing == entry.id }, set: { editing = $0 ? entry.id : nil }))
  }
}

/// One comment: its passage, body, time, replies and state, with its actions.
struct CommentRow: View {
  @ObservedObject var comments: DocumentComments
  let entry: DocumentComments.Entry
  @Binding var editing: Bool
  @State private var text = ""
  var body: some View {
    let comment = entry.comment
    VStack(alignment: .leading, spacing: 6) {
      CommentQuoteView(text: comment.quote.exact, lines: 2)
      if editing {
        CommentEditorBox(text: $text, comments: comments, save: save, cancel: { editing = false; comments.returnFocusToDocument() })
        HStack {
          Spacer(minLength: 0)
          Button("Cancel") { editing = false; comments.returnFocusToDocument() }.buttonStyle(TextButtonStyle())
          Button("Save", action: save).buttonStyle(TextButtonStyle(isOn: true))
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || text.count > CommentsFile.maximumBody)
        }
      } else {
        Text(comment.body).font(.system(size: 13)).foregroundStyle(ReaderPalette.ink)
          .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
          .textSelection(.enabled)
      }
      HStack(spacing: 6) {
        Text(meta(comment)).font(.system(size: 11)).foregroundStyle(ReaderPalette.muted).lineLimit(1)
        if entry.placement == .changed {
          Text("Passage changed").font(.system(size: 10, weight: .semibold)).foregroundStyle(ReaderPalette.amber)
            .padding(.horizontal, 5).frame(height: 16)
            .background(ReaderPalette.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
            .help("The quoted passage is no longer in the document. The comment is kept.")
        }
        Spacer(minLength: 0)
        if !editing {
          Button(comment.status == .open ? "Resolve" : "Reopen") {
            Task { comment.status == .open ? await comments.resolve(comment.id) : await comments.reopen(comment.id) }
          }.buttonStyle(TextButtonStyle()).disabled(comments.saving)
          IconMenu(systemImage: "ellipsis", label: "More comment actions") {
            Button("Edit") { text = comment.body; editing = true }
            Button("Delete", role: .destructive) { Task { await comments.delete(comment.id) } }
          }
          .disabled(comments.saving)
        }
      }
      ForEach(Array(comment.replies.enumerated()), id: \.offset) { _, reply in
        VStack(alignment: .leading, spacing: 2) {
          Text([reply.author ?? "Reply", reply.created.map(Self.time)].compactMap { $0 }.joined(separator: " · "))
            .font(.system(size: 11, weight: .medium)).foregroundStyle(ReaderPalette.muted)
          Text(String(reply.body.prefix(CommentsFile.maximumBody))).font(.system(size: 12)).foregroundStyle(ReaderPalette.ink)
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
        .padding(.leading, 10)
        .overlay(alignment: .leading) { Rectangle().fill(ReaderPalette.line).frame(width: 1) }
      }
    }
    .padding(.horizontal, 16).padding(.vertical, 12)
    .background(comments.chosen == comment.id ? ReaderPalette.fill : .clear)
    .contentShape(Rectangle())
    .onTapGesture { if !editing { comments.choose(comment.id) } }
    .accessibilityElement(children: .contain)
  }
  private func meta(_ comment: ReaderComment) -> String {
    var parts: [String] = []
    if let created = comment.created { parts.append(Self.time(created)) }
    if comment.edited != nil { parts.append("Edited") }
    if let lines = comments.lines(of: comment.id) {
      parts.append(lines.start == lines.end ? "Line \(lines.start)" : "Lines \(lines.start)–\(lines.end)")
    }
    return parts.joined(separator: " · ")
  }
  static func time(_ date: Date) -> String { ReaderFormat.relative.string(from: date) }
  private func save() {
    let body = text, id = entry.id
    Task { if await comments.edit(id, body: body) { editing = false; comments.returnFocusToDocument() } }
  }
}

/// "Comments file can't be read" above a document whose comments file the reader will not touch.
struct CommentsUnreadableRow: View {
  @ObservedObject var comments: DocumentComments
  var body: some View {
    if comments.isUnreadable {
      HStack(spacing: 8) {
        Image(systemName: "exclamationmark.bubble").foregroundStyle(ReaderPalette.red)
        Text(CommentsFile.unreadableMessage).font(.subheadline).foregroundStyle(ReaderPalette.muted)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, ReaderMetrics.readerLeading).frame(height: 32)
      .background(ReaderPalette.panel)
      .help("The comments file beside this document cannot be read. It is left unchanged.")
      .transition(.move(edge: .top).combined(with: .opacity))
    }
  }
}
