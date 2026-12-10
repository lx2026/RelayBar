import HouseStyle
import SwiftUI

/// "Page 3 of 12" at the bottom centre of a PDF's pages, the same in RelayBar and the mobile app: it shows when the
/// page on show changes, by a scroll, a find step or an outline row, and fades out 1.5 seconds after the last change.
/// A PDF of more than one page shows it once as it opens; a single page never does. It takes no clicks.
@MainActor public final class PageCapsule: ObservableObject {
  /// How long the capsule stays after the last change of page.
  public static let linger: Duration = .milliseconds(1500)

  /// The capsule's text while it is on show; nil once it has faded.
  @Published public private(set) var shown: String?
  /// The page on show in words, whether or not the capsule is: what VoiceOver reads as the pages' value.
  @Published public private(set) var value: String?
  private var page = 0
  private var count = 0
  private var hiding: Task<Void, Never>?
  private let wait: @Sendable (Duration) async throws -> Void

  /// `wait` is the clock the capsule fades by; tests pass their own.
  public init(wait: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
    self.wait = wait
  }

  public static func text(page: Int, of count: Int) -> String { "Page \(page + 1) of \(count)" }

  /// A document of `count` pages opens on `page` (from zero): the capsule shows once if it has more than one. The
  /// same file read again after it changed is not opened anew: `quietly` updates the count without showing it.
  public func open(page: Int, count: Int, quietly: Bool = false) {
    self.page = page
    self.count = count
    value = count > 0 ? Self.text(page: page, of: count) : nil
    if count > 1, !quietly { appear() } else if count <= 1 { hide() } else if shown != nil { shown = value }
  }

  /// The page on show is now `page`: the capsule shows if it changed.
  public func turn(to page: Int) {
    guard count > 1, page != self.page, page >= 0, page < count else { return }
    self.page = page
    value = Self.text(page: page, of: count)
    appear()
  }

  /// The document has gone.
  public func close() {
    count = 0
    value = nil
    hide()
  }

  private func appear() {
    shown = Self.text(page: page, of: count)
    hiding?.cancel()
    let wait = wait
    hiding = Task { [weak self] in
      do { try await wait(Self.linger) } catch { return }
      guard !Task.isCancelled else { return }
      self?.shown = nil
    }
  }

  private func hide() {
    hiding?.cancel()
    hiding = nil
    shown = nil
  }
}

/// The capsule over the bottom of the pages: the apps' secondary text on their card colour with its hairline, as the
/// mobile reader's "Saved copy" note is, fading with the small-state timing.
/// With Reduce Motion it fades as ever; with motion off it comes and goes at once.
public struct PageCapsuleView: View {
  @ObservedObject var capsule: PageCapsule
  let font: Font
  /// `font` is 13 points; the mobile app passes one that follows Dynamic Type, as its own secondary text does.
  public init(_ capsule: PageCapsule, font: Font = .system(size: 13)) { self.capsule = capsule; self.font = font }

  public var body: some View {
    ZStack {
      if let text = capsule.shown {
        Text(text)
          .font(font).monospacedDigit()
          .foregroundStyle(HouseColor.muted)
          .padding(.horizontal, 12).padding(.vertical, 6)
          .background(HouseColor.card, in: Capsule())
          .overlay { Capsule().strokeBorder(HouseColor.line, lineWidth: 1) }
          .padding(.bottom, 16)
          .transition(.opacity)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    .animation(Motion.fade(Motion.state), value: capsule.shown)
    .allowsHitTesting(false)
    // VoiceOver reads the page as the pages' own value; the capsule is only its picture.
    .accessibilityHidden(true)
  }
}
