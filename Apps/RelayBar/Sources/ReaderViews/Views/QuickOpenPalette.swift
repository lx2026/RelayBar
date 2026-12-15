import HouseStyle
import RemoteHostContracts
import ReaderCore
import ReaderKit
import PreviewSupport
import SwiftUI

struct QuickOpenPalette: View {
  var store: LibraryStore
  @State private var query = ""
  @State private var appliedQuery: String?
  @State private var matchID: UUID?
  @State private var pendingOpen: String?
  @State private var contentHeight: CGFloat = 90
  @State private var refreshRows = 0
  @State private var rows: [QuickOpenRow] = []
  @State private var selection: String?
  @State private var clearingRecents = false
  /// The scrim fades in and the card fades in rising a little (Task 119).
  @State private var arrived = false

  private struct Revision: Equatable {
    var query: String
    var root: UUID?
    var tree: Int
    var scan: Int
    var host: Int
    var recent: [UUID]
    var remote: [HostLocation]
    var hosts: [HostSource]
    var pins: Int
  }
  private struct IndexRequest: Equatable {
    var grant: UUID?
    var refresh: Int
  }
  private struct MatchRequest: Equatable {
    var query: String
    var refresh: Int
  }
  private var revision: Revision {
    Revision(query: query, root: store.activeRootID, tree: store.remoteFolders?.revision ?? store.localFolders?.revision ?? 0,
      scan: store.libraryScan.revision, host: store.namesRevision, recent: store.recentFolders.map(\.id),
      remote: store.remoteLocations, hosts: store.remoteHosts, pins: store.folderPinsRevision)
  }
  private func enabled(_ row: QuickOpenRow) -> Bool {
    switch row.destination {
    case .choose: store.canChooseLocalFolder
    case .recent: store.canOpenLocalFolder
    default: true
    }
  }
  private func move(_ delta: Int) {
    let choices = rows.filter(enabled)
    guard !choices.isEmpty else { return }
    let index = choices.firstIndex { $0.id == selection } ?? 0
    selection = choices[min(choices.count - 1, max(0, index + delta))].id
  }
  private func command(_ selector: Selector) -> Bool {
    switch selector {
    case #selector(NSResponder.cancelOperation(_:)): store.showsOpenChooser = false
    case #selector(NSResponder.moveUp(_:)): move(-1)
    case #selector(NSResponder.moveDown(_:)): move(1)
    case #selector(NSResponder.insertNewline(_:)):
      if query != appliedQuery { pendingOpen = query }
      else if let row = rows.first(where: { $0.id == selection }), enabled(row) { store.openQuickRow(row) }
    default: return false
    }
    return true
  }

  var body: some View {
    ZStack(alignment: .top) {
      Color.black.opacity(0.22).ignoresSafeArea().onTapGesture { store.showsOpenChooser = false }
        .opacity(arrived ? 1 : 0)
      VStack(alignment: .leading, spacing: 0) {
        ReaderSearchField(placeholder: "Open a file or folder", identifier: TypingGuard.quickOpenIdentifier,
          value: query, focusRequest: 0, focusOnMount: true, restoreFocus: true,
          change: { pendingOpen = nil; query = $0 }, command: command)
          .padding(.horizontal, 7).frame(height: 44)
        Divider()
        ScrollViewReader { proxy in
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
              if let status = store.quickOpenStatus { Text(status).font(.caption).foregroundStyle(.secondary).padding(6) }
              if store.showsRemoteFolders && store.isLoadingRemoteLocations {
                Text("Loading remote locations…").font(.caption).padding(6)
              } else if store.showsRemoteFolders, let error = store.remoteCatalogError {
                HStack { Text(error).lineLimit(2); Button("Retry") { Task { await store.refreshRemoteLocations() } } }.font(.caption)
              }
              if appliedQuery == query && rows.isEmpty { Text("No matches").foregroundStyle(.secondary).padding(8) }
              ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if index == 0 || rows[index - 1].section != row.section {
                  SectionLabel(row.section).padding(.leading, 7).padding(.top, 5)
                }
                QuickOpenRowView(row: row, query: query, selected: row.id == selection, store: store) {
                  if query == appliedQuery { store.openQuickRow(row) }
                }
                .disabled(!enabled(row))
                .contextMenu { RecentsMenu(row: row, store: store, clearing: $clearingRecents) }.id(row.id)
              }
            }.padding(8)
              .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
          }.onChange(of: selection) { _, id in if let id { proxy.scrollTo(id) } }
        }
        .frame(height: min(340, max(50, contentHeight)))
        .animation(Motion.movement(Motion.state), value: min(340, max(50, contentHeight)))
        Divider()
        Text("↑ ↓  Navigate     ↩  Open     esc  Close").font(.caption).foregroundStyle(ReaderPalette.muted)
          .padding(.horizontal, 15).frame(height: 30)
      }
      .frame(maxWidth: 560).background(ReaderPalette.paper, in: RoundedRectangle(cornerRadius: 10))
      .clipShape(RoundedRectangle(cornerRadius: 10)).shadow(color: .black.opacity(0.2), radius: 12, y: 4)
      .padding(.horizontal, 16).padding(.top, 40).padding(.bottom, 12)
      .opacity(arrived ? 1 : 0)
      .offset(y: arrived || Motion.reducesMotion ? 0 : Motion.rise)
    }
    .onAppear { Motion.withFade(Motion.content, .arrive) { arrived = true } }
    .task(id: IndexRequest(grant: store.remoteFolders?.reviewLibrary?.id, refresh: store.namesRefresh)) {
      await store.maintainQuickIndex()
    }
    .task { if store.showsRemoteFolders { await store.refreshRemoteLocations() } }
    .clearRecentLocationsDialog(isPresented: $clearingRecents, store: store)
    .task(id: MatchRequest(query: query, refresh: refreshRows)) { await matchLatest() }
    .onChange(of: revision) { previous, next in
      if previous.query == next.query && matchID == nil { refreshRows += 1 }
    }
  }

  private func matchLatest() async {
    let token = UUID()
    matchID = token
    defer { if matchID == token { matchID = nil } }
    repeat {
      let start = revision
      guard let result = try? await store.quickOpenRows(query), !Task.isCancelled else { return }
      guard start.query == query, start.root == store.activeRootID else { return }
      if appliedQuery != query || !result.contains(where: { $0.id == selection && enabled($0) }) {
        selection = result.first(where: enabled)?.id
      }
      rows = result
      appliedQuery = query
      if pendingOpen == query, let row = result.first(where: { $0.id == selection }), enabled(row) {
        pendingOpen = nil
        store.openQuickRow(row)
        return
      }
      if revision == start { return }
      try? await Task.sleep(for: .milliseconds(150))
    } while !Task.isCancelled && store.showsOpenChooser
  }
}

