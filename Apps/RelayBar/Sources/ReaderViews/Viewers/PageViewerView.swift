import ReaderCore
import ReaderKit
import SwiftUI

/// The page viewer's view: the reading column, with "On this page" or the details beside it.
struct PageViewerView: View {
  static let contribution = ViewerViewContribution(id: .page) { _, chrome in AnyView(PageViewerView(chrome: chrome)) }
  let chrome: ViewerChrome
  @Environment(\.fileOnShow) private var file
  var body: some View {
    if let file {
      DocumentReader(store: file.store, renderer: file.store.documentRenderer, photo: file.photo, showsRail: chrome.showsRail)
    }
  }
}
