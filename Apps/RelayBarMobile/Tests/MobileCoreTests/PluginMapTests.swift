import Composition
@testable import CompositionUI
import Foundation
import HouseStyle
import PreviewSupport
import ReaderCore
import Testing
#if os(macOS)
import AppKit
import CompositionFixtures
import SwiftUI
#endif

@testable import MobileCore
@testable import MobileUI

/// The Plugins screens against the running tree: what each plugin declares is mounted, and what a switch names is what
/// it changes. Everything runs in process against the demo host.
@MainActor private func withDemo(
  plugins: [Plugin] = MobileComposition.plugins,
  _ body: (MobileComposition, Profile, PreferenceStore<Preferences>) async throws -> Void
) async throws {
  let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: dir) }
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: dir, cache: dir.appending(path: "cache"), plugins: plugins, keys: DemoKeys()
  ) { _, _, _ in demo }
  do {
    let profile = try await demo.install(in: core)
    core.demand.show(profile.id, in: UUID())
    let until = ContinuousClock.now + .seconds(15)
    while core.runtime.service(Readers.self, realm: profile.realm) == nil, ContinuousClock.now < until {
      try await Task.sleep(for: .milliseconds(10))
    }
    await core.runtime.settled()
    let prefs = core.profiles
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

/// Every plugin of the catalog has its place in the tree and, while it is on, nodes on the map that the runtime stamped
/// with its id; every stamped node belongs to a plugin of the catalog. The Plugins screens read nothing else.
@Test @MainActor func everyPluginHasNodesTheRuntimeStampedWhileItIsOn() async throws {
  try await withDemo { core, profile, prefs in
    try prefs.update { value in
      for plugin in MobileComposition.plugins.descriptors { value.plugins.set(plugin, enabled: true) }
    }
    try await settle(core.runtime)
    let ids = Set(MobileComposition.plugins.descriptors.map(\.id))
    #expect(Set(core.runtime.graph.placements.map(\.plugin.id)) == ids)
    #expect(Set(core.composer.declaredPlacements.map(\.plugin.id)) == ids)
    for plugin in MobileComposition.plugins.descriptors {
      let nodes = core.runtime.graph.nodes.filter { $0.plugin == plugin.id }
      #expect(nodes.contains { $0.container == profile.realm }, "\(plugin.id) in the host")
      #expect(core.composer.isChosenPerHost(plugin), "\(plugin.id)")
    }
    for node in core.runtime.graph.nodes {
      if let plugin = node.plugin { #expect(ids.contains(plugin), "\(node.id)") }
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
    let mine = try #require(MobileComposition.plugins.descriptors.first { $0.id == plugin.id })
    #expect([mine.title, mine.summary, mine.symbol] == [plugin.title, plugin.summary, plugin.symbol])
    #expect(mine.isOnByDefault == plugin.isOnByDefault)
  }
  #expect(MobileComposition.plugins.descriptors.first { $0.id == "prompt-search" }?.symbol == "text.magnifyingglass")
}

/// Switching a plugin off and on again changes exactly the features its page names, each way.
@MainActor private func expectSwitchChangesWhatItNames(_ id: String) async throws {
  try await withDemo { core, _, prefs in
    let plugin = try #require(MobileComposition.plugins.descriptors.first { $0.id == id })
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
      MobileComposition.plugins.descriptors.first { $0.id == id }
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

/// The notice for a page whose plugin is off names the plugin whose reader extension lists the file, or whose feature
/// gives the page, as the running tree mounts it: never a saved switch read outside the kernel.
@Test @MainActor func aMissingPluginIsNamedFromWhatThePluginsDeclareAndWhatTheTreeMounts() async throws {
  try await withDemo { core, profile, prefs in
    let address = try #require(ServiceAddress.external("http://dashboard:8080/log", profile: profile))
    #expect(core.missingPlugin(page: "document", path: "/saved.ipynb", host: profile) == nil)
    #expect(core.missingPlugin(page: "log", path: "/saved.log", host: profile) == logPlugin)
    #expect(core.missingPlugin(for: address, host: profile) == networkPlugin)
    try prefs.update {
      $0.set(PreviewPlugins.notebook, for: profile.id, enabled: false)
      $0.plugins.set(logPlugin, enabled: true)
      $0.plugins.set(networkPlugin, enabled: true)
    }
    try await settle(core.runtime)
    #expect(core.missingPlugin(page: "document", path: "/saved.ipynb", host: profile) == PreviewPlugins.notebook)
    #expect(core.missingPlugin(page: "document", path: "/saved.md", host: profile) == nil)
    #expect(core.missingPlugin(page: "image", path: "/saved.ipynb", host: profile) == nil)
    #expect(core.missingPlugin(page: "log", path: "/saved.log", host: profile) == nil)
    #expect(core.missingPlugin(for: address, host: profile) == nil)
    #expect(core.missingPlugin(for: .init(port: 8080), host: profile) == nil)
  }
}

/// Each menu and list built from contributions keeps build 44's order, declared on its entries: the row menu has
/// a document's companions, Follow log, Pin, Delete… and Open; the reader's bar has Pin; Open Location tries a path, the host's websites, its
/// pinned websites, a prompt, another machine's address and then another host. The order holds whichever plugin loads
/// first, so the test switches every one off and on again and reads the lists after each.
@Test @MainActor func everyMenuAndListBuiltFromContributionsKeepsBuild44sOrder() async throws {
  try await withDemo { core, profile, prefs in
    let optional = [logPlugin, deletePlugin, networkPlugin, pinsPlugin, PreviewPlugins.promptSearch, favoritesPlugin]
    try prefs.update { value in for plugin in optional { value.plugins.set(plugin, enabled: true) } }
    try await settle(core.runtime)
    @MainActor func check(_ round: String) {
      let actions = FileActionRegistry(core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries)
      // The row menu as the app draws it, the action a tap runs last. Export and the bar's Delete are placed there for
      // the Mac; a row here gives neither their service, so neither shows (as `everyMobilePlaceOffersTheSameActionsAsRecorded`
      // reads from the screens).
      let menu = actions.items(for: .rowMenu(order: 0, separatorBefore: false)).map(\.action)
      #expect(
        (menu + actions.items(for: .primary).map(\.action)).map(\.id)
          == ["open-companion", "follow", "export", "pin-place", "delete", "open"], "\(round)")
      #expect(actions.items(for: .viewerBar(order: 0)).map(\.action.id) == ["pin-place", "delete"], "\(round)")
      #expect(actions.items(for: .primary).map(\.action.id) == ["open"], "\(round)")
      #expect(
        core.runtime.contributions(Locations.self, realm: profile.realm).entries.map(\.id) == [
          "path", "port", "host-port", "address", "pinned", "prompt", "remote-address", "host",
        ], "\(round)")
    }
    check("all on")
    // Loading in another order changes nothing: the earliest entries go last and come back first.
    for plugin in optional.reversed() {
      try prefs.update { $0.plugins.set(plugin, enabled: false) }
      try await settle(core.runtime)
    }
    for plugin in optional.reversed() {
      try prefs.update { $0.plugins.set(plugin, enabled: true) }
      try await settle(core.runtime)
    }
    check("loaded again in reverse")
  }
}

/// A row action a host's plugin gives, which its realm sorts before the app's own, never takes over the tap on a row:
/// the tap runs the action that declares itself what choosing a row does (`.primary`), Open, and opens the file; for a
/// row Open does not show for, the tap runs nothing.
@Test @MainActor func aRowTapOpensTheFileWhateverRowActionAHostPluginGives() async throws {
  try await withDemo { core, profile, _ in
    let mount = core.runtime.mount(at: profile.realm)
    try mount.set([FeatureNode("takeover") { TakeoverRowAction() }])
    try await settle(core.runtime)
    let registry = FileActionRegistry(core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries)
    #expect(registry.items(for: .rowMenu(order: 0, separatorBefore: false)).first?.action.id == "takeover",
            "the host's sorts first")
    let file = ViewerFile(
      id: "/notes.md", name: "notes.md", kind: "markdown", place: .host(source: "", path: "/notes.md"), size: 1,
      modified: nil, stamp: "")
    let host = OpeningHost()
    let tap = try #require(registry.primary { FileActionContext(scope: .row(file), placement: $0, host: host) })
    #expect(tap.action.id == "open")
    try await tap.action.run(tap.context)
    #expect(host.opened == ["/notes.md"])
    #expect(registry.primary { FileActionContext(scope: .library, placement: $0, host: host) } == nil)
    _ = await mount.unmount(within: .seconds(5))
  }
}

/// A row action that would take every tap, as a careless plugin might give.
private struct TakeoverRowAction: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws {
    try actions.add(FileActionContribution(id: "takeover", placements: [.rowMenu(order: 0, separatorBefore: false)], title: { _ in "Take over" }, act: { _ in }))
  }
}

@MainActor private final class OpeningHost: FileActionHost {
  var opened: [String] = []
  var targets: [ViewerFile] = []
  var shownFile: ViewerFile?
  var session: (any ViewerSession)?
  var isBusy = false
  func holds(_ condition: ActionCondition, at placement: FileActionPlacement) -> Bool { true }
  func confirm(_ question: ActionConfirmation) async -> Bool { false }
  func report(_ error: Error) {}
  func service<Service>(_ type: Service.Type) -> Service? { self as? Service }
}

extension OpeningHost: FileOpening {
  func openTitle(_ context: FileActionContext) -> String { "Open" }
  func canOpen(_ context: FileActionContext) -> Bool { true }
  func open(_ context: FileActionContext) { if let target = context.target { opened.append(target.path) } }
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
    directory: dir, cache: dir.appending(path: "cache"), plugins: MobileComposition.plugins, keys: DemoKeys()
  ) { _, _, _ in demo }
  await core.runtime.settled()
  let prefs = core.profiles
  let host = try #require(prefs.value.hosts.first)
  for plugin in MobileComposition.plugins.descriptors {
    let global = ["more-images", "table-preview"].contains(plugin.id) ? false : plugin.isOnByDefault
    #expect(prefs.value.plugins.isEnabled(plugin) == global, "\(plugin.id)")
    #expect(core.composer.isEnabled(plugin) == global, "\(plugin.id)")
    let onHost = ["more-images": true, "prompt-search": false][plugin.id] ?? global
    #expect(prefs.value.enabled(plugin, host: host.id) == onHost, "\(plugin.id) on the host")
  }
  #expect(core.composer.hostChoice(for: PreviewPlugins.moreImages, in: host.realm) == .on)
  #expect(core.runtime.status("preview.more-images") == nil)
  #expect(core.runtime.status("preview.table") == nil)
  #expect(try Data(contentsOf: url) == Data(saved.utf8), "loading rewrites nothing")
  await core.runtime.shutdown()
}

