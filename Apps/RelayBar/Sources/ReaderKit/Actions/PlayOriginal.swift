import Composition
import ReaderCore

extension LibraryActions {
  /// Play original, over the still of a host's video before it is fetched: fetches the original and plays it.
  public static let playOriginal = action(
    "play-original", [.unavailable(order: 3)], title: { _, _ in "Play original" },
    help: { _, _ in "Download original for playback" },
    isVisible: { library, _ in
      let store = library.store, playback = store.playback
      guard let photo = store.selectedPhoto, photo.isVideo, photo.remote != nil else { return false }
      return playback.player == nil && playback.failure == nil && !playback.isPreparing
    },
    perform: { library, _ in
      if let photo = library.store.selectedPhoto { library.store.previews.preparePlayback(photo, downloadOriginal: true) }
    })
}

extension Plugin {
  public static let playOriginal = Plugin.actions("play-original", LibraryActions.playOriginal)
}
