import AppKit
import RemoteFileProtocol
import ReaderKit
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
  @State private var removal: HostSource?
  @State private var clearingRecents = false

  private struct Revision: Equatable {
    var recent: [UUID]
    var available: [Bool]
    var remote: [HostLocation]
    var showsRemote: Bool
    var hosts: [HostSource]
    var focus: Int
  }
  private var revision: Revision {
    Revision(recent: store.recentFolders.map(\.id), available: store.recentFolders.map(\.available),
             remote: store.remoteLocations, showsRemote: showsRemote, hosts: store.remoteHosts, focus: store.startFocusRequests)
  }
  private var showsRemote: Bool { store.showsRemoteFolders }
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
    .background(ReaderPalette.paper)
    .task(id: revision) {
      libraries = store.startLibraries()
      selectFirst()
    }
    .task(id: showsRemote) {
      if showsRemote { await store.refreshRemoteLocations() }
    }
    .onChange(of: query) { _, _ in selectFirst() }
    .onChange(of: expanded) { _, _ in if !content.rows.contains(where: { $0.id == selection }) { selectFirst() } }
    .sheet(item: $addPath) { choice in
      AddPathSheet(store: store, hosts: store.remoteHosts, host: choice.host?.id ?? store.remoteHosts.first?.id)
    }
    // Removing a saved host asks first; the host's folders go from Recent with it.
    .confirmationDialog("Remove this saved host?", isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
                        presenting: removal) { source in
      Button("Remove Saved Host", role: .destructive) { Task { await store.removeHost(source) } }
      Button("Cancel", role: .cancel) {}
    } message: { _ in
      Text("Its recent paths are removed. Forwarding profiles and SSH config will not change.")
    }
    .clearRecentLocationsDialog(isPresented: $clearingRecents, store: store)
  }

  private var field: some View {
    ReaderSearchField(placeholder: "Open a file or folder", identifier: TypingGuard.quickOpenIdentifier,
      value: query, focusRequest: store.startFocusRequests, focusOnMount: true, preserveActiveSelection: true,
      change: { query = $0 }, command: command)
      .padding(.horizontal, 5).frame(height: 36)
      .background(ReaderPalette.card, in: RoundedRectangle(cornerRadius: 9))
      .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(ReaderPalette.line))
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

  /// Add Path… opens while the catalog answers, with no hosts too: its Add Host… adds the first.
  var canAddPath: Bool { store.remoteCatalogError == nil }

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
      if content.rows.isEmpty { Text("No matches").foregroundStyle(ReaderPalette.muted).padding(.horizontal, 10).padding(.top, 8) }
      Text("Open a folder to find files in every folder.").font(.caption).foregroundStyle(ReaderPalette.muted)
        .padding(.horizontal, 10).padding(.top, 14)
    }
  }

  private func rowView(_ row: QuickOpenRow) -> some View {
    QuickOpenRowView(row: row, query: query, selected: row.id == selection, heading: !row.indented && row.section == "Recent Folders") {
      open(row)
    }
    .disabled(!enabled(row))
    .contextMenu {
      RecentsMenu(row: row, store: store, clearing: $clearingRecents)
      if case .host(let source) = row.destination {
        Button("Add Path…") { addPath = AddPathChoice(host: source) }.disabled(store.isFileOperation)
        if store.removableHosts.contains(source.id) {
          Divider()
          Button("Remove Saved Host…", role: .destructive) { removal = source }.disabled(store.isFileOperation)
        }
      }
    }
    .id(row.id)
  }

  /// The palette's lines for the catalog.
  private var statusLines: Bool {
    store.showsRemoteFolders && (store.isLoadingRemoteLocations || store.remoteCatalogError != nil)
  }
  @ViewBuilder private var status: some View {
    Group {
      if store.isLoadingRemoteLocations {
        Text("Loading remote locations…")
      } else if let error = store.remoteCatalogError {
        HStack { Text(error).lineLimit(2); Button("Retry") { Task { await store.refreshRemoteLocations() } } }
      }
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
      Spacer(minLength: 8)
      Text("↑ ↓ Navigate").font(.caption).foregroundStyle(ReaderPalette.muted)
      Text("↩ Open").font(.caption).foregroundStyle(ReaderPalette.muted).padding(.leading, 10)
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
  let host: HostSource?
  var id: String { host?.id ?? "" }
}

/// Remove from Recents on a recent folder, from the reader's recents or RelayBar's history of remote folders; a
/// remote folder's menu also offers the window's Clear Recent Locations….
struct RecentsMenu: View {
  let row: QuickOpenRow
  @ObservedObject var store: LibraryStore
  @Binding var clearing: Bool

  var body: some View {
    switch row.destination {
    case .recent(let id): Button("Remove from Recents") { store.removeRecent(id) }
    case .remote(let location):
      Button("Remove from Recents") { Task { await store.removeRemoteRecent(location) } }
      Button("Clear Recent Locations…", role: .destructive) { clearing = true }
    default: EmptyView()
    }
  }
}

extension View {
  /// The window's confirmation for Clear Recent Locations, with its words.
  func clearRecentLocationsDialog(isPresented: Binding<Bool>, store: LibraryStore) -> some View {
    confirmationDialog("Clear all recent remote paths?", isPresented: isPresented) {
      Button("Clear Recent Locations", role: .destructive) { Task { await store.clearRemoteRecents() } }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Saved hosts, forwarding profiles, and SSH config will not change.")
    }
  }
}

/// Add Path… with the copy RelayBar's own sheet has, and its Add Host….
struct AddPathSheet: View {
  @ObservedObject var store: LibraryStore
  let hosts: [HostSource]
  @State var host: String?
  @State private var path = ""
  @State private var addingHost = false
  @FocusState private var pathFocused: Bool
  @Environment(\.dismiss) private var dismiss

  private var source: HostSource? { hosts.first { $0.id == host } }
  /// Open is enabled only for a host and an absolute path.
  var canOpen: Bool { StartPage.canAddPath(source, path) && !store.isFileOperation }

  var body: some View {
    VStack(alignment: .leading, spacing: 17) {
      VStack(alignment: .leading, spacing: 4) {
        Text("Add Remote Path").font(.title3.weight(.semibold))
        Text("Choose an SSH host and enter an exact absolute path.").font(.caption).foregroundStyle(ReaderPalette.muted)
      }
      VStack(alignment: .leading, spacing: 6) {
        Text("Host").font(.caption.weight(.medium))
        HStack(spacing: 8) {
          if hosts.isEmpty {
            Text("No SSH hosts available").foregroundStyle(ReaderPalette.muted).frame(maxWidth: .infinity, alignment: .leading)
          } else {
            Picker("Host", selection: $host) {
              ForEach(hosts) { Text($0.name).tag(Optional($0.id)) }
            }.labelsHidden().frame(maxWidth: .infinity)
              .onChange(of: hosts) { _, sources in
                if !sources.contains(where: { $0.id == host }) { host = sources.first?.id }
              }
          }
          Button("Add Host…") { addingHost = true }.disabled(store.isFileOperation)
        }
      }
      VStack(alignment: .leading, spacing: 6) {
        Text("Remote path").font(.caption.weight(.medium))
        TextField("/srv/app/output", text: $path).textFieldStyle(.roundedBorder).focused($pathFocused).onSubmit(open)
        Text("Enter an absolute path beginning with /").font(.caption2).foregroundStyle(ReaderPalette.muted)
      }
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Open", action: open).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!canOpen)
      }
    }
    .padding(20).frame(width: 430)
    .foregroundStyle(ReaderPalette.ink).background(ReaderPalette.paper)
    .onAppear { pathFocused = true }
    .sheet(isPresented: $addingHost) { AddSSHHostSheet(store: store) { host = $0.id } }
  }

  private func open() {
    guard canOpen, let source else { return }
    let path = path
    dismiss()
    Task { await store.openRemotePath(source, path: path) }
  }
}

