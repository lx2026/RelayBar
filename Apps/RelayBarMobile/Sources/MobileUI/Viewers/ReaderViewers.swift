import DocumentReview
import CoreGraphics
import Foundation
import HouseStyle
import MobileCore
import ReaderCore
import SwiftUI

/// What the reader screen gives the view of the viewer on show beyond `ViewerChrome`: the file's place and services,
/// the find bar and the tools on the page, links followed and the place read, and the screen gallery's stand-ins.
struct ReaderViewerHost {
  let path: String
  let files: (any RemoteFiles)?
  /// Changes when the host's connection does, so a page is drawn again.
  let filesGeneration: Int
  let host: String
  let find: ReaderFind
  /// The tools on the page, told each page as it is drawn.
  let tools: PageTools
  let typing: PageTyping
  /// The search highlights to draw, while they are not cleared.
  let marks: ReaderMarks?
  let form: HouseForm
  /// Whether the host's web pages may load internet resources, and turning that over.
  let internet: Bool
  let toggleInternet: () -> Void
  let scripts: Bool
  let follow: (ReaderLink) -> Void
  let save: (ReadingPosition, String?) -> Void
  let fail: (String) -> Void
  /// "On this page", and whether it has rows to show beside the file.
  let outline: () -> AnyView
  let hasOutline: Bool
  /// The video fetched for the player, the bytes fetched so far, fetching it and stopping.
  let playback: URL?
  let fetched: Int64?
  let play: () -> Void
  let cancel: () -> Void
  let galleryOutline: Bool
  let galleryImage: CGImage?
  let galleryFetched: Int64?
}

extension EnvironmentValues {
  @Entry var readerViewerHost: ReaderViewerHost?
}

/// The view of each viewer the mobile reader draws, by its id: each viewer's plugin gives its own.
@MainActor enum ReaderViewers {
  static let views: [ViewerViewContribution] = [PageViewerView.contribution, ImageViewerView.contribution,
                                                VideoViewerView.contribution, PDFViewerView.contribution]
  static func view(_ id: ViewerID) -> ViewerViewContribution? { views.first { $0.id == id } }
}

/// The views of each tool on a page the mobile reader draws, by its id: each tool's own file gives them.
@MainActor enum ReaderPageTools {
  static let views: [PageToolViewContribution] = [CommentsViews.contribution]
}
