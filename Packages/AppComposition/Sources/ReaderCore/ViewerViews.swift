import Composition
import SwiftUI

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
