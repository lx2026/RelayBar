import Composition
import Foundation
import ReaderCore
import Testing

@testable import MobileCore
@testable import MobileUI

@MainActor private func composition(_ readerPlugins: [ReaderPlugin] = MobileComposition.readerPlugins)
  throws -> (MobileComposition, DemoHost, URL)
{
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"), readerPlugins: readerPlugins, keys: DemoKeys()
  ) { _, _, _ in demo }
  return (core, demo, directory)
}

/// A host's files are listed as their kinds from the first paint: before the host's realm has loaded anything, a
/// HEIC, WebP or GIF is an image wherever More Image Formats is placed for the host, and another file where it is
/// not; the folder rows know at once whether the host saves data. Every list asks the same catalog: a folder, Recent,
/// the iPad's columns and search results.
@Test(.timeLimit(.minutes(1))) @MainActor func aHostsListsAreRightFromTheFirstPaint() async throws {
  let (core, demo, directory) = try composition()
  defer { try? FileManager.default.removeItem(at: directory) }
  let profile = try await demo.install(in: core)
  // Nothing of the host's realm is mounted yet: the catalog reads the tree the app would set for the host.
  #expect(core.runtime.service(Readers.self, realm: profile.realm) == nil)
  let catalog = core.catalog(for: profile)
  for name in ["a.heic", "a.webp", "a.gif"] {
    #expect(catalog.kinds.facts(forName: name).id == "image", "\(name)")
    #expect(imageFile(name, kinds: catalog.kinds) && FolderTile(name, kinds: catalog.kinds) == .thumbnail, "\(name)")
  }
  #expect(catalog.savesData == core.profiles.value.enabled(dataSaverPlugin, host: profile.id))

  // Switched off for the host: the catalog says so at once, with nothing loaded.
  try core.profiles.update {
    $0.set(moreImagesPlugin, for: profile.id, enabled: false)
    $0.set(dataSaverPlugin, for: profile.id, enabled: true)
  }
  #expect(catalog.kinds.facts(forName: "a.heic").id == "file")
  #expect(!imageFile("a.heic", kinds: catalog.kinds))
  #expect(catalog.savesData)

  // Live, the realm's placements answer the same, and the first answer never changes as its nodes load.
  core.demand.show(profile.id, in: UUID())
  var seen: [Bool] = []
  let watch = catalog.$declarations.sink { seen.append(PlaceKinds(core.kinds, $0).facts(forName: "a.heic").id == "image") }
  while core.runtime.service(Readers.self, realm: profile.realm) == nil {
    try await Task.sleep(for: .milliseconds(10))
  }
  await core.runtime.settled()
  watch.cancel()
  #expect(seen.allSatisfy { !$0 }, "a HEIC never lists as an image while More Image Formats is off: \(seen)")
  #expect(core.runtime.service(Readers.self, realm: profile.realm)?.kind(of: "a.heic").id == "file")
  await core.runtime.shutdown()
}

/// A kind addition from any reader plugin the app mounts, the test-only plugin's included, reaches every list, the
/// host's formats and companion grouping through the catalog.
@Test(.timeLimit(.minutes(1))) @MainActor func aMountedPluginsKindAdditionReachesRowsAndFormats() async throws {
  let (core, demo, directory) = try composition(MobileComposition.readerPlugins + [SampleKindPlugin.plugin])
  defer { try? FileManager.default.removeItem(at: directory) }
  let profile = try await demo.install(in: core)
  let name = "a." + SampleKindPlugin.addedExt
  let kinds = core.placeKinds(for: profile)
  #expect(kinds.facts(forName: name).id == "image")
  #expect(imageFile(name, kinds: kinds) && FolderTile(name, kinds: kinds) == .thumbnail)
  #expect(kinds.mediaExtensions.contains(SampleKindPlugin.addedExt), "it owns companions as an image")
  core.demand.show(profile.id, in: UUID())
  while core.runtime.service(Formats.self, realm: profile.realm) == nil {
    try await Task.sleep(for: .milliseconds(10))
  }
  await core.runtime.settled()
  #expect(core.runtime.service(Formats.self, realm: profile.realm)?.descriptor(for: name)?.id == "image")
  await core.runtime.shutdown()
}