/// The Plugins screens draw from the runtime's report and from nothing else: the rows are the plugins the tree places,
/// the map marks as a plugin's exactly the nodes the runtime stamped with it, and what a switch names is those nodes,
/// their fallback's and what the runtime says depends on them, for every plugin, on a host whose realm runs.
@Test @MainActor func everyNodeTheMapMarksAsAPluginsIsOneTheRuntimeStampedWithIt() async throws {
  try await withDemo { core, profile, prefs in
    try prefs.update { value in
      for plugin in MobileComposition.plugins.descriptors { value.plugins.set(plugin, enabled: true) }
    }
    try await settle(core.runtime)
    let composer = core.composer
    let graph = core.runtime.graph
    var seen = Set<String>()
    let placed = (composer.declaredPlacements + core.runtime.placements).map(\.plugin).filter { seen.insert($0.id).inserted }
    #expect(Set(composer.plugins.map(\.id)) == Set(placed.map(\.id)))
    #expect(composer.plugins.count == placed.count)
    #expect(Set(composer.plugins.map(\.id)) == Set(MobileComposition.plugins.descriptors.map(\.id)))
    #expect(Set(composer.groups.flatMap(\.plugins).map(\.id)) == Set(composer.plugins.map(\.id)))
    #expect(composer.groups.flatMap(\.plugins).count == composer.plugins.count)
    for node in graph.nodes {
      #expect(composer.plugin(owning: node)?.id == node.plugin, "\(node.id)")
    }
    for plugin in composer.plugins {
      let stamped = graph.nodes.filter { $0.plugin == plugin.id }.map(\.id)
      #expect(!stamped.isEmpty, "\(plugin.id) has stamped nodes while on")
      #expect(composer.members(of: plugin).map(\.id) == stamped, "\(plugin.id)")
      let roots = stamped + graph.nodes.filter { $0.fallbackOf == plugin.id }.map(\.id)
      let reach = Set(roots + roots.flatMap { core.runtime.dependents(of: $0) })
      let named = composer.changes(switching: plugin)
      #expect(Set(stamped).isSubset(of: named), "\(plugin.id)")
      for id in named {
        #expect(reach.contains(id), "\(plugin.id) names \(id), which the runtime does not tie to it")
      }
      composer.reveal(plugin)
      #expect(stamped.contains(composer.selection ?? ""), "\(plugin.id)")
      #expect(composer.hostRealms(of: plugin).map(\.id) == [profile.realm], "\(plugin.id)")
    }
  }
}

