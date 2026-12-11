import ReaderCore
import ReaderKit
import SwiftUI

/// The image viewer's view: the image, or its original from a host, centred on the stage beside the details rail.
struct ImageViewerView: View {
  static let contribution = ViewerViewContribution(id: .image) { _, chrome in AnyView(ImageViewerView(chrome: chrome)) }
  let chrome: ViewerChrome
  @Environment(\.fileOnShow) private var file
  @Environment(\.displayScale) private var displayScale
  var body: some View {
    if let file {
      let store = file.store, photo = file.photo
      MediaStage(photo: photo, store: store, showsRail: chrome.showsRail, keepsShape: true, clickFocuses: true) { loaded in
        GeometryReader { geometry in
          let shown = store.originalPreview ?? photo
          LoadedImageView(photo: shown, store: store, maxPixelSize: ContactSheetMetrics.previewPixels(
            width: geometry.size.width, height: geometry.size.height, scale: displayScale), alignment: .top,
            onLoad: { size in loaded(shown.contentID, size) })
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
        }
      }
    }
  }
}
