import DocumentReview
import HouseStyle
import MobileCore
import ReaderCore
import SwiftUI

/// The PDF viewer's view: the shared reader's pages, with "On this page" beside them on a wide iPad.
struct PDFViewerView: View {
  static let contribution = ViewerViewContribution(id: .pdf) { session, chrome in
    AnyView(PDFViewerView(session: session as! PDFViewerSession, chrome: chrome))
  }
  let session: PDFViewerSession
  let chrome: ViewerChrome
  @Environment(\.readerViewerHost) private var host
  var body: some View {
    if let host, let doc = session.document {
      GeometryReader { geo in
        HStack(alignment: .top, spacing: 0) {
          PDFPane(model: session.pdf, form: host.form, follow: host.follow, shown: chrome.ready)
          if chrome.pad, !chrome.focused, geo.size.width >= 1000, host.hasOutline, !host.galleryOutline {
            Divider()
            host.outline().frame(width: 288)
          }
        }.overlay(alignment: .topTrailing) {
          if chrome.pad && host.galleryOutline {
            host.outline().frame(width: 310, height: 620).background(
              HouseColor.card, in: RoundedRectangle(cornerRadius: 14)
            ).shadow(radius: 6).padding(12)
          }
        }
      }.task(id: doc.id) { await session.pdf.load(doc, find: host.find) }
    }
  }
}