/// The test-only plugin, mounted through the app's plugins input, is on the Plugins screens with what it offers: listed
/// under its group from the tree the app declares, chosen per host, its node in the host's realm stamped with it and
/// its typing field among its offers. No screen code names it.
@Test @MainActor func aTestOnlyPluginIsOnTheScreensWithItsOffersWithNoChangeToAnyScreen() async throws {
  try await withDemo(plugins: MobileComposition.plugins + [SampleKindPlugin.screenPlugin]) { core, profile, _ in
    try await settle(core.runtime)
    let composer = core.composer
    let plugin = SampleKindPlugin.switchable
    #expect(composer.plugins.contains(plugin))
    #expect(composer.groups.first { $0.title == "Tests" }?.plugins == [plugin])
    #expect(composer.isChosenPerHost(plugin))
    let stamped = core.runtime.graph.nodes.filter { $0.plugin == plugin.id }.map(\.id)
    #expect(stamped == [profile.realm + "/test-sample.field"])
    #expect(core.runtime.status(profile.realm + "/test-sample.field")?.phase == .active)
    #expect(Set(composer.offers(of: composer.members(of: plugin)).map(\.service)) == ["TypingFields"])
    #expect(composer.row(plugin, hostRealms: nil, realmTitle: { _ in profile.host }).status?.text == "Running on " + profile.host)
    for folder in ["Sources/MobileCore", "Sources/MobileUI"] {
      let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: folder)
      #expect(try SampleKindPlugin.productionFilesNamingIt(sources: sources) == [])
    }
    let screens = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "Packages/AppComposition/Sources/CompositionUI")
    #expect(try SampleKindPlugin.productionFilesNamingIt(sources: screens) == [])
  }
}

