import AppKit
import BridgeProtocol
import FrameKit
import SwiftUI

/// Shown in place of a folder whenever none is on show: the field, Recent Folders with the files last read in each,
/// Recent Hosts and the ways to open a folder. Rows use the palette's row; the field is the palette's kind.
struct StartPageView: View {
  @ObservedObject var store: LibraryStore
  @State private var query = ""
  @State private var libraries: [StartLibrary] = []
  @State private var expanded = false
  @State private var selection: String?
  @State private var addPath: AddPathChoice?
  @State private var relayInstalled: Bool

  init(store: LibraryStore) {
    self.store = store
    _relayInstalled = State(initialValue: store.relayBarInstalled())
  }

  private struct Revision: Equatable {
    var recent: [UUID]
    var available: [Bool]
    var remote: [BridgeLocation]
    var showsRemote: Bool
    var hosts: [BridgeSource]
    var focus: Int
  }
  private var revision: Revision {
    Revision(recent: store.recentFolders.map(\.id), available: store.recentFolders.map(\.available),
             remote: store.remoteLocations, showsRemote: showsRemote, hosts: store.remoteHosts, focus: store.startFocusRequests)
  }
  private var showsRemote: Bool { store.showsRemoteFolders && relayInstalled }
  private var content: StartPageContent {
    StartPage.content(query, libraries: libraries, hosts: showsRemote ? store.remoteHosts : [], expanded: expanded)
  }

  var body: some View {
    let content = content
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 2) {
          if showsRemote {
            Text("Remote Files").font(.system(size: 28, weight: .bold)).padding(.leading, 10).padding(.bottom, 14)
          }
          field
          rows(content)
          actions.padding(.top, 16)
        }
        .frame(width: 600).padding(.top, 56).padding(.bottom, 32)
        .frame(maxWidth: .infinity)
      }
      .overlayScroller()
      .onChange(of: selection) { _, id in if let id { proxy.scrollTo(id) } }
    }
    .background(FramePalette.paper)
    .task(id: revision) {
      relayInstalled = store.relayBarInstalled()
      libraries = store.startLibraries()
      selectFirst()
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      relayInstalled = store.relayBarInstalled()
    }
    .task(id: showsRemote) {
      if showsRemote { await store.refreshRemoteLocations() }
    }
    .onChange(of: query) { _, _ in selectFirst() }
    .onChange(of: expanded) { _, _ in if !content.rows.contains(where: { $0.id == selection }) { selectFirst() } }
    .sheet(item: $addPath) { choice in
      AddPathSheet(store: store, hosts: store.remoteHosts, host: choice.host?.id ?? store.remoteHosts.first?.id)
    }
  }

  private var field: some View {
    FrameSearchField(placeholder: "Open a file or folder", identifier: TypingGuard.quickOpenIdentifier,
      value: query, focusRequest: store.startFocusRequests, focusOnMount: true, preserveActiveSelection: true,
      change: { query = $0 }, command: command)
      .padding(.horizontal, 5).frame(height: 36)
      .background(FramePalette.card, in: RoundedRectangle(cornerRadius: 9))
      .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(FramePalette.line))
  }

  struct Section: Identifiable {
    let id: String
    let rows: [QuickOpenRow]
    let hasStatus: Bool
  }

  static func sections(_ content: StartPageContent, folderStatus: Bool) -> [Section] {
    ["Recent Folders", "Recent Hosts"].compactMap { title in
      let rows = content.rows.filter { $0.section == title }
      let hasStatus = folderStatus && title == "Recent Folders"
      guard !rows.isEmpty || hasStatus else { return nil }
      return Section(id: title, rows: rows, hasStatus: hasStatus)
    }
  }

  var canAddPath: Bool { !store.remoteHosts.isEmpty }

  @ViewBuilder private func rows(_ content: StartPageContent) -> some View {
    ForEach(Self.sections(content, folderStatus: statusLines)) { section in
      SectionLabel(section.id).padding(.horizontal, 10)
        .padding(.top, section.id == "Recent Folders" ? 18 : 14).padding(.bottom, 4)
      ForEach(section.rows) { row in
        if case .toggleRecentFolders = row.destination {
          Button(row.title) { open(row) }
            .buttonStyle(.plain).font(.caption)
            .foregroundStyle(row.id == selection ? .white : Color.accentColor)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(row.id == selection ? Color(nsColor: .selectedContentBackgroundColor) : .clear, in: RoundedRectangle(cornerRadius: 5))
            .accessibilityAddTraits(row.id == selection ? .isSelected : [])
            .id(row.id)
        } else { rowView(row) }
      }
      if section.hasStatus { status }
    }
    if !query.isEmpty {
      if content.rows.isEmpty { Text("No matches").foregroundStyle(FramePalette.muted).padding(.horizontal, 10).padding(.top, 8) }
      Text("Open a folder to find files in every folder.").font(.caption).foregroundStyle(FramePalette.muted)
        .padding(.horizontal, 10).padding(.top, 14)
    }
  }

  private func rowView(_ row: QuickOpenRow) -> some View {
    QuickOpenRowView(row: row, query: query, selected: row.id == selection, heading: !row.indented && row.section == "Recent Folders") {
      open(row)
    }
    .disabled(!enabled(row))
    .contextMenu {
      if case .recent(let id) = row.destination { Button("Remove from Recents") { store.removeRecent(id) } }
    }
    .id(row.id)
  }

  /// The palette's lines for the catalog and a missing RelayBar.
  private var statusLines: Bool {
    store.showsRemoteFolders && (store.isLoadingRemoteLocations || store.remoteCatalogError != nil || !relayInstalled)
  }
  @ViewBuilder private var status: some View {
    Group {
      if store.isLoadingRemoteLocations {
        Text("Loading remote locations…")
      } else if let error = store.remoteCatalogError {
        HStack { Text(error).lineLimit(2); Button("Retry") { Task { await store.refreshRemoteLocations() } } }
      }
      if !relayInstalled { Text("RelayBar isn’t installed.").foregroundStyle(FramePalette.muted) }
    }
    .font(.caption).padding(.horizontal, 10).padding(.top, 6)
  }

  private var actions: some View {
    HStack(spacing: 10) {
      if showsRemote {
        Button("Add Path…") { addPath = AddPathChoice(host: nil) }.buttonStyle(FilledButtonStyle())
          .disabled(!canAddPath)
      }
      Button("Open Folder…", action: store.presentOpenPanel).buttonStyle(FilledButtonStyle(prominent: false))
        .disabled(!store.canOpenLocalFolder)
      if showsRemote {
        Button("Browse in RelayBar…", action: store.browseInRelayBar).buttonStyle(.plain)
          .font(.callout).foregroundStyle(FramePalette.ink)
      }
      Spacer(minLength: 8)
      Text("↑ ↓ Navigate").font(.caption).foregroundStyle(FramePalette.muted)
      Text("↩ Open").font(.caption).foregroundStyle(FramePalette.muted).padding(.leading, 10)
    }
    .padding(.horizontal, 10)
  }

  private func enabled(_ row: QuickOpenRow) -> Bool {
    switch row.destination {
    case .recent, .recentFile(.local, _): store.canOpenLocalFolder
    default: !store.isFileOperation
    }
  }
  private func selectFirst() { selection = content.firstSelection }
  private func move(_ delta: Int) {
    let choices = content.rows.filter(enabled)
    guard !choices.isEmpty else { return }
    let index = choices.firstIndex { $0.id == selection } ?? (delta > 0 ? -1 : choices.count)
    selection = choices[min(choices.count - 1, max(0, index + delta))].id
  }
  private func open(_ row: QuickOpenRow) {
    guard enabled(row) else { return }
    if case .toggleRecentFolders = row.destination { expanded.toggle(); return }
    if case .host(let source) = row.destination { addPath = AddPathChoice(host: source); return }
    store.openQuickRow(row)
  }
  private func command(_ selector: Selector) -> Bool {
    switch selector {
    case #selector(NSResponder.cancelOperation(_:)): query = ""
    case #selector(NSResponder.moveUp(_:)): move(-1)
    case #selector(NSResponder.moveDown(_:)): move(1)
    case #selector(NSResponder.insertNewline(_:)):
      if let row = content.rows.first(where: { $0.id == selection }) { open(row) }
    default: return false
    }
    return true
  }
}

