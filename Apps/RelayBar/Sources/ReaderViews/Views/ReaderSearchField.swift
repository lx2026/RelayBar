import AppKit
import SwiftUI
import ReaderKit

/// AppKit supplies only the editor. The glyph and clear button have their own layout slots.
struct ReaderSearchField: NSViewRepresentable {
  var placeholder: String
  var identifier: NSUserInterfaceItemIdentifier
  var value: String
  var focusRequest: Int
  var symbol = "magnifyingglass"
  var focusOnMount = false
  var restoreFocus = false
  var preserveActiveSelection = false
  var change: (String) -> Void
  var command: (Selector) -> Bool

  final class Controls: NSView {
    let glyph = NSImageView()
    let editor = NSTextField()
    let clear = NSButton()
    weak var previous: NSResponder?
    weak var previousWindow: NSWindow?
    var pendingFocus = false
    var restores = false
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      focusIfReady()
    }
    func focusIfReady() {
      guard pendingFocus, let window else { return }
      if restores {
        previousWindow = window
        if let text = window.firstResponder as? NSTextView, text.isFieldEditor {
          previous = text.delegate as? NSResponder
        } else { previous = window.firstResponder }
      }
      if window.makeFirstResponder(editor) { pendingFocus = false }
    }
  }

  @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
    var config: ReaderSearchField
    var request: Int
    weak var controls: Controls?
    init(_ config: ReaderSearchField) { self.config = config; request = config.focusRequest }
    func controlTextDidChange(_ notification: Notification) {
      if let field = notification.object as? NSTextField { config.change(field.stringValue) }
    }
    @objc func clearText() {
      controls?.editor.stringValue = ""
      config.change("")
      if let view = controls { view.window?.makeFirstResponder(view.editor) }
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
      if selector == #selector(NSResponder.cancelOperation(_:)), config.identifier == TypingGuard.searchFieldIdentifier {
        textView.string = ""
        controls?.editor.stringValue = ""
      }
      return config.command(selector)
    }
  }
  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeNSView(context: Context) -> Controls {
    let view = Controls(), field = view.editor
    context.coordinator.controls = view
    field.identifier = identifier
    field.placeholderString = placeholder
    field.setAccessibilityLabel(placeholder)
    field.isBordered = false
    field.isBezeled = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.font = .systemFont(ofSize: 13)
    field.lineBreakMode = .byTruncatingTail
    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    field.delegate = context.coordinator
    view.glyph.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
    view.glyph.contentTintColor = .secondaryLabelColor
    view.clear.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Clear")
    view.clear.setAccessibilityLabel("Clear")
    view.clear.isBordered = false
    view.clear.target = context.coordinator
    view.clear.action = #selector(Coordinator.clearText)
    for child in [view.glyph, field, view.clear] as [NSView] {
      child.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(child)
      child.centerYAnchor.constraint(equalTo: view.centerYAnchor).isActive = true
    }
    NSLayoutConstraint.activate([
      view.glyph.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 7),
      view.glyph.widthAnchor.constraint(equalToConstant: 15),
      field.leadingAnchor.constraint(equalTo: view.glyph.trailingAnchor, constant: 9),
      // On macOS 15 the focused field editor extends into the gap after the text field.
      view.clear.leadingAnchor.constraint(equalTo: field.trailingAnchor, constant: 8),
      view.clear.widthAnchor.constraint(equalToConstant: 17),
      view.clear.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -5)
    ])
    view.pendingFocus = focusOnMount
    view.restores = restoreFocus
    return view
  }
  func updateNSView(_ view: Controls, context: Context) {
    context.coordinator.config = self
    if view.editor.stringValue != value { view.editor.stringValue = value }
    view.clear.isHidden = value.isEmpty
    view.editor.isEnabled = context.environment.isEnabled
    view.clear.isEnabled = context.environment.isEnabled
    if context.coordinator.request != focusRequest {
      context.coordinator.request = focusRequest
      // Asking AppKit to refocus the current field selects its text again.
      let editing = view.editor.currentEditor().map { $0 === view.window?.firstResponder } ?? false
      view.pendingFocus = !preserveActiveSelection || !editing
    }
    view.focusIfReady()
  }
  static func dismantleNSView(_ view: Controls, coordinator: Coordinator) {
    if view.restores, let previous = view.previous { view.previousWindow?.makeFirstResponder(previous) }
  }
}
