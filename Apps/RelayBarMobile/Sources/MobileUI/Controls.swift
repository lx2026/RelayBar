import PreviewSupport
import HouseStyle
import MobileCore
import ReaderCore
import SwiftUI

enum MobileAccent {
  #if os(macOS)
    static let link = Color(
      nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return NSColor(
          srgbRed: dark ? 0.57 : 0.141, green: dark ? 0.72 : 0.337, blue: dark ? 0.98 : 0.651,
          alpha: 1)
      })
  #else
    static let link = Color(
      uiColor: UIColor { traits in
        let dark = traits.userInterfaceStyle == .dark
        return UIColor(
          red: dark ? 0.57 : 0.141, green: dark ? 0.72 : 0.337, blue: dark ? 0.98 : 0.651, alpha: 1)
      })
  #endif
}
extension View {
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

  func mobileControlTarget() -> some View {
    frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
  }

  func card(_ radius: CGFloat = 16) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    return background(HouseColor.card, in: shape)
      .overlay { shape.strokeBorder(HouseColor.line, lineWidth: 0.5).allowsHitTesting(false) }
  }
  func secondaryText() -> some View { mobileFont(13).foregroundStyle(HouseColor.muted) }
  func mobileField() -> some View {
    #if os(iOS)
      self.textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.go)
    #else
      self
    #endif
  }
  func hideNavigation() -> some View {
    #if os(iOS)
      self.toolbarVisibility(.hidden, for: .navigationBar)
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
      Glyph(symbol).frame(width: 44, height: 44).contentShape(Rectangle())
        .contentTransition(.opacity).animation(Motion.fade(Motion.state), value: symbol)
    }.buttonStyle(.plain).accessibilityLabel(label)
    if circle { button.mobileGlassSurface(in: Circle(), interactive: true) }
    else { button }
  }
}
struct MainButton: View {
  let title: String
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Text(title).mobileFont(17, .semibold).frame(maxWidth: .infinity, minHeight: 50)
        .foregroundStyle(HouseColor.buttonText).background(HouseColor.button, in: Capsule())
    }.buttonStyle(.plain)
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
          .accessibilityLabel("Open Location, \(host), \(location), \(state.label)")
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
  let icon: String
  let title: String
  let subtitle: String
  var time: String? = nil
  var changed = false
  var searchQuery: String? = nil
  var chevron = false
  var rule = true
  var image: CGImage? = nil
  let action: () -> Void
  var body: some View {
    VStack(spacing: 0) {
      Button(action: action) {
        HStack(spacing: 12) {
          ZStack {
            // A thumbnail fades in as it arrives (Task 119).
            if let image {
              Image(decorative: image, scale: 1).resizable().scaledToFill()
                .background(HouseColor.fill).transition(Motion.appearing)
            } else {
              LibraryIcon(icon, size: 28).foregroundStyle(HouseColor.muted).transition(Motion.appearing)
            }
          }.frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 10))
          VStack(alignment: .leading, spacing: 1) {
            searchTitle(title, query: searchQuery ?? "").mobileFont(16, .medium)
            if !subtitle.isEmpty { searchTitle(subtitle, query: searchQuery ?? "").secondaryText() }
            if typeSize.isAccessibilitySize, let time { Text(time).secondaryText() }
          }.padding(.vertical, searchQuery == nil ? 0 : 7).multilineTextAlignment(.leading)
          Spacer(minLength: 4)
          if !typeSize.isAccessibilitySize, let time {
            Text(time).secondaryText().monospacedDigit()
          }
          if changed {
            Circle().fill(MobileAccent.link).frame(width: 8, height: 8).accessibilityLabel(
              "Changed since you read it")
          }
          if chevron { Glyph("chevron.right").font(.caption).foregroundStyle(HouseColor.faint) }
        }.frame(minHeight: 54).contentShape(Rectangle())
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

/// Anchor the form to the top of its pane. A keyboard appearing or disappearing
/// can shorten the scrolling area without moving the field under a finger.
extension View {
  func entryPanel<Panel: View>(
    shown: Bool, height: CGFloat, cancel: @escaping () -> Void, @ViewBuilder panel: @escaping () -> Panel
  ) -> some View {
    self.disabled(shown).allowsHitTesting(!shown).accessibilityHidden(shown).overlay {
      if shown {
        GeometryReader { geometry in
          let pane = ConnectionLayout(size: geometry.size, division: geometry.activeDivision,
                                      first: false, accessible: false).form
          let width = min(520, max(0, pane.width - 24))
          let available = max(0, pane.height - 24)
          let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
          Color.black.opacity(0.4).ignoresSafeArea().accessibilityHidden(true)
          panel()
            .frame(width: width, height: min(height, available))
            .background(HouseColor.panel)
            .clipShape(shape)
            .overlay { shape.strokeBorder(HouseColor.line).allowsHitTesting(false) }
            .shadow(color: .black.opacity(0.14), radius: 16, y: 6)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape, cancel)
            .offset(x: pane.midX - width / 2, y: pane.minY + 12)
        }.transition(Motion.appearing)
      }
    }.animation(Motion.fade(), value: shown)
  }
}
