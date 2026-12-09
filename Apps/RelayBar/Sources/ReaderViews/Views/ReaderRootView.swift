import ReaderKit
import HouseStyle
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Two full-height columns: the library on the panel colour, the file or folder on the paper colour.
public struct ReaderRootView: View {
  @ObservedObject var store: LibraryStore
  /// The root is handed the parts it reads; it hands them on to the views below (`observingParts`).
  @ObservedObject private var fileWork: FileWork
  @ObservedObject private var scans: LibraryScans
  @ObservedObject private var searchState: LibrarySearchState
  @ObservedObject private var mutations: FileMutations
  let modelContainer: ModelContainer

  public init(store: LibraryStore, modelContainer: ModelContainer) {
    self.store = store
    fileWork = store.fileWork; scans = store.scans; searchState = store.searchState; mutations = store.mutations
    self.modelContainer = modelContainer
  }
  @State private var dropTarget = false
  @State private var isFullScreen = false
  /// The start page or the folder view on show. The two cannot both be alive without rebuilding the split view, so one
  /// fades out to the window's background and the other fades in (Task 119).
  @State private var showsStart: Bool?
  @State private var pageOpacity = 1.0
  @State private var pageSwap: Task<Void, Never>?

  public var body: some View {
    if !store.isClosing { workspace }
  }

  private var workspace: some View {
    let showLibrary = (store.showsFolderOutline ?? true) && !store.isFocusMode
    let leading: LeadingControls = showLibrary || store.isFocusMode ? .none : (isFullScreen ? .controls : .windowControls)
    return Group {
      if showsStart ?? store.showsStartPage {
        StartPageView(store: store)
      } else {
        WorkspaceColumns(store: store, showsLibrary: showLibrary, leading: leading).equatable()
      }
    }
    .opacity(pageOpacity)
    .onChange(of: store.showsStartPage) { _, start in swapPage(to: start) }
    .ignoresSafeArea()
    .background(WindowChrome(isFullScreen: $isFullScreen))
    // Leaving full screen by any means, the green button included, ends the full-screen viewer.
    .onChange(of: isFullScreen) { _, value in store.fullScreenDidChange(value) }
    .environmentObject(store.previews)
    .observingParts(of: store)
    .foregroundStyle(ReaderPalette.ink)
    .background(ReaderPalette.paper)
    .background(MediaKeyboardShortcuts(store: store))
    .tint(ReaderPalette.ink)
    .onExitCommand {
      if store.showsOpenChooser { store.showsOpenChooser = false }
      else if !store.startPageCoversLibrary, !DocumentFocus.ownsKeys(store.window()?.firstResponder) { store.escape() }
    }
    .overlay {
      if dropTarget {
        RoundedRectangle(cornerRadius: 10).strokeBorder(ReaderPalette.ink, style: StrokeStyle(lineWidth: 3, dash: [8]))
          .padding(8).allowsHitTesting(false)
      }
    }
    .onDrop(of: [UTType.fileURL.identifier], isTargeted: $dropTarget) { providers in
      guard let provider = providers.first else { return false }
      provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
        let url = (item as? URL) ?? (item as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
        guard let url else { return }
        Task { @MainActor in await store.openRoot(url) }
      }
      return true
    }
    .alert("RelayBar", isPresented: Binding(
      get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } }
    )) {
      Button("OK") { store.errorMessage = nil }
    } message: { Text(store.errorMessage ?? "") }
    .overlay(alignment: .top) {
      if store.showsOpenChooser && !store.showsStartPage {
        QuickOpenPalette(store: store).observingParts(of: store)
          .transition(.asymmetric(insertion: .identity, removal: AnyTransition.opacity.animation(Motion.fade(Motion.state, .leave))))
      }
    }
    // Add Path… over the start page or a folder on show; the folder stays until a path opens (Task 109).
    .sheet(item: $store.addPathRequest) { request in
      AddPathSheet(store: store, hosts: store.remoteHosts, host: request.host?.id ?? store.remoteHosts.first?.id)
        .observingParts(of: store)
    }
    .sheet(isPresented: Binding(get: { !mutations.fileActionFailures.isEmpty }, set: {
      if !$0 { mutations.fileActionFailures = [] }
    })) {
      VStack(alignment: .leading, spacing: 16) {
        Text(mutations.fileActionSummary).font(.headline)
        ScrollView {
          VStack(alignment: .leading, spacing: 12) {
            ForEach(mutations.fileActionFailures) { failure in
              VStack(alignment: .leading, spacing: 4) {
                Text(failure.photo.relativePath).fontWeight(.medium)
                Text(failure.reason).foregroundStyle(ReaderPalette.muted)
              }
            }
          }.frame(maxWidth: .infinity, alignment: .leading).overlayScroller()
        }
        HStack { Spacer(); Button("Done") { mutations.fileActionFailures = [] }.keyboardShortcut(.defaultAction) }
      }.font(.callout).padding(24).frame(width: 520, height: 360)
        .foregroundStyle(ReaderPalette.ink).background(ReaderPalette.paper)
    }
    .task { await store.start(modelContext: modelContainer.mainContext) }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      store.validateSourceAvailability()
    }
  }
}

