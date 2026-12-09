import Composition
import CompositionUI
import Foundation
import ReaderCore
import Testing

@testable import MobileCore
@testable import MobileUI

/// The test-only plugin mounted through the mobile app's own reader plugins input, as the app mounts its list
/// (`MobileComposition.readerPlugins`): a host's file of its kind is listed with the plugin's icon, the way a folder
/// row asks the reader. Opening it in the plugin's own viewer needs the stage to take viewers that plugins contribute
/// (Task 120, design §3, stage step 2); until then that check is a known issue.
@Test(.timeLimit(.minutes(1))) @MainActor func aTestOnlyPluginMountedThroughThePluginsInputListsItsKind() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let path = DemoHost.folder + "/notes." + SampleKindPlugin.ext
  let demo = try DemoHost(extra: [path: Data("sample".utf8)])
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"),
    readerPlugins: MobileComposition.readerPlugins + [SampleKindPlugin.plugin], keys: DemoKeys()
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

/// The plugin's file action, given by its own feature through the same plugins input, appears in a host's row menu and
/// the reader's More menu for a file of its kind, after the app's own, and runs from there; without the plugin it is
/// nowhere.
@Test(.timeLimit(.minutes(1))) @MainActor func aTestOnlyPluginsFileActionAppearsInTheMenusItsPlacementsName() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let path = DemoHost.folder + "/notes." + SampleKindPlugin.ext
  let demo = try DemoHost(extra: [path: Data("sample".utf8)])
  for mounted in [true, false] {
    let core = try MobileComposition(
      directory: directory.appending(path: "\(mounted)"), cache: directory.appending(path: "cache-\(mounted)"),
      readerPlugins: MobileComposition.readerPlugins + (mounted ? [SampleKindPlugin.plugin] : []), keys: DemoKeys()
    ) { _, _, _ in demo }
    let profile = try await demo.install(in: core)
    core.demand.show(profile.id, in: UUID())
    await core.runtime.settled()
    let registry = FileActionRegistry(core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries)
    // Each row as the folder screen gives it to its menu.
    func titles(_ file: String) -> [String] {
      let (scope, host) = FolderScreen.rowActions(
        file, row: FileRow(name: (file as NSString).lastPathComponent, stamp: FileStamp(size: 7, modified: 1, directory: false)),
        kinds: core.kinds, host: profile.id, questions: ActionQuestions(), opening: RowOpening(open: {}, page: { _ in }),
        remove: { _ in }, failure: { _ in })
      return MobileActionHost.rowMenu(registry, scope, host: host).map { $0.action.title($0.context) }
    }
    if mounted {
      #expect(titles(path).suffix(2) == ["Sample Action", "Open"])
      #expect(!titles(DemoHost.report).contains("Sample Action"))
      let reader = MobileActionHost(shown: MobileActionHost.file(path, kinds: core.kinds, host: profile.id),
                                    questions: ActionQuestions(), failure: { _ in })
      let more = MobileActionHost.shown(registry, at: .viewerMenu(order: 0, separatorBefore: false, keyed: false), .shown,
                                        host: reader)
      #expect(more.map { $0.action.title($0.context) }.last == "Sample Action")
      // On iPad, More gives the item its shortcut; the reader's bar draws its symbol after the app's own.
      #expect(more.last.flatMap { ReaderScreen.shortcut($0.action, $0.context) } == SampleKindPlugin.action.shortcut)
      let bar = MobileActionHost.shown(registry, at: .viewerBar(order: 0), .shown, host: reader)
      #expect(bar.last?.action.id == SampleKindPlugin.action.id)
      let before = SampleKindPlugin.runs
      if let item = more.last { item.action.start(item.context) }
      #expect(SampleKindPlugin.runs == before + 1)
    } else {
      #expect(!registry.actions.contains { $0.id == SampleKindPlugin.action.id })
      #expect(titles(path).last == "Open")
    }
    await core.runtime.shutdown()
  }
}