/// Add SSH Host: a name and an SSH host. RelayBar checks the host and saves it.
struct AddSSHHostSheet: View {
  @ObservedObject var store: LibraryStore
  /// Told the host once RelayBar has saved it.
  let added: (HostSource) -> Void
  @State private var name = ""
  @State private var sshHost = ""
  @State private var errorMessage: String?
  @State private var adding = false
  @FocusState private var hostFocused: Bool
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Add SSH Host").font(.title3.weight(.semibold))
      VStack(alignment: .leading, spacing: 6) {
        Text("Name · Optional").font(.caption.weight(.medium))
        TextField("Development server", text: $name).textFieldStyle(.roundedBorder)
      }
      VStack(alignment: .leading, spacing: 6) {
        Text("SSH host").font(.caption.weight(.medium))
        TextField("user@server", text: $sshHost).textFieldStyle(.roundedBorder).focused($hostFocused).onSubmit(add)
        Text("RelayBar uses your existing OpenSSH config, keys, and agent.").font(.caption2).foregroundStyle(ReaderPalette.muted)
      }
      if let errorMessage { Text(errorMessage).font(.caption).foregroundStyle(.red) }
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Add Host", action: add).buttonStyle(.borderedProminent)
          .disabled(adding || sshHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          .keyboardShortcut(.defaultAction)
      }
    }
    .padding(20).frame(width: 360)
    .foregroundStyle(ReaderPalette.ink).background(ReaderPalette.paper)
    .onAppear { hostFocused = true }
  }

  private func add() {
    guard !adding, !sshHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    adding = true
    let name = name, sshHost = sshHost
    Task {
      defer { adding = false }
      do {
        let source = try await store.addHost(name: name, sshHost: sshHost)
        added(source)
        dismiss()
      } catch { errorMessage = error.localizedDescription }
    }
  }
}