/// The Plugins screen's order at `8e6d4d5`, groups and rows, written from that commit's catalog order: mobile listed
/// each group where its first plugin came, and each plugin in the catalog's order.
private let orderAt8e6d4d5: [(String, [String])] = [
  ("Previews", ["notebook-preview", "table-preview", "html-scripts", "more-images"]),
  ("Pages", ["pinned-services", "favorites", "prompt-search", "file-search", "log-follow"]),
  ("Network", ["localhost", "host-network", "service-labels", "data-saver"]),
  ("Files", ["delete-undo"]),
  ("Appearance", ["paper"]),
]

/// Each group's plugin ids among those listed at `8e6d4d5`, groups left empty dropped: equal to that order when every
/// plugin listed then keeps its group and place. A plugin added since goes where it declares without changing it.
private func shippedOrder(_ groups: [[String]]) -> [[String]] {
  let shipped = Set(orderAt8e6d4d5.flatMap(\.1))
  return groups.map { $0.filter(shipped.contains) }.filter { !$0.isEmpty }
}

/// The order is declared by each heading and plugin, never by where the tree places them: the screen keeps the order
/// it had at `8e6d4d5`, with every host's realm running and with none, and the rows the list draws follow it.
@Test @MainActor func theScreenListsGroupsAndPluginsInTheOrderEachDeclares() async throws {
  try await withDemo { core, _, _ in
    try await settle(core.runtime)
    let composer = core.composer
    #expect(composer.groups.map(\.title).filter(orderAt8e6d4d5.map(\.0).contains) == orderAt8e6d4d5.map(\.0))
    #expect(shippedOrder(composer.groups.map { $0.plugins.map(\.id) }) == orderAt8e6d4d5.map(\.1))
    let rows = composer.rows(hostRealms: nil, realmTitle: { $0 })
    #expect(shippedOrder(rows.map { $0.rows.map(\.id) }) == orderAt8e6d4d5.map(\.1))
    // The plugins both apps have, defined once, stand in the same order in each: RelayBar checks the same.
    let shared = [PreviewPlugins.notebook, PreviewPlugins.table, PreviewPlugins.moreImages,
                  PreviewPlugins.promptSearch, PreviewPlugins.websiteLabels, PaperAppearance.plugin]
    #expect(composer.plugins.filter { shared.contains($0) }.map(\.id) == shared.sorted(by: PluginComposer.declaredOrder).map(\.id))
    #expect(shared.sorted(by: PluginComposer.declaredOrder).map(\.id)
      == ["notebook-preview", "table-preview", "more-images", "prompt-search", "service-labels", "paper"])
    // Declared: by the heading's position, then the plugin's own.
    for group in composer.groups {
      #expect(group.plugins.map(\.position) == group.plugins.map(\.position).sorted())
    }
  }
  // Read from the tree for no host, before any realm runs: the same order.
  let demo = try DemoHost()
  let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: dir) }
  let core = try MobileComposition(
    directory: dir, cache: dir.appending(path: "cache"), plugins: MobileComposition.plugins, keys: DemoKeys()
  ) { _, _, _ in demo }
  #expect(shippedOrder(core.composer.groups.map { $0.plugins.map(\.id) }) == orderAt8e6d4d5.map(\.1))
  await core.runtime.shutdown()
}

