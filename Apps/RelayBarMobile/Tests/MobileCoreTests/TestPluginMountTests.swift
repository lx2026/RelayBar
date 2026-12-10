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

/// The test-only plugin mounted through the mobile app's own reader plugins input, as the app mounts its list
/// (`MobileComposition.plugins`): a host's file of its kind is listed with the plugin's icon, the way a folder
/// row asks the reader. Opening it in the plugin's own viewer needs the stage to take viewers that plugins contribute
/// (Task 120, design §3, stage step 2); until then that check is a known issue.
@Test(.timeLimit(.minutes(1))) @MainActor func aTestOnlyPluginMountedThroughThePluginsInputListsItsKind() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let path = DemoHost.folder + "/notes." + SampleKindPlugin.ext
  let demo = try DemoHost(extra: [path: Data("sample".utf8)])
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"),
    plugins: MobileComposition.plugins + [SampleKindPlugin.plugin], keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  let demand = core.demand
  let readers = core.runtime.port(Readers.self, realm: profile.realm)
  demand.show(profile.id, in: UUID())
  for await ready in readers.$value.map({ @Sendable in $0 != nil }).values where ready { break }
  let reader = try #require(readers.value)

  let listed = try #require(try demo.list(DemoHost.folder).first { $0.name == "notes." + SampleKindPlugin.ext })
  let kind = reader.kind(of: listed.name)
  #expect(kind.id == SampleKindPlugin.kind.id)
  #expect(kind.listGlyph == "testtube.2")
  #expect(KindCatalog.chip(forName: listed.name, definition: kind.definition) == "SMPL")
  #expect(kind.definition.words("SMPL") == "SMPL sample")
  #expect(reader.kind(of: "plain.md").id == "markdown", "the plugin takes nothing else")

  await withKnownIssue("Task 120 stage step 2 (design §3): the stage opens a file in a viewer a plugin contributes") {
    let document = try await reader.open(path)
    #expect(document.kind.id == SampleKindPlugin.kind.id)
    #expect(document.kind.viewer == SampleKindPlugin.viewer)
  }
  await core.runtime.shutdown()

  #expect(try SampleKindPlugin.productionFilesNamingIt(sources: sources) == [])
}

/// A document opened as one of the app's formats reads its kind, its descriptor, its offline limit and whether Log
/// Follow offers to follow it from the catalog of the reader plugins the app mounts, not from the built-in catalog: a
/// test-only plugin's text extension opens as text, with the mounted catalog's facts.
@Test(.timeLimit(.minutes(1))) @MainActor func aFormatReadsTheCatalogOfTheMountedPlugins() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let path = DemoHost.folder + "/notes." + SampleKindPlugin.textExt
  let demo = try DemoHost(extra: [path: Data("sample text".utf8)])
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"),
    plugins: MobileComposition.plugins + [SampleKindPlugin.textPlugin], keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  let readers = core.runtime.port(Readers.self, realm: profile.realm)
  core.demand.show(profile.id, in: UUID())
  for await ready in readers.$value.map({ @Sendable in $0 != nil }).values where ready { break }
  let reader = try #require(readers.value)

  let document = try await reader.open(path)
  #expect(document.format == .text)
  #expect(document.kind === core.kinds.facts("text"), "the mounted catalog's facts, not the built-in catalog's")
  #expect(document.kind !== BuiltInKinds.catalog.facts("text"))
  #expect(canFollow(path, kinds: core.kinds), "Log Follow follows a text file of a mounted plugin's extension")
  #expect(!canFollow(path), "the built-in catalog alone does not know the extension")
  #expect(Format.text.descriptor(.all(core.kinds)).extensions.contains(SampleKindPlugin.textExt))
  #expect(Format.text.offlineLimit(in: core.kinds) == Format.text.offlineLimit)
  #expect(Format.text.viewer(in: core.kinds) == .page)
  await core.runtime.shutdown()

  // No production code builds or reads a catalog of the built-in extensions alone.
  let files = (FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? [])
    .filter { $0.pathExtension == "swift" }
  #expect(files.count > 30)
  let reads = try files.filter { url in
    let text = try String(contentsOf: url, encoding: .utf8)
    return text.range(of: #"BuiltInKinds\.catalog|KindCatalog\(extensions:\s*BuiltInKinds"#, options: .regularExpression) != nil
  }.map(\.lastPathComponent)
  #expect(reads == [], "production code reads the built-in catalog alone")
}

