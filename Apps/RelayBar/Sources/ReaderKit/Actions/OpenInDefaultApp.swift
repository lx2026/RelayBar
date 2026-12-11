import Composition
import ReaderCore

extension Plugin {
  public static let openInDefaultApp = Plugin.actions("open-in-default-app", LibraryActions.action(
    "open-in-default-app", [.viewerMenu(order: 9, separatorBefore: false), .unavailable(order: 1)],
    title: { _, _ in "Open in Default App" },
    isVisible: { library, context in
      // Where a viewer cannot show a file, a file that is not an image or a video offers it to its default app; an image or a video offers
      // its Finder location instead.
      guard context.placement.role == .unavailable else { return true }
      return library.store.selectedPhoto.map { !$0.isMedia } ?? false
    },
    isEnabled: { library, _ in library.store.canOpenSelectedInDefaultApp },
    perform: { library, _ in library.store.openSelectedInDefaultApp() }))
}
