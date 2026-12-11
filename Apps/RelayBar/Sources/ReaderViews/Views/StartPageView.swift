import AppKit
import RemoteHostContracts
import ReaderKit
import HouseStyle
import SwiftUI

/// Shown in place of a folder whenever none is on show: the field at the top of the column, then Recent Files, Recent
/// Folders and Recent Hosts in a list that scrolls under it, and a bar at the bottom of the window with Add Path…,
/// Open Folder… and the key hints. Rows use the palette's row; the field is the palette's kind.
struct StartPageView: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  @State private var query = ""
  @State private var libraries: [StartLibrary]
  @State private var expanded = false
  /// Hosts whose recent paths are listed under them (Task 109).
  @State private var expandedHosts: Set<String> = []
  @State private var selection: String?
  @State private var removal: HostSource?
  @State private var clearingRecents = false

  init(store: LibraryStore) {
    self.store = store
    let initial = store.startLibraries()
    _libraries = State(initialValue: initial)
    _selection = State(initialValue: StartPage.content("", libraries: initial,
      hosts: store.showsRemoteFolders ? store.remoteHosts : [], expanded: false,
      expandedHosts: [], kinds: store.previews.kinds).firstSelection)
  }

  /// The column the field, the list and the bar's contents share; it fits the smallest window (960 points wide).
  static let column: CGFloat = 600
  static let barHeight: CGFloat = 52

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
    StartPage.content(query, libraries: libraries, hosts: showsRemote ? store.remoteHosts : [], expanded: expanded,
                      expandedHosts: expandedHosts, kinds: store.previews.kinds)
  }

  var body: some View {
    let content = content
    VStack(spacing: 0) {
      field.frame(width: Self.column).padding(.top, 48).padding(.bottom, 4)
      ScrollViewReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 2) { rows(content) }
            // Show All, Show Less, a host opening and the rows a search keeps change in place (Task 119).
            .animation(Motion.movement(Motion.state), value: content.rows.map(\.id))
            .frame(width: Self.column, alignment: .leading).padding(.bottom, 16)
            .frame(maxWidth: .infinity)
            .overlayScroller()
        }
        .onChange(of: selection) { _, id in if let id { proxy.scrollTo(id) } }
      }
      .frame(maxHeight: .infinity)
      Divider()
      actions.frame(width: Self.column).frame(maxWidth: .infinity).frame(height: Self.barHeight)
    }
    .background(ReaderPalette.paper)
    .onChange(of: revision) { _, _ in
      refreshLibraries()
    }
    .task(id: showsRemote) {
      if showsRemote { await store.refreshRemoteLocations() }
    }
    .onChange(of: query) { _, _ in selectFirst() }
    .onChange(of: expanded) { _, _ in if !content.rows.contains(where: { $0.id == selection }) { selectFirst() } }
    .onChange(of: expandedHosts) { _, _ in if !content.rows.contains(where: { $0.id == selection }) { selectFirst() } }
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
    ["Recent Files", "Recent Folders", "Recent Hosts"].compactMap { title in
      let rows = content.rows.filter { $0.section == title }
      let hasStatus = folderStatus && title == "Recent Folders"
      guard !rows.isEmpty || hasStatus else { return nil }
      return Section(id: title, rows: rows, hasStatus: hasStatus)
    }
  }

  @ViewBuilder private func rows(_ content: StartPageContent) -> some View {
    ForEach(Self.sections(content, folderStatus: statusLines)) { section in
      SectionLabel(section.id).padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 4)
      ForEach(section.rows) { row in
        if case .toggleRecentFolders = row.destination {
          Button(row.title) { open(row) }
            .buttonStyle(.plain).font(.caption)
            .foregroundStyle(row.id == selection ? .white : Color.accentColor)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(row.id == selection ? Color(nsColor: .selectedContentBackgroundColor) : .clear, in: RoundedRectangle(cornerRadius: 5))
            .animation(Motion.fade(Motion.state), value: row.id == selection)
            .accessibilityAddTraits(row.id == selection ? .isSelected : [])
            .id(row.id)
        } else { rowView(row) }
      }
      if section.hasStatus { status }
    }
    if !query.isEmpty {
      if content.rows.isEmpty { Text("No matches").foregroundStyle(ReaderPalette.muted).padding(.horizontal, 10).padding(.top, 14) }
      Text("Open a folder to find files in every folder.").font(.caption).foregroundStyle(ReaderPalette.muted)
        .padding(.horizontal, 10).padding(.top, 14)
    } else if showsRemote {
      // The Remote Files window's note, under the hosts (Task 109).
      Text(Self.privacyNote).font(.caption).foregroundStyle(ReaderPalette.muted)
        .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 10).padding(.top, 14)
    }
  }

  static let privacyNote = "Recent paths stay on this Mac. RelayBar connects only after you open one."

  private func rowView(_ row: QuickOpenRow) -> some View {
    QuickOpenRowView(row: row, query: query, selected: row.id == selection) {
      open(row)
    }
    .padding(.leading, row.nested ? 26 : 0)
    .overlay(alignment: .trailing) {
      // A host with recent paths shows them under it, as in the Remote Files window (Task 109).
      if let open = row.expandedHost, case .host(let source) = row.destination {
        Button { toggleHost(source.id) } label: {
          Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
            .rotationEffect(.degrees(open ? 90 : 0))
            .animation(Motion.movement(Motion.state), value: open)
            .frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(row.id == selection ? Color.white : ReaderPalette.muted)
        .padding(.trailing, 4)
        .help("Show remote paths").accessibilityLabel("Show remote paths")
        .accessibilityAddTraits(open ? .isSelected : [])
      }
    }
    .disabled(!enabled(row))
    .contextMenu {
      RecentsMenu(row: row, store: store, clearing: $clearingRecents)
      if case .toggleRecentFolders = row.destination, !store.remoteLocations.isEmpty {
        Button("Clear Recent Locations…", role: .destructive) { clearingRecents = true }
      }
      if case .host(let source) = row.destination {
        Button("Add Path…") { store.presentAddPath(host: source) }.disabled(fileWork.isFileOperation)
        if !store.remoteLocations.isEmpty {
          Button("Clear Recent Locations…", role: .destructive) { clearingRecents = true }
        }
        if store.removableHosts.contains(source.id) {
          Divider()
          Button("Remove Saved Host…", role: .destructive) { removal = source }.disabled(fileWork.isFileOperation)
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
        Button("Add Path…") { store.presentAddPath() }.buttonStyle(FilledButtonStyle())
          .disabled(!store.canAddPath)
      }
      Button("Open Folder…", action: store.presentOpenPanel).buttonStyle(FilledButtonStyle(prominent: false))
        .disabled(!store.canChooseLocalFolder)
      Spacer(minLength: 8)
      Text("↑ ↓ Navigate").font(.caption).foregroundStyle(ReaderPalette.muted)
      Text("↩ Open").font(.caption).foregroundStyle(ReaderPalette.muted).padding(.leading, 10)
    }
    .padding(.horizontal, 10)
  }

  private func enabled(_ row: QuickOpenRow) -> Bool {
    switch row.destination {
    case .recent, .recentFile(.local, _): store.canOpenLocalFolder
    default: !fileWork.isFileOperation
    }
  }
  private func refreshLibraries() {
    let next = store.startLibraries()
    libraries = next
    selection = StartPage.content(query, libraries: next, hosts: showsRemote ? store.remoteHosts : [],
                                  expanded: expanded, expandedHosts: expandedHosts,
                                  kinds: store.previews.kinds).firstSelection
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
    if case .host(let source) = row.destination { store.presentAddPath(host: source); return }
    store.openQuickRow(row)
  }
  private func toggleHost(_ id: String) {
    if expandedHosts.contains(id) { expandedHosts.remove(id) } else { expandedHosts.insert(id) }
  }
  /// Right and Left on a selected host, while the field is empty, expand and collapse it; Left on one of its paths
  /// goes back to the host (Task 109). Otherwise they move the caret.
  private func expandSelected(_ expand: Bool) -> Bool {
    guard query.isEmpty, let row = content.rows.first(where: { $0.id == selection }) else { return false }
    if case .host(let source) = row.destination, let open = row.expandedHost {
      guard open != expand else { return true }
      toggleHost(source.id)
      return true
    }
    if row.nested, !expand, case .remote(let location) = row.destination {
      expandedHosts.remove(location.source.id)
      selection = "host:" + location.source.id
      return true
    }
    return false
  }
  private func command(_ selector: Selector) -> Bool {
    switch selector {
    case #selector(NSResponder.moveRight(_:)): return expandSelected(true)
    case #selector(NSResponder.moveLeft(_:)): return expandSelected(false)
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

/// Add Path…: a host, and a folder on it chosen from a list that starts at the host's home folder or typed. The list
/// and what Open opens follow `StartPage`'s rules; the sheet only asks the host and shows the answers.
struct AddPathSheet: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  let hosts: [HostSource]
  @State var host: String?
  @State private var path = ""
  /// What the sheet last put in the field; any other text is the person's own and is never replaced.
  @State private var filled: String?
  /// Home folders asked for while the sheet is open, by host.
  @State private var homes: [String: String] = [:]
  @State private var homeFailure: (host: String, message: String)?
  @State private var homeAttempt = 0
  @State private var listing: (key: ListingKey, state: ListingState)?
  @State private var listingAttempt = 0
  /// The folder chosen by click or ↑ ↓ for the text in the field.
  @State private var chosen: String?
  @State private var addingHost = false
  /// While Open waits for the host; the sheet stays, as the Remote Files window's did, until the path opens.
  @State private var opening: Task<Void, Never>?
  /// Why the last Open failed, shown in the sheet with the host and path kept as typed.
  @State private var openFailure: String?
  @Environment(\.dismiss) private var dismiss

  struct ListingKey: Hashable { var host: String; var folder: String; var attempt: Int }
  enum ListingState { case loading, failed(String), loaded([String]) }
  private struct HomeKey: Hashable { var host: String?; var attempt: Int }

  private static let rowHeight = 29.0
  private var source: HostSource? { hosts.first { $0.id == host } }
  private var parts: (folder: String, name: String)? { StartPage.pathParts(path) }
  private var listingKey: ListingKey? {
    guard let host, source != nil, let parts else { return nil }
    return ListingKey(host: host, folder: parts.folder, attempt: listingAttempt)
  }
  /// The listing for the folder the field names; a newer one replaces an older one that has not answered.
  private var state: ListingState? {
    guard let key = listingKey else { return nil }
    return listing?.key == key ? listing?.state : .loading
  }
  private var list: AddPathList? {
    guard case .loaded(let folders) = state, let parts else { return nil }
    return StartPage.pathList(folders, folder: parts.folder, name: parts.name)
  }
  private var selection: String? { list.flatMap { StartPage.pathSelection($0, chosen: chosen) } }
  private var target: String { StartPage.pathToOpen(path, selected: selection) }
  /// Open is enabled only for a host and an absolute path.
  var canOpen: Bool { StartPage.canAddPath(source, target) && !fileWork.isFileOperation && opening == nil }

  var body: some View {
    VStack(alignment: .leading, spacing: 17) {
      VStack(alignment: .leading, spacing: 4) {
        Text("Add Remote Path").font(.title3.weight(.semibold))
        Text("Choose an SSH host and a folder.").font(.caption).foregroundStyle(ReaderPalette.muted)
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
          Button("Add Host…") { addingHost = true }.disabled(fileWork.isFileOperation)
        }
      }
      VStack(alignment: .leading, spacing: 6) {
        Text("Remote path").font(.caption.weight(.medium))
        HStack(spacing: 6) {
          PathField(placeholder: "/srv/app/output", value: path, change: { path = $0 }, command: command)
          Button(action: goUp) { Image(systemName: "arrow.up") }
            .help("Enclosing Folder").accessibilityLabel("Enclosing Folder")
            .disabled(StartPage.enclosing(path) == nil)
        }
        folders
        if StartPage.showsPathHint(path) {
          Text("Enter an absolute path beginning with /").font(.caption2).foregroundStyle(ReaderPalette.muted)
        }
      }
      if let openFailure {
        Label(openFailure, systemImage: "exclamationmark.circle.fill")
          .font(.caption).foregroundStyle(ReaderPalette.red).fixedSize(horizontal: false, vertical: true)
      }
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(opening != nil)
        Button(action: open) {
          if opening != nil { ProgressView().controlSize(.small) } else { Text("Open") }
        }
        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!canOpen)
      }
    }
    .padding(20).frame(width: 430)
    .interactiveDismissDisabled(opening != nil)
    .foregroundStyle(ReaderPalette.ink).background(ReaderPalette.paper)
    .task(id: HomeKey(host: host, attempt: homeAttempt)) { await askHome() }
    .task(id: listingKey) { await askFolders() }
    .onChange(of: path) { _, _ in chosen = nil }
    .onDisappear { opening?.cancel() }
    .sheet(isPresented: $addingHost) { AddSSHHostSheet(store: store) { host = $0.id } }
  }

  /// About seven rows that scroll, or what stands in their place.
  private var folders: some View {
    Group {
      if let state {
        switch state {
        case .loading: ProgressView().controlSize(.small)
        case .failed(let message): failure(message) { listingAttempt += 1 }
        case .loaded: rows
        }
      } else if let host, let failed = homeFailure, failed.host == host, path.isEmpty {
        failure(failed.message) { homeAttempt += 1 }
      } else if let host, homes[host] == nil, path.isEmpty {
        ProgressView().controlSize(.small)
      }
    }
    .frame(maxWidth: .infinity, minHeight: Self.rowHeight * 7, maxHeight: Self.rowHeight * 7)
    .background(ReaderPalette.card, in: RoundedRectangle(cornerRadius: 6))
    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ReaderPalette.line))
  }

  @ViewBuilder private var rows: some View {
    if let list, let empty = list.empty {
      Text(empty).foregroundStyle(ReaderPalette.muted)
    } else if let list {
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(list.rows) { row in
              QuickOpenRowView(row: row, query: parts?.name ?? "", selected: row.id == selection) { chosen = row.id }
                .simultaneousGesture(TapGesture(count: 2).onEnded { enter(row.id) })
                .id(row.id)
            }
          }.padding(4)
        }
        .onChange(of: selection) { _, id in if let id { proxy.scrollTo(id) } }
      }
    }
  }

  private func failure(_ message: String, retry: @escaping () -> Void) -> some View {
    VStack(spacing: 8) {
      Text(message).font(.caption).multilineTextAlignment(.center).lineLimit(3)
      Button("Retry", action: retry)
    }.padding(.horizontal, 12)
  }

  /// The host's home folder, asked for once per host while the sheet is open, fills a field the person has not typed in.
  private func askHome() async {
    guard let source else { return }
    if let home = homes[source.id] { fill(home); return }
    do {
      let home = try await store.hostHome(source)
      guard !Task.isCancelled else { return }
      homes[source.id] = home
      homeFailure = nil
      fill(home)
    } catch {
      guard !Task.isCancelled else { return }
      homeFailure = (source.id, error.localizedDescription)
    }
  }

  private func fill(_ home: String) {
    guard StartPage.fillsHome(path, filled: filled) else { return }
    set(StartPage.entering(home))
  }

  private func askFolders() async {
    guard let key = listingKey, let source else { return }
    listing = (key, .loading)
    do {
      let names = try await store.hostFolders(source, path: key.folder)
      guard !Task.isCancelled else { return }
      listing = (key, .loaded(names))
    } catch {
      guard !Task.isCancelled else { return }
      listing = (key, .failed(error.localizedDescription))
    }
  }

  /// Text the sheet puts in the field; it stays the sheet's own until the person edits it.
  private func set(_ text: String) {
    path = text
    filled = text
  }
  private func enter(_ folder: String) { set(StartPage.entering(folder)) }
  private func goUp() { if let up = StartPage.enclosing(path) { set(up) } }
  /// ↑ and ↓ move the selection; with no folder listed they are the field's own.
  private func move(_ delta: Int) -> Bool {
    guard let rows = list?.rows, !rows.isEmpty else { return false }
    let index = rows.firstIndex { $0.id == selection } ?? (delta > 0 ? -1 : rows.count)
    chosen = rows[min(rows.count - 1, max(0, index + delta))].id
    return true
  }

  private func command(_ selector: Selector) -> Bool {
    switch selector {
    case #selector(NSResponder.moveUp(_:)): return move(-1)
    case #selector(NSResponder.moveDown(_:)): return move(1)
    case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.moveToEndOfDocument(_:)):
      guard let selection else { return false }
      enter(selection)
    case #selector(NSResponder.moveToBeginningOfDocument(_:)):
      guard StartPage.enclosing(path) != nil else { return false }
      goUp()
    case #selector(NSResponder.insertNewline(_:)): open()
    default: return false
    }
    return true
  }

  /// Open asks the host and waits with a spinner; the sheet closes once the path opens, and otherwise stays with the
  /// reason.
  private func open() {
    guard canOpen, let source else { return }
    let target = target
    openFailure = nil
    opening = Task {
      let failure = await store.addPath(source, path: target)
      guard !Task.isCancelled else { return }
      opening = nil
      if let failure { openFailure = failure } else { dismiss() }
    }
  }
}