extension ReaderRootView {
  /// Out in `Motion.state` eased in, then in in `Motion.content` eased out; at once with motion off.
  fileprivate func swapPage(to start: Bool) {
    pageSwap?.cancel()
    guard let fadeOut = Motion.fade(Motion.state, .leave) else {
      showsStart = nil; pageOpacity = 1
      return
    }
    if showsStart == nil { showsStart = !start }
    pageSwap = Task { @MainActor in
      withAnimation(fadeOut) { pageOpacity = 0 }
      try? await Task.sleep(for: .seconds(Motion.state))
      guard !Task.isCancelled else { return }
      showsStart = nil
      withAnimation(Motion.fade(Motion.content, .arrive)) { pageOpacity = 1 }
    }
  }
}

/// The house palette for SwiftUI. A view that reads one of these in its body redraws when the form changes.
enum ReaderPalette {
  static var paper: Color { HouseColor.paper }
  static var panel: Color { HouseColor.panel }
  static var stage: Color { HouseColor.stage }
  static var card: Color { HouseColor.card }
  static var ink: Color { HouseColor.ink }
  static var muted: Color { HouseColor.muted }
  static var amber: Color { HouseColor.amber }
  static var red: Color { HouseColor.red }
  static var line: Color { HouseColor.line }
  static var fill: Color { HouseColor.fill }
  static var button: Color { HouseColor.button }
  static var buttonText: Color { HouseColor.buttonText }
}

/// Shared sizes on a 4-point rhythm: both columns' top rows, the footer and the controls share them.
enum ReaderMetrics {
  static let inset: CGFloat = 16
  static let barHeight: CGFloat = 44
  static let topRowHeight: CGFloat = 52
  static let footerHeight: CGFloat = 40
  static let radius: CGFloat = 7
  /// The reader column's leading and trailing insets in its top row.
  static let readerLeading: CGFloat = 28
  static let readerTrailing: CGFloat = 14
  /// Room the window controls take at the start of a top row: their inset, three 12-point lights 8 points
  /// apart, and 10 points after them.
  static let windowControlsWidth: CGFloat = 78
  static let windowControlPitch: CGFloat = 20
  static let railWidth: CGFloat = 240
  static let outlineWidth: CGFloat = 200
}

/// The one emphasised action of a surface; `prominent: false` gives its neutral companion the same shape.
struct FilledButtonStyle: ButtonStyle {
  var prominent = true
  @Environment(\.isEnabled) private var enabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.callout.weight(.semibold))
      .padding(.horizontal, ReaderMetrics.inset).frame(minHeight: 28)
      .foregroundStyle(!enabled ? ReaderPalette.muted : prominent ? ReaderPalette.buttonText : ReaderPalette.ink)
      .background(enabled && prominent ? ReaderPalette.button : ReaderPalette.panel,
                  in: RoundedRectangle(cornerRadius: ReaderMetrics.radius))
      .opacity(configuration.isPressed ? 0.8 : 1)
  }
}