/// The plugin's file action, in its smallest form, given by its own feature through the same plugins input: it appears in
/// a row's menu for a file of its kind, after the app's own and before Open, and runs from there; the reader takes its
/// shortcut for a file of its kind on show, where the device has a keyboard. Each host is the one the screen makes: the
/// folder screen's row actions and the reader screen's own. Without the plugin it is nowhere.
@Test(.timeLimit(.minutes(1))) @MainActor func aTestOnlyPluginsFileActionAppearsInTheMenusItsPlacementsName() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let path = DemoHost.folder + "/notes." + SampleKindPlugin.ext
  let demo = try DemoHost(extra: [path: Data("sample".utf8)])
  for mounted in [true, false] {
    let core = try MobileComposition(
      directory: directory.appending(path: "\(mounted)"), cache: directory.appending(path: "cache-\(mounted)"),
      plugins: MobileComposition.plugins + (mounted ? [SampleKindPlugin.plugin] : []), keys: DemoKeys()
    ) { _, _, _ in demo }
    let profile = try await demo.install(in: core)
    core.demand.show(profile.id, in: UUID())
    await core.runtime.settled()
    let registry = FileActionRegistry(core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries)
    func row(_ file: String) -> [PlacedAction] { rowMenu(core, profile, registry, file) }
    let reader = readerHost(core, profile, path), other = readerHost(core, profile, DemoHost.report)
    if mounted {
      #expect(row(path).suffix(2).map { $0.action.title($0.context) } == ["Sample Action", "Open"])
      #expect(row(path).dropLast().last?.placement.separatorBefore == true)
      #expect(!row(DemoHost.report).contains { $0.action.id == SampleKindPlugin.action.id })
      let before = SampleKindPlugin.runs
      if let item = row(path).dropLast().last { item.action.start(item.context) }
      #expect(SampleKindPlugin.runs == before + 1)
      // The reader draws it nowhere, so the reader screen takes its shortcut for the file on show.
      let taken = ReaderShortcuts.taken(registry, host: reader)
      #expect(taken.map(\.action.id) == [SampleKindPlugin.action.id], "\(taken.map(\.action.id))")
      #expect(taken.first?.action.shortcut == KeyShortcut("s", modifiers: [.control, .option, .command]))
      if let item = taken.first { item.action.start(item.context) }
      #expect(SampleKindPlugin.runs == before + 2)
      #expect(ReaderShortcuts.taken(registry, host: other).isEmpty, "not for a file of another kind")
      for place in [FileActionPlacement.viewerBar(order: 0), .viewerMenu(order: 0, separatorBefore: false)] {
        #expect(!MobileActionHost.shown(registry, at: place, .shown, host: reader).contains { $0.action.id == SampleKindPlugin.action.id })
      }
    } else {
      #expect(!registry.actions.contains { $0.id == SampleKindPlugin.action.id })
      #expect(row(path).last.map { $0.action.title($0.context) } == "Open")
      #expect(ReaderShortcuts.taken(registry, host: reader).isEmpty)
    }
    await core.runtime.shutdown()
  }
}

