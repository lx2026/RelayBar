import AppKit

/// Remembers that someone was working in a text control. If that control then loses the focus without a
/// click in the window or a key that leaves it, the next keystroke was still meant for it, so it must not
/// run a single-key shortcut such as Delete.
public struct TypingGuard: Equatable, Sendable {
  /// The text control that was being typed in.
  public enum Field: Equatable, Sendable {
    case search
    case quickOpen
    case find
    /// The library search's results list. It takes every key typed in it, so none runs a shortcut.
    case results
    /// A comment editor: Return and Enter add a line and Tab a tab, so only Escape leaves it.
    case comment
    case other
  }

  /// What to do with a keystroke.
  public enum Outcome: Equatable, Sendable {
    /// Handle the key as usual.
    case pass
    /// Drop the key. `refocusSearch` is true when the control that lost the focus was the search field or its
    /// results list.
    case swallow(refocusSearch: Bool)
  }

  /// Names the library search field, so typing in it can be told from typing in any other text control.
  public static let searchFieldIdentifier = NSUserInterfaceItemIdentifier("ReaderPromptSearch")
  public static let quickOpenIdentifier = NSUserInterfaceItemIdentifier("ReaderQuickOpen")
  public static let findFieldIdentifier = NSUserInterfaceItemIdentifier("ReaderDocumentFind")
  /// Names the library search's results list.
  public static let searchResultsIdentifier = NSUserInterfaceItemIdentifier("ReaderSearchResults")
  /// Names the comment editor's text view.
  public static let commentFieldIdentifier = NSUserInterfaceItemIdentifier("ReaderCommentField")
  private static let tab: UInt16 = 48
  /// Return, keypad Enter and Escape end editing in an ordinary field. The search field keeps the focus.
  private static let endingKeys: Set<UInt16> = [36, 76, 53]
  private static let escape: UInt16 = 53
  private var typingIn: Field?

  public init() {}

  /// A pointer press in the window: the person chose where the focus goes.
  public mutating func pointerDown() {
    typingIn = nil
  }

  /// Records a keystroke. `focused` is the text control being edited when the key arrives, if any, and
  /// `wouldAct` says whether the key would run a shortcut on the selection.
  ///
  /// Every key that arrives while a text control has the focus, including editing commands such as
  /// Command-A and Command-V, keeps the guard on. Only Tab, or Return, Enter or Escape in a field other
  /// than search, releases it, because those are how someone leaves a field from the keyboard. In a comment
  /// editor only Escape does: Return and Enter start a new line there and Tab types a tab.
  public mutating func key(code: UInt16, focused: Field?, wouldAct: Bool) -> Outcome {
    if let focused {
      let leaves: Bool
      switch focused {
      case .comment: leaves = code == Self.escape
      case .quickOpen: leaves = false
      case .find, .search, .results: leaves = code == Self.tab
      case .other: leaves = code == Self.tab || Self.endingKeys.contains(code)
      }
      typingIn = leaves ? nil : focused
      return .pass
    }
    guard let typingIn, wouldAct else { return .pass }
    return .swallow(refocusSearch: typingIn == .search || typingIn == .results)
  }

  /// True when the responder is a text control being edited: an editable text view, which includes a field
  /// editor, or a text field.
  @MainActor public static func isEditingText(_ responder: NSResponder?) -> Bool {
    (responder as? NSTextView)?.isEditable == true || responder is NSTextField
  }

  /// The text control being edited, or the results list, if either has the focus. A field editor stands for the
  /// field it edits.
  @MainActor public static func field(for responder: NSResponder?) -> Field? {
    if (responder as? NSView)?.identifier == searchResultsIdentifier { return .results }
    guard isEditingText(responder) else { return nil }
    let editor = responder as? NSTextView
    let edited = editor?.isFieldEditor == true ? editor?.delegate as? NSView : nil
    let control = edited ?? responder as? NSView
    if control?.identifier == quickOpenIdentifier { return .quickOpen }
    if control?.identifier == findFieldIdentifier { return .find }
    if control?.identifier == commentFieldIdentifier { return .comment }
    return control?.identifier == searchFieldIdentifier ? .search : .other
  }
}
