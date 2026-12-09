import Composition
import CompositionFixtures
import Foundation
import PreviewSupport
import ReaderCore
import Testing

@testable import MobileCore

/// No host, screen or menu names an action: outside the files that define actions, by their paths, production code names
/// one only where a feature gives it, and holds no literal equal to an action's id, unless the literal means something
/// else in that file. The ids are a host's real registry, with every plugin on. A place runs what the actions declare.
@Test(.timeLimit(.minutes(1))) @MainActor func noProductionCodeOutsideTheActionsNamesAnAction() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"), readerPlugins: MobileComposition.readerPlugins,
    keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  core.demand.show(profile.id, in: UUID())
  try core.profiles.update { value in
    for plugin in [logPlugin, deletePlugin, networkPlugin, pinsPlugin, PreviewPlugins.promptSearch, favoritesPlugin] {
      value.plugins.set(plugin, enabled: true)
    }
  }
  await core.runtime.settled()
  let registered = Set(core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries.map(\.id))
  await core.runtime.shutdown()
  #expect(registered.isSuperset(of: ["open", "delete", "pin-place", "open-companion", "move-place-up", "follow", "find"]))
  let found = try ActionNamingScan.namings(
    ids: registered, types: ["BuiltInActions", "LibraryActions", "MobileActions"],
    definitions: [
      "Packages/AppComposition/Sources/ReaderCore/BuiltInActions.swift",
      "Apps/RelayBarMobile/Sources/MobileCore/MobileActions.swift",
    ],
    folders: ["Apps/RelayBarMobile/Sources", "Packages/AppComposition/Sources"],
    allowing: [
      .init("Apps/RelayBarMobile/Sources/MobileCore/ReaderComments.swift", "open", because: "a comment's status"),
      .init("Apps/RelayBarMobile/Sources/MobileUI/MobileGallery.swift", "archive", because: "a made-up host's name"),
      .init("Packages/AppComposition/Sources/CompositionFixtures/DocumentReviewFixture.swift", "open", because: "a comment's status"),
      .init("Packages/AppComposition/Sources/Composition/PreferenceStore.swift", "previous", because: "a backup's extension"),
      .init("Packages/AppComposition/Sources/MarkdownRendering/ObsidianMarkdownCompatibility.swift", "open",
            because: "a kind of Markdown token"),
    ])
  #expect(found == [], "production code names an action outside the files that define actions")
}

/// The scan catches each way of naming an action without spelling its type, and flags nothing else.
@Test func theActionNamingScanCatchesEachDodge() throws {
  #expect(try ActionNamingScan.missedDodges() == [])
}
