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

#if os(iOS)
/// The workspace uses its own toolbar, so iPadOS doesn't move its controls out
/// of the way of the window buttons. Observe this scene, even on another display.
private struct PadWindowObserver: UIViewRepresentable {
  @Binding var windowed: Bool

  final class Probe: UIView {
    var report: ((Bool) -> Void)?
    private var lastValue: Bool?

    override func didMoveToWindow() {
      super.didMoveToWindow()
      setNeedsLayout()
    }
    override func layoutSubviews() {
      super.layoutSubviews()
      guard let scene = window?.windowScene, traitCollection.userInterfaceIdiom == .pad else { return }
      let size = scene.effectiveGeometry.coordinateSpace.bounds.size
      let display = scene.screen.bounds.size
      let windowed = size.width < display.width || size.height < display.height
      guard lastValue != windowed else { return }
      lastValue = windowed
      Task { @MainActor [weak self] in self?.report?(windowed) }
    }
  }

  func makeUIView(context: Context) -> Probe { Probe() }
  func updateUIView(_ view: Probe, context: Context) {
    view.report = { value in
      if windowed != value { windowed = value }
    }
  }
}
#endif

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
  @State private var windowed = false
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
            .frame(maxHeight: bounds.height, alignment: .topLeading)
            .padding(10)
            .accessibilityAction(.escape) { dismissSidebar() }
            .transition(Motion.reducesMotion ? Motion.appearing : .move(edge: .leading))
        }
      }
      .environment(\.workspaceSidebarVisible, pinned)
      .modifier(WorkspaceToolbar(workspace: workspace, route: selection.treeSelection, sidebarVisible: pinned))
      .animation(Motion.movement(), value: pinned)
      .animation(Motion.movement(), value: floating)
      .animation(Motion.movement(), value: selection.beside != nil)
      .onChange(of: pinnedWidth != nil) { floatingSidebar = false }
    }
    #if os(iOS)
    .background { PadWindowObserver(windowed: $windowed).allowsHitTesting(false) }
    #endif
    .background(HouseColor.paper)
    // A website can appear in both the sidebar and the picker. Only the
    // foreground copy should be available to VoiceOver until the sheet closes.
    .accessibilityHidden(websitePicker != nil)
    .sheet(item: $websitePicker) { mode in
      NavigationStack { picker(mode) }
    }
    .onChange(of: selection.primary) {
      focused = false
      dismissSidebar()
    }
    .background {
      Button(action: workspace.showLocation) { Color.clear.frame(width: 1, height: 1) }
        .keyboardShortcut("k", modifiers: .command).accessibilityLabel("Open location")
        .allowsHitTesting(false).accessibilityHidden(true)
    }
  }

  private func picker(_ mode: WebsitePicker.Mode) -> some View {
    WebsitePicker(workspace: workspace, mode: mode, cancel: { websitePicker = nil }) { address in
      websitePicker = nil
      service(address, mode == .beside)
    }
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
    // Put window controls beside the tools when the row has room. In a narrow
    // or split window keep them above the tools so neither pane loses a target.
    let needsSpace = windowed && !pinned
    let leading: CGFloat = needsSpace && selection.beside == nil && size.width >= 560 ? 64 : 0
    let topInset: CGFloat = workspace.sideToolbar ? 0 : (needsSpace && leading == 0 ? MobileMetrics.target : 10)
    // Keep the covered pane mounted when the keyboard or a resized window takes
    // away split space. Changing layouts preserves the live document and browser.
    let layout = !paired ? AnyLayout(ZStackLayout())
      : across ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
    let first = split.primary(selection.fraction, offset: dividerOffset)
    let second = split.available - first
    let primaryWidth = paired && across ? first : size.width
    return layout {
      primaryPane(showSidebar: pinned || floating, canPin: canPin, canSplit: split.canSplit, leading: leading)
        .padding(.top, topInset)
        .environment(\.splitReader, paired)
        .environment(\.pageWidth, primaryWidth)
        .opacity(panes == .secondary ? 0 : 1)
        .accessibilityHidden(panes == .secondary)
        .allowsHitTesting(panes != .secondary)
        .frame(width: primaryWidth, height: paired && !across ? first : size.height)
        .simultaneousGesture(TapGesture().onEnded {
          if paired && selection.selectedBeside == true { selection.selectedBeside = false }
        })
        .accessibilityElement(children: .contain)
      if paired {
        if split.adjustable {
          divider(split).zIndex(1)
        } else {
          Color.clear.frame(width: across ? split.gap : nil, height: across ? nil : split.gap)
        }
      }
      if selection.beside != nil {
        let secondaryWidth = paired && across ? second : size.width
        let secondaryInset = paired && !across ? 0 : topInset
        secondary()
          .padding(.top, secondaryInset)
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
                .padding(.trailing, 12).padding(.top, secondaryInset + 6)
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

  private var sidebarShape: RoundedRectangle {
    RoundedRectangle(cornerRadius: workspace.sideToolbar ? HomeEdges.sidebar : 28, style: .continuous)
  }

  @ViewBuilder private func sidebar(floating: Bool, canSplit: Bool) -> some View {
    let list = navigation(floating: floating, canSplit: canSplit)
    Group {
      if floating {
        ViewThatFits(in: .vertical) {
          list.fixedSize(horizontal: false, vertical: true)
          ScrollView { list }
        }
      } else {
        PageScroll { list.padding(.vertical, 10) }
      }
    }
    .clipShape(sidebarShape).contentShape(sidebarShape)
    .mobileGlassSurface(in: sidebarShape)
    .padding(.horizontal, floating ? 0 : 8)
    .padding(.vertical, !floating && workspace.sideToolbar ? 10 : 0)
  }

  private func navigation(floating: Bool, canSplit: Bool) -> some View {
    let places = roots
    let websites = workspace.serviceList
    return VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 4) {
        Button(action: workspace.hosts) {
          sidebarHost.frame(minHeight: 44).contentShape(Rectangle())
        }.accessibilityLabel("Switch host")
          .accessibilityValue(workspace.profile.account + "@" + workspace.profile.host + ", " + workspace.state.label)
        if workspace.sideToolbar && !floating {
          IconButton(label: "Hide sidebar", symbol: "sidebar.left", circle: false) {
            selection.sidebarVisible = false
          }
        } else if floating {
          IconButton(label: "Hide sidebar", symbol: "xmark", circle: false, action: dismissSidebar)
        }
      }.padding(.leading, windowed ? 60 : 10).padding(.trailing, floating ? 0 : 10)
      Hairline().padding(.vertical, 6)
      Button {
        if workspace.sideToolbar, selection.beside == nil, let current = selection.primary,
          ["document", "folder"].contains(current.kind) {
          workspace.presentHome()
        } else {
          selection.select(.init(kind: "start", path: ""), beside: false)
        }
        dismissSidebar()
      } label: {
        sidebarLabel(workspace.sideToolbar ? "Home" : "Start", workspace.sideToolbar ? "house" : "safari", selected: selection.treeSelection == nil || workspace.showingHome)
      }
      if !workspace.sideToolbar && selection.treeSelection != nil {
        workspace.serverViewers(placement: .sidebar, beforeOpen: dismissSidebar)
      }
      if places.count > 1 { sectionTitle("Places") }
      ForEach(places, id: \.self) { root in
        PlaceRow(workspace: workspace, path: root, selected: workspace.showingHome ? nil : selection.markedFolder, roots: places) {
          workspace.dismissHome()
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
            .modifier(SidebarSelection(selected: isSelected(address)))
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
      if !workspace.sideToolbar || !floating {
        Hairline().padding(.vertical, 6)
        Button {
          dismissSidebar()
          workspace.settings()
        } label: {
          actionLabel("Settings", "gearshape")
        }
      }
    }.padding(.horizontal, 12).padding(.bottom, 12).padding(.top, floating ? 12 : 0)
  }

  @ViewBuilder private var sidebarHost: some View {
    if typeSize.isAccessibilitySize {
      StackedHostLabel(workspace: workspace).font(.callout.weight(.semibold))
    } else {
      HStack(spacing: 8) {
        if !windowed { RelayMark(size: 26).frame(width: 20) }
        VStack(alignment: .leading, spacing: 2) {
          Text(workspace.homeHost.replacingOccurrences(of: ".", with: ".\u{200B}"))
            .font(.callout.weight(.semibold)).lineLimit(2).truncationMode(.middle)
          HostStatusLine(workspace: workspace)
        }.frame(maxWidth: .infinity, alignment: .leading)
        Glyph("chevron.down").font(.system(size: 13, weight: .medium)).foregroundStyle(HouseColor.muted)
      }
    }
  }

  private func sectionTitle(_ title: String) -> some View {
    Text(title).secondaryText().padding(.leading, 10).padding(.top, 10)
      .accessibilityAddTraits(.isHeader)
  }

  private func actionLabel(_ name: String, _ symbol: String) -> some View {
    HStack(spacing: 8) {
      Glyph(symbol).font(.system(size: MobileMetrics.symbol)).frame(width: 20)
      Text(name)
    }.font(.subheadline).padding(.leading, 10)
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

  /// In the horizontal layout the sidebar control shares the page's own header.
  private var readerOwnsBar: Bool {
    ["document", "image", "folder", "service"].contains(selection.primary?.kind ?? "")
  }
  private func primaryPane(showSidebar: Bool, canPin: Bool, canSplit: Bool, leading: CGFloat) -> some View {
    func toggleSidebar() {
      focused = false
      if canPin { selection.sidebarVisible = !showSidebar }
      else { floatingSidebar = !showSidebar }
    }
    let page = primary().environment(\.padReader, true)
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
          }, focus: { focused.toggle() },
          leadingInset: readerOwnsBar && !workspace.sideToolbar ? MobileMetrics.target + leading : 0,
          canSplit: canSplit)
      )
      #if os(iOS)
      .toolbar {
        if #available(iOS 27.1, *), workspace.sideToolbar, !showSidebar, !workspace.searchingReader {
          ToolbarItem(placement: .topBarTrailing) {
            Button("Show sidebar", systemImage: "sidebar.left", action: toggleSidebar)
          }.axisBehavior(.verticalPreferred)
        }
      }
      #endif
    let sidebarButton = IconButton(label: showSidebar ? "Hide sidebar" : "Show sidebar",
                                   symbol: "sidebar.left", action: toggleSidebar).padding(.leading, leading)
    // The Start header grows with Dynamic Type. Readers reserve their own slot for the same button.
    return VStack(spacing: 0) {
      if !workspace.sideToolbar && !readerOwnsBar {
        HStack(spacing: 12) {
          sidebarButton
          if selection.primary == nil {
            if showSidebar {
              Text("Start").font(.title2.bold()).lineLimit(1)
                .accessibilityAddTraits(.isHeader).accessibilityIdentifier("start.title")
            } else {
              Button(action: workspace.hosts) {
                HStack(spacing: 6) {
                  RelayMark(size: 25)
                  Text(workspace.homeHost).font(.title3.bold()).lineLimit(1).truncationMode(.middle)
                  StatusMark(state: workspace.state)
                  Glyph("chevron.down").font(.caption.weight(.semibold))
                }.frame(minHeight: 44).contentShape(Rectangle())
              }.accessibilityLabel("Switch host")
                .accessibilityValue([workspace.profile.host, workspace.profile.account, workspace.state.label]
                  .joined(separator: ", "))
                .layoutPriority(1)
            }
            Spacer(minLength: 0)
            workspace.serverViewers()
          }
        }.padding(.horizontal, 12).frame(maxWidth: .infinity, alignment: .leading)
          .fixedSize(horizontal: false, vertical: true)
      }
      page.overlay(alignment: .topLeading) {
        if !workspace.sideToolbar && readerOwnsBar { sidebarButton.padding(.horizontal, 12) }
      }
    }
  }
}

