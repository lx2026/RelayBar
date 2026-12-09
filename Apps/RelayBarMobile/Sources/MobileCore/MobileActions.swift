import Composition
import Foundation
import ReaderCore

// The file actions only the mobile app offers, each written once with its places by role, words and rules, beside the
// services its screens give them. The services are public, so a plugin's action can ask for them as the app's own do.
// The actions both apps offer are ReaderCore's `BuiltInActions`.

/// Shows a file in one of the app's pages, such as Log Follow's.
@MainActor public protocol PageShowing {
  func show(_ file: ViewerFile, page: String)
}

/// Shares the file on show through the system's share sheet.
@MainActor public protocol FileSharing {
  func share(_ context: FileActionContext)
}

/// Clears the highlights a library search left in the document on show.
@MainActor public protocol HighlightClearing {
  func offersClear(_ context: FileActionContext) -> Bool
  func clear(_ context: FileActionContext)
}

/// Focus: the reader alone, without the folder beside it.
@MainActor public protocol Focusing {
  var isFocused: Bool { get }
  func toggleFocus()
}

/// Opens a file's companion, such as report.html beside report.md.
@MainActor public protocol CompanionOpening {
  /// The companions' names, in the order the row lists them.
  func companions(_ context: FileActionContext) -> [String]
  func openCompanion(_ name: String, _ context: FileActionContext)
}

/// Moves a pinned place up or down the host's list.
@MainActor public protocol PlaceOrdering {
  func canMove(_ context: FileActionContext, by offset: Int) -> Bool
  func move(_ context: FileActionContext, by offset: Int) throws
}

