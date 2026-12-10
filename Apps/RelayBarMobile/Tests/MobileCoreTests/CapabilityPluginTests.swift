import AppKit
import Composition
import CompositionFixtures
import CompositionUI
import Foundation
import ReaderCore
import SwiftUI
import Testing

@testable import MobileCore
@testable import MobileUI

/// A plugin written only in this test target. It declares host capabilities in its own definition, as any plugin may,
/// and runs one node that loads or fails. No production file may name it.
enum SampleCapabilityPlugin {
  static let descriptor = PluginDescriptor(
    id: "test-capabilities", title: "Sample Capabilities", summary: "Declares host capabilities for a test.",
    symbol: "testtube.2", isOnByDefault: true, group: PluginHeading(title: "Test", position: 100), position: 10)
  static let reason = "The sample node could not start."

  struct Node: Feature {
    let fails: Bool
    func run(_ context: FeatureContext) async throws {
      if fails { throw CompositionError(SampleCapabilityPlugin.reason) }
    }
  }

  static func plugin(_ declares: [PluginDeclaration], fails: Bool = false) -> Plugin {
    Plugin(describedBy: descriptor, declares: declares, nodes: [
      .at(MobileSites.Host.self) { _ in [FeatureNode("test.capabilities") { Node(fails: fails) }] }
    ])
  }

  /// Every capability a host's realm reads from what its plugins declare.
  static let everyCapability: [PluginDeclaration] = [
    .declare(MobileDeclarations.SavesData.self, true), .declare(MobileDeclarations.PinsPlaces.self, true),
    .declare(MobileDeclarations.PinsWebsites.self, true), .declare(MobileDeclarations.IndexesFiles.self, true),
    .declare(MobileDeclarations.ReachesOtherMachines.self, true), .declare(MobileDeclarations.Pages.self, LogFeature.page),
  ]
  /// The app's own plugins that declare those capabilities, switched off so the sample plugin is the only one.
  static let appsOwn = [dataSaverPlugin, favoritesPlugin, pinsPlugin, fileSearchPlugin, networkPlugin, logPlugin]
}

@MainActor private func composition(adding plugins: [Plugin]) async throws -> (MobileComposition, Profile, URL) {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"), plugins: MobileComposition.plugins + plugins,
    keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  return (core, profile, directory)
}

@MainActor private func show(_ core: MobileComposition, _ profile: Profile) async throws {
  core.demand.show(profile.id, in: UUID())
  let readers = core.runtime.port(Readers.self, realm: profile.realm)
  for await ready in readers.$value.map({ @Sendable in $0 != nil }).values where ready { break }
  await core.runtime.settled()
}

@MainActor private func workspace(_ core: MobileComposition, _ profile: Profile) -> HostWorkspace {
  HostWorkspace(
    core: core, profile: profile, profiles: core.profiles, initialRoute: nil, choose: { _ in }, resume: { _, _ in },
    add: { _ in }, settings: {}, hosts: {}, questions: ActionQuestions())
}

/// Each host capability is one any plugin may declare: with the app's own plugins that declare them off, a test-only
/// plugin declaring them in its own definition gets the behaviour that reads them, and the Plugins screens' report
/// names it as the plugin in effect for each.
@Test(.timeLimit(.minutes(1))) @MainActor func aCapabilityDeclaredByAnyPluginIsReadFromThatPlugin() async throws {
  let sample = SampleCapabilityPlugin.plugin(SampleCapabilityPlugin.everyCapability)
  let (core, profile, directory) = try await composition(adding: [sample])
  defer { try? FileManager.default.removeItem(at: directory) }
  let folder = "/srv/pinned"
  try core.profiles.update { value in
    for plugin in SampleCapabilityPlugin.appsOwn { value.set(plugin, for: profile.id, enabled: false) }
    value.togglePin(Place(path: folder, directory: true), host: profile.id)
  }
  try await show(core, profile)

  // What behaviour reads, each from the sample plugin alone.
  let catalog = core.catalog(for: profile)
  #expect(catalog.savesData, "SavesData: transfers held back, a folder's title, the deferred index")
  #expect(catalog.canPin, "PinsPlaces: pinning is offered")
  #expect(workspace(core, profile).pinned.map(\.path).contains(folder), "PinsPlaces: the saved places are listed")
  #expect(core.searchRoots(core.profiles.value)[profile.id]?.contains(folder) == true, "IndexesFiles and PinsPlaces")
  let elsewhere = ServiceAddress(port: 80, destination: "nas.invalid")
  #expect(core.missingPlugin(for: elsewhere, host: profile) == nil, "ReachesOtherMachines: nothing is missing")
  #expect(core.missingPlugin(page: LogFeature.page, path: "/srv/run.log", host: profile) == nil, "Pages")
  let place = core.declarations(for: profile)
  #expect(place.declares(MobileDeclarations.PinsWebsites.self), "PinsWebsites: pinned websites keep their pictures")
  #expect(place.declaring(MobileDeclarations.ReachesOtherMachines.self, true)?.id == SampleCapabilityPlugin.descriptor.id)

  // The report the Plugins screens draw from names the sample plugin as the one in effect, for each capability.
  let live = core.runtime.declarations(in: profile.realm)
  for capability in SampleCapabilityPlugin.everyCapability {
    let declaring = live.plugins(declaringKeyOf: capability).map(\.id)
    #expect(declaring == [SampleCapabilityPlugin.descriptor.id], "\(capability.name): \(declaring)")
  }
  #expect(core.composer.plugins.contains { $0.id == SampleCapabilityPlugin.descriptor.id }, "listed on the screens")
  let report = core.composer.report(of: SampleCapabilityPlugin.descriptor)
  #expect(report.places.map(\.realm) == [profile.realm])
  #expect(Set(report.inEffect.map(\.key)) == Set(SampleCapabilityPlugin.everyCapability.map(\.name)))
  #expect(report.places.first?.nodes.map(\.state) == [.running])
  for plugin in SampleCapabilityPlugin.appsOwn {
    #expect(core.composer.report(of: plugin).inEffect.isEmpty, "\(plugin.title) is off for the host")
  }
  await core.runtime.shutdown()
  #expect(try productionFilesNaming(["test-capabilities", "SampleCapabilityPlugin"]) == [])
}

