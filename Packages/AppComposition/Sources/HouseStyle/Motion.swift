import Foundation
import Observation
import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif
import QuartzCore

/// How RelayBar and the mobile app move from one state to the next (Task 119): one set of timings, one reading of
/// Reduce Motion, for SwiftUI, AppKit, UIKit and the document page.
///
/// What arrives eases out, what leaves eases in, what moves eases both ways. There are no springs, no bounce and no
/// overshoot. With Reduce Motion fades stay and nothing slides, rises or scrolls by itself; with motion off (tests and
/// the interface check's copy) nothing animates at all.
public enum Motion {
    /// A small change of state: selection, hover, a switch, a chevron turning.
    public static let state: TimeInterval = 0.12
    /// Content replacing content, or something appearing.
    public static let content: TimeInterval = 0.18
    /// A part that takes or gives up space.
    public static let space: TimeInterval = 0.24
    /// How long a load may take before its spinner shows. A quicker load never shows one.
    public static let spinnerDelay: TimeInterval = 0.3
    /// Waits out a spinner's wait of the given length. Tests replace it to decide when the wait ends.
    @MainActor public static var spinnerWait: @Sendable (TimeInterval) async throws -> Void = {
        try await Task.sleep(for: .seconds($0))
    }
    /// How far a floating part rises as it arrives, in points.
    public static let rise: CGFloat = 6

    /// Where the apps take their motion from.
    public enum Setting: String, Sendable {
        /// The system's Reduce Motion decides.
        case system
        /// As with Reduce Motion: fades only.
        case reduced
        /// Every movement, whatever the system says.
        case full
        /// Nothing animates: for picture tests and the interface check's copy of the app.
        case off
    }

    /// The one switch. `RELAYBAR_MOTION=off|reduced|full` in the environment sets it at launch; tests set it directly.
    @MainActor public static var setting: Setting {
        get { preferences.setting }
        set {
            guard newValue != preferences.setting else { return }
            preferences.setting = newValue
            NotificationCenter.default.post(name: didChangeNotification, object: nil)
        }
    }

    // SwiftUI tracks reads inside its body. WebKit and AppKit use the notification.
    @MainActor @Observable fileprivate final class Preferences {
        var setting = Setting(rawValue: ProcessInfo.processInfo.environment["RELAYBAR_MOTION"] ?? "") ?? .system
        var systemRevision = 0
    }
    @MainActor private static let preferences = Preferences()

    /// Posted on the main thread when Reduce Motion or `setting` changes, for anything that keeps its own copy, such as
    /// a document page.
    public static let didChangeNotification = Notification.Name("MotionDidChange")

    /// Nothing animates.
    @MainActor public static var isOff: Bool { setting == .off }

    /// Movement is left out: Reduce Motion is on, `setting` asks for fades only, or motion is off.
    @MainActor public static var reducesMotion: Bool {
        switch setting {
        case .off, .reduced: return true
        case .full: return false
        case .system: return systemReducesMotion
        }
    }

    /// The system's Reduce Motion: the only place the apps read it.
    @MainActor public static var systemReducesMotion: Bool {
        observeSystem()
        _ = preferences.systemRevision
        #if os(macOS)
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #elseif os(iOS)
        return UIAccessibility.isReduceMotionEnabled
        #else
        return false
        #endif
    }

