import AppKit

/// Letters typed after a command asked for a field and before that field has the focus. ⌘F in the full-screen
/// viewer leaves full screen and shows the find bar; its field takes the focus only once it is drawn, and letters
/// typed meanwhile would go to the document and be lost. While held, they are kept and put into the field the moment
/// it has the focus. A command key or Escape ends the hold; letters still held after `limit` go into the field if it is
/// drawn, focusing it, and otherwise on as typed.
@MainActor
public final class FieldTypeAhead {
  public let field: NSUserInterfaceItemIdentifier
  public var limit: TimeInterval = 1.5
  private weak var window: NSWindow?
  private var held: [NSEvent] = []
  private var monitor: Any?
  private var timer: Timer?
  private var deadline = Date.distantPast

  public init(field: NSUserInterfaceItemIdentifier) { self.field = field }

  /// Holding letters for the field.
  public var isHolding: Bool { window != nil }

  /// Starts holding letters typed in `window` until the field has the focus; nothing when it has it already.
  public func begin(in window: NSWindow?) {
    guard let window, !fieldFocused(in: window) else { return }
    end()
    self.window = window
    deadline = Date().addingTimeInterval(limit)
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self else { return event }
      return take(event)
    }
    timer = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.tick() }
    }
  }

  /// A key typed while holding: kept, or let through.
  func take(_ event: NSEvent) -> NSEvent? {
    guard let window, event.type == .keyDown, event.window === window || event.windowNumber == window.windowNumber else {
      return event
    }
    if fieldFocused(in: window) { release(); return event }
    if Date() > deadline { release(); return event }
    let modifiers = event.modifierFlags.intersection([.command, .control, .option])
    guard modifiers.isEmpty, let characters = event.characters, !characters.isEmpty,
          characters.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && $0.value < 0xF700 })
    else {
      // A command, Escape, Return or an arrow: what was held goes on first, as typed, then this key.
      release()
      return event
    }
    held.append(event)
    return nil
  }

  /// Puts held letters into the field once it has the focus; past the limit they go on as typed.
  func tick() {
    guard let window else { return end() }
    if fieldFocused(in: window) || Date() > deadline { release() }
  }

  private func release() {
    guard let window else { return end() }
    // A field already drawn takes the letters even when the page took the focus back, as it does while the viewer
    // leaves full screen; posted on, they would go to the page and be lost.
    if !fieldFocused(in: window), let drawn = drawnField(in: window.contentView) { window.makeFirstResponder(drawn) }
    let events = held
    held = []
    if fieldFocused(in: window), let editor = window.firstResponder as? NSTextView {
      for event in events { editor.insertText(event.characters ?? "", replacementRange: editor.selectedRange()) }
      end()
    } else {
      end()
      for event in events { NSApp?.postEvent(event, atStart: false) }
    }
  }

  private func end() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    timer?.invalidate()
    timer = nil
    window = nil
  }

  private func drawnField(in view: NSView?) -> NSView? {
    guard let view, !view.isHidden else { return nil }
    if view is NSTextField, view.identifier == field { return view }
    return view.subviews.lazy.compactMap { self.drawnField(in: $0) }.first
  }

  private func fieldFocused(in window: NSWindow) -> Bool {
    guard let editor = window.firstResponder as? NSTextView, editor.isFieldEditor,
          let control = editor.delegate as? NSView else { return false }
    return control.identifier == field
  }
}
