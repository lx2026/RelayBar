import PreviewSupport
import Composition
import DocumentReview
import HouseStyle
import MobileCore
import SwiftUI

struct PadSelection: Codable, Equatable {
  static func restores(_ timestamp: Double, now: Double = Date().timeIntervalSince1970) -> Bool {
    timestamp > 0 && (0..<600).contains(now - timestamp)
  }
  var markedFolder: String? {
    guard let route = treeSelection else { return nil }
    switch route.kind {
    case "folder": return route.path
    case "document", "image", "log": return (route.path as NSString).deletingLastPathComponent
    default: return nil
    }
  }
  var selectedBeside: Bool?
  var treeSelection: Route? { selectedBeside == true ? beside ?? primary : primary }
  var sidebarVisible: Bool?
  private static let start = Route(kind: "start", path: "")
  var primary: Route?
  var beside: Route?
  var fraction = 0.45
  var previous: [Route] = []
  var forward: [Route] = []

  /// A compact window looks at the same history. Merely folding leaves both
  /// panes, the divider position and forward history intact. A pop is a real Back.
  var compactPath: [Route] {
    get {
      guard let primary else { return [] }
      let first = previous.lastIndex(of: Self.start).map { $0 + 1 } ?? 0
      var path = Array(previous[first...]) + [primary]
      if selectedBeside == true, let beside { path.append(beside) }
      return path
    }
    set {
      let current = compactPath
      guard current != newValue else { return }
      if current.starts(with: newValue) {
        for _ in current.dropFirst(newValue.count) { compactBack() }
      } else {
        closeBeside()
        previous = Array(([Self.start] + newValue.dropLast()).suffix(50))
        primary = newValue.last
        forward.removeAll()
      }
    }
  }

  mutating func compactBack() {
    let wasBeside = selectedBeside == true && beside != nil
    closeBeside()
    guard !wasBeside, primary != nil else { return }
    if previous.isEmpty { primary = nil } else { back() }
  }

  mutating func closeBeside() {
    selectedBeside = false
    beside = nil
  }

  mutating func back() {
    guard let last = previous.popLast() else { return }
    forward.append(primary ?? Self.start)
    selectedBeside = false
    primary = last == Self.start ? nil : last
    if beside == last { beside = nil }
  }
  mutating func next() {
    guard let next = forward.popLast() else { return }
    previous.append(primary ?? Self.start)
    selectedBeside = false
    primary = next == Self.start ? nil : next
    if beside == next { beside = nil }
  }
  mutating func select(_ route: Route, beside alternate: Bool) {
    if alternate, let primary, route != primary {
      selectedBeside = true
      sidebarVisible = false
      beside = route
    } else {
      if (primary ?? Self.start) != route {
        previous = Array((previous + [primary ?? Self.start]).suffix(50))
        forward = []
      }
      selectedBeside = false
      primary = route.kind == "start" ? nil : route
      beside = nil
    }
  }
  /// Go to with a file's path: its folder, unless that is already on show, then the file, so Back returns to the
  /// folder (Task 117).
  mutating func open(_ opening: PathOpening, file: Route) {
    switch opening {
    case .folder(let path): select(.folder(path), beside: false)
    case .file(let folder, _):
      if primary != .folder(folder) { select(.folder(folder), beside: false) }
      select(file, beside: false)
    }
  }
  static func clamped(_ value: Double) -> Double { min(0.72, max(0.28, value)) }
  mutating func resize(_ value: Double) { fraction = Self.clamped(value) }
}

/// Geometry is local to the window, including when two apps share the screen.
/// The saved ratio survives resizing and is only changed by a real divider edit.
struct WorkspaceSplit {
  let axis: Axis
  let gap: CGFloat
  let available: CGFloat
  let followsFold: Bool
  let adjustable: Bool
  let canSplit: Bool
  private let limits: ClosedRange<CGFloat>