/// An action placed on the reader's surfaces shows on each, after the app's own, through the reader screen's own host:
/// More draws its shortcut and takes it on iPad (`AppSurfaces.mobile`), the bar draws its symbol; the reader screen then takes
/// no shortcut of its own for it. A key the action owns runs it only while it is enabled.
@Test(.timeLimit(.minutes(1))) @MainActor func anActionOnTheReadersSurfacesShowsOnEachAndRunsOnlyWhileEnabled() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"),
    plugins: MobileComposition.plugins + [SurfacesActionPlugin.plugin], keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  core.demand.show(profile.id, in: UUID())
  await core.runtime.settled()
  let registry = FileActionRegistry(core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries)
  let reader = readerHost(core, profile, DemoHost.report)
  let more = MobileActionHost.shown(registry, at: .viewerMenu(order: 0, separatorBefore: false), .shown, host: reader)
  #expect(more.last?.action.id == SurfacesActionPlugin.action.id, "More, after the app's own")
  #expect(more.last.flatMap { ReaderScreen.shortcut($0.action, $0.context) } == SurfacesActionPlugin.action.shortcut)
  let bar = MobileActionHost.shown(registry, at: .viewerBar(order: 0), .shown, host: reader)
  #expect(bar.last?.action.id == SurfacesActionPlugin.action.id, "the bar, after the app's own")
  #expect(bar.last.map { $0.action.symbol?($0.context) } == "testtube.2")
  #expect(ReaderShortcuts.taken(registry, host: reader).isEmpty, "More's item takes it")
  let before = SurfacesActionPlugin.runs
  for enabled in [false, true] {
    SurfacesActionPlugin.enabled = enabled
    if let item = more.last { item.action.press(item.context) }
    #expect(SurfacesActionPlugin.runs == before + (enabled ? 1 : 0), "a disabled action does not run")
  }
  await core.runtime.shutdown()
}

/// Two actions that would answer one key press in one state of one screen clash, whatever realm, place or placement each
/// came from, as an id given twice does: the plugin that comes later fails, its reason is the trouble the Plugins screen
/// shows under it, and the app's own action keeps the key. One clash for a menu's shortcut (⌘F, Find's, which the
/// reader's More takes on iPad), one for a document's key (⇧F, Find's), and one from a plugin in a host's own realm,
/// which sees the app's actions beside its own. An action placed where it is drawn by its symbol, with none, is refused.
@Test(.timeLimit(.minutes(1)), arguments: ClashingActionPlugin.allCases)
@MainActor func aPluginWhoseActionTakesAKeyAnotherHoldsFailsWithItsReason(_ clash: ClashingActionPlugin) async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"),
    plugins: MobileComposition.plugins + [clash.plugin], keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  core.demand.show(profile.id, in: UUID())
  await core.runtime.settled()
  let composer = PluginComposer(runtime: core.runtime, isEnabled: { _ in true },
                                setEnabled: { _, _ in })
  let trouble = try #require(composer.trouble(of: clash.descriptor), "the Plugins screen shows trouble")
  guard case .failed(let reason) = trouble.phase else { Issue.record("\(trouble.phase)"); return }
  #expect(reason.contains(clash.reason), "\(reason)")
  if let sentence = clash.sentence {
    let node = try #require(core.runtime.graph.nodes.first { $0.plugin == clash.descriptor.id && $0.refusal != nil })
    #expect(composer.state(of: node).reason == sentence)
  }
  let registry = FileActionRegistry(core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries)
  #expect(!registry.actions.contains { $0.id == clash.action.id })
  switch clash {
  case .menuKeyEquivalent, .hostRealm:
    let owners = registry.actions.filter { $0.shortcut == KeyShortcut("f", modifiers: .command) }
    #expect(owners.map(\.id) == ["find"], "Find keeps ⌘F")
  case .viewerKey:
    let owners = registry.actions.filter { $0.keys.contains(ActionKey("f", modifiers: .shift, at: .document)) }
    #expect(owners.map(\.id) == ["find"], "Find keeps ⇧F")
  case .noSymbol, .menuBarOnly:
    break
  }
  await core.runtime.shutdown()
}