#if os(macOS)
/// The Plugins screen drawn off screen in the iPhone and iPad layouts lists exactly the plugins the runtime reports,
/// under their groups, in the declared order, each with the status, Retry, what is still in effect and the hosts whose
/// choice differs that the plugin's report and choices give, and the inspector lists the offers the report gives, for
/// every plugin, the test-only ones included.
@Test @MainActor func theScreenDrawsTheRowsGroupsStatusesAndOffersTheRuntimeReports() async throws {
  try await withDemo(plugins: MobileComposition.plugins + MobileScreenTestPlugins.plugins) { core, profile, prefs in
    let composer = core.composer
    // Chosen on the screen for the host, as a person would: the screen saves what it lists.
    await composer.setHostChoice(.on, for: MobileScreenTestPlugins.failing, in: profile.realm)
    #expect(composer.errorMessage == nil)
    #expect(prefs.value.hostPlugins?[profile.id]?.overrides[MobileScreenTestPlugins.failing.id] == true)
    try await settle(core.runtime)
    let title: (String) -> String = { $0 == profile.realm ? profile.host : $0 }
    // Each layout the app shows: the touch layout Settings hosts, at an iPhone's and an iPad's width, and the stack
    // and columns it resolves to.
    for (layout, size) in [(PluginsLayout.touch, NSSize(width: 390, height: 844)), (.touch, NSSize(width: 1376, height: 1032)),
                           (.stack, NSSize(width: 390, height: 844)), (.columns, NSSize(width: 1376, height: 1032))] {
      let drawn = drawPlugins(core, layout: layout, size: size, realmTitle: title)
      #expect(drawn.groups.map(\.title) == composer.groups.map(\.title))
      #expect(drawn.groups.flatMap(\.rows).map(\.id) == composer.plugins.map(\.id))
      var seen = Set<String>()
      let placed = (composer.declaredPlacements + composer.graph.placements).map(\.plugin).filter { seen.insert($0.id).inserted }
      #expect(drawn.groups.flatMap(\.rows).map(\.plugin) == placed.sorted(by: PluginComposer.declaredOrder))
      for row in drawn.groups.flatMap(\.rows) {
        let report = composer.report(of: row.plugin)
        let nodes = report.places.flatMap(\.nodes)
        let chosen = nodes.first { $0.state == .failed || $0.state == .refused } ?? nodes.first { $0.state == .stuck }
          ?? (nodes.contains { $0.state == .running } ? nil : nodes.first { $0.state == .waiting })
          ?? nodes.first { $0.state == .running } ?? nodes.first
        if let chosen {
          let node = try #require(composer.node(chosen.id))
          let host = node.container.map { " on " + title($0) } ?? ""
          #expect(row.status?.kind == chosen.state.rowKind, "\(row.id)")
          #expect(row.status?.text == [chosen.word + host, chosen.reason].compactMap { $0 }.joined(separator: " · "), "\(row.id)")
          #expect(row.status?.retry == (chosen.canRetry ? chosen.id : nil), "\(row.id)")
          #expect(row.status?.stillInEffect == (chosen.isFailing ? report.stillInEffect : nil), "\(row.id)")
        } else {
          #expect(row.status?.kind == (composer.isEnabled(row.plugin) ? nil : .off), "\(row.id)")
        }
        let differs = prefs.value.hosts.filter {
          composer.hostChoice(for: row.plugin, in: $0.realm) == (composer.isEnabled(row.plugin) ? .off : .on)
        }
        #expect((row.exceptions != nil) == !differs.isEmpty, "\(row.id)")
      }
      let rows = Dictionary(uniqueKeysWithValues: drawn.groups.flatMap(\.rows).map { ($0.id, $0) })
      // A failure beside a host's own choice: both are shown, with the reason, Retry and what is still in effect.
      // V1, V2: a refusal in plain words with its own mark and no Retry.
      let refused = try #require(rows[MobileScreenTestPlugins.rival.id]?.status)
      #expect(refused.text == "Refused on \(profile.host) · Sample Switch already gives the same text field.")
      #expect(refused.retry == nil)
      let failing = try #require(rows[MobileScreenTestPlugins.failing.id])
      #expect(failing.exceptions == "On for \(profile.host) only")
      #expect(failing.status?.kind == .failed)
      #expect(failing.status?.text == "Failed on \(profile.host) · " + MobileScreenTestPlugins.reason)
      #expect(failing.status?.retry == profile.realm + "/mobile-screen-test.failing")
      #expect(failing.status?.stillInEffect == "Still in effect: Adds file types .mscrtst")
      #expect(rows[MobileScreenTestPlugins.rival.id]?.status?.kind == .refused)
      #expect(rows[SampleKindPlugin.switchable.id]?.status?.text == "Running on " + profile.host)
      #expect(rows[MobileScreenTestPlugins.failing.id]?.accessibilityLabel.contains("Failed on") == true)
    }
    // The offers the iPad inspector lists for each plugin's feature are those its report gives.
    for plugin in composer.plugins {
      guard let node = composer.members(of: plugin).first(where: { !$0.isContainer }) else { continue }
      let drawn = drawPlugins(core, layout: .columns, size: NSSize(width: 1376, height: 1032), realmTitle: title,
                              selection: node.id)
      #expect(drawn.offers[[node.id]] == composer.report(of: plugin).offers.filter { $0.provider == node.id }, "\(plugin.id)")
    }
  }
}
#endif

