import Composition
import ReaderCore

extension LibraryActions {
  /// Reveal in Finder, where the viewer cannot show an image or play a video on this Mac: the file on show, which for
  /// an image is the original once it is loaded.
  public static let revealInFinder = action(
    "reveal-in-finder", [.unavailable(order: 2)], title: { _, _ in "Reveal in Finder" },
    isVisible: { library, _ in
      guard let photo = library.store.originalPreview ?? library.store.selectedPhoto, photo.remote == nil else { return false }
      return photo.viewer == .image || photo.viewer == .video
    },
    perform: { library, _ in
      if let photo = library.store.originalPreview ?? library.store.selectedPhoto {
        library.store.transfers.revealInFinder(photo.url)
      }
    })
}

extension Plugin {
  public static let revealInFinder = Plugin.actions("reveal-in-finder", LibraryActions.revealInFinder)
}
