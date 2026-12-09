import Composition
import CompositionUI
import Foundation
import HouseStyle
import PreviewSupport
import ReaderCore
import Testing

@testable import MobileCore
@testable import MobileUI

/// Each real plugin that declares something, on for a host, with the node its file names forced to fail. What the
/// Plugins screens report (what is still in effect, what is not working until fixed) is compared with what the code a
/// screen calls does: an effect the plugin's file says holds from the declaration alone still acts, and one it says
/// needs the failed node does not. The behaviour is the one a person saw at 8e6d4d5 with the node failed, read through
/// the same declarations and services; only the report's wording follows the plugin's file now.
private let reason = "Failed for this check."

@MainActor private func failing(
  _ plugin: PluginDescriptor, node: String, files: [String: Data] = [:], readerLoads: Bool = true
) async throws -> (MobileComposition, Profile, URL) {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  let demo = try DemoHost(extra: files)
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"),
    plugins: MobileComposition.plugins.failing(plugin, node: node, reason: reason), keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  try core.profiles.update { $0.plugins.set(plugin, enabled: true) }
  core.demand.show(profile.id, in: UUID())
  if readerLoads {
    let readers = core.runtime.port(Readers.self, realm: profile.realm)
    for await ready in readers.$value.map({ @Sendable in $0 != nil }).values where ready { break }
  }
  await core.runtime.settled()
  return (core, profile, directory)
}

@MainActor private func workspace(_ core: MobileComposition, _ profile: Profile) -> HostWorkspace {
  HostWorkspace(
    core: core, profile: profile, profiles: core.profiles, initialRoute: nil, choose: { _ in }, resume: { _, _ in },
    add: { _ in }, settings: {}, hosts: {})
}

/// The report for the host's place: the node failed there, and the two lines the screens draw under the failure.
@MainActor private func expectReport(
  _ core: MobileComposition, _ plugin: PluginDescriptor, node: String, profile: Profile,
  still: String?, notWorking: String?, sourceLocation: SourceLocation = #_sourceLocation
) {
  let report = core.composer.report(of: plugin)
  #expect(report.failing.map(\.id).contains(profile.realm + "/" + node), "\(report.failing)", sourceLocation: sourceLocation)
  #expect(report.stillInEffect == still, sourceLocation: sourceLocation)
  #expect(report.notWorking == notWorking, sourceLocation: sourceLocation)
  // The row the list draws carries the same two lines.
  let row = core.composer.rows(hostRealms: nil, realmTitle: { $0 }).flatMap(\.rows).first { $0.plugin.id == plugin.id }
  #expect(row?.status?.stillInEffect == still, sourceLocation: sourceLocation)
  #expect(row?.status?.notWorking == notWorking, sourceLocation: sourceLocation)
}

@Test(.timeLimit(.minutes(1))) @MainActor func dataSaverStillSavesDataWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failing(dataSaverPlugin, node: "thumbnail-budget")
  defer { try? FileManager.default.removeItem(at: directory) }
  expectReport(core, dataSaverPlugin, node: "thumbnail-budget", profile: profile,
               still: "Still in effect: Saves data", notWorking: nil)
  #expect(core.catalog(for: profile).savesData)
  core.transferPolicy.costly = true
  #expect(workspace(core, profile).thumbnailLimit == 0, "no thumbnails on a costly network, from the declaration")
  await core.runtime.shutdown()
}

@Test(.timeLimit(.minutes(1))) @MainActor func pinnedPlacesStillListsPlacesWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failing(favoritesPlugin, node: "saved-files")
  defer { try? FileManager.default.removeItem(at: directory) }
  try core.profiles.update { $0.togglePin(Place(path: "/srv/pinned", directory: true), host: profile.id) }
  expectReport(core, favoritesPlugin, node: "saved-files", profile: profile,
               still: "Still in effect: Lists pinned places", notWorking: nil)
  #expect(workspace(core, profile).pinned.map(\.path).contains("/srv/pinned"))
  #expect(core.searchRoots(core.profiles.value)[profile.id]?.contains("/srv/pinned") == true)
  await core.runtime.shutdown()
}