struct FolderPinButton: View {
  let row: QuickOpenRow
  let store: LibraryStore

  var body: some View {
    switch row.destination {
    case .recent(let id): button(row.isPinnedFolder) { store.toggleFolderPin(.local(id)) }
    case .remote(let location): button(row.isPinnedFolder) { store.toggleFolderPin(.remote(location)) }
    case .folder(let path): button(store.isFolderPinned(path)) { store.toggleFolderPin(path) }
    default: EmptyView()
    }
  }

  private func button(_ pinned: Bool, action: @escaping () -> Void) -> some View {
    let title = pinned ? "Unpin Folder" : "Pin Folder"
    return Button(action: action) {
      Label(title, systemImage: pinned ? "pin.fill" : "pin")
        .frame(minWidth: 24, minHeight: 24).contentShape(Rectangle())
    }
      .help(title).accessibilityLabel(title + " " + row.title)
      .disabled(store.isFileOperation)
  }
}

/// One row of the palette and of the start page: the glyph, the name with its matched letters emphasised, then on the
/// same line where it is (its host, then its path) in the secondary colour. The selected row is filled with the accent
/// and drawn in white; an unavailable folder is dimmed. VoiceOver reads the name and the place.
struct QuickOpenRowView: View {
  let row: QuickOpenRow
  let query: String
  let selected: Bool
  var store: LibraryStore?
  let action: () -> Void
  @State private var hovered = false

  var body: some View {
    HStack(spacing: 0) {
      openButton
      if let store {
        FolderPinButton(row: row, store: store)
          .labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 12))
          .foregroundStyle(selected ? Color.white : row.isPinnedFolder ? ReaderPalette.amber : ReaderPalette.muted)
          .padding(.trailing, 5)
          .opacity(row.isPinnedFolder || selected || hovered ? 1 : 0)
      }
    }
    .contentShape(Rectangle()).onHover { hovered = $0 }
    .background(selected ? Color(nsColor: .selectedContentBackgroundColor) : .clear, in: RoundedRectangle(cornerRadius: 5))
    .animation(Motion.fade(Motion.state), value: selected)
  }

  private var openButton: some View {
    Button(action: action) {
      HStack(spacing: 8) {
        LibraryIcon(row.symbol, size: 16, selected: selected).frame(width: 18)
        Text(marked(title: true)).lineLimit(1).layoutPriority(2)
        if let host = row.host {
          Text(host).font(.caption2.weight(.medium)).lineLimit(1)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(selected ? Color.white.opacity(0.2) : ReaderPalette.fill, in: RoundedRectangle(cornerRadius: 4))
            .foregroundStyle(selected ? Color.white : ReaderPalette.muted).layoutPriority(1)
        }
        if !row.place.isEmpty {
          Text(AttributedString(row.lead) + marked(title: false)).font(.caption).lineLimit(1).truncationMode(.middle)
            .foregroundStyle(selected ? Color.white : ReaderPalette.muted)
        }
        Spacer(minLength: 0)
      }
      .opacity(row.unavailable && !selected ? 0.5 : 1)
      .padding(.horizontal, 8).frame(height: 29).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .foregroundStyle(selected ? Color.white : ReaderPalette.ink)
    .accessibilityLabel(row.spokenLabel)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private func marked(title: Bool) -> AttributedString {
    let text = title ? row.title : row.detail
    guard let query = SearchMatching.Query(query) else { return AttributedString(text) }
    var marks = title ? row.prepared?.emphasis(query, inName: true) ?? SearchMatching.emphasis(query, in: text)
                      : SearchMatching.emphasis(query, in: text)
    if row.tier == 3 || row.tier == 5 {
      let path = row.detail + "/" + row.title
      let offset = title ? row.detail.count + 1 : 0
      let pathMarks = row.detail.isEmpty ? SearchMatching.emphasis(query, in: path) :
        row.prepared?.emphasis(query, inName: false) ?? SearchMatching.emphasis(query, in: path)
      marks.formUnion(pathMarks.map { $0 - offset })
    }
    return SearchMatching.emphasized(text, marks: marks)
  }
}
