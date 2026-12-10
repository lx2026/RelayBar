import Composition
import Foundation
import ReaderCore

/// Shows a file in one of the app's pages, such as Log Follow's.
@MainActor public protocol PageShowing {
  func show(_ file: ViewerFile, page: String)
}

/// Whether Log Follow offers to follow a file: a text file, as the catalog of the mounted reader plugins names text.
package func canFollow(_ path: String, kinds: KindCatalog) -> Bool {
  let ext = (path as NSString).pathExtension.lowercased()
  return Format.text.descriptor(.all(kinds)).extensions.contains(ext)
    || ["out", "err", "text", "md", "json", "csv", "tsv"].contains(ext)
}

extension MobileActions {
  /// Follow log, in a text file's row menu while Log Follow is on: shows the file in its following page. Text is as the
  /// catalog of the mounted reader plugins names it.
  package static func follow(kinds: KindCatalog) -> FileActionContribution { FileActionContribution(
    id: "follow", placements: [.rowMenu(order: 1, separatorBefore: false)], title: { _ in "Follow log" },
    isVisible: { context in
      guard case .file(let file)? = context.target, context.service(PageShowing.self) != nil else { return false }
      return canFollow(FileActionContext.Target.file(file).path, kinds: kinds)
    },
    act: { context in
      if case .file(let file)? = context.target { context.service(PageShowing.self)?.show(file, page: LogFeature.page) }
    }) }
}

/// Log Follow: a page that follows a growing file, and Follow log in a text file's row menu.
struct LogFeature: Feature {
  /// The page it gives, which follows a growing file.
  static let page = "log"
  @Constant var kinds: KindCatalog
  @Contribute(ReaderKeys.FileActions.self) var actions
  @Contribute(Pages.self) var pages
  func run(_ context: FeatureContext) async throws {
    try pages.add(.init(id: Self.page) { view, path in view.log(path) })
    try actions.add(MobileActions.follow(kinds: kinds).offered(by: context))
  }
}