/// File Search's node also gives the host's files (`Files`), and its fallback, plain browsing, is mounted only while
/// the plugin is off: with the node failed the host's folders do not load, as at 8e6d4d5.
@Test(.timeLimit(.minutes(1))) @MainActor func fileSearchDoesNotIndexWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failing(fileSearchPlugin, node: "search.files", readerLoads: false)
  defer { try? FileManager.default.removeItem(at: directory) }
  expectReport(core, fileSearchPlugin, node: "search.files", profile: profile, still: nil,
               notWorking: "Not working until fixed: Indexes files (Failed: \(reason))")
  #expect(workspace(core, profile).fileSearch.value as NameIndex? == nil, "the location field finds no indexed file")
  #expect(core.runtime.service(Files.self, realm: profile.realm) == nil, "the host's folders do not load")
  await core.runtime.shutdown()
}

@Test(.timeLimit(.minutes(1))) @MainActor func pinnedWebsitesKeepsNoneWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failing(pinsPlugin, node: "services.pins")
  defer { try? FileManager.default.removeItem(at: directory) }
  try core.profiles.update { $0.pinnedServices = [profile.id: [ServiceAddress(port: 8080)]] }
  expectReport(core, pinsPlugin, node: "services.pins", profile: profile, still: nil,
               notWorking: "Not working until fixed: Keeps pinned websites (Failed: \(reason))")
  #expect(workspace(core, profile).pins.isEmpty, "Home shows no pinned website")
  await core.runtime.shutdown()
}

@Test(.timeLimit(.minutes(1))) @MainActor func logFollowGivesNoPageWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failing(logPlugin, node: "pages.follow")
  defer { try? FileManager.default.removeItem(at: directory) }
  expectReport(core, logPlugin, node: "pages.follow", profile: profile, still: nil,
               notWorking: "Not working until fixed: Gives the log page (Failed: \(reason))")
  #expect(!core.runtime.contributions(Pages.self, realm: profile.realm).entries.contains { $0.id == LogFeature.page })
  #expect(core.missingPlugin(page: LogFeature.page, path: "/srv/run.log", host: profile) == nil, "no notice")
  await core.runtime.shutdown()
}

@Test(.timeLimit(.minutes(1))) @MainActor func theHostsNetworkOpensNoOtherMachineWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failing(networkPlugin, node: "routes.network")
  defer { try? FileManager.default.removeItem(at: directory) }
  expectReport(core, networkPlugin, node: "routes.network", profile: profile, still: nil,
               notWorking: "Not working until fixed: Opens other machines (Failed: \(reason))")
  #expect(core.runtime.service(NetworkAccess.self, realm: profile.realm) == nil)
  let elsewhere = ServiceAddress(port: 80, destination: "nas.invalid")
  #expect(core.missingPlugin(for: elsewhere, host: profile) == nil, "no notice")
  await core.runtime.shutdown()
}

