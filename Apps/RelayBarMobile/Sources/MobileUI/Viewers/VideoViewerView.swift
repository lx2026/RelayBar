import DocumentReview
import HouseStyle
import MobileCore
import PreviewSupport
import ReaderCore
import SwiftUI

/// The video viewer's view: the player, streaming from the host or playing the file fetched for it.
struct VideoViewerView: View {
  static let contribution = ViewerViewContribution(id: .video) { session, _ in
    AnyView(VideoViewerView(session: session as! DocumentSession))
  }
  let session: DocumentSession
  @Environment(\.readerViewerHost) private var host
  var body: some View {
    if let host, let doc = session.document {
      #if os(iOS)
        if let files = host.files,
          let media = try? MediaSource(path: host.path, stamp: doc.file.stamp, files: files)
        {
          VideoReader(
            loader: VideoLoader(media), local: host.playback,
            fetching: host.fetched.map { TransferProgress.describe($0, of: media.size) },
            cancel: host.cancel, download: host.play)
        } else {
          Text("Waiting for video…")
        }
      #else
        if let galleryFetched = host.galleryFetched {
          VStack {
            HouseColor.stage
            VideoFetchStrip(
              progress: TransferProgress.describe(galleryFetched, of: Int64(doc.file.stamp.size ?? 0)),
              cancel: {})
          }
        }
      #endif
    }
  }
}