private struct AddPathChoice: Identifiable {
  let host: BridgeSource?
  var id: String { host?.id ?? "" }
}

/// Add Path… with the copy RelayBar's own sheet has. Hosts are still added in RelayBar.
struct AddPathSheet: View {
  @ObservedObject var store: LibraryStore
  let hosts: [BridgeSource]
  @State var host: String?
  @State private var path = ""
  @FocusState private var pathFocused: Bool
  @Environment(\.dismiss) private var dismiss

  private var source: BridgeSource? { hosts.first { $0.id == host } }
  /// Open is enabled only for a host and an absolute path.
  var canOpen: Bool { StartPage.canAddPath(source, path) && !store.isFileOperation }

  var body: some View {
    VStack(alignment: .leading, spacing: 17) {
      VStack(alignment: .leading, spacing: 4) {
        Text("Add Remote Path").font(.title3.weight(.semibold))
        Text("Choose an SSH host and enter an exact absolute path.").font(.caption).foregroundStyle(FramePalette.muted)
      }
      VStack(alignment: .leading, spacing: 6) {
        Text("Host").font(.caption.weight(.medium))
        Picker("Host", selection: $host) {
          ForEach(hosts) { Text($0.name).tag(Optional($0.id)) }
        }.labelsHidden().disabled(hosts.isEmpty)
          .onChange(of: hosts) { _, sources in
            if !sources.contains(where: { $0.id == host }) { host = sources.first?.id }
          }
      }
      VStack(alignment: .leading, spacing: 6) {
        Text("Remote path").font(.caption.weight(.medium))
        TextField("/srv/app/output", text: $path).textFieldStyle(.roundedBorder).focused($pathFocused).onSubmit(open)
        Text("Enter an absolute path beginning with /").font(.caption2).foregroundStyle(FramePalette.muted)
      }
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Open", action: open).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!canOpen)
      }
    }
    .padding(20).frame(width: 430)
    .foregroundStyle(FramePalette.ink).background(FramePalette.paper)
    .onAppear { pathFocused = true }
  }

  private func open() {
    guard canOpen, let source else { return }
    let path = path
    dismiss()
    Task { await store.openRemotePath(source, path: path) }
  }
}
