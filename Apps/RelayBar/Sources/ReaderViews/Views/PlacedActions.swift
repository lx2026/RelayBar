import Composition
import ReaderCore
import ReaderKit
import SwiftUI

/// The file actions at one place of the reader's top row or find bar, drawn from the registry in their order: a symbol
/// button for an action with a symbol, a text button otherwise, and in a menu an item each. A plugin's action at the
/// place appears here without a change to the views that hold it.
struct PlacedActions: View {
  @ObservedObject var store: LibraryStore
  /// Redraws when a plugin adds or removes an action.
  @ObservedObject var actions: Contributions<FileActionContribution>
  /// Redraws when a page's Back and Forward or the find bar's matches change.
  @ObservedObject var renderer: DocumentRenderer
  @ObservedObject var find: DocumentFind
  /// The actions' titles, visibility and enabled state read the store's parts, which do not pass their change notices
  /// on through the store: each is observed here.
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  let place: FileActionPlacement
  /// Which of the place's items to draw, by placement; all by default.
  var including: (FileActionPlacement) -> Bool = { _ in true }

  init(store: LibraryStore, place: FileActionPlacement, including: @escaping (FileActionPlacement) -> Bool = { _ in true }) {
    self.store = store
    actions = store.previews.fileActions(remote: store.isRemote)
    renderer = store.documentRenderer
    find = store.documentRenderer.find
    self.place = place
    self.including = including
  }

  /// An action's shortcut as SwiftUI draws it beside a menu item.
  static func shortcut(_ shortcut: KeyShortcut) -> KeyboardShortcut {
    let equivalent: KeyEquivalent = switch shortcut.key {
    case .character(let character): KeyEquivalent(character)
    case .space: .space
    case .return: .return
    case .escape: .escape
    case .delete: .delete
    case .forwardDelete: .deleteForward
    case .up: .upArrow
    case .down: .downArrow
    case .left: .leftArrow
    case .right: .rightArrow
    }
    var modifiers: EventModifiers = []
    if shortcut.modifiers.contains(.command) { modifiers.insert(.command) }
    if shortcut.modifiers.contains(.shift) { modifiers.insert(.shift) }
    if shortcut.modifiers.contains(.option) { modifiers.insert(.option) }
    if shortcut.modifiers.contains(.control) { modifiers.insert(.control) }
    return KeyboardShortcut(equivalent, modifiers: modifiers)
  }

  /// The actions that show at the place now, each with its context.
  static func shown(_ store: LibraryStore, at place: FileActionPlacement) -> [PlacedAction] {
    let host = LibraryActionHost(store: store)
    return host.registry.shown(at: place, context: host.context)
  }

  var body: some View {
    let items = Self.shown(store, at: place).filter { including($0.placement) }
    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
      if place.role == .viewerMenu {
        if item.placement.separatorBefore, index > 0 { Divider() }
        Button(item.action.title(item.context)) { item.action.start(item.context) }
          .keyboardShortcut(AppSurfaces.relayBar.drawnShortcut(item.action, at: item.placement).map(Self.shortcut))
          .disabled(!item.action.isEnabled(item.context))
          .help(item.action.help?(item.context) ?? "")
      } else {
        ActionButton(action: item.action, context: item.context, place: place)
      }
    }
  }
}

/// One action as a button of the top row or the find bar.
private struct ActionButton: View {
  let action: FileActionContribution
  let context: FileActionContext
  let place: FileActionPlacement

  var body: some View {
    let enabled = action.isEnabled(context)
    if let symbol = action.symbol?(context) {
      let button = Button { action.start(context) } label: { Image(systemName: symbol) }
        .help(action.help?(context) ?? "")
        .accessibilityLabel(action.accessibilityLabel?(context) ?? action.title(context))
        .disabled(!enabled)
      if place.role == .findBar {
        button.buttonStyle(.borderless)
      } else {
        button.buttonStyle(IconButtonStyle(tint: Self.color(action.tint?(context) ?? .standard)))
      }
    } else {
      Button(action.title(context)) { action.start(context) }
        .buttonStyle(TextButtonStyle(isOn: action.isChecked?(context) ?? true))
        .help(action.help?(context) ?? "")
        .disabled(!enabled)
    }
  }

  static func color(_ tint: ActionTint) -> Color {
    switch tint {
    case .standard, .muted: ReaderPalette.muted
    case .highlighted: ReaderPalette.amber
    case .destructive: ReaderPalette.red
    }
  }
}

/// What the viewer offers instead of a file it cannot show, such as Export Exact Copy… and Open in Default App, or
/// cannot show yet, such as Play original over a host video's still: the file actions at `.unavailable` that show
/// now, after the view's own Retry. A row of plain buttons over a page; filled
/// buttons in a message, the last one prominent when there is no Retry.
struct UnavailableActions: View {
  enum Style { case plain, filled(retries: Bool) }
  @ObservedObject var store: LibraryStore
  @ObservedObject var actions: Contributions<FileActionContribution>
  /// The actions' titles, visibility and enabled state read the store's parts, which do not pass their change notices
  /// on through the store: each is observed here.
  @EnvironmentObject private var fileWork: FileWork
  @EnvironmentObject private var scans: LibraryScans
  @EnvironmentObject private var searchState: LibrarySearchState
  @EnvironmentObject private var mutations: FileMutations
  let style: Style

  init(store: LibraryStore, style: Style) {
    self.store = store
    actions = store.previews.fileActions(remote: store.isRemote)
    self.style = style
  }

  var body: some View {
    let items = PlacedActions.shown(store, at: .unavailable(order: 0))
    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
      let button = Button(item.action.title(item.context)) { item.action.start(item.context) }
        .disabled(!item.action.isEnabled(item.context))
        .help(item.action.help?(item.context) ?? "")
      switch style {
      case .plain: button
      case .filled(let retries): button.buttonStyle(FilledButtonStyle(prominent: !retries && index == items.count - 1))
      }
    }
  }
}
