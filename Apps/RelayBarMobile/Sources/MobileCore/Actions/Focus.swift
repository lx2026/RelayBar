import Composition
import Foundation
import ReaderCore

/// Focus: the reader alone, without the folder beside it.
@MainActor public protocol Focusing {
  var isFocused: Bool { get }
  func toggleFocus()
}

extension Plugin {
  /// Focus or Leave Focus, at the end of the reader's bar.
  package static let focus = Plugin.actions("focus", FileActionContribution(
    id: "focus", placements: [.viewerBarEnd(order: 0)], needs: [.service(Focusing.self)],
    title: { context in context.service(Focusing.self)?.isFocused == true ? "Leave Focus" : "Focus" },
    symbol: { _ in "arrow.up.left.and.arrow.down.right" },
    act: { context in context.service(Focusing.self)?.toggleFocus() }))
}