/// An action that asks first asks on whichever surface runs it, through the questions the screen that drew it shows:
/// a pinned place's menu, its row on the Go page, the folder's bar and a folder that failed ask through the host's
/// workspace, which shows them; a row's menu through the folder screen's; the reader's bar and More through the reader's.
/// No leaves it undone, yes runs it, and a screen that goes away with the question open answers no.
@Test(.timeLimit(.minutes(1))) @MainActor func anActionThatAsksFirstAsksOnEverySurfaceThatRunsIt() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"),
    plugins: MobileComposition.plugins + [ConfirmingActionPlugin.plugin], keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  core.demand.show(profile.id, in: UUID())
  await core.runtime.settled()
  let registry = FileActionRegistry(core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries)
  let windowQuestions = ActionQuestions()
  let workspace = HostWorkspace(
    core: core, profile: profile, profiles: core.profiles, initialRoute: nil,
    choose: { _ in }, resume: { _, _ in }, add: { _ in }, settings: {}, hosts: {}, questions: windowQuestions)
  let folder = Place(path: DemoHost.folder, directory: true)
  let id = ConfirmingActionPlugin.action.id
  var surfaces: [(String, PlacedAction?)] = [
    ("place menu", workspace.placeActions(registry, folder, at: .placeMenu(order: 0)).first { $0.action.id == id }),
    ("Go page row", workspace.placeActions(registry, folder, at: .rowBar(order: 0)).first { $0.action.id == id }),
    ("folder bar", workspace.placeActions(registry, folder, at: .folderBar(order: 0)).first { $0.action.id == id }),
    ("failed folder", FolderScreen.unavailable(registry, path: DemoHost.folder, workspace: workspace).first { $0.action.id == id }),
    ("row menu", rowMenu(core, profile, registry, DemoHost.report).first { $0.action.id == id }),
  ]
  let reader = readerHost(core, profile, DemoHost.report)
  for place in [FileActionPlacement.viewerBar(order: 0), .viewerMenu(order: 0, separatorBefore: false)] {
    surfaces.append(("reader \(place.role)", MobileActionHost.shown(registry, at: place, .shown, host: reader).first { $0.action.id == id }))
  }
  for (surface, found) in surfaces {
    let item = try #require(found, "\(surface) offers it")
    let host = try #require(item.context.host as? MobileActionHost)
    if surface.hasPrefix("reader") || surface == "row menu" {
      #expect(host.questions !== windowQuestions, "\(surface) asks on its own screen")
    } else {
      #expect(host.questions === windowQuestions, "\(surface) asks through the workspace")
    }
    for answer in [false, true, nil] {
      let before = ConfirmingActionPlugin.runs
      let task = Task { @MainActor in try await item.action.run(item.context) }
      for _ in 0..<1_000 where host.questions.question == nil { await Task.yield() }
      #expect(host.questions.question == ConfirmingActionPlugin.question, "\(surface) asks")
      if let answer { host.questions.reply(answer) } else { host.questions.dismissed() }
      try await task.value
      #expect(host.questions.question == nil)
      #expect(ConfirmingActionPlugin.runs == before + (answer == true ? 1 : 0), "\(surface): \(String(describing: answer))")
    }
  }
  await core.runtime.shutdown()
}