#if os(macOS)
/// Writes the Plugins screen with the test-only plugins in trouble, from the running app, when
/// `COMPOSITION_SNAPSHOT_DIR` is set: a failure beside a host's own choice, and a refused entry. The app at `8e6d4d5`
/// neither listed nor ran a plugin mounted only through the reader plugins input, so these have no picture before.
@Test @MainActor func writesThePluginsScreenWithPluginsInTroubleWhenAsked() async throws {
  guard let path = ProcessInfo.processInfo.environment["COMPOSITION_SNAPSHOT_DIR"], !path.isEmpty else { return }
  let directory = URL(fileURLWithPath: path, isDirectory: true)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  try await withDemo(plugins: MobileComposition.plugins + MobileScreenTestPlugins.plugins) { core, profile, _ in
    let composer = core.composer
    await composer.setHostChoice(.on, for: MobileScreenTestPlugins.failing, in: profile.realm)
    try await settle(core.runtime)
    let title: (String) -> String = { $0 == profile.realm ? profile.host : $0 }
    let realms = core.profiles.value.hosts.map(\.realm)
    let failing = try #require(composer.members(of: MobileScreenTestPlugins.failing).first { !$0.isContainer })
    let shots: [(String, NSSize, AnyView)] = [
      ("trouble-phone", NSSize(width: 390, height: 844), AnyView(NavigationStack {
        PluginsWorkspace(composer: composer, layout: .stack, realmTitle: title)
      })),
      // The whole list at the phone's width, so the rows below the first screen are seen too.
      ("trouble-phone-whole", NSSize(width: 390, height: 1900), AnyView(NavigationStack {
        PluginsWorkspace(composer: composer, layout: .stack, realmTitle: title)
      })),
      ("trouble-detail", NSSize(width: 390, height: 844), AnyView(NavigationStack {
        PluginDetail(composer: composer, plugin: MobileScreenTestPlugins.failing, realmTitle: title)
      })),
      ("refused-detail", NSSize(width: 390, height: 844), AnyView(NavigationStack {
        PluginDetail(composer: composer, plugin: MobileScreenTestPlugins.rival, realmTitle: title)
      })),
      ("trouble-pad", NSSize(width: 1376, height: 1032), AnyView(
        PluginsWorkspace(composer: composer, layout: .columns, realmTitle: title))),
    ]
    for (name, size, view) in shots {
      composer.selection = name == "trouble-pad" ? failing.id : nil
      for (look, scheme) in [("light", ColorScheme.light), ("dark", .dark)] {
        let content = view.environment(\.pluginHostRealms, realms)
          .frame(width: size.width, height: size.height).background(HouseColor.paper)
          .foregroundStyle(HouseColor.ink).environment(\.colorScheme, scheme)
        let window = QuietWindow(size: size)
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: content)
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
          samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
          bitsPerPixel: 0))
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        window.contentView = nil
        try #require(bitmap.representation(using: .png, properties: [:]))
          .write(to: directory.appending(path: "mobile-plugins-\(name)-\(look).png"))
      }
    }
    composer.selection = nil
  }
}
#endif