/// The Remote path field: a text field whose list keys (↑ ↓, Tab, ⌘↑, ⌘↓ and ↩) go to `command` first. It takes the
/// keyboard when it appears.
struct PathField: NSViewRepresentable {
  var placeholder: String
  var value: String
  var change: (String) -> Void
  var command: (Selector) -> Bool

  @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
    var config: PathField
    init(_ config: PathField) { self.config = config }
    func controlTextDidChange(_ notification: Notification) {
      if let field = notification.object as? NSTextField { config.change(field.stringValue) }
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
      config.command(selector)
    }
  }
  final class Field: NSTextField {
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      window?.makeFirstResponder(self)
    }
  }
  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeNSView(context: Context) -> NSTextField {
    let field = Field()
    field.placeholderString = placeholder
    field.bezelStyle = .roundedBezel
    field.lineBreakMode = .byTruncatingHead
    field.cell?.isScrollable = true
    field.delegate = context.coordinator
    field.setContentHuggingPriority(.defaultLow, for: .horizontal)
    return field
  }
  func updateNSView(_ field: NSTextField, context: Context) {
    context.coordinator.config = self
    guard field.stringValue != value else { return }
    field.stringValue = value
    // Text the sheet puts in leaves the caret at its end, ready for a name.
    if let editor = field.currentEditor() { editor.selectedRange = NSRange(location: (value as NSString).length, length: 0) }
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