/// Two actions that would answer one key in one place clash, as an id given twice does: the plugin that comes later
/// fails, its reason is the trouble the Plugins screen shows under it, and the app's own action keeps the key. One
/// clash for a menu's key equivalent (⌘F, Find's, which the reader's More takes on iPad), one for a viewer's key (⇧F in
/// the document, Find's).
@Test(.timeLimit(.minutes(1)), arguments: ClashingActionPlugin.allCases)
@MainActor func aPluginWhoseActionTakesAKeyAnotherHoldsFailsWithItsReason(_ clash: ClashingActionPlugin) async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"),
    readerPlugins: MobileComposition.readerPlugins + [clash.plugin], keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  core.demand.show(profile.id, in: UUID())
  await core.runtime.settled()
  let composer = PluginComposer(runtime: core.runtime, plugins: [clash.descriptor], isEnabled: { _ in true },
                                setEnabled: { _, _ in })
  let trouble = try #require(composer.trouble(of: clash.descriptor), "the Plugins screen shows trouble")
  guard case .failed(let reason) = trouble.phase else { Issue.record("\(trouble.phase)"); return }
  #expect(reason.contains(clash.claim) && reason.contains("is already given by"), "\(reason)")
  let registry = FileActionRegistry(core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries)
  #expect(!registry.actions.contains { $0.id == clash.action.id })
  switch clash {
  case .menuKeyEquivalent:
    let owners = registry.actions.filter { $0.shortcut == KeyShortcut("f", modifiers: .command) }
    #expect(owners.map(\.id) == ["find"], "Find keeps ⌘F")
  case .viewerKey:
    let owners = registry.actions.filter { $0.keys.contains(ActionKey("f", modifiers: .shift, at: .document)) }
    #expect(owners.map(\.id) == ["find"], "Find keeps ⇧F")
  }
  await core.runtime.shutdown()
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
    readerPlugins: MobileComposition.readerPlugins + [SessionActionPlugin.plugin], keys: DemoKeys()
  ) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  core.demand.show(profile.id, in: UUID())
  await core.runtime.settled()
  let registry = FileActionRegistry(core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries)
  #expect(registry.actions.contains { $0.id == SessionActionPlugin.action.id })
  // The reader's host, as the reader screen makes it for the file on show.
  let reader = MobileActionHost(shown: MobileActionHost.file(DemoHost.report, kinds: core.kinds, host: profile.id),
                                questions: ActionQuestions(), failure: { _ in })
  let more = MobileActionHost.shown(registry, at: .viewerMenu(order: 0, separatorBefore: false, keyed: false), .shown, host: reader)
  #expect(!more.contains { $0.action.id == SessionActionPlugin.action.id }, "not offered without a session")
  #expect(!MobileActionHost.shown(registry, at: .viewerBar(order: 0), .shown, host: reader)
    .contains { $0.action.id == SessionActionPlugin.action.id })
  let context = FileActionContext(scope: .shown, placement: .viewerMenu(order: 0, separatorBefore: false, keyed: false), host: reader)
  #expect(SessionActionPlugin.action.unmetNeeds(context) == ["the viewer's session"])
  withKnownIssue("Task 120 stage step 2 (design §3): the stage gives the host the session of the viewer on show") {
    #expect(more.contains { $0.action.id == SessionActionPlugin.action.id })
  }
  await core.runtime.shutdown()
}

/// A test-only plugin whose action needs the session of the viewer on show.
enum SessionActionPlugin {
  static let action = FileActionContribution(
    id: "test-session-action", placements: [.viewerMenu(order: 12, separatorBefore: true, keyed: false), .viewerBar(order: 10)],
    needs: [.session], title: { _ in "Session Action" }, symbol: { _ in "testtube.2" }, act: { _ in })
  static let descriptor = PluginDescriptor(id: "test-session", title: "Session", summary: "Needs the viewer's session.",
                                           symbol: "testtube.2", isOnByDefault: true, group: "Test")
  static let plugin = ReaderPlugin(shared: ReaderExtension(id: descriptor.id), appFeatures: { place in
    place == .localRoot ? [.plugin(descriptor, enabled: true) { FeatureNode("test-session.action") { SessionActionFeature() } }] : []
  })
}

/// Gives the session plugin's action.
struct SessionActionFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws { try actions.add(SessionActionPlugin.action.offered(by: context)) }
}

/// A test-only plugin whose action takes a key one of the app's own actions holds.
enum ClashingActionPlugin: CaseIterable, Sendable {
  case menuKeyEquivalent, viewerKey

  var descriptor: PluginDescriptor {
    PluginDescriptor(id: "test-clash-\(self)", title: "Clash", summary: "Takes a key the app holds.", symbol: "testtube.2",
                     isOnByDefault: true, group: "Test")
  }
  /// The claim the kernel names in its reason.
  var claim: String { self == .menuKeyEquivalent ? "shortcut ⌘F" : "key ⇧F at document" }
  var action: FileActionContribution {
    switch self {
    case .menuKeyEquivalent:
      FileActionContribution(id: "test-clash-menu", placements: [.viewerMenu(order: 20, separatorBefore: false, keyed: true)],
                             shortcut: KeyShortcut("f", modifiers: .command), title: { _ in "Clash" }, act: { _ in })
    case .viewerKey:
      FileActionContribution(id: "test-clash-viewer", placements: [.viewerBar(order: 9)],
                             keys: [ActionKey("f", modifiers: .shift, at: .document)], title: { _ in "Clash" }, act: { _ in })
    }
  }
  var plugin: ReaderPlugin {
    let descriptor = descriptor, which = self
    return ReaderPlugin(shared: ReaderExtension(id: descriptor.id), appFeatures: { place in
      place == .localRoot
        ? [.plugin(descriptor, enabled: true) { FeatureNode("\(descriptor.id).action") { ClashingActionFeature(which: which) } }] : []
    })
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