  init(size: CGSize, division: CGRect?, accessible: Bool) {
    let minimumWidth: CGFloat = accessible ? 360 : 320
    let minimumHeight: CGFloat = accessible ? 310 : 250
    followsFold = division != nil
    let stacked = division.map { $0.width > $0.height }
      ?? (size.width < 2 * minimumWidth + 12 && size.height >= 2 * minimumHeight + 12)
    axis = stacked ? .vertical : .horizontal
    let length = max(0, stacked ? size.height : size.width)
    let minimum = stacked ? minimumHeight : minimumWidth
    if let division {
      // Use both edges of the active fold, even with asymmetric safe-area insets.
      let start = min(length, max(0, stacked ? division.minY : division.minX))
      let end = min(length, max(start, stacked ? division.maxY : division.maxX))
      gap = end - start
      available = length - gap
      limits = start...start
      adjustable = false
      canSplit = min(start, length - end) >= 0.8 * minimum
    } else {
      gap = min(12, length)
      available = length - gap
      let lower = min(available / 2, max(available * 0.28, minimum))
      limits = lower...(available - lower)
      adjustable = lower < available / 2
      canSplit = available >= minimum * 2
    }
  }

  func drawerBounds(in size: CGSize, accessible: Bool) -> CGSize {
    let width = followsFold && axis == .horizontal ? primary(0.5) : size.width
    let height = followsFold && axis == .vertical ? primary(0.5) : size.height
    return CGSize(width: min(max(0, width - 20), accessible ? 376 : 328), height: max(0, height - 20))
  }

  enum Panes { case primary, secondary, both }

  func panes(for selection: PadSelection) -> Panes {
    guard selection.beside != nil else { return .primary }
    guard selection.primary != nil else { return .secondary }
    if canSplit { return .both }
    return selection.selectedBeside == true ? .secondary : .primary
  }

  func primary(_ fraction: Double, offset: CGFloat = 0) -> CGFloat {
    let base = min(limits.upperBound, max(limits.lowerBound, available * fraction))
    return min(limits.upperBound, max(limits.lowerBound, base + offset))
  }
}

