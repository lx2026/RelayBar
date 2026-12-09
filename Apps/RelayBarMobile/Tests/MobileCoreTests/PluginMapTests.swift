import Composition
import CompositionUI
import Foundation
import HouseStyle
import PreviewSupport
import ReaderCore
import Testing

@testable import MobileCore
@testable import MobileUI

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
      for plugin in MobileComposition.plugins { value.plugins.set(plugin, enabled: true) }
    }
    try await settle(core.runtime)
    let ids = Set(MobileComposition.plugins.map(\.id))
    #expect(Set(core.runtime.graph.placements.map(\.plugin.id)) == ids)
    #expect(Set(core.composer.declaredPlacements.map(\.plugin.id)) == ids)
    for plugin in MobileComposition.plugins {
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

/// The notice for a page whose plugin is off names the plugin whose reader extension lists the file, or whose feature
/// gives the page, as the running tree mounts it: never a saved switch read outside the kernel.
@Test @MainActor func aMissingPluginIsNamedFromWhatThePluginsDeclareAndWhatTheTreeMounts() async throws {
  try await withDemo { core, profile, prefs in
    let address = try #require(ServiceAddress.external("http://dashboard:8080/log", profile: profile))
    #expect(core.missingPlugin(page: "document", path: "/saved.ipynb", host: profile) == nil)
    #expect(core.missingPlugin(page: "log", path: "/saved.log", host: profile) == logPlugin)
    #expect(core.missingPlugin(for: address, host: profile) == networkPlugin)
    try prefs.update {
      $0.set(notebookPlugin, for: profile.id, enabled: false)
      $0.plugins.set(logPlugin, enabled: true)
      $0.plugins.set(networkPlugin, enabled: true)
    }
    try await settle(core.runtime)
    #expect(core.missingPlugin(page: "document", path: "/saved.ipynb", host: profile) == notebookPlugin)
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
      let primary = { (action: FileActionContribution) in action.placements.contains(.primary) }
      #expect(
        (menu.filter { !primary($0) } + menu.filter(primary)).map(\.id)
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
    directory: dir, cache: dir.appending(path: "cache"), readerPlugins: MobileComposition.readerPlugins, keys: DemoKeys()
  ) { _, _, _ in demo }
  await core.runtime.settled()
  let prefs = core.profiles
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

/// A folder that fails to list offers Retry, then Unpin while it is one of the host's pinned places, then Dismiss, as
/// the folder screen reads them: Unpin is Pinned Places' Pin at `.unavailable`, and choosing it unpins the folder.
@Test @MainActor func aFolderThatFailsOffersUnpinOnlyWhilePinned() async throws {
  try await withDemo { core, profile, prefs in
    try prefs.update { $0.plugins.set(favoritesPlugin, enabled: true) }
    try await settle(core.runtime)
    let workspace = HostWorkspace(
      core: core, profile: profile, profiles: core.profiles, initialRoute: nil,
      choose: { _ in }, resume: { _, _ in }, add: { _ in }, settings: {}, hosts: {})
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