package enum MobileActions {
  /// Open <companion>, one for each companion, first in a document row's menu.
  package static let openCompanion = FileActionContribution(
    id: "open-companion", placements: [.rowMenu(order: 0, separatorBefore: false)],
    needs: [.service(CompanionOpening.self)],
    title: { context in "Open " + (context.variant ?? "") },
    variants: { context in context.service(CompanionOpening.self)?.companions(context) ?? [] },
    act: { context in
      if let name = context.variant { context.service(CompanionOpening.self)?.openCompanion(name, context) }
    })

  /// Pin or Unpin: adds the file or folder to the host's pinned places, or takes it off. In a row's menu, on the
  /// reader's bar and the folder's bar, on a folder's row among search results, in a pinned place's own menu, and as
  /// Unpin beside a pinned folder that cannot be listed. Its own action, not the Mac's Pin and Next, which flags files.
  package static let pinPlace = FileActionContribution(
    id: "pin-place",
    placements: [.rowMenu(order: 2, separatorBefore: false), .rowBar(order: 0), .viewerBar(order: 0), .folderBar(order: 0),
                 .placeMenu(order: 2), .folderUnavailable(order: 0)],
    needs: [.service(FilePinning.self)],
    title: { isPinned($0) ? "Unpin" : "Pin" },
    symbol: { isPinned($0) ? "pin.fill" : "pin" },
    tint: { isPinned($0) ? .highlighted : .muted },
    accessibilityLabel: { context in
      (isPinned(context) ? "Unpin " : "Pin ") + ((context.target?.path ?? "") as NSString).lastPathComponent
    },
    isVisible: { context in
      guard context.service(FilePinning.self)?.offersPin(context) == true else { return false }
      switch context.placement.role {
      // A search result's row offers it for a folder only.
      case .rowBar: return context.target?.isFolder == true
      // A folder that cannot be listed offers Unpin only.
      case .folderUnavailable: return isPinned(context)
      default: return true
      }
    },
    isEnabled: { context in context.service(FilePinning.self)?.canPin(context) ?? false },
    act: { context in try context.service(FilePinning.self)?.togglePin(context) })

  /// Move Up and Move Down in a pinned place's menu, where there is a place to move past.
  package static let movePlaceUp = movePlace(id: "move-place-up", offset: -1, order: 0, title: "Move Up")
  package static let movePlaceDown = movePlace(id: "move-place-down", offset: 1, order: 1, title: "Move Down")

  private static func movePlace(id: String, offset: Int, order: Int, title: String) -> FileActionContribution {
    FileActionContribution(
      id: id, placements: [.placeMenu(order: order)], needs: [.service(PlaceOrdering.self)], title: { _ in title },
      isVisible: { context in context.service(PlaceOrdering.self)?.canMove(context, by: offset) ?? false },
      act: { context in try context.service(PlaceOrdering.self)?.move(context, by: offset) })
  }

  @MainActor private static func isPinned(_ context: FileActionContext) -> Bool {
    context.service(FilePinning.self)?.isPinned(context) ?? false
  }

  /// Follow log, in a text file's row menu while Log Follow is on: shows the file in its following page.
  package static let follow = FileActionContribution(
    id: "follow", placements: [.rowMenu(order: 1, separatorBefore: false)], title: { _ in "Follow log" },
    isVisible: { context in
      guard case .file(let file)? = context.target, context.service(PageShowing.self) != nil else { return false }
      return canFollow(FileActionContext.Target.file(file).path)
    },
    act: { context in
      if case .file(let file)? = context.target { context.service(PageShowing.self)?.show(file, page: LogFeature.page) }
    })

  /// Clear search highlights, in the reader's More menu while a search's highlights are on the document.
  package static let clearHighlights = FileActionContribution(
    id: "clear-highlights", placements: [.viewerMenu(order: 1, separatorBefore: false)],
    title: { _ in "Clear search highlights" },
    isVisible: { context in context.service(HighlightClearing.self)?.offersClear(context) ?? false },
    act: { context in context.service(HighlightClearing.self)?.clear(context) })

  /// Share file, in the reader's More menu.
  package static let share = FileActionContribution(
    id: "share", placements: [.viewerMenu(order: 3, separatorBefore: false)],
    needs: [.service(FileSharing.self)], title: { _ in "Share file" },
    act: { context in context.service(FileSharing.self)?.share(context) })

  /// Focus or Leave Focus, at the end of the reader's bar.
  package static let focus = FileActionContribution(
    id: "focus", placements: [.viewerBarEnd(order: 0)], needs: [.service(Focusing.self)],
    title: { context in context.service(Focusing.self)?.isFocused == true ? "Leave Focus" : "Focus" },
    symbol: { _ in "arrow.up.left.and.arrow.down.right" },
    act: { context in context.service(Focusing.self)?.toggleFocus() })

  /// The reader's actions every host offers: those both apps offer, then the mobile app's own.
  package static let reader: [FileActionContribution] = [
    BuiltInActions.find, BuiltInActions.findNext, BuiltInActions.findPrevious, BuiltInActions.previous, BuiltInActions.next,
    BuiltInActions.addComment, BuiltInActions.export, clearHighlights, share, focus, openCompanion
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
    // The keys RelayBar and mobile answer themselves first, less what the actions the app gives hold: these, and Open,
    // which the app's entries give before them. Delete with Undo gives Delete without its keys, which this holds.
    try actions.add(.appKeys(besides: MobileActions.reader + [BuiltInActions.open]))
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

/// Pinned Places' order, the service its Move Up and Move Down need: a place moves past its neighbour.
@MainActor struct PinnedPlacesOrdering: PlaceOrdering, Sendable {
  let preferences: PreferenceStore<Preferences>
  let host: UUID
  /// The places as the list draws them, and where the action's place is among them.
  private func position(_ context: FileActionContext) -> (places: [Place], index: Int)? {
    guard let target = context.target else { return nil }
    let places = PinnedPlacesReader(preferences: preferences, host: host).places
    return places.firstIndex { $0.path == target.path }.map { (places, $0) }
  }
  func canMove(_ context: FileActionContext, by offset: Int) -> Bool {
    guard let (places, index) = position(context) else { return false }
    return places.indices.contains(index + offset)
  }
  func move(_ context: FileActionContext, by offset: Int) throws {
    guard let target = context.target else { return }
    try preferences.update { value in
      guard let places = value.pinnedPlaces?[host], let position = places.firstIndex(where: { $0.path == target.path }),
            places.indices.contains(position + offset) else { return }
      value.pinnedPlaces?[host]?.swapAt(position, position + offset)
    }
  }
}
