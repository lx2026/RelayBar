import AppKit

/// The comment editor's text view. Return adds a line, Command-Return saves, Escape cancels, and Command-Z and
/// Shift-Command-Z undo and redo typing here before the app menu can treat them as Undo Trash.
public final class CommentTextView: NSTextView {
  public var onSave: (() -> Void)?
  public var onCancel: (() -> Void)?
  public var onFocus: ((Bool) -> Void)?
  private let ownUndo = UndoManager()

  public static func make() -> (scroll: NSScrollView, text: CommentTextView) {
    let scroll = NSScrollView()
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.drawsBackground = false
    scroll.borderType = .noBorder
    let text = CommentTextView(frame: .zero)
    text.identifier = TypingGuard.commentFieldIdentifier
    text.isRichText = false
    text.importsGraphics = false
    text.allowsUndo = true
    text.isAutomaticQuoteSubstitutionEnabled = false
    text.isAutomaticDashSubstitutionEnabled = false
    text.isAutomaticTextReplacementEnabled = false
    text.font = .systemFont(ofSize: 13)
    text.drawsBackground = false
    text.textContainerInset = NSSize(width: 4, height: 6)
    text.isVerticallyResizable = true
    text.isHorizontallyResizable = false
    text.autoresizingMask = [.width]
    text.textContainer?.widthTracksTextView = true
    text.minSize = NSSize(width: 0, height: 0)
    text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    text.setAccessibilityLabel("Comment")
    scroll.documentView = text
    return (scroll, text)
  }

  /// The editor keeps its own history, so undoing typing never reaches anything else the window could undo.
  public override var undoManager: UndoManager? { ownUndo }

  public override func performKeyEquivalent(with event: NSEvent) -> Bool {
    guard window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
    let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
    switch (event.charactersIgnoringModifiers?.lowercased(), modifiers) {
    case ("z", [.command]):
      if ownUndo.canUndo { ownUndo.undo() }
      return true
    case ("z", [.command, .shift]):
      if ownUndo.canRedo { ownUndo.redo() }
      return true
    default:
      if event.keyCode == 36 || event.keyCode == 76, modifiers == [.command] { onSave?(); return true }
      return super.performKeyEquivalent(with: event)
    }
  }

  public override func keyDown(with event: NSEvent) {
    let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
    if event.keyCode == 36 || event.keyCode == 76, modifiers == [.command] { onSave?(); return }
    super.keyDown(with: event)
  }

  public override func cancelOperation(_ sender: Any?) { onCancel?() }

  public override func becomeFirstResponder() -> Bool {
    let became = super.becomeFirstResponder()
    if became { onFocus?(true) }
    return became
  }

  public override func resignFirstResponder() -> Bool {
    let resigned = super.resignFirstResponder()
    if resigned { onFocus?(false) }
    return resigned
  }
}