struct PadWorkspace<Primary: View, Secondary: View>: View {
  let workspace: HostWorkspace
  @Binding var selection: PadSelection
  let pick: (Route, Bool) -> Void
  let service: (ServiceAddress, Bool) -> Void
  @ViewBuilder let primary: () -> Primary
  @ViewBuilder let secondary: () -> Secondary
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.layoutDirection) private var direction
  @State private var focused = false
  @State private var websitePicker: WebsitePicker.Mode?
  @State private var floatingSidebar = false
  // Changing the drag should never persist the entire navigation history.
  @GestureState private var dividerOffset: CGFloat = 0

  var body: some View {
    GeometryReader { geometry in
      let size = geometry.size
      let split = WorkspaceSplit(size: size, division: geometry.activeDivision, accessible: typeSize.isAccessibilitySize)
      let pinnedWidth = sidebarWidth(in: size, split: split)
      let pinned = pinnedWidth != nil && !focused && (selection.sidebarVisible ?? true)
      let floating = pinnedWidth == nil && floatingSidebar
      let inset = pinned ? pinnedWidth ?? 0 : 0
      HStack(spacing: 0) {
        if pinned {
          HStack(spacing: 0) {
            sidebar(floating: false, canSplit: split.canSplit)
            Divider()
            if split.followsFold && split.axis == .horizontal { Color.clear.frame(width: split.gap) }
          }
          .frame(width: inset)
          .transition(Motion.reducesMotion ? Motion.appearing : .move(edge: .leading))
        }
        pages(size: CGSize(width: max(0, size.width - inset), height: size.height),
              split: split, pinned: pinned, floating: floating, canPin: pinnedWidth != nil)
      }
      .allowsHitTesting(!floating)
      .accessibilityHidden(floating)
      .overlay {
        if floating {
          Color.black.opacity(0.24).ignoresSafeArea().onTapGesture { dismissSidebar() }
            .accessibilityHidden(true).transition(.opacity)
        }
      }
      .overlay(alignment: .topLeading) {
        if floating {
          let bounds = split.drawerBounds(in: size, accessible: typeSize.isAccessibilitySize)
          sidebar(floating: true, canSplit: split.canSplit)
            .frame(width: bounds.width, alignment: .leading)
            .mobileGlassSurface(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .frame(maxHeight: bounds.height, alignment: .topLeading)
            .padding(10)
            .accessibilityAction(.escape) { dismissSidebar() }
            .transition(Motion.reducesMotion ? Motion.appearing : .move(edge: .leading))
        }
      }
      .animation(Motion.movement(), value: pinned)
      .animation(Motion.movement(), value: floating)
      .animation(Motion.movement(), value: selection.beside != nil)
      .onChange(of: pinnedWidth != nil) { floatingSidebar = false }
    }
    .background(HouseColor.paper)
    // The native presentation keeps the reader's WebKit accessibility tree
    // and gestures out of the way while the port field has focus.
    #if os(iOS)
    .fullScreenCover(item: $websitePicker) { mode in
      Color.clear.entryPanel(shown: true, height: pickerHeight, cancel: { websitePicker = nil }) {
        picker(mode)
      }.presentationBackground(.clear)
    }
    #else
    .sheet(item: $websitePicker, content: picker)
    #endif
    .onChange(of: selection.primary) {
      focused = false
      dismissSidebar()
    }
    .background {
      Button("Open location", action: workspace.showLocation)
        .keyboardShortcut("k", modifiers: .command).opacity(0).accessibilityHidden(true)
    }
  }

  private func picker(_ mode: WebsitePicker.Mode) -> some View {
    WebsitePicker(workspace: workspace, mode: mode, cancel: { websitePicker = nil }) { address in
      websitePicker = nil
      service(address, mode == .beside)
    }
  }

  private var pickerHeight: CGFloat {
    if typeSize.isAccessibilitySize { return .infinity }
    let count = workspace.serviceList.count
    return count == 0 ? 314 : 366 + CGFloat(min(5, count)) * 58
  }

  /// A drawer keeps both pages readable in a split, and never squeezes a single
  /// page below its usable width in a narrow window.
  private func sidebarWidth(in size: CGSize, split: WorkspaceSplit) -> CGFloat? {
    guard selection.beside == nil else { return nil }
    if split.followsFold {
      guard split.axis == .horizontal, split.canSplit else { return nil }
      return split.primary(0.5) + split.gap
    }
    let width: CGFloat = typeSize.isAccessibilitySize ? 320 : 264
    return size.width >= width + 420 ? width : nil
  }

  private func pages(size: CGSize, split: WorkspaceSplit, pinned: Bool, floating: Bool, canPin: Bool) -> some View {
    let panes = split.panes(for: selection)
    let paired = panes == .both
    let across = split.axis == .horizontal
    // Keep the covered pane mounted when the keyboard or a resized window takes
    // away split space. Changing layouts preserves the live document and browser.
    let layout = !paired ? AnyLayout(ZStackLayout())
      : across ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
    let first = split.primary(selection.fraction, offset: dividerOffset)
    let second = split.available - first
    let primaryWidth = paired && across ? first : size.width
    return layout {
      primaryPane(showSidebar: pinned || floating, canPin: canPin, canSplit: split.canSplit)
        .environment(\.splitReader, paired)
        .environment(\.pageWidth, primaryWidth)
        .opacity(panes == .secondary ? 0 : 1)
        .accessibilityHidden(panes == .secondary)
        .allowsHitTesting(panes != .secondary)
        .frame(width: primaryWidth, height: paired && !across ? first : size.height)
        .simultaneousGesture(TapGesture().onEnded {
          if paired && selection.selectedBeside == true { selection.selectedBeside = false }
        })
      if paired {
        if split.adjustable {
          divider(split).zIndex(1)
        } else {
          Color.clear.frame(width: across ? split.gap : nil, height: across ? nil : split.gap)
        }
      }
      if selection.beside != nil {
        let secondaryWidth = paired && across ? second : size.width
        secondary()
          .environment(\.padReader, true)
          .environment(\.splitReader, paired)
          .environment(\.pageWidth, secondaryWidth)
          .environment(\.closePane, PadClose { selection.closeBeside() })
          .frame(width: secondaryWidth, height: paired && !across ? second : size.height)
          .simultaneousGesture(TapGesture().onEnded {
            if selection.beside != nil && selection.selectedBeside != true { selection.selectedBeside = true }
          })
          .overlay(alignment: .topTrailing) {
            if selection.beside?.kind != "service" {
              IconButton(label: "Close second page", symbol: "xmark") { selection.closeBeside() }
            }
          }
          .opacity(panes == .primary ? 0 : 1)
          .accessibilityHidden(panes == .primary)
          .allowsHitTesting(panes != .primary)
          .transition(Motion.appearing)
      }
    }
  }

  private func divider(_ split: WorkspaceSplit) -> some View {
    let across = split.axis == .horizontal
    let sign: CGFloat = across && direction == .rightToLeft ? -1 : 1
    let first = split.primary(selection.fraction, offset: dividerOffset)
    return Rectangle().fill(HouseColor.line)
      .frame(width: across ? 1 : nil, height: across ? nil : 1)
      .overlay {
        Capsule().fill(HouseColor.muted).frame(width: across ? 4 : 36, height: across ? 36 : 4)
      }
      .frame(width: across ? 44 : nil, height: across ? nil : 44)
      .contentShape(Rectangle())
      .gesture(
        DragGesture(coordinateSpace: .global)
          .updating($dividerOffset) { drag, offset, transaction in
            transaction.disablesAnimations = true
            offset = across ? drag.translation.width * sign : drag.translation.height
          }
          .onEnded { drag in
            let delta = across ? drag.translation.width * sign : drag.translation.height
            selection.resize(split.primary(selection.fraction, offset: delta) / split.available)
          }
      )
      .frame(width: across ? split.gap : nil, height: across ? nil : split.gap)
      .accessibilityElement()
      .accessibilityLabel("Page divider")
      .accessibilityValue(Double(first / split.available).formatted(.percent))
      .accessibilityAdjustableAction { direction in
        let delta = split.available * (direction == .increment ? 0.05 : -0.05)
        selection.resize(split.primary(selection.fraction, offset: delta) / split.available)
      }
  }

  private func dismissSidebar() { floatingSidebar = false }

  @ViewBuilder private func sidebar(floating: Bool, canSplit: Bool) -> some View {
    let list = navigation(floating: floating, canSplit: canSplit)
    if floating {
      ViewThatFits(in: .vertical) {
        list.fixedSize(horizontal: false, vertical: true)
        ScrollView { list }
      }
    } else {
      PageScroll { list }.background(HouseColor.panel)
    }
  }

  private func navigation(floating: Bool, canSplit: Bool) -> some View {
    let places = roots
    let websites = workspace.serviceList
    return VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 4) {
        Button(action: workspace.hosts) {
          HStack(spacing: 9) {
            StatusMark(state: workspace.state)
            VStack(alignment: .leading, spacing: 2) {
              let profile = workspace.profile
              Text(profile.host.replacingOccurrences(of: ".", with: ".\u{200B}"))
                .mobileFont(16, .semibold).lineLimit(2).truncationMode(.middle)
              Text(profile.account + " · " + workspace.state.label).secondaryText().lineLimit(2)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Glyph("chevron.down").font(.caption.weight(.medium)).foregroundStyle(HouseColor.muted)
          }.frame(minHeight: 44).contentShape(Rectangle())
        }.accessibilityLabel("Switch host").accessibilityValue(workspace.profile.account + "@" + workspace.profile.host)
        if floating {
          IconButton(label: "Hide sidebar", symbol: "xmark", circle: false, action: dismissSidebar)
        }
      }.padding(.leading, 10).padding(.trailing, floating ? 0 : 10)
      Hairline().padding(.vertical, 6)
      Button {
        selection.select(.init(kind: "start", path: ""), beside: false)
        dismissSidebar()
      } label: {
        sidebarLabel("Start", "safari", selected: selection.treeSelection == nil)
      }
      if places.count > 1 { sectionTitle("Places") }
      ForEach(places, id: \.self) { root in
        PlaceRow(workspace: workspace, path: root, selected: selection.markedFolder, roots: places) {
          pick(.folder($0), false)
          dismissSidebar()
        }
      }
      if !websites.isEmpty { sectionTitle("Websites") }
      ForEach(websites, id: \.self) { address in
        Button {
          service(address, false)
          dismissSidebar()
        } label: {
          WebsiteRow(address: address, title: workspace.websiteTitle(address))
            .background(isSelected(address) ? HouseColor.fill : Color.clear, in: Capsule())
        }.contextMenu {
          if canSplit && selection.primary != nil {
            Button("Open beside reader") {
              service(address, true)
              dismissSidebar()
            }
          }
        }
      }
      Button {
        dismissSidebar()
        websitePicker = .open
      } label: {
        actionLabel("Open a website", "plus")
      }
      Hairline().padding(.vertical, 6)
      Button {
        dismissSidebar()
        workspace.settings()
      } label: {
        actionLabel("Settings", "gearshape")
      }
    }.padding(12)
  }

  private func sectionTitle(_ title: String) -> some View {
    Text(title).secondaryText().padding(.leading, 10).padding(.top, 10)
      .accessibilityAddTraits(.isHeader)
  }

  private func actionLabel(_ name: String, _ symbol: String) -> some View {
    Label(name, systemImage: symbol).mobileFont(15).padding(.leading, 10)
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
  }

  private func isSelected(_ address: ServiceAddress) -> Bool {
    guard let page = selection.treeSelection, page.kind == "service" else { return false }
    return HostWorkspace.serviceAddress(for: page.path, profile: workspace.profile)?.saved == address.saved
  }
  private var roots: [String] {
    let paths =
      [workspace.homePath].compactMap { $0 }
      + workspace.pinned.filter {
        $0.directory == true && !($0.path as NSString).lastPathComponent.hasPrefix(".")
      }.map(\.path)
    if let path = selection.markedFolder,
      !paths.contains(where: { path.isSamePath($0) || path.hasPathPrefix($0 == "/" ? "/" : $0 + "/") })
    {
      return paths + [path]
    }
    return paths
  }

  /// A lone reader has its own top bar, so the sidebar button shares that bar instead of taking a row.
  private var readerOwnsBar: Bool {
    ["document", "image", "folder", "service"].contains(selection.primary?.kind ?? "")
  }
  private func primaryPane(showSidebar: Bool, canPin: Bool, canSplit: Bool) -> some View {
    primary().environment(\.padReader, true)
      .environment(\.readerFocused, focused)
      .environment(
        \.readerControls,
        PadControls(
          canGoBack: !selection.previous.isEmpty, canGoForward: !selection.forward.isEmpty,
          back: { selection.back() },
          next: { selection.next() },
          open: { pick(.document($0), false) },
          split: {
            websitePicker = .beside
          }, focus: { focused.toggle() }, leadingInset: readerOwnsBar ? 44 : 0, canSplit: canSplit)
      )
      .padding(.top, readerOwnsBar ? 0 : 44)
      .overlay(alignment: .topLeading) {
        HStack(spacing: 12) {
          IconButton(
            label: showSidebar ? "Hide sidebar" : "Show sidebar", symbol: "sidebar.left"
          ) {
            focused = false
            if canPin { selection.sidebarVisible = !showSidebar }
            else { floatingSidebar = !showSidebar }
          }
          if selection.primary == nil {
            Text("Start").mobileFont(22, .bold).lineLimit(1).layoutPriority(1)
            Spacer(minLength: 0)
            workspace.serverViewers
          }
        }.padding(.horizontal, 12)
      }
  }
}

