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

  /// The actions that show at the place now, each with its context.
  static func shown(_ store: LibraryStore, at place: FileActionPlacement)
    -> [(action: FileActionContribution, placement: FileActionPlacement, context: FileActionContext)] {
    let host = LibraryActionHost(store: store)
    return host.registry.items(for: place).compactMap { action, placement in
      let context = host.context(placement)
      return action.isVisible(context) ? (action, placement, context) : nil
    }
  }

  var body: some View {
    let items = Self.shown(store, at: place).filter { including($0.placement) }
    ForEach(Array(items.enumerated()), id: \.element.action.id) { index, item in
      if case .more = place {
        if item.placement.separatorBefore, index > 0 { Divider() }
        Button(item.action.title(item.context)) { item.action.start(item.context) }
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
      if case .findBar = place {
        button.buttonStyle(.borderless)
      } else {
        button.buttonStyle(IconButtonStyle(tint: Self.color(action.tint?(context) ?? .standard)))
      }
    } else {
      Button(action.title(context)) { action.start(context) }
        .buttonStyle(TextButtonStyle(isOn: true))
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
