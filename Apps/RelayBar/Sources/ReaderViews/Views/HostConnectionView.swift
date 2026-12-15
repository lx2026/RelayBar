import AppKit
import HouseStyle
import ReaderKit
import RemoteHostContracts
import SwiftUI

/// First use and Connect to Host share the same field. Only a submit or an explicit row choice starts SSH.
struct HostConnectionView: View {
  let store: LibraryStore
  var close: (() -> Void)?
  var openLocal: (() -> Void)?
  var connected: () -> Void = {}
  @State private var address = ""
  @State private var folder = ""
  @State private var name = ""
  @State private var options = false
  @State private var selected: HostSource?
  @State private var failure: String?
  @State private var attempt: Task<Void, Never>?
  @State private var focus = 0

  private var typed: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var suggestions: [HostSource] {
    let query = typed
    return store.remoteHosts.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
  }
  private var busy: Bool { attempt != nil }
  private var canSubmit: Bool { !busy && !store.isFileOperation && store.canAddPath }

  var body: some View {
    VStack(spacing: 0) {
      Spacer(minLength: 16)
      VStack(alignment: .leading, spacing: 12) {
        VStack(spacing: 9) {
          Image(systemName: "folder.badge.gearshape").font(.system(size: 42, weight: .light))
            .symbolRenderingMode(.hierarchical).foregroundStyle(Color.accentColor).accessibilityHidden(true)
          Text("Connect to a host").font(.title.weight(.semibold)).accessibilityAddTraits(.isHeader)
        }.frame(maxWidth: .infinity).padding(.bottom, 6)
        HStack(spacing: 10) {
          ReaderSearchField(placeholder: "user@host or SSH alias", identifier: TypingGuard.quickOpenIdentifier,
            value: address, focusRequest: store.startFocusRequests + focus, symbol: "terminal", focusOnMount: true,
            preserveActiveSelection: true, change: { address = $0; selected = nil; failure = nil }, command: command)
            .padding(.horizontal, 4).frame(height: 36)
            .background(ReaderPalette.card, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(ReaderPalette.line))
            .disabled(busy)
          if busy {
            ProgressView().controlSize(.small).accessibilityLabel("Connecting")
            Button("Cancel") { attempt?.cancel() }.keyboardShortcut(.cancelAction)
          } else {
            Button(action: submit) { Text("Connect").frame(height: 36) }
              .buttonStyle(FilledButtonStyle()).disabled(!canSubmit || (typed.isEmpty && selected == nil))
          }
        }
        if let failure {
          Text(failure).foregroundStyle(ReaderPalette.red).fixedSize(horizontal: false, vertical: true)
        } else if let error = store.remoteCatalogError {
          HStack {
            Text(error).lineLimit(2)
            Button("Retry") { Task { await store.refreshRemoteLocations() } }
          }
        }
        Text("Opens your home folder or a path like host:/var/log using this Mac’s SSH settings. New hosts are saved after you connect.")
          .font(.callout).foregroundStyle(ReaderPalette.muted).fixedSize(horizontal: false, vertical: true)
        DisclosureGroup("Start folder and display name", isExpanded: $options) {
          Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
            GridRow {
              Text("Start folder")
              TextField("Home folder", text: $folder).accessibilityLabel("Start folder")
            }
            GridRow {
              Text("Display name")
              TextField("Optional for new hosts", text: $name).accessibilityLabel("Display name")
            }
          }.textFieldStyle(.roundedBorder).padding(.top, 6).onSubmit(submit)
        }.disabled(busy)
        if !store.remoteHosts.isEmpty {
          // Keep the address field still as typing filters the suggestions.
          hostList.opacity(suggestions.isEmpty ? 0 : 1)
            .frame(height: 36 + CGFloat(min(options ? 2 : 4, store.remoteHosts.count)) * 32, alignment: .top)
        }
      }.frame(width: 420)
      Spacer(minLength: 16)
      if close != nil || openLocal != nil {
        HStack(spacing: 16) {
          if let close, !busy { Button("Cancel", action: close).keyboardShortcut(.cancelAction) }
          if let openLocal {
            Button("Open Local Folder…", action: openLocal).disabled(!store.canChooseLocalFolder)
          }
        }.disabled(busy).padding(.bottom, 20)
      }
    }
    .foregroundStyle(ReaderPalette.ink)
    .onChange(of: folder) { _, _ in failure = nil }
    .onChange(of: name) { _, _ in failure = nil }
    .onChange(of: store.remoteHosts) { _, hosts in
      if let selected, !hosts.contains(selected) { self.selected = nil }
    }
    .onDisappear { if store.showsStartPage || openLocal == nil { attempt?.cancel() } }
    .interactiveDismissDisabled(busy)
  }

  private var hostList: some View {
    let hosts = suggestions
    return VStack(alignment: .leading, spacing: 4) {
      Divider()
      SectionLabel("Available Hosts").padding(.top, 6).padding(.leading, 6)
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(hosts) { host in
              Button { connect(.known(host)) } label: {
                HStack(spacing: 9) {
                  LibraryIcon("server.rack", size: 16, selected: selected == host)
                  Text(host.name).lineLimit(1).truncationMode(.middle)
                  Spacer()
                  Text("Open").foregroundStyle(selected == host ? Color.white : Color.accentColor)
                }
                .padding(.horizontal, 7).frame(height: 32).contentShape(Rectangle())
                .foregroundStyle(selected == host ? Color.white : ReaderPalette.ink)
                .background(selected == host ? Color(nsColor: .selectedContentBackgroundColor) : .clear,
                            in: RoundedRectangle(cornerRadius: 5))
              }.buttonStyle(.plain).accessibilityLabel("Open \(host.name)").id(host.id)
            }
          }
        }.frame(height: CGFloat(min(options ? 2 : 4, hosts.count)) * 32)
          .onChange(of: selected) { _, host in if let host { proxy.scrollTo(host.id) } }
      }
    }.disabled(!canSubmit)
  }

  private func command(_ selector: Selector) -> Bool {
    switch selector {
    case #selector(NSResponder.insertNewline(_:)): submit()
    case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:)):
      let rows = suggestions
      guard !rows.isEmpty else { return false }
      let down = selector == #selector(NSResponder.moveDown(_:))
      let current = selected.flatMap { rows.firstIndex(of: $0) } ?? -1
      let next = down ? min(current + 1, rows.count - 1) : current - 1
      selected = next >= 0 ? rows[next] : nil
    case #selector(NSResponder.cancelOperation(_:)):
      if selected != nil { selected = nil }
      else if !address.isEmpty { address = ""; failure = nil }
      else { close?() }
    default: return false
    }
    return true
  }

  private func submit() {
    if let selected { connect(.known(selected)) }
    else if !typed.isEmpty { connect(.address(typed, name: options ? name : "")) }
  }

  private func connect(_ target: HostTarget) {
    guard canSubmit else { return }
    let path = options && !folder.isEmpty ? folder : nil
    failure = nil
    attempt = Task {
      defer { attempt = nil }
      do {
        try await store.connectHost(target, folder: path)
        connected()
      } catch {
        if !Task.isCancelled { failure = error.localizedDescription }
        focus += 1
      }
    }
  }
}
