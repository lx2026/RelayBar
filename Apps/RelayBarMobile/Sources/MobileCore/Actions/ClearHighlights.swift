import Composition
import Foundation
import ReaderCore

/// Clears the highlights a library search left in the document on show.
@MainActor public protocol HighlightClearing {
  func offersClear(_ context: FileActionContext) -> Bool
  func clear(_ context: FileActionContext)
}

extension MobileActions {
  /// Clear search highlights, in the reader's More menu while a search's highlights are on the document.
  package static let clearHighlights = FileActionContribution(
    id: "clear-highlights", placements: [.viewerMenu(order: 1, separatorBefore: false)],
    title: { _ in "Clear search highlights" },
    isVisible: { context in context.service(HighlightClearing.self)?.offersClear(context) ?? false },
    act: { context in context.service(HighlightClearing.self)?.clear(context) })
}

extension Plugin {
  package static let clearHighlights = Plugin.actions("clear-highlights", MobileActions.clearHighlights)
}
