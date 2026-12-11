import Composition
import Foundation
import ReaderCore

/// The mobile app's own actions, each extended in its own plugin's file.
package enum MobileActions {}

/// Pinned Places' pins: whether a file or a folder is a pinned place of its host, and pinning or unpinning it.
@MainActor public protocol FilePinning {
  /// Whether Pin is offered for it at all, such as never for a host's home folder.
  func offersPin(_ context: FileActionContext) -> Bool
  func canPin(_ context: FileActionContext) -> Bool
  func isPinned(_ context: FileActionContext) -> Bool
  func togglePin(_ context: FileActionContext) throws
}

/// Moves a pinned place up or down the host's list.
@MainActor public protocol PlaceOrdering {
  func canMove(_ context: FileActionContext, by offset: Int) -> Bool
  func move(_ context: FileActionContext, by offset: Int) throws
}

extension MobileActions {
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
}

/// Pinned Places' node: pinning and unpinning from a row's menu and the reader's bar.
struct FavouritesFeature: Feature {
  let host: UUID
  @Contribute(ReaderKeys.FileActions.self) var actions
  @Constant var preferences: PreferenceStore<Preferences>
  func run(_ context: FeatureContext) async throws {
    // Pin, for every file and folder but the host's home folder, in a row's menu, on the reader's bar and in a pinned
    // place's menu, with Move Up and Move Down beside it there.
    try actions.add(MobileActions.pinPlace.using(PinnedPlacesPinning(preferences: preferences, host: host)).offered(by: context))
    let ordering = PinnedPlacesOrdering(preferences: preferences, host: host)
    try actions.add(MobileActions.movePlaceUp.using(ordering).offered(by: context))
    try actions.add(MobileActions.movePlaceDown.using(ordering).offered(by: context))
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
    let places = preferences.value.places(for: host)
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