private struct WebsiteRow: View {
  let address: ServiceAddress
  let title: String

  var body: some View {
    HStack(spacing: 10) {
      LibraryIcon("globe", size: 19)
      Text(title).mobileFont(15).lineLimit(2)
      Spacer(minLength: 0)
      Text(verbatim: ":" + String(address.port)).font(.caption.monospaced()).foregroundStyle(HouseColor.muted)
    }.padding(.horizontal, 10).frame(minHeight: 44).contentShape(Rectangle())
  }
}

private struct WebsitePicker: View {
  enum Mode: Identifiable {
    case open, beside
    var id: Self { self }
  }
  let workspace: HostWorkspace
  let mode: Mode
  let cancel: () -> Void
  let open: (ServiceAddress) -> Void
  @State private var input = ""
  @FocusState private var enteringPort: Bool

  private var address: ServiceAddress? {
    ServiceAddress.parse(input.trimmingCharacters(in: .whitespacesAndNewlines), profile: workspace.profile, kind: "port")
  }
  private func submit() {
    if let address { open(address) }
  }

  var body: some View {
    let websites = workspace.serviceList
    let valid = address != nil
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          Text(mode == .beside ? "Open beside reader" : "Open a website").mobileFont(22, .bold)
            .accessibilityAddTraits(.isHeader)
          Spacer(minLength: 0)
          IconButton(label: "Cancel", symbol: "xmark", circle: false, action: cancel)
        }
        Text(workspace.profile.host).mobileFont(15).foregroundStyle(HouseColor.muted)
        HStack {
          Glyph("network").foregroundStyle(HouseColor.muted)
          TextField("Port", text: $input).mobileField().focused($enteringPort)
            .frame(minHeight: 48).contentShape(Rectangle()).onTapGesture { enteringPort = true }
            .accessibilityLabel("Website port").onSubmit(submit)
            #if os(iOS)
            .keyboardType(.asciiCapableNumberPad)
            #endif
          IconButton(label: "Clear port", symbol: "xmark.circle.fill", circle: false) {
            input = ""
            enteringPort = true
          }.foregroundStyle(HouseColor.muted).opacity(input.isEmpty ? 0 : 1)
            .disabled(input.isEmpty).accessibilityHidden(input.isEmpty)
        }.padding(.leading, 16).padding(.trailing, 4).frame(minHeight: 52).card()
        Text("Enter a port from 1 to 65535.").mobileFont(14)
          .foregroundStyle(!input.isEmpty && !valid ? HouseColor.failure : HouseColor.muted)
        MainButton(title: "Open", action: submit).disabled(!valid).opacity(valid ? 1 : 0.45)
        if !websites.isEmpty {
          Text("Websites").secondaryText().padding(.top, 4)
          ForEach(websites, id: \.self) { address in
            Button { open(address) } label: {
              WebsiteRow(address: address, title: workspace.websiteTitle(address))
            }
          }
        }
      }.padding(20).frame(maxWidth: .infinity)
    }.scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively)
      .buttonStyle(.plain)
      .onAppear { enteringPort = websites.isEmpty }
  }
}

