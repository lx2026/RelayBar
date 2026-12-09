import Composition
import Foundation
import ReaderCore

// The file actions only the mobile app offers, each written once with its place, words and rules, beside the services
// its screens give them. The actions both apps offer are ReaderCore's `BuiltInActions`.

/// Shows a file in one of the app's pages, such as Log Follow's.
@MainActor package protocol PageShowing {
  func show(_ file: ViewerFile, page: String)
}

/// Shares the file on show through the system's share sheet.
@MainActor package protocol FileSharing {
  func share(_ context: FileActionContext)
}

/// Clears the highlights a library search left in the document on show.
@MainActor package protocol HighlightClearing {
  func offersClear(_ context: FileActionContext) -> Bool
  func clear(_ context: FileActionContext)
}

/// Focus: the reader alone, without the folder beside it.
@MainActor package protocol Focusing {
  var isFocused: Bool { get }
  func toggleFocus()
}

package enum MobileActions {
  /// Follow log, in a text file's row menu while Log Follow is on: shows the file in its following page.
  package static let follow = FileActionContribution(
    id: "follow", placements: [.mobileFileMenu(order: 1)], title: { _ in "Follow log" },
    isVisible: { context in
      guard case .file(let file)? = context.target, context.service(PageShowing.self) != nil else { return false }
      return canFollow(FileActionContext.Target.file(file).path)
    },
    act: { context in
      if case .file(let file)? = context.target { context.service(PageShowing.self)?.show(file, page: LogFeature.page) }
    })

  /// Clear search highlights, in the reader's More menu while a search's highlights are on the document.
  package static let clearHighlights = FileActionContribution(
    id: "clear-highlights", placements: [.mobileReaderMenu(order: 1, keyed: false)], title: { _ in "Clear search highlights" },
    isVisible: { context in context.service(HighlightClearing.self)?.offersClear(context) ?? false },
    act: { context in context.service(HighlightClearing.self)?.clear(context) })

  /// Share file, in the reader's More menu.
  package static let share = FileActionContribution(
    id: "share", placements: [.mobileReaderMenu(order: 3, keyed: false)], title: { _ in "Share file" },
    isVisible: { $0.service(FileSharing.self) != nil },
    act: { context in context.service(FileSharing.self)?.share(context) })

  /// Focus or Leave Focus, at the end of the reader's bar.
  package static let focus = FileActionContribution(
    id: "focus", placements: [.mobileReaderTrailing(order: 0)],
    title: { context in context.service(Focusing.self)?.isFocused == true ? "Leave Focus" : "Focus" },
    symbol: { _ in "arrow.up.left.and.arrow.down.right" },
    isVisible: { $0.service(Focusing.self) != nil },
    act: { context in context.service(Focusing.self)?.toggleFocus() })

  /// The reader's actions every host offers: those both apps offer, then the mobile app's own.
  package static let reader: [FileActionContribution] = [
    BuiltInActions.find, BuiltInActions.findNext, BuiltInActions.findPrevious, BuiltInActions.previous, BuiltInActions.next,
    BuiltInActions.addComment, BuiltInActions.export, clearHighlights, share, focus
  ]

  /// The reader's actions as the built-in plugin the app mounts at its root; every host's realm sees them after its own.
  package static let plugin = ReaderPlugin(shared: ReaderExtension(id: "file-actions"), appFeatures: { place in
    place == .localRoot ? [FeatureNode("file-actions") { ReaderActionsFeature() }] : []
  })
}

/// Gives the reader's actions every host offers.
struct ReaderActionsFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws {
    for action in MobileActions.reader { try actions.add(action.offered(by: context)) }
  }
}

/// Pinned Places' pins, the service its Pin needs: every file and folder of the host but its home folder.
@MainActor struct PinnedPlacesPinning: FilePinning, Sendable {
  let preferences: PreferenceStore<Preferences>
  let host: UUID
  func offersPin(_ context: FileActionContext) -> Bool {
    guard let target = context.target else { return false }
    return target.path != preferences.value.homeFolders?[host]
  }
  func canPin(_ context: FileActionContext) -> Bool { true }
  func isPinned(_ context: FileActionContext) -> Bool {
    guard let target = context.target else { return false }
    return preferences.value.places(for: host).contains { $0.path == target.path }
  }
  func togglePin(_ context: FileActionContext) throws {
    guard let target = context.target else { return }
    try preferences.update { $0.togglePin(.init(path: target.path, directory: target.isFolder), host: host) }
  }
}
