import Composition
import ReaderCore

extension LibraryActions {
  /// Pin and Next: flags the files chosen as pinned, or clears the flag, and moves to the next file. The menu bar, the top
  /// row, and F in the window and on the grid. Its own action: mobile's Pin adds a pinned place, which is another thing.
  public static let pinAndNext = action(
    "pin-and-next", [.appMenu(.media, group: 1, order: 0), .viewerBar(order: 0)],
    keys: [ActionKey("f", at: .window), ActionKey("f", at: .fileGrid)],
    title: { library, context in
      let pinned = library.store.allActionPhotosFavorite
      if context.placement.isAppMenu { return pinned ? "Unpin and Next (F)" : "Pin and Next (F)" }
      return pinned ? "Unpin" : "Pin"
    },
    symbol: { library, _ in library.store.allActionPhotosFavorite ? "pin.fill" : "pin" },
    tint: { library, _ in library.store.allActionPhotosFavorite ? .highlighted : .muted },
    help: { library, _ in library.store.allActionPhotosFavorite ? "Unpin and next (F)" : "Pin and next (F)" },
    accessibilityLabel: { library, context in
      let pinned = library.store.allActionPhotosFavorite
      if context.placement.role == .viewerBar { return pinned ? "Unpin this item" : "Pin this item" }
      return pinned ? "Unpin" : "Pin"
    },
    isEnabled: { library, _ in library.store.canFavorite }, perform: { library, _ in library.store.toggleFavorite() })
}

extension Plugin {
  public static let pinAndNext = Plugin.actions("pin-and-next", LibraryActions.pinAndNext)
}