@MainActor private func sidebarLabel(_ name: String, _ icon: String, selected: Bool) -> some View {
  Label { Text(name) } icon: { LibraryIcon(icon, size: 19, tint: icon == "safari" ? .primary : nil) }
    .mobileFont(15).padding(.leading, 10)
    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    .contentShape(Rectangle())
    .background(selected ? HouseColor.fill : Color.clear, in: Capsule())
    .animation(Motion.fade(Motion.state), value: selected)
    .accessibilityAddTraits(selected ? .isSelected : [])
}

/// One place in the sidebar. It is marked while the page shows it or anything inside it.
private struct PlaceRow: View {
  let workspace: HostWorkspace
  let path: String
  let selected: String?
  let roots: [String]
  let pick: (String) -> Void
  var body: some View {
    // The deepest place that holds the page owns the mark, so a pinned subfolder wins over Home.
    let owner = roots.filter { root in
      selected.map { $0.isSamePath(root) || $0.hasPathPrefix(root == "/" ? "/" : root + "/") } == true
    }.max { $0.utf8.count < $1.utf8.count }
    Button {
      pick(path)
    } label: {
      sidebarLabel(
        path == workspace.homePath ? "Home" : (path as NSString).lastPathComponent,
        path == workspace.homePath ? "house" : "folder", selected: owner == path)
    }
  }
}