/// A plugin whose node failed while what it declares still counts is reported as exactly that: the failure, with its
/// reason and Retry, and what is still in effect. The app's behaviour matches the report: the host still saves data.
@Test(.timeLimit(.minutes(1))) @MainActor func aPluginWhoseNodeFailedIsReportedWithWhatItStillDoes() async throws {
  let sample = SampleCapabilityPlugin.plugin([.declare(MobileDeclarations.SavesData.self, true)], fails: true)
  let (core, profile, directory) = try await composition(adding: [sample])
  defer { try? FileManager.default.removeItem(at: directory) }
  try core.profiles.update { $0.set(dataSaverPlugin, for: profile.id, enabled: false) }
  try await show(core, profile)

  let report = core.composer.report(of: SampleCapabilityPlugin.descriptor)
  let failing = try #require(report.failing.first)
  #expect(failing.id == profile.realm + "/test.capabilities")
  #expect(failing.state == .failed && failing.canRetry)
  #expect(failing.reason == SampleCapabilityPlugin.reason)
  #expect(report.isFailingWhileInEffect)
  #expect(report.stillInEffect == "Still in effect: Saves data")
  // Behaviour reads the same catalog: the host saves data, the thumbnail limit on a costly network is nil.
  #expect(core.catalog(for: profile).savesData)
  #expect(core.runtime.declarations(in: profile.realm).plugins(declaring: MobileDeclarations.SavesData.self).map(\.id) == [SampleCapabilityPlugin.descriptor.id])
  core.transferPolicy.receive(expensive: true, constrained: false, moved: true)
  #expect(workspace(core, profile).thumbnailLimit == 0)
  await core.runtime.shutdown()
}

/// Pinned Places' list is read from the saved places through what the host's plugins declare, as build 44 read it:
/// right on the first paint, before any node of the host has loaded, the same once they have, and empty while the
/// plugin is off for the host.
@Test(.timeLimit(.minutes(1))) @MainActor func pinnedPlacesAreRightOnTheFirstPaint() async throws {
  let (core, profile, directory) = try await composition(adding: [])
  defer { try? FileManager.default.removeItem(at: directory) }
  let folder = "/srv/pinned"
  try core.profiles.update { $0.togglePin(Place(path: folder, directory: true), host: profile.id) }
  #expect(core.runtime.service(Readers.self, realm: profile.realm) == nil, "nothing of the host has loaded")
  let first = workspace(core, profile)
  #expect(first.canPin)
  let saved = core.profiles.value.places(for: profile.id)
  #expect(saved.contains { $0.path == folder })
  #expect(first.pinned == saved, "listed before the node loads: no 'Pin a folder' and no 'Pin' button")
  try await show(core, profile)
  #expect(workspace(core, profile).pinned == saved)
  try core.profiles.update { $0.set(favoritesPlugin, for: profile.id, enabled: false) }
  #expect(workspace(core, profile).pinned.isEmpty, "off for the host, as at build 44")
  #expect(!workspace(core, profile).canPin)
  await core.runtime.shutdown()
}

