import PreviewSupport
import HouseStyle
import MobileCore
import ReaderCore
import SwiftUI

/// A full page and its floating controls move together when the fold changes.
/// Split pages already have separate frames and keep them when the fold is outside the page.
private struct WorkPane: ViewModifier {
  @Environment(\.mobileRailOnLeft) private var railOnLeft

  func body(content: Content) -> some View {
    GeometryReader { area in
      let pane = MobilePanes(size: area.size, division: area.activeDivision, preferLeft: railOnLeft).controls
      content.environment(\.pageWidth, pane.width).inMobilePane(pane)
    }
  }
}

extension View {
  func mobileWorkPane() -> some View { modifier(WorkPane()) }

  /// Use the system scroll-edge treatment where the address bar floats over the page.
  func mobileBottomBar<Bar: View>(@ViewBuilder content: () -> Bar) -> some View {
    #if os(iOS)
      safeAreaBar(edge: .bottom, spacing: 0, content: content)
    #else
      safeAreaInset(edge: .bottom, spacing: 0, content: content)
    #endif
  }

  func mobileGlassSurface(in shape: some Shape, interactive: Bool = false) -> some View {
    modifier(MobileGlassSurface(shape: shape, interactive: interactive))
  }

  func card(_ radius: CGFloat = MobileMetrics.card) -> some View { mobileCard(radius) }
  func mobileInputCard(focused: Bool) -> some View {
    frame(minHeight: MobileMetrics.row).mobileCard()
      .overlay {
        RoundedRectangle(cornerRadius: MobileMetrics.card, style: .continuous)
          .strokeBorder(MobileAccent.link.opacity(focused ? 0.85 : 0), lineWidth: 1.5)
          .allowsHitTesting(false).animation(Motion.fade(), value: focused)
      }
  }

  func secondaryText() -> some View { font(.footnote).foregroundStyle(HouseColor.muted) }
  func mobileField() -> some View {
    #if os(iOS)
      self.textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.go)
    #else
      self
    #endif
  }
}

/// Related controls share one glass rendering pass. Leave the reading surface and file cards opaque.
struct MobileGlassGroup<Content: View>: View {
  var spacing: CGFloat = 4
  @ViewBuilder var content: Content
  var body: some View {
    #if os(iOS)
      GlassEffectContainer(spacing: spacing) { content }
    #else
      content
    #endif
  }
}

private struct MobileGlassSurface<S: Shape>: ViewModifier {
  let shape: S
  let interactive: Bool
  @Environment(\.accessibilityReduceTransparency) private var opaque
  @Environment(\.renderingGallery) private var snapshot

  func body(content: Content) -> some View {
    #if os(iOS)
      if !snapshot && !opaque {
        content.glassEffect(.regular.interactive(interactive && !Motion.reducesMotion), in: shape)
      } else {
        solid(content)
      }
    #else
      solid(content)
    #endif
  }

  private func solid(_ content: Content) -> some View {
    content.background(HouseColor.card, in: shape)
      .overlay { shape.stroke(HouseColor.line).allowsHitTesting(false) }
  }
}

/// A dismissal with no pending changes. A draft or session has its own exit.
struct MobileClose: ViewModifier {
  let label: String
  let action: () -> Void

  func body(content: Content) -> some View {
    content.toolbar {
      ToolbarItem(placement: .cancellationAction) {
        #if os(iOS)
        Button(role: .close, action: action).accessibilityLabel(label).tint(HouseColor.ink)
          .keyboardShortcut(.cancelAction)
        #else
        Button("Done", action: action)
        #endif
      }
    }
  }
}

