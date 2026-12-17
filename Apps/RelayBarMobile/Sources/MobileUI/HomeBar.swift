import HouseStyle
import SwiftUI

/// Keep a page alive underneath Home. Only the bar and the grabber take a drag.
struct HomeActions {
  let open, back, search: @MainActor () -> Void
  let searchLabel: String
  let showing: Bool
}

extension EnvironmentValues {
  @Entry var homeActions: HomeActions?
  @Entry var readingScroll: ReadingScroll?
}

enum HomeDrag {
  static func commits(_ translation: CGSize, predicted: CGSize, opening: Bool) -> Bool {
    let distance = translation.height * (opening ? -1 : 1)
    return distance > abs(translation.width)
      && (distance >= 72 || (distance >= 24 && predicted.height * (opening ? -1 : 1) >= 100))
  }
}

/// Ignore rubber-banding, small reversals and programmatic jumps (including restoring a file).
struct ReadingDirection {
  private var start: CGFloat?
  private var last: CGFloat?
  mutating func update(offset: CGFloat, dragging: Bool, collapsed: Bool) -> Bool {
    defer { last = dragging ? offset : nil }
    guard dragging else { start = nil; return collapsed }
    guard let last else { start = offset; return collapsed }
    if collapsed ? offset > last : offset < last { start = offset }
    if offset <= 2 { start = offset; return false }
    let delta = offset - (start ?? offset)
    return collapsed ? delta > -14 : delta >= 32
  }
}

@MainActor
final class ReadingScroll: ObservableObject {
  @Published private(set) var collapsed = false
  @Published var paper: Color?
  private var direction = ReadingDirection()

  func update(offset: CGFloat, dragging: Bool) {
    let next = direction.update(offset: offset, dragging: dragging, collapsed: collapsed)
    if next != collapsed { collapsed = next }
  }
}

struct HomeBar: View {
  let title: String?
  let actions: HomeActions
  let showNavigation: Bool
  var minimized = false
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
  @GestureState private var drag: CGFloat = 0

  private var small: Bool { title == nil || (minimized && !voiceOver && !switchControl) }

  var body: some View {
    HStack(spacing: 8) {
      if showNavigation {
        IconButton(label: "Back", symbol: "chevron.backward", action: actions.back)
      }
      Button(action: actions.open) {
        HStack(spacing: 10) {
          Glyph("house").font(.body.weight(.medium)).foregroundStyle(HouseColor.ink)
          if let title, !small {
            Text(verbatim: title).mobileFont(15, .semibold)
              .lineLimit(1).truncationMode(.middle)
              .frame(maxWidth: .infinity)
          }
          Glyph("chevron.up").font(.caption.weight(.bold)).foregroundStyle(HouseColor.muted)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 16)
        .frame(maxWidth: small ? nil : 410, minHeight: MobileMetrics.target)
        .contentShape(Capsule())
        .contentShape(.accessibility, Capsule())
      }
      .buttonStyle(.plain)
      .mobileGlassSurface(in: Capsule(), interactive: true)
      .accessibilityLabel("Open Home")
      .accessibilityValue(title ?? "")
      .accessibilityHint("Tap or swipe up to see places and recent files.")
      .accessibilityIdentifier("workspace.homeBar")
      .offset(y: Motion.reducesMotion ? 0 : drag)
      .simultaneousGesture(
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
          .updating($drag) { value, drag, _ in drag = max(-24, min(0, value.translation.height * 0.26)) }
          .onEnded { value in
            if HomeDrag.commits(value.translation, predicted: value.predictedEndTranslation, opening: true) {
              actions.open()
            }
          }
      )
      if showNavigation {
        IconButton(label: actions.searchLabel, symbol: "magnifyingglass", action: actions.search)
      }
    }
    // Keep the bar's accessibility bounds independent of a tappable parent pane.
    .accessibilityElement(children: .contain)
    .animation(Motion.movement(Motion.space), value: small)
  }
}

struct HomeCover: View {
  let workspace: HostWorkspace
  @GestureState private var drag: CGFloat = 0
  var body: some View {
    VStack(spacing: 0) {
      Button(action: workspace.dismissHome) {
        Capsule().fill(HouseColor.muted.opacity(0.55)).frame(width: 42, height: 5)
          .frame(width: 120, height: 44).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Return to previous page")
      .accessibilityIdentifier("workspace.dismissHome")
      .simultaneousGesture(
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
          .updating($drag) { value, drag, _ in drag = max(0, value.translation.height) }
          .onEnded { value in
            if HomeDrag.commits(value.translation, predicted: value.predictedEndTranslation, opening: false) {
              workspace.dismissHome()
            }
          }
      )
      workspace.home()
    }
    .mobileWorkPane()
    .background(HouseColor.paper.ignoresSafeArea())
    .offset(y: Motion.reducesMotion ? 0 : drag)
    .accessibilityAction(.escape, workspace.dismissHome)
    .accessibilityAddTraits(.isModal)
  }
}

#if os(iOS)
  import UIKit
  import WebKit

  /// Follow WebKit's pan without taking its delegate, competing with links or
  /// changing layout during a drag. Leave room to scroll the last line clear.
  @MainActor final class WebReadingPan: NSObject {
    private weak var scroll: UIScrollView?
    private weak var state: ReadingScroll?
    private var bottom: CGFloat = 0
    private var colorObservation: NSKeyValueObservation?

    func attach(_ web: WKWebView, state: ReadingScroll?, usePageColor: Bool = false) {
      let view = web.scrollView
      guard view !== scroll || self.state !== state else { return }
      detach()
      guard let state else { return }
      scroll = view
      self.state = state
      // Extend only the background behind the system status region, never HTML controls.
      if usePageColor {
        colorObservation = web.observe(\.underPageBackgroundColor, options: [.initial, .new]) { [weak self] page, _ in
          Task { @MainActor [weak self, weak page] in
            guard let self, let page, page.scrollView === self.scroll else { return }
            self.state?.paper = Color(uiColor: page.underPageBackgroundColor)
          }
        }
      } else {
        Task { @MainActor [weak self] in self?.state?.paper = nil }
      }
      bottom = view.contentInset.bottom
      view.contentInset.bottom = bottom + 74
      view.panGestureRecognizer.addTarget(self, action: #selector(changed(_:)))
    }

    func detach() {
      colorObservation = nil
      scroll?.panGestureRecognizer.removeTarget(self, action: #selector(changed(_:)))
      scroll?.contentInset.bottom = bottom
      scroll = nil
      state = nil
    }

    @objc private func changed(_ gesture: UIPanGestureRecognizer) {
      guard let scroll else { return }
      let insets = scroll.adjustedContentInset
      let maxOffset = max(0, scroll.contentSize.height + insets.top + insets.bottom - scroll.bounds.height)
      state?.update(offset: min(maxOffset, max(0, scroll.contentOffset.y + insets.top)),
                    dragging: gesture.state == .began || gesture.state == .changed)
    }
  }
#endif