/// Data Saver's effect is a declaration known when the tree is planned: on a costly network a host's first paint
/// starts no thumbnail fetch, before Data Saver's node has loaded. Off, the full limit.
@Test(.timeLimit(.minutes(1))) @MainActor func theThumbnailLimitFollowsDataSaverFromTheFirstPaint() async throws {
  let (core, profile, directory) = try await composition(adding: [])
  defer { try? FileManager.default.removeItem(at: directory) }
  core.transferPolicy.receive(expensive: true, constrained: false, moved: true)
  #expect(core.runtime.service(ThumbnailLimit.self, realm: profile.realm) == nil, "Data Saver's node has not loaded")
  #expect(workspace(core, profile).thumbnailLimit == 0)
  try core.profiles.update { $0.set(dataSaverPlugin, for: profile.id, enabled: false) }
  #expect(workspace(core, profile).thumbnailLimit == DocumentCache.thumbnailSourceLimit)
  core.transferPolicy.receive(expensive: false, constrained: false, moved: true)
  try core.profiles.update { $0.set(dataSaverPlugin, for: profile.id, enabled: true) }
  #expect(workspace(core, profile).thumbnailLimit == DocumentCache.thumbnailSourceLimit)
  await core.runtime.shutdown()
}

private func productionFilesNaming(_ names: [String]) throws -> [String] {
  let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Sources")
  let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?
    .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
  return try files.filter { url in
    let text = try String(contentsOf: url, encoding: .utf8)
    return names.contains { text.contains($0) }
  }.map(\.lastPathComponent)
}

/// Every offer the Plugins screens list for any plugin has a reader in production, with every plugin on and a host
/// shown: a feature that needs or collects it, or a screen that reads it through the runtime.
@Test(.timeLimit(.minutes(1))) @MainActor func everyOfferAPluginIsListedWithHasAReader() async throws {
  QuietWindow.prepareTestProcess()
  let (core, profile, directory) = try await composition(adding: [])
  defer { try? FileManager.default.removeItem(at: directory) }
  try core.profiles.update { value in
    for plugin in MobileComposition.plugins.descriptors { value.plugins.set(plugin, enabled: true) }
  }
  try await show(core, profile)
  // The host's screens read what the plugins offer as a person opens them, drawn off screen: the workspace's home, a
  // folder, a document and the location field it opens; and a website on another machine, which asks before it loads
  // anything. Only what the app's own modules read counts (`OfferReaders`): the gallery and the tests are not the app.
  for route in [nil, Route.folder("/"), Route.document("/notes.md")] {
    draw(
      HostWorkspace(
        core: core, profile: profile, profiles: core.profiles, initialRoute: route, choose: { _ in },
        resume: { _, _ in }, add: { _ in }, settings: {}, hosts: {}, questions: ActionQuestions()))
    await core.runtime.settled()
  }
  draw(
    GoPage(
      workspace: workspace(core, profile), fromHome: true, hosts: core.profiles.value.hosts, states: core.states.values))
  let browser = ServiceBrowser()
  let address = try #require(ServiceAddress.external("http://dashboard:6006/", profile: profile))
  await browser.start(
    core: core, profile: profile, address: address, generation: 1, routes: [.privateName, .network],
    requested: nil, remembered: nil, saveTitle: { _ in })
  browser.stop()
  let offers = OfferReaders.offers(core.composer)
  #expect(!offers.isEmpty)
  let unread = OfferReaders.unread(offers, runtime: core.runtime, appModules: shippedModules)
  #expect(unread == [], "\(unread)")
  await core.runtime.shutdown()
}

/// Draws `screen` off screen at phone size, as a person would see it, and lets its first tasks start.
@MainActor private func draw(_ screen: some View) {
  let size = NSSize(width: 390, height: 844)
  let host = NSHostingView(rootView: NavigationStack { screen })
  let window = QuietWindow(size: size)
  window.contentView = host
  host.frame = NSRect(origin: .zero, size: size)
  host.layoutSubtreeIfNeeded()
  host.display()
  window.contentView = nil
}

/// The modules the mobile app ships: the libraries its app target links. Only their reads count as the app's
/// (`theShippedModulesLinkNoTestSupport` holds the list to the package).
let shippedModules: Set<String> = ["MobileCore", "MobileUI"]

/// What the app target links is MobileUI, which links MobileCore: those are the modules it ships, and neither links
/// nor imports test support; the gallery that draws screens from fixtures is a target of its own.
@Test func theShippedModulesLinkNoTestSupport() throws {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  let manifest = try String(contentsOf: root.appendingPathComponent("Package.swift"), encoding: .utf8)
  let project = try String(contentsOf: root.appendingPathComponent("RelayBarMobile.xcodeproj/project.pbxproj"), encoding: .utf8)
  #expect(ShippedModules.linkedProducts(inProject: project) == ["MobileUI"])
  #expect(ShippedModules.declaration(of: "MobileUI", inManifest: manifest)?.contains("\"MobileCore\"") == true)
  #expect(ShippedModules.problems(shippedModules, manifest: manifest, sources: root.appendingPathComponent("Sources")) == [])
  #expect(ShippedModules.declaration(of: "MobileGallery", inManifest: manifest)?.contains("CompositionFixtures") == true)
}