struct Glyph: View {
  let name: String
  init(_ name: String) { self.name = name }
  var body: some View { Image(systemName: name).accessibilityHidden(true) }
}
struct IconButton: View {
  let label: String
  let symbol: String
  var circle = true
  let action: () -> Void
  var body: some View {
    let button = Button(action: action) {
      Glyph(symbol).font(.system(size: MobileMetrics.symbol, weight: .medium)).mobileControlTarget()
        .contentTransition(.opacity).animation(Motion.fade(Motion.state), value: symbol)
    }.buttonStyle(.plain).accessibilityLabel(label)
    if circle { button.mobileGlassSurface(in: Circle(), interactive: true) }
    else { button }
  }
}
struct StatusMark: View {
  let state: HostState
  var body: some View {
    Group {
      switch state {
      case .connected: Circle().fill(HouseColor.running)
      case .connecting:
        ProgressArc(color: HouseColor.retrying)
      case .failed: Glyph("exclamationmark.triangle.fill").foregroundStyle(HouseColor.failure)
      case .idle: Circle().strokeBorder(HouseColor.faint, lineWidth: 1.6)
      }
    }.frame(width: 12, height: 12).accessibilityLabel(state.label)
      .animation(Motion.fade(Motion.state), value: state)
  }
}
struct LocationBar: View {
  @Environment(\.dynamicTypeSize) private var typeSize
  let host: String
  let location: String
  let state: HostState
  var back: (() -> Void)?
  let go: () -> Void
  var body: some View {
    MobileGlassGroup {
      HStack(spacing: 8) {
        if let back { IconButton(label: "Back", symbol: "chevron.left", action: back) }
        Button(action: go) {
          HStack(spacing: 10) {
            StatusMark(state: state)
            let address = Text(host).mobileFont(15, .semibold).truncationMode(.middle)
            let path = Text(state == .connected ? location : state.label)
              .mobileFont(15).truncationMode(.head)
              .foregroundStyle(state == .connected ? HouseColor.ink : HouseColor.warning)
            ViewThatFits(in: .horizontal) {
              if !typeSize.isAccessibilitySize {
                HStack(spacing: 8) {
                  address
                  Divider().frame(height: 18)
                  path
                }.fixedSize(horizontal: true, vertical: false)
              }
              VStack(alignment: .leading, spacing: 1) {
                address
                path
              }.padding(.vertical, 6)
            }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
          }
          .padding(.horizontal, 16).frame(minHeight: 46).contentShape(Capsule())
        }.buttonStyle(.plain).mobileGlassSurface(in: Capsule(), interactive: true)
          .accessibilityLabel("Search, \(host), \(location), \(state.label)")
      }
    }.padding(.horizontal, 14).padding(.vertical, 5)
  }
}
func searchEmphasis(_ title: String, query: String, prepared: SearchMatching.Candidate? = nil) -> AttributedString {
  guard let query = SearchMatching.Query(query) else { return AttributedString(title) }
  let offsets = prepared?.emphasis(query, inName: true) ?? SearchMatching.emphasis(query, in: title)
  return SearchMatching.emphasized(title, marks: offsets, color: MobileAccent.link)
}

func searchTitle(_ title: String, query: String, prepared: SearchMatching.Candidate? = nil) -> some View {
  Text(searchEmphasis(title, query: query, prepared: prepared)).accessibilityLabel(Text(verbatim: title))
}