    @MainActor private static var observing: NSObjectProtocol?
    @MainActor private static func observeSystem() {
        guard observing == nil else { return }
        #if os(macOS)
        observing = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { systemChanged() }
        }
        #elseif os(iOS)
        observing = NotificationCenter.default.addObserver(
            forName: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { systemChanged() }
        }
        #endif
    }

    @MainActor private static func systemChanged() {
        preferences.systemRevision &+= 1
        NotificationCenter.default.post(name: didChangeNotification, object: nil)
    }

    /// Which way a change goes, and so its easing.
    public enum Direction: Sendable {
        /// Something arriving: eases out.
        case arrive
        /// Something leaving: eases in.
        case leave
        /// Something moving or changing in place: eases both ways.
        case move
    }

    /// The control points of each easing, shared by SwiftUI, Core Animation and the page.
    static func curve(_ direction: Direction) -> (Double, Double, Double, Double) {
        switch direction {
        case .arrive: return (0, 0, 0.58, 1)
        case .leave: return (0.42, 0, 1, 1)
        case .move: return (0.3, 0, 0.2, 1)
        }
    }

    // MARK: SwiftUI

    /// A change of opacity or colour: kept with Reduce Motion, nil with motion off.
    @MainActor public static func fade(_ duration: TimeInterval = content, _ direction: Direction = .move) -> Animation? {
        isOff ? nil : animation(duration, direction)
    }

    /// A change of place or size: nil with Reduce Motion or motion off, so the change is immediate.
    @MainActor public static func movement(_ duration: TimeInterval = space, _ direction: Direction = .move) -> Animation? {
        reducesMotion ? nil : animation(duration, direction)
    }

    static func animation(_ duration: TimeInterval, _ direction: Direction) -> Animation {
        let (a, b, c, d) = curve(direction)
        return .timingCurve(a, b, c, d, duration: duration)
    }

    /// Runs `change` with a fade, or plainly with motion off.
    @MainActor public static func withFade<Result>(_ duration: TimeInterval = content, _ direction: Direction = .move,
                                                   _ change: () throws -> Result) rethrows -> Result {
        try withAnimation(fade(duration, direction), change)
    }

    /// Runs `change` with movement, or plainly with Reduce Motion or motion off.
    @MainActor public static func withMovement<Result>(_ duration: TimeInterval = space, _ direction: Direction = .move,
                                                       _ change: () throws -> Result) rethrows -> Result {
        try withAnimation(movement(duration, direction), change)
    }

    /// A part that floats over the page, such as a notice: it fades in rising a little and fades out sinking a little.
    /// With Reduce Motion it only fades.
    @MainActor public static func floating(edge: Edge = .bottom) -> AnyTransition {
        let rise = reducesMotion ? 0 : Self.rise
        let offset = edge == .bottom ? rise : -rise
        return .asymmetric(
            insertion: AnyTransition.opacity.combined(with: .offset(y: offset))
                .animation(fade(content, .arrive)),
            removal: AnyTransition.opacity.combined(with: .offset(y: offset))
                .animation(fade(state, .leave)))
    }

    /// Content that appears or goes in place: a fade in eased out, or a quicker fade out eased in.
    @MainActor public static var appearing: AnyTransition {
        .asymmetric(insertion: AnyTransition.opacity.animation(fade(content, .arrive)),
                    removal: AnyTransition.opacity.animation(fade(state, .leave)))
    }

    // MARK: Core Animation

    /// The easing for an AppKit or UIKit animation.
    public static func timing(_ direction: Direction) -> CAMediaTimingFunction {
        let (a, b, c, d) = curve(direction)
        return CAMediaTimingFunction(controlPoints: Float(a), Float(b), Float(c), Float(d))
    }

    /// How long an AppKit or UIKit fade lasts: `duration`, or 0 with motion off.
    @MainActor public static func fadeDuration(_ duration: TimeInterval = content) -> TimeInterval { isOff ? 0 : duration }

    /// How long an AppKit or UIKit movement lasts: `duration`, or 0 with Reduce Motion or motion off.
    @MainActor public static func movementDuration(_ duration: TimeInterval = space) -> TimeInterval {
        reducesMotion ? 0 : duration
    }

    // MARK: The page

    /// Sets `window.readerMotion` in the world the reader's own page scripts run in: whether a scroll the reader makes
    /// is smooth, and how long a mark takes to fade. Evaluated after each page commits and whenever Reduce Motion
    /// changes; a script that runs before it reads the default, which moves nothing.
    @MainActor public static var pageScript: String {
        let smooth = !reducesMotion
        let fade = isOff ? 0 : Int((content * 1000).rounded())
        return "window.readerMotion={smooth:\(smooth),fade:\(fade)};true"
    }
}

public extension View {
    /// Only the artwork shrinks. The button's target and hover fill stay fixed.
    func iconPress(_ pressed: Bool) -> some View {
        scaleEffect(pressed && !Motion.reducesMotion ? 0.92 : 1)
            .animation(Motion.movement(Motion.state, .arrive), value: pressed)
    }
}

/// An open ring that turns while the tunnel connects; still under Reduce Motion (`Motion.reducesMotion`).
public struct ProgressArc: View {
    let color: Color
    @State private var isTurning = false

    public init(color: Color) { self.color = color }

    public var body: some View {
        Circle()
            .inset(by: 1)
            .trim(from: 0, to: 0.75)
            .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            // The gap faces the trailing side at rest.
            .rotationEffect(.degrees(45 + (isTurning ? 360 : 0)))
            .animation(
                isTurning ? .linear(duration: 1).repeatForever(autoreverses: false) : nil,
                value: isTurning
            )
            .frame(width: 10, height: 10)
            .onAppear { isTurning = !Motion.reducesMotion }
            .onReceive(NotificationCenter.default.publisher(for: Motion.didChangeNotification)) { _ in
                isTurning = !Motion.reducesMotion
            }
    }
}
