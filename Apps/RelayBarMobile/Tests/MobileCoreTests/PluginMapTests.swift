import Composition
import CompositionUI
import Foundation
import HouseStyle
import PreviewSupport
import Testing

@testable import MobileCore

/// The Plugins screens against the running tree: what each plugin declares is mounted, and what a switch names is what
/// it changes. Everything runs in process against the demo host.
@MainActor private func withDemo(
  _ body: (MobileComposition, Profile, PreferenceStore<Preferences>) async throws -> Void
) async throws {
  let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: dir) }
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: dir, cache: dir.appending(path: "cache"), readerPlugins: MobileComposition.readerPlugins, keys: DemoKeys()
  ) { _, _, _ in demo }
  do {
    let profile = try await demo.install(in: core)
    core.runtime.service(Demand.self)?.show(profile.id, in: UUID())
    let until = ContinuousClock.now + .seconds(15)
    while core.runtime.service(Readers.self, realm: profile.realm) == nil, ContinuousClock.now < until {
      try await Task.sleep(for: .milliseconds(10))
    }
    await core.runtime.settled()
    let prefs = try #require(core.runtime.service(Profiles.self))
    try await body(core, profile, prefs)
  } catch {
    await core.runtime.shutdown()
    throw error
  }
  await core.runtime.shutdown()
}

/// Each wanted feature's generation; a feature that came, went or loaded again shows as a difference.
@MainActor private func generations(_ runtime: FeatureRuntime) -> [String: UInt64] {
  Dictionary(runtime.statuses.map { ($0.id, $0.generation) }, uniquingKeysWith: { first, _ in first })
}

private func changed(_ before: [String: UInt64], _ after: [String: UInt64]) -> Set<String> {
  Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }
}

/// Waits until nothing has loaded again for a moment, so a reload that follows a reload is counted.
@MainActor private func settle(_ runtime: FeatureRuntime) async throws {
  await runtime.settled()
  var last = generations(runtime)
  for _ in 0..<20 {
    try await Task.sleep(for: .milliseconds(50))
    await runtime.settled()
    let next = generations(runtime)
    if next == last { return }
    last = next
  }
}

@Test @MainActor func everyFeatureAPluginDeclaresIsMountedWhileItIsOn() async throws {
  try await withDemo { core, profile, prefs in
    try prefs.update { value in
      for plugin in MobileComposition.plugins { value.plugins.set(plugin, enabled: true) }
    }
    try await settle(core.runtime)
    let mounted = Set(core.runtime.graph.nodes.map(\.id))
    for plugin in MobileComposition.plugins {
      for feature in plugin.features {
        #expect(mounted.contains(feature), "\(plugin.id): \(feature)")
      }
      for feature in plugin.realmRelativeFeatures {
        #expect(mounted.contains(profile.realm + "/" + feature), "\(plugin.id): \(feature)")
      }
    }
  }
}

/// A plugin both apps offer has one title, summary, icon and default, from one definition; Prompt Search has the
/// Mac's icon.
@Test func aPluginBothAppsOfferHasOneTitleSummaryAndIcon() throws {
  let shared = [
    PreviewPlugins.notebook, PreviewPlugins.table, PreviewPlugins.moreImages, PreviewPlugins.promptSearch,
    PaperAppearance.plugin,
  ]
  for plugin in shared {
    let mine = try #require(MobileComposition.plugins.first { $0.id == plugin.id })
    #expect([mine.title, mine.summary, mine.symbol] == [plugin.title, plugin.summary, plugin.symbol])
    #expect(mine.isOnByDefault == plugin.isOnByDefault)
  }
  #expect(MobileComposition.plugins.first { $0.id == "prompt-search" }?.symbol == "text.magnifyingglass")
}

/// Switching a plugin off and on again changes exactly the features its page names, each way.
@MainActor private func expectSwitchChangesWhatItNames(_ id: String) async throws {
  try await withDemo { core, _, prefs in
    let plugin = try #require(MobileComposition.plugins.first { $0.id == id })
    let composer = core.composer
    try await settle(core.runtime)
    #expect(composer.isEnabled(plugin), "\(id) starts on")
    let named = Set(composer.changes(switching: plugin))
    #expect(!named.isEmpty)
    for on in [false, true] {
      let before = generations(core.runtime)
      try prefs.update { $0.plugins.set(plugin, enabled: on) }
      // A dependent reloads once the feature it needs offers again, which a loaded Mac can delay past `settle`'s
      // quiet moment: wait for every named node to have loaded again (the limit only catches a hang), then settle
      // so a further reload is still counted.
      let until = ContinuousClock.now + .seconds(60)
      while !named.isSubset(of: changed(before, generations(core.runtime))), ContinuousClock.now < until {
        await core.runtime.settled()
        try await Task.sleep(for: .milliseconds(10))
      }
      try await settle(core.runtime)
      let after = generations(core.runtime)
      let actual = changed(before, after)
      #expect(
        actual == named,
        "\(id) \(on ? "on" : "off"): changed \(actual.sorted()), named \(named.sorted())")
    }
  }
}