private struct SidebarSelection: ViewModifier {
  let selected: Bool
  @Environment(\.dynamicTypeSize) private var typeSize

  func body(content: Content) -> some View {
    content.padding(.vertical, typeSize.isAccessibilitySize ? 6 : 0)
      .background(selected ? HouseColor.fill : Color.clear,
                  in: RoundedRectangle(cornerRadius: typeSize.isAccessibilitySize ? 16 : 22, style: .continuous))
      .animation(Motion.fade(Motion.state), value: selected)
      .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

private struct WebsiteRow: View {
  let address: ServiceAddress
  let title: String
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let stacked = typeSize >= .xxLarge
    let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
      : AnyLayout(HStackLayout(spacing: 8))
    HStack(spacing: 10) {
      LibraryIcon("globe", size: 19)
      layout {
        Text(title).font(.subheadline).lineLimit(stacked ? nil : 2)
        if !stacked { Spacer(minLength: 0) }
        Text(verbatim: ":" + String(address.port)).font(.caption.monospaced()).foregroundStyle(HouseColor.muted)
          .lineLimit(1).minimumScaleFactor(0.85).layoutPriority(1)
      }
    }.padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .multilineTextAlignment(.leading).contentShape(Rectangle())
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
        Text(workspace.profile.host).font(.subheadline).foregroundStyle(HouseColor.muted)
        MobileFieldRow("Port") {
          TextField(mobile: "Website port", text: $input, hint: "e.g. 6006").mobilePortField(.go)
            .focused($enteringPort).frame(minHeight: 48)
            .contentShape(Rectangle()).onTapGesture { enteringPort = true }
            .accessibilityLabel("Website port").onSubmit(submit)
          if !input.isEmpty {
            IconButton(label: "Clear port", symbol: "xmark.circle.fill", circle: false) {
              input = ""
              enteringPort = true
            }.foregroundStyle(HouseColor.muted)
          }
        }.padding(.leading, MobileMetrics.inset).padding(.trailing, 4)
          .mobileInputCard(focused: enteringPort)
        Text("Enter a port from 1 to 65535.").mobileFont(14)
          .foregroundStyle(!input.isEmpty && !valid ? HouseColor.failure : HouseColor.muted)
        MobilePrimaryButton(title: "Open", action: submit).disabled(!valid)
        if !websites.isEmpty {
          Text("Websites").secondaryText().padding(.top, 4)
          ForEach(websites, id: \.self) { address in
            Button { open(address) } label: {
              WebsiteRow(address: address, title: workspace.websiteTitle(address))
            }.buttonStyle(.plain)
          }
        }
      }.frame(maxWidth: 484).padding(20).frame(maxWidth: .infinity)
    }.scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively)
      .mobileWorkPane()
      .background(HouseColor.paper)
      .navigationTitle(mode == .beside ? "Open beside reader" : "Open a website")
      #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          MobileCancelButton(action: cancel)
        }
      }
      .onAppear { enteringPort = websites.isEmpty }
  }
}

