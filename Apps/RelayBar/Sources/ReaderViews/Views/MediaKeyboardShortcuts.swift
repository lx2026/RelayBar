import DocumentReview
import ReaderKit
import SwiftUI
import WebKit

/// Window-scoped keys remain available after clicking viewer controls or metadata.
struct MediaKeyboardShortcuts: NSViewRepresentable {
  static func opensFind(key: String?, modifiers: NSEvent.ModifierFlags, searchable: Bool,
                        editingText: Bool, webFocused: Bool, page: CommentPageKind?) -> Bool {
    searchable && !editingText && page != .html && !(webFocused && page == nil) &&
      key?.lowercased() == "f" && modifiers.intersection([.command, .shift, .option, .control]) == .shift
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
      let shortcut = MediaKeyAction.resolve(keyCode: event.keyCode, modifiers: event.modifierFlags,
          viewing: store.viewMode == .inspect, editingText: false, selecting: store.isSelecting)
      let webFocused = DocumentFocus.ownsKeys(window.firstResponder)
      let findShortcut = MediaKeyboardShortcuts.opensFind(key: event.charactersIgnoringModifiers, modifiers: event.modifierFlags,
        searchable: store.showsSearchableDocument, editingText: focused != nil, webFocused: webFocused,
        page: store.documentRenderer.displayedDocument?.kind)
      if case .swallow(let refocusSearch) = typing.key(code: event.keyCode, focused: focused, wouldAct: shortcut != nil || findShortcut) {
        if refocusSearch {
          store.searchState.focusSearch()
        }
        return nil
      }
      let editing = focused != nil
      if findShortcut { store.revealFind(); return nil }
      if webFocused { return event }
      var responder = window.firstResponder as? NSView
      while let current = responder {
        if current.identifier?.rawValue == "ReaderFileTree" { return event }
        responder = current.superview
      }
      guard let action = MediaKeyAction.resolve(keyCode: event.keyCode, modifiers: event.modifierFlags,
          viewing: store.viewMode == .inspect, editingText: editing, selecting: store.isSelecting) else { return event }
      switch action {
      case .delete: store.mutations.deleteSelected()
      case .previous: store.navigate(by: -1)
      case .next: store.navigate(by: 1)
      case .toggleSelection: store.toggleCurrentSelection()
      case .favorite: store.toggleFavorite()
      }
      return nil
    }
    func stop() {
      if let monitor { NSEvent.removeMonitor(monitor) }
      monitor = nil
    }
  }
}