/// A question belongs to the window that asked it: two windows of the app, each made as the app makes one
/// (`SceneScreen`, in windows that never appear), show one host, each workspace with its own questions; a pinned
/// place's action asked in one is shown only there; the other window going away leaves it open, and only the window
/// that asked answers it. It answers no, so the action's count stays the other tests' to read.
@Test(.timeLimit(.minutes(1))) @MainActor func aQuestionBelongsToTheWindowThatAskedIt() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"),
    plugins: MobileComposition.plugins + [ConfirmingActionPlugin.plugin], keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  core.demand.show(profile.id, in: UUID())
  await core.runtime.settled()
  let registry = FileActionRegistry(core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries)
  try core.profiles.update { $0.lastHost = profile.id }
  var shown: [ActionQuestions] = []
  let windows = (0..<2).map { _ in QuietWindow(size: NSSize(width: 900, height: 700)) }
  defer { for window in windows { window.contentView = nil } }
  for window in windows {
    window.contentView = NSHostingView(rootView: SceneScreen(
      core: core, profiles: core.profiles, states: core.states, showsWorkspace: { shown.append($0) }))
    window.contentView?.layoutSubtreeIfNeeded()
  }
  for _ in 0..<1_000 where shown.count < 2 { await Task.yield() }
  try #require(shown.count == 2, "each window shows the host's workspace")
  let (first, second) = (shown[0], shown[1])
  #expect(first !== second, "each window's workspace has its own questions")
  let window = { (questions: ActionQuestions) in
    HostWorkspace(
      core: core, profile: profile, profiles: core.profiles, initialRoute: nil,
      choose: { _ in }, resume: { _, _ in }, add: { _ in }, settings: {}, hosts: {}, questions: questions)
  }
  let (one, two) = (window(first), window(second))
  let folder = Place(path: DemoHost.folder, directory: true)
  let item = try #require(one.placeActions(registry, folder, at: .placeMenu(order: 0))
    .first { $0.action.id == ConfirmingActionPlugin.action.id })
  #expect(two.placeActions(registry, folder, at: .placeMenu(order: 0)).allSatisfy { ($0.context.host as? MobileActionHost)?.questions === second })
  let task = Task { @MainActor in try await item.action.run(item.context) }
  for _ in 0..<1_000 where first.question == nil { await Task.yield() }
  #expect(first.question == ConfirmingActionPlugin.question, "the window that asked shows it")
  #expect(second.question == nil, "the other window shows nothing")
  second.dismissed()
  #expect(first.question == ConfirmingActionPlugin.question, "the other window going away leaves it open")
  first.reply(false)
  try await task.value
  #expect(first.question == nil, "the window that asked answered it")
  await core.runtime.shutdown()
}

/// A row's menu as the folder screen makes it: its host, with its row actions, as the screen draws the menu.
@MainActor func rowMenu(_ core: MobileComposition, _ profile: Profile, _ registry: FileActionRegistry,
                                _ file: String) -> [PlacedAction] {
  let (scope, host) = FolderScreen.rowActions(
    file, row: FileRow(name: (file as NSString).lastPathComponent, stamp: FileStamp(size: 7, modified: 1, directory: false)),
    kinds: core.kinds, host: profile.id, questions: ActionQuestions(), opening: RowOpening(open: {}, page: { _ in }),
    remove: { _ in }, failure: { _ in })
  return MobileActionHost.rowMenu(registry, scope, host: host)
}

/// The host the reader screen makes for the file at `path` on show.
@MainActor func readerHost(_ core: MobileComposition, _ profile: Profile, _ path: String) -> MobileActionHost {
  let workspace = HostWorkspace(
    core: core, profile: profile, profiles: core.profiles, initialRoute: nil,
    choose: { _ in }, resume: { _, _ in }, add: { _ in }, settings: {}, hosts: {}, questions: ActionQuestions())
  let screen = ReaderScreen(
    path: path, profile: profile, core: core, profiles: core.profiles, reader: workspace.readerPort,
    scriptPort: core.runtime.port(HTMLScripts.self, realm: profile.realm), files: workspace.files)
  let document = ReadDocument(
    path: path, format: .text,
    file: CachedFile(stamp: FileStamp(size: 6, directory: false), data: Data("sample".utf8), date: Date(timeIntervalSince1970: 0)),
    title: (path as NSString).lastPathComponent)
  return screen.actionHost(document)
}

