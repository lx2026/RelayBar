import DocumentReview
import HouseStyle
import MobileCore
import ReaderCore
import SwiftUI

/// The Comments plugin's views in the mobile reader: its button with the list and the editor, and its notice.
enum CommentsViews {
  static let contribution = PageToolViewContribution(
    id: CommentsTool.id,
    button: { AnyView(CommentsButton(comments: $0 as! ReaderComments)) },
    notice: { AnyView(CommentsNotice(comments: $0 as! ReaderComments)) })
}

/// The Comments button, while the host's files can be reached: the open comments' count, the list it opens and the
/// editor for a passage chosen on the page.
private struct CommentsButton: View {
  @ObservedObject var comments: ReaderComments
  var body: some View {
    if comments.connected != nil {
      let open = comments.entries.filter { $0.status == .open }.count
      Button {
        comments.listed = true
      } label: {
        HStack(spacing: 4) {
          Image(systemName: CommentsTool.symbol(unreadable: false))
          Text(String(open)).monospacedDigit()
        }.mobileFont(15, .medium).fixedSize().mobileControlTarget()
      }.accessibilityLabel(CommentsTool.label(open: open, unreadable: false))
      .popover(isPresented: $comments.listed) {
        ReaderCommentList(comments: comments).frame(idealWidth: 420, idealHeight: 560).presentationCompactAdaptation(.sheet)
      }
      .popover(isPresented: Binding(get: { comments.draft != nil }, set: { if !$0 { comments.draft = nil } })) {
        if let draft = comments.draft {
          ReaderCommentEditor(quote: draft.quote.exact, bodyText: "", comments: comments, save: comments.add)
            .commentEditorPresentation()
        }
      }
    }
  }
}

/// Why the last read or write of the comments failed.
private struct CommentsNotice: View {
  @ObservedObject var comments: ReaderComments
  var body: some View {
    if let issue = comments.issue { Text(issue).secondaryText().padding(.horizontal) }
  }
}

struct CommentPassage: View {
  let text: String
  var body: some View {
    Text(text).italic().mobileFont(15).foregroundStyle(HouseColor.muted)
      .lineLimit(3).multilineTextAlignment(.leading)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.leading, 12).frame(maxWidth: .infinity, alignment: .leading)
      .overlay(alignment: .leading) { Capsule().fill(HouseColor.amber).frame(width: 3) }
      .accessibilityLabel("Passage: \(text)")
  }
}

extension View {
  func commentEditorPresentation() -> some View {
    frame(idealWidth: 420, idealHeight: 300).presentationDetents([.medium, .large])
      .presentationCompactAdaptation(.sheet)
  }
}

struct ReaderCommentEditor: View {
  let quote: String
  @State var bodyText: String
  @ObservedObject var comments: ReaderComments
  let save: (String) async -> Bool
  @Environment(\.dismiss) private var dismiss

  var canSave: Bool {
    !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !comments.saving && !comments.unreadable
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Button { dismiss() } label: { Text("Cancel").mobileControlTarget() }
        Spacer()
        Text("Comment").mobileFont(18, .semibold)
        Spacer()
        Button {
          Task { if await save(bodyText.trimmingCharacters(in: .whitespacesAndNewlines)) { dismiss() } }
        } label: {
          Text("Save").fontWeight(.semibold).foregroundStyle(canSave ? MobileAccent.link : HouseColor.muted).mobileControlTarget()
        }.disabled(!canSave)
      }.mobileFont(16)
      Hairline()
      CommentPassage(text: quote)
      ZStack(alignment: .topLeading) {
        TextEditor(text: $bodyText).textEditorStyle(.plain).mobileFont(17).scrollContentBackground(.hidden)
          .scrollIndicators(.hidden).padding(8).accessibilityLabel("Comment")
        if bodyText.isEmpty {
          Text("Add a comment").mobileFont(17).foregroundStyle(HouseColor.muted)
            .padding(.horizontal, 13).padding(.top, 16).allowsHitTesting(false).accessibilityHidden(true)
        }
      }
      .card(12).clipShape(RoundedRectangle(cornerRadius: 12))
      if let issue = comments.issue { Text(issue).secondaryText() }
    }.padding(.horizontal, 20).padding(.vertical, 12)
      .foregroundStyle(HouseColor.ink).buttonStyle(.plain).background(HouseColor.paper)
  }
}

