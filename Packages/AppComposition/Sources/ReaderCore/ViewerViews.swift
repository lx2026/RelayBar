import Composition
import PreviewSupport
import SwiftUI

public extension KeyShortcut {
    var keyEquivalent: KeyEquivalent {
        switch key {
        case .character(let character): KeyEquivalent(character)
        case .space: .space
        case .return: .return
        case .escape: .escape
        case .delete: .delete
        case .forwardDelete: .deleteForward
        case .up: .upArrow
        case .down: .downArrow
        case .left: .leftArrow
        case .right: .rightArrow
        }
    }

    var eventModifiers: EventModifiers {
        var flags: EventModifiers = []
        if modifiers.contains(.command) { flags.insert(.command) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.control) { flags.insert(.control) }
        return flags
    }

    var keyboardShortcut: KeyboardShortcut {
        KeyboardShortcut(keyEquivalent, modifiers: eventModifiers)
    }
}

public extension View {
    /// Applies an optional `KeyShortcut` as a SwiftUI keyboard shortcut.
    @ViewBuilder func actionShortcut(_ shortcut: KeyShortcut?) -> some View {
        if let shortcut {
            keyboardShortcut(shortcut.keyboardShortcut)
        } else {
            self
        }
    }
}

public extension SearchMatching {
    /// Renders `text` with characters at `marks` strongly emphasized (and optionally tinted).
    static func emphasized(_ text: String, marks: Set<Int>, color: Color? = nil) -> AttributedString {
        var result = AttributedString()
        for (index, character) in text.enumerated() {
            var part = AttributedString(String(character))
            if marks.contains(index) {
                part[AttributeScopes.FoundationAttributes.InlinePresentationIntentAttribute.self] = .stronglyEmphasized
                if let color { part[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = color }
            }
            result.append(part)
        }
        return result
    }
}

/// The app's view of a viewer. Each app's plugin file contributes one per viewer it can draw; an `NSView` or `UIView`
/// appears only behind a representable in that file.
public struct ViewerViewContribution: Identifiable, PluginPart {
    public let id: ViewerID
    public let make: @MainActor @Sendable (any ViewerSession, ViewerChrome) -> AnyView
    public init(id: ViewerID, make: @escaping @MainActor @Sendable (any ViewerSession, ViewerChrome) -> AnyView) {
        self.id = id; self.make = make
    }
}

/// What the app tells a viewer's view about its surroundings.
public struct ViewerChrome {
    /// The details rail on the Mac, the outline column on iPad.
    public let showsRail: Bool
    /// The reader is on an iPad, and in Focus there.
    public let pad: Bool
    public let focused: Bool
    /// Tells the content swap the view has drawn.
    public let ready: @MainActor () -> Void
    public init(showsRail: Bool, pad: Bool = false, focused: Bool = false, ready: @escaping @MainActor () -> Void = {}) {
        self.showsRail = showsRail; self.pad = pad; self.focused = focused; self.ready = ready
    }
}
