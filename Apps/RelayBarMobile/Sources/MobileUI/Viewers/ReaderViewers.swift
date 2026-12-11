import DocumentReview
import CoreGraphics
import Foundation
import HouseStyle
import MobileCore
import ReaderCore
import SwiftUI

/// The view of each viewer the mobile reader draws, by its id: each viewer's plugin gives its own, and a plugin that
/// brings a viewer of its own carries its view as a part.
@MainActor enum ReaderViewers {
  static let views: [ViewerViewContribution] = [PageViewerView.contribution, ImageViewerView.contribution,
                                                VideoViewerView.contribution]
    + MobileComposition.plugins.flatMap { $0.parts(ViewerViewContribution.self) }
  static func view(_ id: ViewerID) -> ViewerViewContribution? { views.first { $0.id == id } }
}

/// The views of each tool on a page the mobile reader draws, by its id: each tool's own file gives them.
@MainActor enum ReaderPageTools {
  static let views: [PageToolViewContribution] = [CommentsViews.contribution]
}
