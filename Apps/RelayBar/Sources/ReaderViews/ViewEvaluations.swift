import Foundation

/// Counts how often the reader's main views work out what they draw: each view's body, and each AppKit-backed list's
/// update, says its name here. Nothing listens in the app; a test that measures redraws sets `observer`.
@MainActor enum ViewEvaluations {
  static var observer: ((String) -> Void)?
  static func note(_ name: String) { observer?(name) }
}