@Test(.timeLimit(.minutes(1))) @MainActor func notebookPreviewListsButDoesNotOpenWithItsNodeFailed() async throws {
  let path = DemoHost.folder + "/cells.ipynb"
  let (core, profile, directory) = try await failing(
    PreviewPlugins.notebook, node: "preview.notebook", files: [path: Data(#"{"cells":[]}"#.utf8)])
  defer { try? FileManager.default.removeItem(at: directory) }
  expectReport(core, PreviewPlugins.notebook, node: "preview.notebook", profile: profile, still: nil,
               notWorking: "Not working until fixed: Shows .ipynb files (Failed: \(reason))")
  #expect(core.placeKinds(for: profile).facts(forName: path).id == "notebook", "listed as a notebook")
  let reader = try #require(core.runtime.service(Readers.self, realm: profile.realm))
  await #expect(throws: (any Error).self) { try await reader.open(path) }
  await core.runtime.shutdown()
}

@Test(.timeLimit(.minutes(1))) @MainActor func tablePreviewListsButDoesNotOpenWithItsNodeFailed() async throws {
  let path = DemoHost.folder + "/rows.csv"
  let (core, profile, directory) = try await failing(
    PreviewPlugins.table, node: "preview.table", files: [path: Data("a,b\n1,2\n".utf8)])
  defer { try? FileManager.default.removeItem(at: directory) }
  expectReport(core, PreviewPlugins.table, node: "preview.table", profile: profile, still: nil,
               notWorking: "Not working until fixed: Shows .csv, .tsv files (Failed: \(reason))")
  #expect(core.placeKinds(for: profile).facts(forName: path).id == "table", "listed as a table")
  let reader = try #require(core.runtime.service(Readers.self, realm: profile.realm))
  await #expect(throws: (any Error).self) { try await reader.open(path) }
  await core.runtime.shutdown()
}

@Test(.timeLimit(.minutes(1))) @MainActor func moreImageFormatsStillAddsItsTypesWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failing(PreviewPlugins.moreImages, node: "preview.more-images")
  defer { try? FileManager.default.removeItem(at: directory) }
  expectReport(core, PreviewPlugins.moreImages, node: "preview.more-images", profile: profile,
               still: "Still in effect: Adds file types .bmp, .gif, .heic, .heif, .tif, .tiff, .webp", notWorking: nil)
  #expect(core.placeKinds(for: profile).facts(forName: "photo.webp").id == "image")
  let formats = try #require(core.runtime.service(Formats.self, realm: profile.realm))
  #expect(formats.descriptor(for: "photo.webp")?.id == "image", "a WebP file opens as an image")
  await core.runtime.shutdown()
}

@Test(.timeLimit(.minutes(1))) @MainActor func paperAppearanceStillDrawsPaperWithItsNodeFailed() async throws {
  let (core, profile, directory) = try await failing(PaperAppearance.plugin, node: "paper-appearance")
  defer { try? FileManager.default.removeItem(at: directory) }
  expectReport(core, PaperAppearance.plugin, node: "paper-appearance", profile: profile,
               still: "Still in effect: Paper colours", notWorking: nil)
  #expect(PaperAppearance.form(core.declarations(for: profile)) == .paper, "the host's documents are drawn on paper")
  await core.runtime.shutdown()
}

/// Every real plugin that declares something is checked above, so a new one needs its own case.
@Test func everyRealPluginThatDeclaresSomethingHasACase() {
  let checked: Set<String> = [
    dataSaverPlugin.id, favoritesPlugin.id, fileSearchPlugin.id, pinsPlugin.id, logPlugin.id, networkPlugin.id,
    PreviewPlugins.notebook.id, PreviewPlugins.table.id, PreviewPlugins.moreImages.id, PaperAppearance.plugin.id,
  ]
  let declaring = Set(MobileComposition.plugins.filter { !$0.declarations.isEmpty }.compactMap(\.descriptor?.id))
  #expect(declaring == checked)
}

/// Q3 of the fourth review: a host's scenes and its documents draw in one form, read from what the host's realm
/// declares, right on the first paint before any node of the host loads, and following the host's own choice.
@Test(.timeLimit(.minutes(1))) @MainActor func aHostsPaperFormComesFromOneSourceFromTheFirstPaint() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"), plugins: MobileComposition.plugins,
    keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  #expect(core.runtime.status(profile.realm + "/paper-appearance") == nil, "nothing of the host has loaded")
  #expect(workspace(core, profile).place.form == .paper, "the host's scenes are on paper from the first paint")
  #expect(core.catalog(for: profile).form == .paper, "the host's documents read the same")
  try core.profiles.update { $0.set(PaperAppearance.plugin, for: profile.id, enabled: false) }
  #expect(workspace(core, profile).place.form == .standard, "off for the host")
  await core.runtime.shutdown()
}
