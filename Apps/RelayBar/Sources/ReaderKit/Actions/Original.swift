import Composition
import ReaderCore

extension LibraryActions {
  public static let original = action(
    "original", [.viewerMenu(order: 5, separatorBefore: false)], title: { _, _ in "Original" },
    help: { _, _ in "Download full-resolution original" },
    isVisible: { library, _ in
      guard let photo = library.store.selectedPhoto else { return false }
      return photo.remote != nil && photo.isImage
    },
    isEnabled: { library, _ in !(library.store.isLoadingOriginal || library.store.originalPreview != nil || !library.store.hasAvailableSelection) },
    perform: { library, _ in library.store.loadOriginal() })
}

extension Plugin {
  public static let original = Plugin.actions("original", LibraryActions.original)
}