struct PadClose { let action: @MainActor @Sendable () -> Void }

struct PadControls {
  let canGoBack, canGoForward: Bool
  let back, next: @MainActor @Sendable () -> Void
  var open: @MainActor @Sendable (String) -> Void
  var split: @MainActor @Sendable () -> Void
  var focus: @MainActor @Sendable () -> Void = {}
  /// Room the reader's top bar leaves at its leading edge for the sidebar button drawn over it.
  var leadingInset: CGFloat = 0
  var canSplit: Bool = true
}
extension EnvironmentValues {
  @Entry var readerControls: PadControls?
  @Entry var pageWidth: CGFloat = 1112
  @Entry var readerFocused = false
  @Entry var splitReader = false
  @Entry var closePane: PadClose?
  @Entry var padReader = false
}

struct PadStart: View {
  let workspace: HostWorkspace
  @Environment(\.pageWidth) var width
  @Environment(\.dynamicTypeSize) private var typeSize
  var galleryPictures: [ServiceAddress: CGImage] = [:]
  @Environment(\.galleryRows) private var facts
  @State private var thumbnails: [String: CGImage] = [:]
  @State var pictures: [ServiceAddress: CGImage] = [:]
  var query = ""
  var hits: [NameHit] = []
  var galleryMessage: String?
  var body: some View {
    PageScroll {
      GoPage(
        workspace: workspace, fromHome: false, hosts: workspace.profiles.value.hosts,
        states: workspace.states.values, canvas: AnyView(sections), galleryMessage: galleryMessage,
        query: query, hits: hits
      )
      .padding(.horizontal, width < 600 ? 18 : 32).padding(.vertical, 24)
    }
  }
  private var sections: some View {
    VStack(alignment: .leading, spacing: 30) {
      if let visit = workspace.visits.first {
        ReadingCard(visit: visit, home: workspace.homePath) { workspace.push(.recent(visit)) }
      }
      section("Websites", minimum: 202) {
        ForEach(workspace.serviceList, id: \.self) { address in
          Button {
            workspace.openService(address)
          } label: {
            shortcut(workspace.websiteTitle(address), ":" + String(address.port)) {
              if let picture = galleryPictures[address] ?? pictures[address] {
                Image(decorative: picture, scale: 1).resizable().scaledToFill()
                  .frame(width: 32, height: 32)
                  .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                  .transition(Motion.appearing)
              } else {
                LibraryIcon("globe", size: 26)
              }
            }
            .task(id: workspace.pictureRevision) {
              pictures[address] = await workspace.websitePicture(address)
            }
          }
        }
        Button(action: workspace.showLocation) {
          shortcut("Open a port", workspace.profile.host) {
            Glyph("plus").font(.title3)
          }
        }
      }
      if workspace.visits.count > 1 {
        section("Recent", minimum: 250) {
          ForEach(workspace.visits.dropFirst().prefix(6), id: \.path) { visit in
            Button {
              workspace.push(.recent(visit))
            } label: {
              CanvasCard(
                title: visit.title, excerpt: visit.excerpt,
                detail: (visit.path as NSString).deletingLastPathComponent.components(
                  separatedBy: "/"
                ).suffix(2).joined(separator: " › ")
                  + " · " + visit.date.formatted(.relative(presentation: .named)), height: 144,
                image: workspace.thumbnailLimit > 0
                  ? facts[visit.path]?.image ?? thumbnails[visit.path] : nil
              )
              .task(id: workspace.thumbnailLimit) {
                if imageFile(visit.path, kinds: workspace.kinds) {
                  thumbnails[visit.path] = await smallImage(
                    visit.path, visit.stamp, workspace.readerPort.value, workspace.thumbnailLimit)
                }
              }
            }
          }
        }
      }
      section("Places", minimum: 202) {
        ForEach(
          ([workspace.homePath].compactMap { $0 }.map { Place(path: $0, directory: true) }
            + workspace.pinned)
        ) { place in
          Button {
            workspace.choosePlace(place)
          } label: {
            let home = place.path == workspace.homePath
            shortcut(home ? "Home" : (place.path as NSString).lastPathComponent,
                     displayPath(place.path, home: workspace.homePath)) {
              LibraryIcon(home ? "house" : place.directory == true ? "folder" : "doc", size: 26)
            }
          }
        }
      }
    }
  }
  private func shortcut<Icon: View>(
    _ title: String, _ detail: String, @ViewBuilder icon: () -> Icon
  ) -> some View {
    HStack(spacing: 12) {
      icon().frame(width: 32)
      VStack(alignment: .leading, spacing: 3) {
        Text(title).mobileFont(16, .semibold).lineLimit(2)
        Text(detail).secondaryText().lineLimit(1).truncationMode(.middle)
      }
      Spacer(minLength: 0)
    }
    .multilineTextAlignment(.leading).padding(14)
    .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
    .card(20).contentShape(Rectangle())
  }