/// Borderless symbol buttons: one glyph size, a 28-point square, a faint fill under the pointer and when on.
struct IconButtonStyle: ButtonStyle {
  var size: CGFloat = 28
  var tint: Color = ReaderPalette.muted
  var isOn = false
  func makeBody(configuration: Configuration) -> some View {
    IconButtonBody(configuration: configuration, size: size, tint: tint, isOn: isOn)
  }
}

private struct IconButtonBody: View {
  let configuration: ButtonStyleConfiguration
  let size: CGFloat
  let tint: Color
  let isOn: Bool
  @Environment(\.isEnabled) private var enabled
  @State private var hovered = false
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: ReaderMetrics.radius, style: .continuous)
    configuration.label
      .font(.system(size: size < 28 ? 11 : 14)).imageScale(.medium)
      .foregroundStyle(tint)
      .frame(width: size, height: size)
      .background(shape.fill(isOn || (enabled && (hovered || configuration.isPressed)) ? ReaderPalette.fill : .clear))
      .contentShape(shape)
      .opacity(!enabled ? 0.35 : configuration.isPressed ? 0.7 : 1)
      .onHover { hovered = $0 }
  }
}

/// A menu that looks like an icon button.
struct IconMenu<Content: View>: View {
  let systemImage: String
  let label: String
  @ViewBuilder var content: () -> Content
  var body: some View {
    Menu(content: content) {
      Image(systemName: systemImage).font(.system(size: 14)).foregroundStyle(ReaderPalette.muted)
    }
    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    .frame(width: 28, height: 28)
    .accessibilityLabel(label).help(label)
  }
}

/// The kind of a file in capitals on a small ink chip.
struct KindChip: View {
  let text: String
  var body: some View {
    Text(text).font(.system(size: 9.5, weight: .bold)).tracking(0.3)
      .foregroundStyle(ReaderPalette.paper)
      .padding(.horizontal, 5).frame(height: 16)
      .background(ReaderPalette.ink, in: RoundedRectangle(cornerRadius: 4))
      .fixedSize()
  }
}

/// A one-point rule in the line colour.
struct Hairline: View {
  var vertical = false
  var body: some View {
    ReaderPalette.line.frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
  }
}

/// The one treatment for section labels (Recent, Local).
struct SectionLabel: View {
  let title: String
  init(_ title: String) { self.title = title }
  var body: some View {
    Text(title).textCase(.uppercase).font(.caption.weight(.semibold)).tracking(0.8).foregroundStyle(ReaderPalette.muted)
  }
}