/// An action that needs the session of the viewer on show is not offered while the reader's host has none: not in
/// More or the reader's bar. The viewer stage gives the host that session (Task 120, stage step 2); until then such an
/// action is offered nowhere, which is the known issue here.
@Test(.timeLimit(.minutes(1))) @MainActor func anActionThatNeedsTheViewersSessionIsNotOfferedUntilTheStageGivesOne() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"),
    plugins: MobileComposition.plugins + [SessionActionPlugin.plugin], keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  core.demand.show(profile.id, in: UUID())
  await core.runtime.settled()
  let registry = FileActionRegistry(core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries)
  #expect(registry.actions.contains { $0.id == SessionActionPlugin.action.id })
  // The reader's host, as the reader screen makes it for the file on show.
  let reader = readerHost(core, profile, DemoHost.report)
  let more = MobileActionHost.shown(registry, at: .viewerMenu(order: 0, separatorBefore: false), .shown, host: reader)
  #expect(!more.contains { $0.action.id == SessionActionPlugin.action.id }, "not offered without a session")
  #expect(!MobileActionHost.shown(registry, at: .viewerBar(order: 0), .shown, host: reader)
    .contains { $0.action.id == SessionActionPlugin.action.id })
  let context = FileActionContext(scope: .shown, placement: .viewerMenu(order: 0, separatorBefore: false), host: reader)
  #expect(SessionActionPlugin.action.unmetNeeds(context) == ["the viewer's session"])
  withKnownIssue("Task 120 stage step 2: the host's `session` gives the `ViewerSession` on show, which an action reads with `ViewerSessions.shown(in: context.host)`; an action keeps the session it started with if the file on show changes while it runs; this check and its twin in the other app then pass") {
    #expect(more.contains { $0.action.id == SessionActionPlugin.action.id })
  }
  await core.runtime.shutdown()
}

/// A test-only plugin whose action needs the session of the viewer on show.
enum SessionActionPlugin {
  static let action = FileActionContribution(
    id: "test-session-action", placements: [.viewerMenu(order: 12, separatorBefore: true), .viewerBar(order: 10)],
    needs: [.session], title: { _ in "Session Action" }, symbol: { _ in "testtube.2" }, act: { _ in })
  static let descriptor = PluginDescriptor(id: "test-session", title: "Session", summary: "Needs the viewer's session.",
                                           symbol: "testtube.2", isOnByDefault: true, group: PluginHeading(title: "Tests", position: 100), position: 10)
  static let plugin = Plugin(describedBy: descriptor, nodes: [
    .at(PluginSites.AppRoot.self) { _ in [FeatureNode("test-session.action") { SessionActionFeature() }] }
  ])
}

/// Gives the session plugin's action.
struct SessionActionFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws { try actions.add(SessionActionPlugin.action.offered(by: context)) }
}

/// A test-only plugin whose action takes a key one of the app's own actions holds, or is placed where it is drawn by a
/// symbol and gives none.
enum ClashingActionPlugin: CaseIterable, Sendable {
  case menuKeyEquivalent, viewerKey, hostRealm, noSymbol, menuBarOnly

  var descriptor: PluginDescriptor {
    PluginDescriptor(id: "test-clash-\(self)", title: "Clash", summary: "Takes a key the app holds.", symbol: "testtube.2",
                     isOnByDefault: true, group: PluginHeading(title: "Tests", position: 100), position: 10)
  }
  /// What the kernel's reason says.
  var reason: String {
    switch self {
    case .menuKeyEquivalent, .hostRealm: "(claiming ⌘F) is already given by"
    case .viewerKey: "(claiming ⇧F) is already given by"
    case .noSymbol: "is refused: it is placed at rowBar, where an action is drawn by its symbol, and gives none."
    case .menuBarOnly: "is refused: its shortcut ⌃⌥⌘J reaches only a menu bar, which only the app's own actions may."
    }
  }
  /// The one sentence the Plugins screen shows for a refusal over a key, the same in both apps; nil for the others.
  var sentence: String? {
    switch self {
    case .menuKeyEquivalent, .hostRealm: "The app keeps ⌘F for itself."
    case .viewerKey: "The app keeps ⇧F for itself."
    case .noSymbol, .menuBarOnly: nil
    }
  }
  var action: FileActionContribution {
    switch self {
    case .menuKeyEquivalent, .hostRealm:
      FileActionContribution(id: "test-clash-menu", placements: [.viewerMenu(order: 20, separatorBefore: false)],
                             shortcut: KeyShortcut("f", modifiers: .command), title: { _ in "Clash" }, act: { _ in })
    case .viewerKey:
      FileActionContribution(id: "test-clash-viewer", placements: [.viewerBar(order: 9)],
                             keys: [ActionKey("f", modifiers: .shift, at: .document)], title: { _ in "Clash" },
                             symbol: { _ in "testtube.2" }, act: { _ in })
    case .noSymbol:
      FileActionContribution(id: "test-no-symbol", placements: [.rowBar(order: 9)], title: { _ in "Clash" }, act: { _ in })
    case .menuBarOnly:
      FileActionContribution(id: "test-menu-bar-only", placements: [.viewerMenu(order: 20, separatorBefore: false)],
                             shortcut: KeyShortcut("j", modifiers: [.control, .option, .command], reach: .appMenu),
                             title: { _ in "Clash" }, act: { _ in })
    }
  }
  var plugin: Plugin {
    let descriptor = descriptor, which = self
    let node: PluginNodes = which == .hostRealm
      ? .at(PluginSites.EachHost.self) { _ in [FeatureNode("\(descriptor.id).action") { ClashingActionFeature(which: which) }] }
      : .at(PluginSites.AppRoot.self) { _ in [FeatureNode("\(descriptor.id).action") { ClashingActionFeature(which: which) }] }
    return Plugin(describedBy: descriptor, nodes: [node])
  }
}

