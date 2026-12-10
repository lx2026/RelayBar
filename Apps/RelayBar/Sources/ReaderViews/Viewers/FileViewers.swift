import ReaderCore
import ReaderKit
import SwiftUI

/// The file on show and the library it is in, as the window gives them to the view of the viewer that shows it.
struct FileOnShow {
  let store: LibraryStore
  let photo: PhotoItem
}

extension EnvironmentValues {
  @Entry var fileOnShow: FileOnShow?
}

/// The view of each viewer the reader's window draws, by its id: each viewer's own file gives it, and a plugin that
/// brings a viewer of its own carries its view as a part.
@MainActor enum FileViewers {
  static let views: [ViewerViewContribution] = [PageViewerView.contribution, ImageViewerView.contribution,
                                                VideoViewerView.contribution]
    + ReaderPlugins.mounted.flatMap { $0.parts(ViewerViewContribution.self) }
  static func view(_ id: ViewerID) -> ViewerViewContribution? { views.first { $0.id == id } }
}

/// The views of each tool on a page the reader's window draws, by its id: each tool's own file gives them.
@MainActor enum PageToolViews {
  static let views: [PageToolViewContribution] = [CommentsViews.contribution]
}

extension EnvironmentValues {
  /// Whether the page the tools draw over is on show, rather than held behind the page before it.
  @Entry var pageShown = true
}