struct ReaderCommentList: View {
  @ObservedObject var comments: ReaderComments
  @State private var editing: ReaderComment?
  @State private var showsResolved = false
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text("Comments").mobileFont(20, .semibold)
        Spacer()
        Menu {
          #if os(iOS)
            Button("Copy All") { UIPasteboard.general.string = comments.markdown }
          #endif
          ScreenEffects.shareLink(comments.markdown)
        } label: { Image(systemName: "square.and.arrow.up").mobileControlTarget() }
          .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Share comments")
        Button { dismiss() } label: { Text("Done").mobileFont(16, .semibold).mobileControlTarget() }
      }.padding(.horizontal, 20).padding(.vertical, 8)
      Hairline()
      ScrollViewReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 0) {
            if let issue = comments.issue { Text(issue).secondaryText().padding(.vertical, 12) }
            let open = comments.entries.filter { $0.status == .open }
            let resolved = comments.entries.filter { $0.status == .resolved }
            if open.isEmpty && comments.issue == nil {
              Text(resolved.isEmpty ? "No comments yet" : "No open comments").secondaryText().padding(.vertical, 18)
            }
            ForEach(open) { item in row(item) }
            if !resolved.isEmpty {
              Button { showsResolved.toggle() } label: {
                HStack {
                  Image(systemName: showsResolved ? "chevron.down" : "chevron.right")
                  Text("Resolved (\(resolved.count))")
                }.mobileFont(15, .medium).foregroundStyle(HouseColor.muted).mobileControlTarget()
              }.accessibilityValue(showsResolved ? "Expanded" : "Collapsed")
              if showsResolved { ForEach(resolved) { item in row(item) } }
            }
          }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20)
        }.onAppear {
          if let chosen = comments.chosen { proxy.scrollTo(chosen, anchor: .top) }
        }
      }
    }.multilineTextAlignment(.leading).foregroundStyle(HouseColor.ink)
      .buttonStyle(.plain).background(HouseColor.paper).popover(item: $editing) { item in
        ReaderCommentEditor(quote: item.quote.exact, bodyText: item.body, comments: comments) { body in
          await comments.save(.edit(id: item.id, body: body))
        }.commentEditorPresentation()
      }
  }

  private func row(_ item: ReaderComment) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      CommentPassage(text: item.quote.exact)
      Text(item.body).mobileFont(17).fixedSize(horizontal: false, vertical: true)
      let detail = metadata(item)
      if !detail.isEmpty { Text(detail).secondaryText() }
      if comments.changed.contains(item.id) {
        Text("Passage changed").mobileFont(13, .semibold).foregroundStyle(HouseColor.ink)
          .padding(.horizontal, 8).padding(.vertical, 3)
          .background(HouseColor.amber.opacity(0.2), in: Capsule())
      }
      ForEach(Array(item.replies.enumerated()), id: \.offset) { _, reply in
        VStack(alignment: .leading, spacing: 3) {
          Text([reply.author ?? "Reply", reply.created.map(Self.time)].compactMap { $0 }.joined(separator: " · "))
            .secondaryText()
          Text(reply.body).mobileFont(15)
        }.padding(.leading, 12).overlay(alignment: .leading) { Rectangle().fill(HouseColor.line).frame(width: 2) }
      }
      HStack(spacing: 6) {
        Button {
          Task { await comments.save(.setStatus(id: item.id, item.status == .open ? .resolved : .open)) }
        } label: {
          Text(item.status == .open ? "Resolve" : "Reopen").mobileFont(15, .medium)
            .padding(.horizontal, 12).padding(.vertical, 5).background(HouseColor.fill, in: Capsule()).mobileControlTarget()
        }
        Menu {
          Button("Edit") { editing = item }
          Button("Delete", role: .destructive) { Task { await comments.save(.delete(id: item.id)) } }
        } label: { Image(systemName: "ellipsis").mobileControlTarget() }
          .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More comment actions")
      }.disabled(comments.saving || comments.unreadable)
    }.padding(.top, 14).padding(.bottom, 4).frame(maxWidth: .infinity, alignment: .leading)
      .background(comments.chosen == item.id ? HouseColor.fill : .clear)
      .overlay(alignment: .bottom) { Hairline() }.id(item.id)
  }

  private static func time(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .shortened) }

  private func metadata(_ item: ReaderComment) -> String {
    var parts = item.created.map { [Self.time($0)] } ?? []
    if item.edited != nil { parts.append("Edited") }
    if let lines = comments.located[item.id] ?? item.lines {
      parts.append(lines.start == lines.end ? "Line \(lines.start)" : "Lines \(lines.start)–\(lines.end)")
    }
    return parts.joined(separator: " · ")
  }
}