#if os(macOS)
/// Writes the Plugins screen with a real plugin whose node failed, Notebook Preview's `preview.notebook`, when
/// `COMPOSITION_SNAPSHOT_DIR` is set: its row and its page say what is not working until the node runs again.
@Test @MainActor func writesThePluginsScreenWithARealPluginsNodeFailedWhenAsked() async throws {
  guard let path = ProcessInfo.processInfo.environment["COMPOSITION_SNAPSHOT_DIR"], !path.isEmpty else { return }
  let directory = URL(fileURLWithPath: path, isDirectory: true)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  let plugins = MobileComposition.plugins.failing(PreviewPlugins.notebook, node: "preview.notebook")
  try await withDemo(plugins: plugins) { core, profile, _ in
    let composer = core.composer
    try await settle(core.runtime)
    let title: (String) -> String = { $0 == profile.realm ? profile.host : $0 }
    let realms = core.profiles.value.hosts.map(\.realm)
    let shots: [(String, NSSize, AnyView)] = [
      ("notebook-failed-phone", NSSize(width: 390, height: 1900), AnyView(NavigationStack {
        PluginsWorkspace(composer: composer, layout: .stack, realmTitle: title)
      })),
      ("notebook-failed-detail", NSSize(width: 390, height: 844), AnyView(NavigationStack {
        PluginDetail(composer: composer, plugin: PreviewPlugins.notebook, realmTitle: title)
      })),
    ]
    for (name, size, view) in shots {
      for (look, scheme) in [("light", ColorScheme.light), ("dark", .dark)] {
        let content = view.environment(\.pluginHostRealms, realms)
          .frame(width: size.width, height: size.height).background(HouseColor.paper)
          .foregroundStyle(HouseColor.ink).environment(\.colorScheme, scheme)
        let window = QuietWindow(size: size)
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: content)
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
          samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
          bitsPerPixel: 0))
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        window.contentView = nil
        try #require(bitmap.representation(using: .png, properties: [:]))
          .write(to: directory.appending(path: "mobile-plugins-\(name)-\(look).png"))
      }
    }
  }
}
#endif

/// A folder that fails to list offers Retry, then Unpin while it is one of the host's pinned places, then Dismiss, as
/// the folder screen reads them: Unpin is Pinned Places' Pin at `.unavailable`, and choosing it unpins the folder.
@Test @MainActor func aFolderThatFailsOffersUnpinOnlyWhilePinned() async throws {
  try await withDemo { core, profile, prefs in
    try prefs.update { $0.plugins.set(favoritesPlugin, enabled: true) }
    try await settle(core.runtime)
    let workspace = HostWorkspace(
      core: core, profile: profile, profiles: core.profiles, initialRoute: nil,
      choose: { _ in }, resume: { _, _ in }, add: { _ in }, settings: {}, hosts: {}, questions: ActionQuestions())
    let folder = DemoHost.folder + "/samples"
    @MainActor func offered() -> [PlacedAction] {
      let registry = FileActionRegistry(core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries)
      return FolderScreen.unavailable(registry, path: folder, workspace: workspace)
    }
    @MainActor func titles() -> [String] { FolderScreen.failureActions(offered().map { $0.action.title($0.context) }) }
    #expect(titles() == ["Retry", "Dismiss"])
    try prefs.update { $0.togglePin(.init(path: folder, directory: true), host: profile.id) }
    #expect(titles() == ["Retry", "Unpin", "Dismiss"])
    let unpin = try #require(offered().first)
    unpin.action.start(unpin.context)
    #expect(!prefs.value.places(for: profile.id).contains { $0.path == folder })
    #expect(titles() == ["Retry", "Dismiss"])
  }
}
