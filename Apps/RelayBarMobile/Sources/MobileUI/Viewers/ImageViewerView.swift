import DocumentReview
import HouseStyle
import ImageIO
import MobileCore
import PreviewSupport
import ReaderCore
import SwiftUI

/// The image viewer's view: the picture over its details.
struct ImageViewerView: View {
  static let contribution = ViewerViewContribution(id: .image) { session, _ in
    AnyView(ImageViewerView(session: session as! DocumentSession))
  }
  let session: DocumentSession
  @Environment(\.readerViewerHost) private var host
  var body: some View {
    if let doc = session.document { ImagePage(doc: doc, image: host?.galleryImage) }
  }
}

struct ImagePage: View {
  let doc: ReadDocument
  @State var image: CGImage?
  @Environment(\.padReader) private var pad
  @Environment(\.contentSwap) private var contentSwap
  var body: some View {
    VStack(spacing: 0) {
      ZStack {
        if let image {
          // The picture fades in when it is decoded rather than appearing from nothing (Task 119).
          Image(decorative: image, scale: 1).resizable().scaledToFit().padding(20)
            .accessibilityLabel(doc.title)
            .transition(Motion.appearing)
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
      PageScroll {
        VStack(alignment: .leading, spacing: 8) {
          if !pad {
            Capsule().fill(HouseColor.fill).frame(width: 36, height: 5).frame(maxWidth: .infinity)
          }
          if !pad {
            Text(doc.title).mobileFont(17, .semibold)
            Text(
              [
                doc.details["Dimensions"], (doc.path as NSString).pathExtension.uppercased(),
                ByteCountFormatter.string(
                  fromByteCount: Int64(doc.file.data.count), countStyle: .file),
              ].compactMap { $0 }.joined(separator: " · ")
            ).secondaryText()
          }
          let details = doc.imageDetails
          ForEach(details.prompts) { row in
            Text(row.label).secondaryText().padding(.top, 6)
            Text(row.value).mobileFont(15).textSelection(.enabled)
          }
          let identity = pad ? [
            MetadataRow(label: "Dimensions", value: doc.details["Dimensions"] ?? ""),
            MetadataRow(label: "File size", value: ByteCountFormatter.string(fromByteCount: Int64(doc.file.data.count), countStyle: .file))
          ] : []
          LazyVGrid(
            columns: pad
              ? Array(repeating: GridItem(.flexible()), count: 2)
              : [GridItem(.adaptive(minimum: 85), alignment: .topLeading)], alignment: .leading,
            spacing: 8
          ) {
            ForEach(details.rows + details.capture + identity) { row in
              if pad {
                VStack(spacing: 5) {
                  Hairline()
                  HStack {
                    Text(row.label).secondaryText()
                    Spacer()
                    Text(row.value).mobileFont(14)
                  }
                }
              } else {
                VStack(alignment: .leading, spacing: 2) {
                  Text(row.label).secondaryText()
                  Text(row.value).mobileFont(15).textSelection(.enabled)
                }
              }
            }
          }.padding(.top, 6)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(
          .vertical, 8)
      }.frame(maxHeight: pad ? 218 : 207).background(
        HouseColor.card,
        in: UnevenRoundedRectangle(topLeadingRadius: pad ? 0 : 24, topTrailingRadius: pad ? 0 : 24))
    }.background(HouseColor.stage).task(id: doc.id) {
      let data = doc.file.data
      let thumbnail = await Task.detached {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
          return nil as CGImage?
        }
        return CGImageSourceCreateThumbnailAtIndex(
          source, 0,
          [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 3072,
          ] as CFDictionary)
      }.value
      image = thumbnail
      contentSwap.ready()
    }
    .onAppear { if image != nil { contentSwap.ready() } }
  }
}

