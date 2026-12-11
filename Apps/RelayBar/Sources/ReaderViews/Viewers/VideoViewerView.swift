import AVKit
import HouseStyle
import PreviewSupport
import ReaderCore
import ReaderKit
import SwiftUI

/// The video viewer's view: the player on the stage beside the details rail.
struct VideoViewerView: View {
  static let contribution = ViewerViewContribution(id: .video) { _, chrome in AnyView(VideoViewerView(chrome: chrome)) }
  let chrome: ViewerChrome
  @Environment(\.fileOnShow) private var file
  var body: some View {
    if let file {
      MediaStage(photo: file.photo, store: file.store, showsRail: chrome.showsRail) { _ in
        VideoStage(photo: file.photo, playback: file.store.playback, store: file.store)
      }
    }
  }
}

struct VideoStage: View {
  let photo: PhotoItem
  @ObservedObject var playback: PlaybackController
  /// Offers Export Exact Copy… when the video is over the reader's limit.
  var store: LibraryStore? = nil
  @EnvironmentObject private var previews: ReaderComposition
  var body: some View {
    Group {
      if !previews.enabledKinds.contains("video") {
        WorkspaceMessage(symbol: "play.slash", title: "Video preview disabled", detail: "Enable video in Settings.") {}
      } else if let failure = playback.failure {
        WorkspaceMessage(symbol: "play.slash", title: "Video unavailable", detail: failure) {
          HStack(spacing: 10) {
            if photo.remote != nil {
              Button("Retry") { previews.preparePlayback(photo, downloadOriginal: true) }.buttonStyle(FilledButtonStyle())
            }
            if let store { UnavailableActions(store: store, style: .filled(retries: photo.remote != nil)) }
          }
        }
      } else if let player = playback.player {
        // The first frame fades in; the spinner before it shows only after the wait (Task 119).
        NativeVideoPlayer(player: player).transition(Motion.appearing)
      } else if photo.remote != nil && !playback.isPreparing {
        LoadedImageView(photo: photo, maxPixelSize: 2048)
          .overlay(alignment: .bottom) {
            if let store { UnavailableActions(store: store, style: .filled(retries: false)).padding(20) }
          }
      } else {
        AfterLoadingWait {
          VStack(spacing: 10) {
            ProgressView(TransferProgress.loadingVideo).controlSize(.small)
            FetchProgressLine(transfers: previews.transfers, id: photo.id)
            // A video fetched from a host can be stopped, as in the Remote Files window (Task 109).
            if photo.remote != nil, let store {
              Button("Cancel", action: store.cancelVideoFetch).buttonStyle(FilledButtonStyle(prominent: false))
            }
          }
        }
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
      .onChange(of: previews.playbackSettingsID(for: photo)) { _, _ in
        if previews.enabledKinds.contains("video"), photo.remote == nil || previews.link.isConnected { previews.preparePlayback(photo) }
      }
  }
}

private struct NativeVideoPlayer: NSViewRepresentable {
  let player: AVPlayer
  func makeNSView(context: Context) -> AVPlayerView {
    let view = AVPlayerView()
    view.controlsStyle = .floating
    view.videoGravity = .resizeAspect
    view.showsFullScreenToggleButton = false
    view.player = player
    return view
  }
  func updateNSView(_ view: AVPlayerView, context: Context) {
    if view.player !== player { view.player = player }
  }
  static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) { view.player = nil }
}