/// Files shows one file; Icons shows the folder as thumbnails.
struct ModeSwitch: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  var body: some View {
    // The labels go before the switch is squeezed, so it never truncates.
    ViewThatFits(in: .horizontal) {
      segments(titled: true)
      segments(titled: false)
    }
  }
  private func segments(titled: Bool) -> some View {
    HStack(spacing: 2) {
      segment("Files", systemImage: "list.bullet", mode: .inspect, titled: titled)
      segment("Icons", systemImage: "square.grid.2x2", mode: .contactSheet, titled: titled)
    }
    .fixedSize()
    .padding(2)
    .background(ReaderPalette.fill, in: RoundedRectangle(cornerRadius: ReaderMetrics.radius, style: .continuous))
    .animation(Motion.fade(Motion.state), value: store.viewMode)
    .disabled(store.activeRootID == nil || fileWork.isFileOperation)
    .accessibilityElement(children: .contain).accessibilityLabel("View")
  }
  private func segment(_ title: String, systemImage: String, mode: ReaderViewMode, titled: Bool) -> some View {
    let isOn = store.viewMode == mode && store.activeRootID != nil
    return Button { store.setViewMode(mode) } label: {
      HStack(spacing: 4) {
        Image(systemName: systemImage).font(.system(size: 11, weight: .medium))
        if titled { Text(title).font(.system(size: 12, weight: isOn ? .medium : .regular)) }
      }
      .foregroundStyle(isOn ? ReaderPalette.ink : ReaderPalette.muted)
      .padding(.horizontal, titled ? 8 : 9).frame(height: 24)
      .background {
        if isOn {
          RoundedRectangle(cornerRadius: 5, style: .continuous).fill(ReaderPalette.card)
            .shadow(color: .black.opacity(0.1), radius: 0.75, y: 1)
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(ReaderPalette.line, lineWidth: 0.5))
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
    .accessibilityAddTraits(isOn ? .isSelected : [])
    .help(mode == .inspect ? "Show one file" : "Show the folder as icons (G in viewer)")
  }
}

/// Shows or hides the library column.
struct SidebarButton: View {
  @ObservedObject var store: LibraryStore
  var body: some View {
    let shows = store.showsFolderOutline ?? true
    Button { store.showsFolderOutline = !shows } label: { Image(systemName: "sidebar.left") }
      .buttonStyle(IconButtonStyle())
      .accessibilityLabel(shows ? "Hide folders" : "Show folders")
      .help(shows ? "Hide folders" : "Show folders")
  }
}

/// Back, beside the folders button: the folder opened before this one, or the start page; while a folder is being read
/// it cancels that, as the Remote Files window's Back did (Task 109).
struct BackButton: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  @EnvironmentObject private var transfers: Transfers
  var body: some View {
    Button(action: store.goBack) { Image(systemName: "chevron.left") }
      .buttonStyle(IconButtonStyle())
      .disabled(!store.canGoBack)
      .accessibilityLabel("Back")
      .help("\(store.backHelp) (⌘[)")
  }
}

struct LibrarySearchField: View {
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  var body: some View {
    ReaderSearchField(placeholder: "Search", identifier: TypingGuard.searchFieldIdentifier,
      value: searchState.searchQuery, focusRequest: searchState.searchFocusRequests, change: searchState.setSearchQuery) { selector in
        switch selector {
        case #selector(NSResponder.cancelOperation(_:)): searchState.clearSearch()
        case #selector(NSResponder.moveDown(_:)):
          guard !searchState.searchResults.isEmpty else { return false }
          searchState.focusSearchResults()
        default: return false
        }
        return true
      }
  }
}

struct NoticeView: View {
  let notice: ReaderNotice
  @ObservedObject var store: LibraryStore
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  @EnvironmentObject private var transfers: Transfers

  var body: some View {
    HStack(spacing: 12) {
      Text(notice.message).lineLimit(2)
      if let actionTitle = notice.actionTitle {
        Button(actionTitle, action: store.performNoticeAction).buttonStyle(.plain).fontWeight(.semibold)
          .underline()
      }
      Button(action: store.dismissNotice) { Image(systemName: "xmark") }
        .buttonStyle(IconButtonStyle(size: 20)).accessibilityLabel("Dismiss notice")
    }
    .font(.callout)
    .foregroundStyle(ReaderPalette.ink)
    .padding(.vertical, 8).padding(.leading, 12).padding(.trailing, 8)
    .background(ReaderPalette.paper, in: RoundedRectangle(cornerRadius: 8))
    .overlay { RoundedRectangle(cornerRadius: 8).stroke(ReaderPalette.muted, lineWidth: 1) }
    .shadow(color: .black.opacity(0.15), radius: 10, y: 3)
  }
}

/// The hosted columns observe the store independently. Replace their roots only when a
/// split-view input changes, so typing doesn't also remount both column hierarchies.
private struct WorkspaceColumns: View, Equatable {
  let store: LibraryStore
  let showsLibrary: Bool
  let leading: LeadingControls

  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.store === rhs.store && lhs.showsLibrary == rhs.showsLibrary && lhs.leading == rhs.leading
  }

  var body: some View {
    ColumnSplitView(showsFirst: showsLibrary,
      first: LibraryColumn(store: store).environmentObject(store.previews).observingParts(of: store),
      second: ReaderColumn(store: store, leading: leading).environmentObject(store.previews).observingParts(of: store))
  }
}
