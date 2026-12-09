import Combine
import Composition
import Foundation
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
package struct FileAction: Identifiable {
  package let id: String
  package let title: String
  package var command: FileCommand = .ordinary
  package let perform: @MainActor (String, () -> Void) throws -> Void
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

struct BuiltInEntries: Feature {
  @Contribute(Pages.self) var pages
  @Contribute(Sections.self) var sections
  @Contribute(FileActions.self) var actions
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
    try actions.add(.init(id: "open", title: "Open") { _, open in open() })
    try locations.add(
      .init(id: "host") { input in
        guard !input.isEmpty, UInt16(input) == nil, !input.contains("/"),
          !input.contains(":") || input.contains("@"),
          input.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil
        else { return nil }
        return .host(input)
      })
  }
}

struct FavouritesFeature: Feature {
  let host: UUID
  @Contribute(FileActions.self) var actions
  @Need(Profiles.self) var preferences
  func run(_ context: FeatureContext) async throws {
    let preferences = preferences
    try actions.add(
      .init(id: "favourite", title: "Pin") { path, _ in
        try preferences.update { $0.togglePin(.init(path: path, directory: false), host: host) }
      })
  }
}

struct PromptSearchFeature: Feature {
  /// An image's prompt is kept for search when it is read; no other file has one.
  static func recordsPrompt(_ doc: ReadDocument) -> Bool {
    switch doc.viewer { case .image: true; case .page, .video, .pdf: false }
  }
  let host: UUID
  @Need(Profiles.self) var preferences
  @Contribute(Locations.self) var locations
  @Contribute(DocumentObservers.self) var observers
  func run(_ context: FeatureContext) async throws {
    try observers.add(
      .init(id: "image-prompt") { doc, preferences in
        guard Self.recordsPrompt(doc) else { return }
        var prompts = preferences.prompts ?? [:]
        prompts[host, default: [:]][doc.path] = doc.imagePrompt.map { String($0.prefix(4096)) }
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
        }))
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
      })
  }
}