struct FileLine: View {
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.prefersSideToolbar) private var sideToolbar
  let icon: String
  let title: String
  let subtitle: String
  var time: String? = nil
  var changed = false
  var searchQuery: String? = nil
  var chevron = false
  var rule = true
  var image: CGImage? = nil
  var onHome = false
  var inExpandedList = false
  var location: FileLocation?
  let action: () -> Void
  private var subtitleLines: Int? {
    if typeSize.isAccessibilitySize { return nil }
    if onHome { return 1 }
    return inExpandedList ? 2 : nil
  }

  var body: some View {
    VStack(spacing: 0) {
      Button(action: action) {
        HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: 12) {
          ZStack {
            // A thumbnail fades in as it arrives (Task 119).
            if let image {
              Image(decorative: image, scale: 1).resizable().scaledToFill()
                .background(HouseColor.fill).transition(Motion.appearing)
            } else if onHome {
              LibraryIcon(icon, size: 24).transition(Motion.appearing)
            } else {
              LibraryIcon(icon, size: 28).foregroundStyle(HouseColor.muted).transition(Motion.appearing)
            }
          }.frame(width: 40, height: 40)
            .background(onHome && !chevron ? HouseColor.fill : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: sideToolbar && onHome ? HomeEdges.icon : 11,
                                        style: sideToolbar && onHome ? .continuous : .circular))
          VStack(alignment: .leading, spacing: onHome ? 4 : 1) {
            searchTitle(title, query: searchQuery ?? "").font(.callout.weight(.medium))
              .lineLimit(onHome && !typeSize.isAccessibilitySize ? 2 : nil)
              .truncationMode(onHome ? .middle : .tail)
              .fixedSize(horizontal: false, vertical: true)
            if let location {
              location.secondaryText()
            } else if !subtitle.isEmpty {
              searchTitle(subtitle, query: searchQuery ?? "").secondaryText()
                .lineLimit(subtitleLines)
                .truncationMode(onHome ? .head : .tail)
            }
            if typeSize.isAccessibilitySize, let time { Text(time).secondaryText() }
          }.padding(.vertical, onHome ? 10 : (inExpandedList || searchQuery != nil ? 7 : 0))
            .multilineTextAlignment(.leading)
          Spacer(minLength: onHome ? 0 : 4)
          if !typeSize.isAccessibilitySize, let time {
            Text(time).secondaryText().monospacedDigit().fixedSize(horizontal: onHome, vertical: false)
          }
          if changed {
            Circle().fill(MobileAccent.link).frame(width: 8, height: 8).accessibilityLabel(
              "Changed since you read it")
          }
          if chevron { Glyph("chevron.right").font(.caption).foregroundStyle(HouseColor.faint) }
        }.frame(minHeight: onHome && !chevron ? 64 : 54).contentShape(Rectangle())
      }.buttonStyle(.plain)
      if rule { Hairline().padding(.leading, 52) }
    }
  }
}

extension EnvironmentValues {
  @Entry var renderingGallery = false
}

/// ImageRenderer draws SwiftUI primitives. A native scroll viewport needs a window,
/// so use its content at the same proposed width for the off-screen portrait.
struct PageScroll<Content: View>: View {
  @Environment(\.renderingGallery) var snapshot
  @ViewBuilder var content: Content
  var body: some View {
    if snapshot {
      GeometryReader { proxy in
        content.frame(width: proxy.size.width, alignment: .topLeading).fixedSize(
          horizontal: false, vertical: true)
      }.clipped()
    } else {
      ScrollView { content }
    }
  }
}

/// Keep the panel attached to the lower edge while the keyboard changes its available height.
extension View {
  func bottomPanel<Panel: View>(
    shown: Bool, fraction: CGFloat, @ViewBuilder content: @escaping () -> Panel
  ) -> some View {
    self.disabled(shown).accessibilityHidden(shown).overlay {
      GeometryReader { proxy in
        ZStack(alignment: .bottom) {
          if shown {
            Color.black.opacity(0.22).ignoresSafeArea().transition(Motion.appearing)
            content()
              .frame(maxWidth: .infinity)
              .frame(height: proxy.size.height * fraction)
              .background(HouseColor.panel)
              .clipShape(UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22))
              .background(alignment: .bottom) {
                HouseColor.panel.frame(height: 1).ignoresSafeArea(edges: .bottom)
              }
              .accessibilityAddTraits(.isModal)
              .transition(Motion.reducesMotion ? Motion.appearing : .move(edge: .bottom))
              .zIndex(1)
          }
        }
        .animation(Motion.movement(), value: shown)
      }
      .allowsHitTesting(shown)
    }
  }
}