/// Gives a clashing plugin's action.
struct ClashingActionFeature: Feature {
  let which: ClashingActionPlugin
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws { try actions.add(which.action.offered(by: context)) }
}

private let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")

/// A test-only plugin whose action sits on the reader's bar and More, with a shortcut, and can be switched off.
enum SurfacesActionPlugin {
  @MainActor static var runs = 0
  @MainActor static var enabled = true
  static let action = FileActionContribution(
    id: "test-surfaces-action", placements: [.viewerBar(order: 11), .viewerMenu(order: 13, separatorBefore: true)],
    shortcut: KeyShortcut("t", modifiers: [.control, .option, .command]), title: { _ in "Surfaces Action" },
    symbol: { _ in "testtube.2" }, isEnabled: { _ in enabled }, act: { _ in runs += 1 })
  static let descriptor = PluginDescriptor(id: "test-surfaces", title: "Surfaces", summary: "On the reader's surfaces.",
                                           symbol: "testtube.2", isOnByDefault: true, group: PluginHeading(title: "Tests", position: 100), position: 10)
  static let plugin = Plugin(describedBy: descriptor, nodes: [
    .at(PluginSites.AppRoot.self) { _ in [FeatureNode("test-surfaces.action") { SurfacesActionFeature() }] }
  ])
}

/// Gives the surfaces plugin's action.
struct SurfacesActionFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws { try actions.add(SurfacesActionPlugin.action.offered(by: context)) }
}

/// A test-only plugin whose action asks first, on every surface the mobile app draws.
enum ConfirmingActionPlugin {
  static let question = ActionConfirmation(title: "Erase the sample?", subject: "", confirm: "Erase", isDestructive: true)
  @MainActor static var runs = 0
  static let action = FileActionContribution(
    id: "test-confirming-action",
    placements: [.placeMenu(order: 9), .rowBar(order: 9), .folderBar(order: 9), .folderUnavailable(order: 9),
                 .rowMenu(order: 9, separatorBefore: true), .viewerBar(order: 12),
                 .viewerMenu(order: 14, separatorBefore: true)],
    role: .destructive, title: { _ in "Erase Sample" }, symbol: { _ in "testtube.2" }, confirmation: { _ in question },
    perform: { _ in runs += 1 })
  static let descriptor = PluginDescriptor(id: "test-confirming", title: "Confirming", summary: "Asks first.",
                                           symbol: "testtube.2", isOnByDefault: true, group: PluginHeading(title: "Tests", position: 100), position: 10)
  static let plugin = Plugin(describedBy: descriptor, nodes: [
    .at(PluginSites.AppRoot.self) { _ in [FeatureNode("test-confirming.action") { ConfirmingActionFeature() }] }
  ])
}

/// Gives the confirming plugin's action.
struct ConfirmingActionFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws { try actions.add(ConfirmingActionPlugin.action.offered(by: context)) }
}
