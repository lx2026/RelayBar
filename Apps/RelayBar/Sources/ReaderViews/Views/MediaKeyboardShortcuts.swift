import DocumentReview
import ReaderCore
import ReaderKit
import SwiftUI
import WebKit

/// Window-scoped keys remain available after clicking viewer controls or metadata.
struct MediaKeyboardShortcuts: NSViewRepresentable {
  /// The window's state as the reader's one key rule reads it (`ReaderKeyRoute`): the document its renderer has on
  /// show, if any, a web page for HTML; whether text is typed in a field of the app or inside the page; and whether a
  /// web view has the focus, which the page's typing needs.
  static func route(editingText: Bool, pageTyping: Bool, webFocused: Bool, page: CommentPageKind?) -> ReaderKeyRoute {
    ReaderKeyRoute(showing: page == nil ? .nothing : page == .html ? .webPage : .document, typing: editingText,
                   pageTyping: pageTyping, pageFocused: webFocused, webViewFocused: webFocused)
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
            store.mutations.fileActionFailures.isEmpty, store.errorMessage == nil else { return event }
      // The start page over a kept folder takes keys as the start page does; none reaches the folder behind it.
      guard !store.startPageCoversLibrary else { return event }
      let focused = TypingGuard.field(for: window.firstResponder)
      // What this key would do to the selection if nothing were being typed.
      let actions = LibraryActionHost(store: store)
      let shortcut = actions.windowKey(keyCode: event.keyCode, modifiers: event.modifierFlags, editingText: false)
      let ownShortcut = actions.shortcutKey(event)
      let webFocused = DocumentFocus.ownsKeys(window.firstResponder)
      let route = MediaKeyboardShortcuts.route(editingText: focused != nil,
                                               pageTyping: store.documentRenderer.pageTyping.isTyping, webFocused: webFocused, page: store.documentRenderer.displayedDocument?.kind)
      let documentKey = route.reaches(.document)
        ? actions.documentKey(event.charactersIgnoringModifiers, modifiers: event.modifierFlags) : nil
      if case .swallow(let refocusSearch) = typing.key(code: event.keyCode, focused: focused,
                                                       wouldAct: shortcut != nil || documentKey != nil || ownShortcut != nil) {
        if refocusSearch {
          store.searchState.focusSearch()
        }
        return nil
      }
      let editing = focused != nil
      if let documentKey { documentKey.action.press(documentKey.context); return nil }
      // A plugin's shortcut no menu bar item carries, wherever the focus is.
      if route.shortcutsReach, let ownShortcut { ownShortcut.action.press(ownShortcut.context); return nil }
      if webFocused { return event }
      var responder = window.firstResponder as? NSView
      while let current = responder {
        if current.identifier?.rawValue == "ReaderFileTree" { return event }
        responder = current.superview
      }
      guard let key = actions.windowKey(keyCode: event.keyCode, modifiers: event.modifierFlags, editingText: editing) else {
        return event
      }
      // A key the action owns is taken even when it cannot act now; it runs then only if its keys act while disabled.
      key.action.press(key.context)
      return nil
    }
    func stop() {
      if let monitor { NSEvent.removeMonitor(monitor) }
      monitor = nil
    }
  }
}
