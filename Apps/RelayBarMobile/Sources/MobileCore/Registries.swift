import Combine
import Composition
import DocumentReview
import Foundation
import PreviewSupport
import ReaderCore
import SwiftUI

@MainActor package protocol WorkspaceViews {
  func log(_ path: String) -> AnyView
  func home() -> AnyView
  func folder(_ path: String) -> AnyView
  func reader(_ path: String) -> AnyView
  func continueReading() -> AnyView
  func places() -> AnyView
  func recent() -> AnyView
  func openServices() -> AnyView
  func browser(_ url: String) -> AnyView
  func services() -> AnyView
}

package struct PageKind: Identifiable {
  package let id: String
  package let render: @MainActor (any WorkspaceViews, String) -> AnyView
}
package struct HomeSection: Identifiable {
  package let id: String
  package let order: Int
  package let render: @MainActor (any WorkspaceViews) -> AnyView
}
package struct LocationResolver: Identifiable {
  package let id: String
  package let matches: @MainActor (String) -> [Location]
  init(id: String, _ resolve: @escaping @MainActor (String) -> Location?) {
    self.id = id
    self.matches = { resolve($0).map { [$0] } ?? [] }
  }
  init(id: String, all: @escaping @MainActor (String) -> [Location]) {
    self.id = id
    self.matches = all
  }
  @MainActor package func resolve(_ text: String) -> Location? { matches(text).first }
  @MainActor package static func candidates(_ text: String, resolvers: [Self], hosts: [Profile])
    -> [Location]
  {
    var results: [Location] = []
    for target in resolvers.flatMap({ $0.matches(text) }) {
      var options = [target]
      if case .host(let name) = target {
        let known = hosts.filter { $0.host == name || $0.account + "@" + $0.host == name }
        if !known.isEmpty { options = known.map(Location.profile) }
      }
      for option in options where !results.contains(option) { results.append(option) }
    }
    return results
  }
}
struct DocumentObserver: Identifiable {
  let id: String
  let record: @MainActor (ReadDocument, inout Preferences) -> Void
}
/// What a host records about each document read: the observers of the host's realm only.
enum DocumentObservers: ContributionKey {
  typealias Entry = DocumentObserver
  static let plainName = "record of documents read"
  static let inherits = false
}
package enum ThumbnailLimit: ServiceKey { package typealias Value = Int }

/// The order Open Location offers what typed text could be, as build 44 offered it: the host's own resolvers in the
/// order its features gave them, then the app's.
enum LocationOrder {
  static let path = 1, port = 2, hostPort = 3, address = 4, pinned = 5, prompt = 6, remoteAddress = 7, host = 8
  static func service(_ kind: String) -> Int { ["port": port, "host-port": hostPort, "address": address][kind] ?? address }
}

struct BuiltInEntries: Feature {
  @Contribute(Pages.self) var pages
  @Contribute(Sections.self) var sections
  @Contribute(ReaderKeys.FileActions.self) var actions
  @Contribute(Locations.self) var locations
  func run(_ context: FeatureContext) async throws {
    try pages.add(.init(id: "home") { view, _ in view.home() })
    try pages.add(.init(id: "folder") { view, path in view.folder(path) })
    try pages.add(.init(id: "tabs") { view, _ in view.openServices() })
    try pages.add(.init(id: "service") { view, url in view.browser(url) })
    for kind in ["document", "image"] {
      try pages.add(.init(id: kind) { view, path in view.reader(path) })
    }
    try sections.add(.init(id: "continue", order: 0) { $0.continueReading() })
    try sections.add(.init(id: "places", order: 1) { $0.places() })
    try sections.add(.init(id: "recent", order: 3) { $0.recent() })
    try sections.add(.init(id: "services", order: 4) { $0.services() })
    // A tap on a row opens it; the row's menu offers the same. A row's menu reads, with every plugin on: Follow log, Pin
    // or Unpin, Delete…, then Open, after the row's companions.
    try actions.add(BuiltInActions.open.offered(by: context))
    try locations.add(
      LocationResolver(id: "host") { input in
        guard !input.isEmpty, UInt16(input) == nil, !input.contains("/"),
          !input.contains(":") || input.contains("@"),
          input.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil
        else { return nil }
        return .host(input)
      }, order: LocationOrder.host)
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

struct PathResolverFeature: Feature {
  @Contribute(Locations.self) var locations
  @Need(Formats.self) var formats
  func run(_ context: FeatureContext) async throws {
    let formats = formats
    try locations.add(
      .init(id: "path") { input in
        guard !input.contains("://") else { return nil }
        return input.hasPrefix("~") || input.contains("/") || formats.descriptor(for: input) != nil
          ? .path(input) : nil
      }, order: LocationOrder.path)
  }
}
