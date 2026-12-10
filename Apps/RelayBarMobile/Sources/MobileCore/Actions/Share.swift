import Composition
import Foundation
import ReaderCore

/// Shares the file on show through the system's share sheet.
@MainActor public protocol FileSharing {
  func share(_ context: FileActionContext)
}

extension MobileActions {
  /// Share file, in the reader's More menu.
  package static let share = FileActionContribution(
    id: "share", placements: [.viewerMenu(order: 3, separatorBefore: false)],
    needs: [.service(FileSharing.self)], title: { _ in "Share file" },
    act: { context in context.service(FileSharing.self)?.share(context) })
}

extension Plugin {
  package static let share = Plugin.actions("share", MobileActions.share)
}