@Test func switchingDataSaverChangesWhatItsPageNames() async throws {
  try await expectSwitchChangesWhatItNames("data-saver")
}

@Test func switchingMoreImageFormatsChangesWhatItsPageNames() async throws {
  try await expectSwitchChangesWhatItNames(PreviewPlugins.moreImages.id)
}

/// More Image Formats is chosen for each host as Notebook Preview and Table Preview are: its page shows the host with
/// its feature and a choice, and a host's own choice is what that host's readers follow.
@Test @MainActor func moreImageFormatsIsChosenForEachHostAsNotebookAndTableAre() async throws {
  try await withDemo { core, profile, prefs in
    let composer = core.composer
    let plugins = ["more-images", "notebook-preview", "table-preview"].compactMap { id in
      MobileComposition.plugins.first { $0.id == id }
    }
    #expect(plugins.count == 3)
    for plugin in plugins {
      #expect(composer.isChosenPerHost(plugin), "\(plugin.id)")
      #expect(composer.hostRealms(of: plugin).map(\.id) == [profile.realm], "\(plugin.id)")
      #expect(composer.graph.nodes.contains { $0.container == profile.realm && composer.owns(plugin, $0) }, "\(plugin.id)")
    }
    let images = plugins[0]
    await composer.setHostChoice(.off, for: images, in: profile.realm)
    try await settle(core.runtime)
    #expect(!prefs.value.enabled(images, host: profile.id))
    #expect(prefs.value.plugins.isEnabled(images))
    #expect(core.runtime.status(profile.realm + "/preview.more-images") == nil)
    #expect(core.runtime.status("preview.more-images") != nil)
    #expect(
      core.runtime.service(Formats.self, realm: profile.realm)?.descriptor(for: "a.webp") == nil)
    #expect(core.runtime.service(Formats.self)?.descriptor(for: "a.webp")?.id == "image")
    #expect(composer.changes(switching: images) == ["formats", "preview.more-images"])
  }
}

@Test func switchingTablePreviewChangesWhatItsPageNames() async throws {
  try await expectSwitchChangesWhatItNames(PreviewPlugins.table.id)
}

@Test func switchingPaperAppearanceChangesWhatItsPageNames() async throws {
  try await expectSwitchChangesWhatItNames(PaperAppearance.plugin.id)
}

/// A preference file written before this change, with global and per-host plugin choices, loads unchanged: every
/// switch is where it was and the file is not rewritten.
@Test @MainActor func aPreferenceFileOfTodaysShapeLoadsWithEverySwitchWhereItWas() async throws {
  let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: dir) }
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  let saved = """
    {"preferences":{"history":[],"hostPlugins":["00000000-0000-4000-8000-000000000001",\
    {"more-images":true,"prompt-search":false}],"hosts":[{"account":"reader","host":"lab.invalid",\
    "id":"00000000-0000-4000-8000-000000000001","port":22}],"plugins":{"more-images":false,"table-preview":false}},\
    "version":1}
    """
  let url = dir.appending(path: "preferences.json")
  try Data(saved.utf8).write(to: url)
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: dir, cache: dir.appending(path: "cache"), readerPlugins: MobileComposition.readerPlugins, keys: DemoKeys()
  ) { _, _, _ in demo }
  await core.runtime.settled()
  let prefs = try #require(core.runtime.service(Profiles.self))
  let host = try #require(prefs.value.hosts.first)
  for plugin in MobileComposition.plugins {
    let global = ["more-images", "table-preview"].contains(plugin.id) ? false : plugin.isOnByDefault
    #expect(prefs.value.plugins.isEnabled(plugin) == global, "\(plugin.id)")
    #expect(core.composer.isEnabled(plugin) == global, "\(plugin.id)")
    let onHost = ["more-images": true, "prompt-search": false][plugin.id] ?? global
    #expect(prefs.value.enabled(plugin, host: host.id) == onHost, "\(plugin.id) on the host")
  }
  #expect(core.composer.hostChoice(for: moreImagesPlugin, in: host.realm) == .on)
  #expect(core.runtime.status("preview.more-images") == nil)
  #expect(core.runtime.status("preview.table") == nil)
  #expect(try Data(contentsOf: url) == Data(saved.utf8), "loading rewrites nothing")
  await core.runtime.shutdown()
}
