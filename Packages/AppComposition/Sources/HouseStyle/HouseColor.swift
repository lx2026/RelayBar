import Observation
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

#if os(iOS)
/// A scene may draw a different host's appearance without changing the other scenes.
public extension EnvironmentValues {
    @Entry var hostHouseForm: HouseForm? = nil
}

private struct HostColor: ShapeStyle, Hashable {
    let token: HouseToken
    let fallback: HouseForm
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.token === rhs.token && lhs.fallback == rhs.fallback }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(token)); hasher.combine(fallback) }
    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        token.swiftUI[environment.hostHouseForm ?? fallback]!.resolve(in: environment)
    }
}
#endif

public extension HouseToken {
    /// The colour for SwiftUI. A view that reads it while drawing its body is drawn again when the form changes,
    /// keeping its state: Observation sees the read.
    var color: Color {
        HouseFormTracking.read()
        #if os(iOS)
        return Color(HostColor(token: self, fallback: HousePalette.form))
        #else
        return swiftUI[HousePalette.form]!
        #endif
    }
}

/// The house palette's tokens for SwiftUI.
public enum HouseColor {
    /// The app accent used for selections and plugin features.
    public static var accent: Color { .accentColor }
    public static var paper: Color { HousePalette.paper.color }
    public static var panel: Color { HousePalette.panel.color }
    public static var stage: Color { HousePalette.stage.color }
    public static var card: Color { HousePalette.card.color }
    public static var selected: Color { HousePalette.selected.color }
    public static var ink: Color { HousePalette.ink.color }
    public static var muted: Color { HousePalette.muted.color }
    public static var faint: Color { HousePalette.faint.color }
    public static var line: Color { HousePalette.line.color }
    public static var fill: Color { HousePalette.fill.color }
    public static var amber: Color { HousePalette.amber.color }
    public static var red: Color { HousePalette.red.color }
    public static var button: Color { HousePalette.button.color }
    public static var buttonText: Color { HousePalette.buttonText.color }
    public static var running: Color { HousePalette.running.color }
    public static var retrying: Color { HousePalette.retrying.color }
    public static var warning: Color { HousePalette.warning.color }
    public static var failure: Color { HousePalette.failure.color }
}

/// How SwiftUI learns that the form changed: every read of a token registers with Observation, which SwiftUI
/// tracks in every body it draws, and a change of form is a mutation it sees.
enum HouseFormTracking {
    static func read() {
        ObservedForm.shared.read()
    }

    @MainActor static func changed() {
        ObservedForm.shared.changed()
    }
}

/// Registers a read of the form with Observation, which SwiftUI tracks in every body it draws.
private final class ObservedForm: Observable, @unchecked Sendable {
    static let shared = ObservedForm()
    private let registrar = ObservationRegistrar()
    private var generation = 0

    func read() {
        registrar.access(self, keyPath: \.generation)
    }

    func changed() {
        registrar.withMutation(of: self, keyPath: \.generation) { generation += 1 }
    }
}

/// A hairline in the line colour where a `Divider` would go, with the divider's own size and direction.
public struct HouseDivider: View {
    public init() {}

    public var body: some View {
        Divider().hidden().overlay(HousePalette.line.color)
    }
}

/// A one-point rule in the line colour, horizontal by default or vertical when requested.
public struct Hairline: View {
    public var vertical: Bool
    public init(vertical: Bool = false) { self.vertical = vertical }

    public var body: some View {
        HouseColor.line.frame(width: vertical ? 1 : nil, height: vertical ? nil : 1).accessibilityHidden(true)
    }
}

/// Copies plain text to the platform's general pasteboard.
public enum HouseClipboard {
    @MainActor public static func copy(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}
