import ReaderCore
import ReaderKit
import SwiftUI

/// The PDF viewer's view: its pages, with the outline or the details beside them.
struct PDFViewerView: View {
  static let contribution = ViewerViewContribution(id: .pdf) { _, chrome in AnyView(PDFViewerView(chrome: chrome)) }
  let chrome: ViewerChrome
  @Environment(\.fileOnShow) private var file
  var body: some View {
    if let file { PDFReader(store: file.store, photo: file.photo, showsRail: chrome.showsRail) }
  }
}