  private func section<Content: View>(
    _ title: String, minimum: CGFloat, @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).mobileFont(19, .semibold)
      let column: GridItem.Size = typeSize.isAccessibilitySize
        ? .flexible() : .adaptive(minimum: min(minimum, max(120, width - 64)))
      LazyVGrid(columns: [GridItem(column, spacing: 14)], spacing: 12, content: content)
    }
  }
}

/// The same reading position and action stay visible when a compact window expands.
struct ReadingCard: View {
  let visit: Visit
  let home: String?
  var plugin: String?
  let action: () -> Void
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 10) {
        Text("Continue reading").secondaryText().fontWeight(.semibold)
        VStack(alignment: .leading, spacing: 4) {
          Text(visit.title).mobileFont(25, .bold).lineLimit(2)
          let path = visit.path as NSString
          Text(path.lastPathComponent + " · " + displayPath(path.deletingLastPathComponent, home: home))
            .secondaryText().lineLimit(1).truncationMode(.middle)
        }
        if let plugin { Text("Turn on " + plugin).mobileFont(15, .semibold) }
        if visit.position.heading != nil || !visit.excerpt.isEmpty {
          VStack(alignment: .leading, spacing: 3) {
            if let heading = visit.position.heading {
              Text("At " + heading).mobileFont(15, .semibold).lineLimit(1)
            }
            if !visit.excerpt.isEmpty {
              Text(visit.excerpt).mobileFont(15).foregroundStyle(HouseColor.muted).lineLimit(2)
            }
          }.padding(.vertical, 2)
        }
        let footer = typeSize.isAccessibilitySize
          ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
          : AnyLayout(HStackLayout(spacing: 12))
        footer {
          HStack(spacing: 5) {
            Glyph("clock")
            Text(visit.date.formatted(.relative(presentation: .named)))
              .accessibilityLabel("Last read " + visit.date.formatted(.relative(presentation: .named)))
          }.secondaryText()
          if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
          ContinueAction().layoutPriority(1)
        }
      }
      .multilineTextAlignment(.leading)
      .padding(20).frame(maxWidth: .infinity, alignment: .leading)
      .background {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        shape.fill(HouseColor.card)
          .overlay {
            shape.fill(LinearGradient(colors: [.clear, MobileAccent.link.opacity(0.11)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
          }
      }
      .contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
}

private struct ContinueAction: View {
  var body: some View {
    HStack(spacing: 7) {
      Text("Continue")
      Glyph("arrow.forward").font(.callout.weight(.semibold))
    }
    .mobileFont(16, .semibold).padding(.horizontal, 18).frame(minHeight: 44)
    .mobileGlassSurface(in: Capsule(), interactive: true)
  }
}

struct ContinueLine: View {
  let visit: Visit
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack {
        LibraryIcon("doc.text", size: 21)
        Text(visit.title).mobileFont(15, .semibold).lineLimit(1)
        if let heading = visit.position.heading {
          Text("· " + heading).secondaryText().lineLimit(1)
        }
        Spacer()
        ContinueAction()
      }.padding(8).padding(.leading, 8).card(24)
    }
  }
}

struct CanvasCard: View {
  let title, excerpt, detail: String
  let height: CGFloat
  var image: CGImage?
  var body: some View {
    HStack {
      VStack(alignment: .leading, spacing: 8) {
        Text(title).mobileFont(17, .semibold).lineLimit(2)
        Text(excerpt).mobileFont(15).foregroundStyle(HouseColor.muted).lineLimit(
          height > 150 ? 5 : 3)
        Spacer(minLength: 4)
        Text(detail).secondaryText().lineLimit(1)
      }.frame(maxWidth: .infinity, alignment: .leading)
      if let image {
        Image(decorative: image, scale: 1).resizable().scaledToFit().frame(width: 70).transition(Motion.appearing)
      }
    }.padding(16).frame(minHeight: height).card(20)
  }
}
