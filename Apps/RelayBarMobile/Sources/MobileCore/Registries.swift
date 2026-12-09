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
  static let inherits = false
}
package enum ThumbnailLimit: ServiceKey { package typealias Value = Int }

/// The order of a file row's menu, as build 44 showed it with every plugin on: Follow log, Pin or Unpin, Delete…, then
/// Open. A row's companions come before all of them.
/// The action a tap on a file's row runs, as the app declares it: Open. Another plugin's row action, even one its host
/// realm sorts first, never takes the tap, and the tap runs nothing for a row Open does not show for.
package enum RowTap {
  package static let action = "open"
  @MainActor package static func item(_ registry: FileActionRegistry, _ context: FileActionContext)
    -> (action: FileActionContribution, placement: FileActionPlacement)?
  {
    registry.items(for: .mobileRow).first { $0.action.id == action && $0.action.isVisible(context) }
  }
}

enum FileMenuOrder {
  static let follow = 1, pin = 2, delete = 3, open = 4
}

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
    // A tap on a row opens it; the row's menu offers the same.
    try actions.add(
      FileActionContribution(
        id: RowTap.action, placements: [.mobileRow, .mobileFileMenu(order: FileMenuOrder.open)],
        title: { $0.target?.isFolder == true ? "Open Folder" : "Open" }, isVisible: { $0.target != nil }
      ) { action in
        if let target = action.target { action.host.open(target) }
      })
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

package let favoritesPlugin = PluginDescriptor(
  id: "favorites", title: "Pinned Places", summary: "Pin folders and files to Places.", symbol: "pin",
  isOnByDefault: true, group: .pages, position: 20)

extension MobilePlugin {
  /// Pinned Places: where it is placed, a host's saved pinned places are listed in Places and indexed for search, and a
  /// row's menu and the reader's bar pin and unpin. The list is read from the saved places through this declaration,
  /// so it is right on the first paint, before the node loads, and stays while the node has failed.
  static let pinnedPlaces = MobilePlugin(favoritesPlugin, declares: [.declare(MobileDeclarations.PinsPlaces.self, true)]) {
    place in
    guard let host = place.host else { return [] }
    return [FeatureNode("saved-files") { FavouritesFeature(host: host.id, preferences: place.preferences) }]
  }
  /// Prompt Search: an opened image's prompt text is kept, and `prompt:` in Go to finds it.
  static let promptSearch = MobilePlugin(PreviewPlugins.promptSearch) { place in
    guard let host = place.host else { return [] }
    return [FeatureNode("prompt-search") { PromptSearchFeature(host: host.id, preferences: place.preferences) }]
  }
}

/// Pinned Places' node: pinning and unpinning from a row's menu and the reader's bar.
struct FavouritesFeature: Feature {
  let host: UUID
  @Contribute(ReaderKeys.FileActions.self) var actions
  @Constant var preferences: PreferenceStore<Preferences>
  func run(_ context: FeatureContext) async throws {
    let preferences = preferences, host = host
    let isPinned: @MainActor @Sendable (FileActionContext) -> Bool = { action in
      guard let target = action.target else { return false }
      return preferences.value.places(for: host).contains { $0.path == target.path }
    }
    // Offered for every file and folder but the host's home folder, in a row's menu and on the reader's bar.
    try actions.add(
      FileActionContribution(
        id: "favourite", placements: [.mobileFileMenu(order: FileMenuOrder.pin), .mobileReaderBar(order: 0)],
        title: { isPinned($0) ? "Unpin" : "Pin" }, symbol: { isPinned($0) ? "pin.fill" : "pin" },
        isVisible: { action in
          guard let target = action.target else { return false }
          return target.path != preferences.value.homeFolders?[host]
        }
      ) { action in
        guard let target = action.target else { return }
        try preferences.update { $0.togglePin(.init(path: target.path, directory: target.isFolder), host: host) }
      })
  }
}

struct PromptSearchFeature: Feature {
  /// An image's prompt text is kept for search when it is read; no other file has one. The text is `PromptText`'s,
  /// the same RelayBar's library search reads: the image's companions' text, then a PNG's text chunks.
  static func recordsPrompt(_ doc: ReadDocument) -> Bool {
    switch doc.viewer { case .image: true; case .page, .video, .pdf: false }
  }
  /// How much of each part is kept per image.
  static let keptCharacters = 4096
  /// The text `prompt:` matches for an opened image: the parsed prompt first, kept as build 44 kept it (its first 4,096
  /// characters), so every image build 44 found is still found however long the companions or a ComfyUI graph are;
  /// then the wider text RelayBar's search reads, within the same bound. Nil when the image has neither.
  static func kept(_ doc: ReadDocument) -> String? {
    let parsed = doc.imagePrompt.map { String($0.prefix(keptCharacters)) }
    let wider = doc.promptText.flatMap { $0.isEmpty ? nil : String($0.prefix(keptCharacters)) }
    let parts = [parsed, wider].compactMap { $0 }
    return parts.isEmpty ? nil : parts.joined(separator: "\n")
  }
  let host: UUID
  @Constant var preferences: PreferenceStore<Preferences>
  @Contribute(Locations.self) var locations
  @Contribute(DocumentObservers.self) var observers
  func run(_ context: FeatureContext) async throws {
    try observers.add(
      .init(id: "image-prompt") { doc, preferences in
        guard Self.recordsPrompt(doc) else { return }
        var prompts = preferences.prompts ?? [:]
        prompts[host, default: [:]][doc.path] = Self.kept(doc)
        preferences.prompts = prompts
      })
    let preferences = preferences
    try locations.add(
      .init(
        id: "prompt",
        all: { input in
          guard input.hasPrefix("prompt:"), let entries = preferences.value.prompts?[host] else {
            return []
          }
          let query = input.dropFirst(7).trimmingCharacters(in: .whitespaces)
          guard !query.isEmpty else { return [] }
          return entries.keys.sorted().filter {
            entries[$0]?.localizedCaseInsensitiveContains(query) == true
          }.map(Location.path)
        }), order: LocationOrder.prompt)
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
