import Composition
import ReaderCore

extension LibraryActions {
  public static let openInDefaultApp = action(
    "open-in-default-app", [.viewerMenu(order: 9, separatorBefore: false), .unavailable(order: 1)],
    title: { _, _ in "Open in Default App" },
    isVisible: { library, context in
      // Where a viewer cannot show a file, a page or a PDF offers it to its default app; an image or a video offers
      // its Finder location instead.
      guard context.placement.role == .unavailable else { return true }
      switch library.store.selectedPhoto?.viewer {
      case .page, .pdf: return true
      case .image, .video, nil: return false
      }
    },
    isEnabled: { library, _ in library.store.canOpenSelectedInDefaultApp },
    perform: { library, _ in library.store.openSelectedInDefaultApp() })
}

extension Plugin {
  public static let openInDefaultApp = Plugin.actions("open-in-default-app", LibraryActions.openInDefaultApp)
}
