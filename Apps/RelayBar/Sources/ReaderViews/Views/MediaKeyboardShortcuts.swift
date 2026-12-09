import DocumentReview
import ReaderCore
import ReaderKit
import SwiftUI
import WebKit

/// Window-scoped keys remain available after clicking viewer controls or metadata.
struct MediaKeyboardShortcuts: NSViewRepresentable {
  /// Whether a document's key, such as ⇧F for Find, reaches the document on show: never while text is typed, never in a
  /// web page, which takes its own keys, and never while a plain web view other than a document has the focus.
  static func routesDocumentKey(editingText: Bool, webFocused: Bool, page: CommentPageKind?) -> Bool {
    !editingText && page != .html && !(webFocused && page == nil)
  }

  /// ⇧F opens Find in a document that can be searched, as `routesDocumentKey` routes it.
  static func opensFind(key: String?, modifiers: NSEvent.ModifierFlags, searchable: Bool,
                        editingText: Bool, webFocused: Bool, page: CommentPageKind?) -> Bool {
    searchable && routesDocumentKey(editingText: editingText, webFocused: webFocused, page: page)
      && BuiltInActions.find.viewerKeys.contains { MediaKeyAction.documentTakes($0, character: key, modifiers: modifiers) }
  }

  let store: LibraryStore
  func makeCoordinator() -> Coordinator { Coordinator(store: store) }
  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    context.coordinator.install(in: view)
    return view
  }
  func updateNSView(_ view: NSView, context: Context) { context.coordinator.store = store }
  static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { coordinator.stop() }

  @MainActor final class Coordinator {
    var store: LibraryStore
    private var monitor: Any?
    /// Keystrokes meant for a text control that lost the focus on its own never become shortcuts.
    private var typing = TypingGuard()
    init(store: LibraryStore) { self.store = store }
    func install(in view: NSView) {
      monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self, weak view] event in
        guard let self, let window = view?.window, event.window === window else { return event }
        guard event.type != .keyDown || window.isKeyWindow else { return event }
        return handle(event, in: window)
      }
    }
    func handle(_ event: NSEvent, in window: NSWindow) -> NSEvent? {
      if store.showsOpenChooser {
        _ = typing.key(code: event.type == .keyDown ? event.keyCode : 0, focused: .quickOpen, wouldAct: false)
        return event
      }
      guard event.type == .keyDown else {
        typing.pointerDown()
        return event
      }
      // Letters held for the find field are its, never shortcuts.
      if store.findTypeAhead.isHolding { return event }
      guard window.attachedSheet == nil, NSApp.modalWindow == nil,
            store.fileActionFailures.isEmpty, store.errorMessage == nil else { return event }
      // The start page over a kept folder takes keys as the start page does; none reaches the folder behind it.
      guard !store.startPageCoversLibrary else { return event }
      let focused = TypingGuard.field(for: window.firstResponder)
      // What this key would do to the selection if nothing were being typed.
      let actions = LibraryActionHost(store: store)
      let shortcut = actions.windowKey(keyCode: event.keyCode, modifiers: event.modifierFlags, editingText: false)
      let webFocused = DocumentFocus.ownsKeys(window.firstResponder)
      let documentKey = MediaKeyboardShortcuts.routesDocumentKey(editingText: focused != nil, webFocused: webFocused,
                                                                 page: store.documentRenderer.displayedDocument?.kind)
        ? actions.documentKey(event.charactersIgnoringModifiers, modifiers: event.modifierFlags) : nil
      if case .swallow(let refocusSearch) = typing.key(code: event.keyCode, focused: focused,
                                                       wouldAct: shortcut != nil || documentKey != nil) {
        if refocusSearch {
          store.focusSearch()
        }
        return nil
      }
      let editing = focused != nil
      if let documentKey { documentKey.action.start(documentKey.context); return nil }
      if webFocused { return event }
      var responder = window.firstResponder as? NSView
      while let current = responder {
        if current.identifier?.rawValue == "ReaderFileTree" { return event }
        responder = current.superview
      }
      guard let key = actions.windowKey(keyCode: event.keyCode, modifiers: event.modifierFlags, editingText: editing) else {
        return event
      }
      // A key the action owns is taken even when it cannot act now; its own work refuses then, as it always has.
      key.action.start(key.context)
      return nil
    }
    func stop() {
      if let monitor { NSEvent.removeMonitor(monitor) }
      monitor = nil
    }
  }
}