@MainActor func sidebarLabel(_ name: String, _ icon: String, selected: Bool) -> some View {
  HStack(spacing: 8) {
    LibraryIcon(icon, size: 19, tint: icon == "safari" ? .primary : nil).frame(width: 20)
    Text(name)
  }
    .font(.subheadline).padding(.leading, 10)
    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    .contentShape(Rectangle())
    .modifier(SidebarSelection(selected: selected))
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
        path == workspace.homePath ? "Home folder" : (path as NSString).lastPathComponent,
        path == workspace.homePath && !workspace.sideToolbar ? "house" : "folder", selected: owner == path)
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
    let shortcutsOnly = workspace.serviceList.isEmpty && workspace.pinned.isEmpty
    return VStack(alignment: .leading, spacing: 22) {
      if let visit = workspace.visits.first {
        ReadingCard(
          visit: visit, home: workspace.homePath, kind: FileKind(visit.path, kinds: workspace.kinds),
          plugin: workspace.core.missingPlugin(
            page: visit.pageKind ?? "document", path: visit.path, host: workspace.profile)?.title
        ) { workspace.push(.recent(visit)) }
      }
      section(shortcutsOnly ? nil : "Websites", minimum: shortcutsOnly ? width / 3 : 180) {
        if shortcutsOnly { homeFolder }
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
          shortcut("Open a port", "") {
            Glyph("plus").font(.title3).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
          }
        }
      }
      if workspace.visits.count > 1 {
        recentFiles
      }
      if !shortcutsOnly {
        section("Places", minimum: 180) {
          homeFolder
          ForEach(workspace.pinned) { place in
            Button {
              workspace.choosePlace(place)
            } label: {
              let path = place.path as NSString
              shortcut(path.lastPathComponent, displayPath(path.deletingLastPathComponent, home: workspace.homePath)) {
                LibraryIcon(place.directory == true ? "folder" : "doc", size: 26)
              }
            }
          }
        }
      }
    }
  }

  // An eager grid keeps the cards in each row the same height when a filename wraps.
  private var recentFiles: some View {
    let visits = Array(workspace.visits.dropFirst().prefix(6))
    let columns = typeSize.isAccessibilitySize ? 1 : min(3, max(1, Int((width - 50) / 260)))
    return VStack(alignment: .leading, spacing: 8) {
      Text("Recent").font(.title3.weight(.semibold))
      Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 12) {
        ForEach(Array(stride(from: 0, to: visits.count, by: columns)), id: \.self) { start in
          GridRow {
            ForEach(0..<columns, id: \.self) { column in
              if start + column < visits.count {
                recentFile(visits[start + column])
              } else {
                Color.clear.gridCellUnsizedAxes(.vertical)
              }
            }
          }
        }
      }
    }
  }

  private func recentFile(_ visit: Visit) -> some View {
    Button {
      workspace.push(.recent(visit))
    } label: {
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: 10) {
          if workspace.thumbnailLimit > 0,
            let picture = facts[visit.path]?.image ?? thumbnails[visit.path] {
            Image(decorative: picture, scale: 1).resizable().scaledToFill()
              .frame(width: 32, height: 32).clipShape(RoundedRectangle(cornerRadius: 8))
          } else {
            LibraryIcon(workspace.kinds.facts(forName: visit.path).listGlyph, size: 26)
              .frame(width: 32)
          }
          VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: visit.title).font(.callout.weight(.semibold))
              .lineLimit(typeSize.isAccessibilitySize ? nil : 2).truncationMode(.middle)
              .fixedSize(horizontal: false, vertical: true)
            FileLocation(visit, home: workspace.homePath).font(.footnote).foregroundStyle(HouseColor.muted)
          }
        }
        Text(visit.date.formatted(.relative(presentation: .named))).secondaryText()
          .frame(maxHeight: .infinity, alignment: .bottom)
      }
      .multilineTextAlignment(.leading)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .padding(14).card(18).contentShape(Rectangle())
      .id(visit.path)
      .task(id: workspace.thumbnailLimit) {
        if imageFile(visit.path, kinds: workspace.kinds) {
          thumbnails[visit.path] = await smallImage(
            visit.path, visit.stamp, workspace.readerPort.value, workspace.thumbnailLimit)
        }
      }
    }
  }

  private var homeFolder: some View {
    Button {
      workspace.choosePlace(nil)
    } label: {
      shortcut("Home folder", "") { LibraryIcon("house", size: 26) }
    }
  }

  private func shortcut<Icon: View>(
    _ title: String, _ detail: String, @ViewBuilder icon: () -> Icon
  ) -> some View {
    HStack(spacing: 12) {
      icon().frame(width: 32)
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.callout.weight(.semibold)).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
        if !detail.isEmpty {
          Text(detail).font(.footnote).foregroundStyle(HouseColor.muted)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 1).truncationMode(.middle)
        }
      }
      Spacer(minLength: 0)
    }
    .multilineTextAlignment(.leading).padding(14)
    .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
    .card(20).contentShape(Rectangle())
  }

  private func section<Content: View>(
    _ title: String?, minimum: CGFloat, @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      if let title { Text(title).font(.title3.weight(.semibold)) }
      let column: GridItem.Size = typeSize.isAccessibilitySize
        ? .flexible() : .adaptive(minimum: min(minimum, max(120, width - 64)))
      LazyVGrid(columns: [GridItem(column, spacing: 14, alignment: .top)], spacing: 12, content: content)
    }
  }
}

private struct ContinueAction: View {
  var body: some View {
    HStack(spacing: 7) {
      Text("Continue")
      Glyph("arrow.forward").font(.callout.weight(.semibold))
    }
    .font(.callout.weight(.semibold)).padding(.horizontal, 18).frame(minHeight: 44)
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
        Text(visit.title).font(.subheadline.weight(.semibold)).lineLimit(1)
        if let heading = visit.position.heading {
          Text("· " + heading).secondaryText().lineLimit(1)
        }
        Spacer()
        ContinueAction()
      }.padding(8).padding(.leading, 8).card(24)
    }
  }
}
