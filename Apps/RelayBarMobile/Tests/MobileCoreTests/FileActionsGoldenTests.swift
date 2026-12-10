import Composition
import Foundation
import ReaderCore
import Testing

@testable import MobileCore
@testable import MobileUI

/// Every place the mobile app offers a file action, recorded for files and folders of a host with the optional plugins
/// off and on: a row's menu, a tap on the row, the reader's bar and its More menu, the find bar and the folder
/// navigation. Each item is written with its title, symbol, role, shortcut and enabled state, in order, and compared with
/// `Tests/Golden/file-actions.txt`. The `view.*` sections that follow are read from the views themselves (`GoldenViews`):
/// each row's context menu as `FolderScreen.item(_:)` builds it, the route a tap and each opening choice opens, what Pin
/// changes, and each pinned place's menu with what Move and Unpin do; they were recorded by the same reader at commit
/// 8e6d4d5, before the actions were drawn from one registry, and match it. No choice that asks, shares or deletes runs,
/// so no sheet, share sheet or file picker can open.
@Test(.timeLimit(.minutes(2))) @MainActor func everyMobilePlaceOffersTheSameActionsAsRecorded() async throws {
  let golden = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Golden/file-actions.txt")
  let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: dir) }
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: dir, cache: dir.appending(path: "cache"), plugins: MobileComposition.plugins, keys: DemoKeys()
  ) { _, _, _ in demo }
  var lines: [String] = [], views: [String] = []
  do {
    let profile = try await demo.install(in: core)
    core.demand.show(profile.id, in: UUID())
    let until = ContinuousClock.now + .seconds(15)
    while core.runtime.service(Readers.self, realm: profile.realm) == nil, ContinuousClock.now < until {
      try await Task.sleep(for: .milliseconds(10))
    }
    await core.runtime.settled()
    let optional = [logPlugin, deletePlugin, favoritesPlugin]
    for round in ["default", "all-on", "all-off"] {
      try core.profiles.update { value in
        for plugin in optional {
          switch round {
          case "all-on": value.plugins.set(plugin, enabled: true)
          case "all-off": value.plugins.set(plugin, enabled: false)
          default: value.plugins.set(plugin, enabled: plugin.isOnByDefault)
          }
        }
      }
      await core.runtime.settled()
      lines += MobileActionSurfaces.describe(core: core, profile: profile, round: round)
      views += await GoldenViews.describe(core: core, profile: profile, round: round)
    }
    lines += MobileActionSurfaces.describeReader(core: core, profile: profile)
    lines += views
  } catch {
    await core.runtime.shutdown()
    throw error
  }
  await core.runtime.shutdown()
  let text = lines.joined(separator: "\n") + "\n"
  if ProcessInfo.processInfo.environment["RECORD_FILE_ACTIONS"] == "1" {
    try text.write(to: golden, atomically: true, encoding: .utf8)
  }
  let recorded = try String(contentsOf: golden, encoding: .utf8)
  let expected = recorded.components(separatedBy: "\n"), actual = text.components(separatedBy: "\n")
  if let index = expected.indices.first(where: { $0 >= actual.count || actual[$0] != expected[$0] }) {
    Issue.record("line \(index + 1) differs:\nexpected \(expected[index])\nactual   \(index < actual.count ? actual[index] : "<none>")")
  }
  #expect(expected.count == actual.count)
}

@MainActor enum MobileActionSurfaces {
  /// A row's menu, the row's tap and the reader's bar, for files of each kind, a folder and the host's home folder.
  static func describe(core: MobileComposition, profile: Profile, round: String) -> [String] {
    var lines = ["# \(round)"]
    let registry = FileActionRegistry(core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries)
    let home = core.profiles.value.homeFolders?[profile.id] ?? "/"
    let files = [DemoHost.report, DemoHost.image, DemoHost.folder + "/train.log", DemoHost.folder + "/weights.bin"]
    let folders = [DemoHost.folder + "/samples", home]
    for removable in [true, false] {
      for path in files + folders {
        let isFolder = folders.contains(path)
        var row = FileRow(name: (path as NSString).lastPathComponent, stamp: FileStamp(size: 7, modified: 1, directory: isFolder))
        if removable { row.remove = {} }
        let (scope, host) = FolderScreen.rowActions(
          path, row: row, kinds: core.kinds, host: profile.id, questions: ActionQuestions(),
          opening: RowOpening(open: {}, page: { _ in }), remove: { _ in }, failure: { _ in })
        let name = (path as NSString).lastPathComponent + (removable ? "" : " (fixed)")
        for item in MobileActionHost.rowMenu(registry, scope, host: host) {
          lines.append("row.\(name) " + item.action.title(item.context) + (item.action.role == .destructive ? " destructive" : "")
                       + (item.action.isEnabled(item.context) ? "" : " disabled"))
        }
        let tap = MobileActionHost.primary(registry, scope, host: host)
        lines.append("tap.\(name) \(tap.map { $0.action.title($0.context) } ?? "none")")
      }
    }
    for path in [DemoHost.image, DemoHost.report] {
      let host = MobileActionHost(shown: MobileActionHost.file(path, kinds: core.kinds, host: profile.id), questions: ActionQuestions(),
                                  failure: { _ in })
      let bar = FileActionPlacement.viewerBar(order: 0)
      let context = FileActionContext(scope: .shown, placement: bar, host: host)
      for item in registry.items(for: bar) where item.action.isVisible(context) {
        guard let symbol = item.action.symbol else { continue }
        lines.append("bar.\((path as NSString).lastPathComponent) \(item.action.title(context)) symbol=\(symbol(context))")
      }
    }
    return lines
  }

  /// The reader's More menu, its find bar, its folder navigation and Focus, as `ReaderScreen` draws them from the
  /// registry for each viewer, with the services the screen gives them.
  static func describeReader(core: MobileComposition, profile: Profile) -> [String] {
    var lines = ["# reader"]
    let registry = FileActionRegistry(core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm).entries)
    func host(viewer: String = "page", marks: Bool = false, selection: Bool = false, canStep: Bool = true,
              extra: [Any] = []) -> MobileActionHost {
      let services = ReaderActionServices(
        findsText: viewer == "page" || viewer == "pdf", openFind: {}, canStepMatch: canStep, stepMatch: { _ in },
        commenting: ChosenText(chosen: selection), hasMarks: marks, clearMarks: {}, prepare: { _ in })
      return MobileActionHost(shown: MobileActionHost.file(DemoHost.report, kinds: core.kinds, host: profile.id),
                              questions: ActionQuestions(), services: [services] + extra, failure: { _ in })
    }
    func shown(_ place: FileActionPlacement, _ host: MobileActionHost) -> [(FileActionContribution, FileActionContext)] {
      MobileActionHost.shown(registry, at: place, .shown, host: host).map { ($0.action, $0.context) }
    }
    func key(_ shortcut: KeyShortcut?) -> String {
      guard let shortcut else { return "" }
      let modifiers = (shortcut.modifiers.contains(.shift) ? "⇧" : "") + (shortcut.modifiers.contains(.command) ? "⌘" : "")
      guard case .character(let character) = shortcut.key else { return " [\(modifiers)\(shortcut.key)]" }
      return " [\(modifiers)\(character)]"
    }
    for viewer in ["page", "pdf", "image", "video"] {
      for marks in [false, true] {
        for selection in [false, true] {
          let items = shown(.viewerMenu(order: 0, separatorBefore: false), host(viewer: viewer, marks: marks, selection: selection))
            .map { action, context in
              action.title(context) + key(ReaderScreen.shortcut(action, context))
                + (action.isEnabled(context) ? "" : " disabled")
            }
          lines.append("more.\(viewer) marks=\(marks) selection=\(selection) " + items.joined(separator: " | "))
        }
      }
    }
    lines.append("more label=Document actions symbol=ellipsis.circle disabled-while-preparing")
    for (action, context) in shown(.findBar(order: 0), host()) {
      let stepping = action.isEnabled(context), still = action.isEnabled(shown(.findBar(order: 0), host(canStep: false))
        .first { $0.0.id == action.id }!.1)
      lines.append("find \(action.title(context)) symbol=\(action.symbol?(context) ?? "")\(key(action.shortcut))"
                   + " enabled=" + (stepping && !still ? "canStep" : "\(stepping)"))
    }
    let paths = ["/a.md", "/b.md", "/c.md"]
    let controls = PadControls(canGoBack: false, canGoForward: false, back: {}, next: {}, open: { _ in }, split: {})
    for index in paths.indices {
      let stepping = host(extra: ReaderScreen.placeServices(path: paths[index], paths: paths, controls: controls, split: false,
                                                            focused: false))
      let items = shown(.navigation(order: 0), stepping)
      func wide(_ item: (FileActionContribution, FileActionContext)) -> String {
        "\(item.0.title(item.1)) symbol=\(item.0.symbol?(item.1) ?? "")" + (item.0.isEnabled(item.1) ? "" : " disabled")
      }
      func menu(_ item: (FileActionContribution, FileActionContext)) -> String {
        item.0.title(item.1) + (item.0.isEnabled(item.1) ? "" : " disabled")
      }
      let position = "position=\(index + 1) of \(paths.count)"
      lines.append("nav wide \(position) " + items.map(wide).joined(separator: " | "))
      lines.append("nav menu \(position) " + (["Back to <folder>"] + items.map(menu)).joined(separator: " | "))
    }
    // Without the iPad's controls, and in a reader beside another, neither stepping nor Focus is offered.
    #expect(shown(.navigation(order: 0), host(extra: ReaderScreen.placeServices(path: paths[0], paths: paths, controls: nil,
                                                                                 split: false, focused: false))).isEmpty)
    let besideAnother = ReaderScreen.placeServices(path: paths[0], paths: paths, controls: controls, split: true, focused: false)
    #expect(shown(.viewerBarEnd(order: 0), host(extra: besideAnother)).isEmpty)
    #expect(shown(.navigation(order: 0), host(extra: besideAnother)).count == 2)
    for focused in [false, true] {
      let services = ReaderScreen.placeServices(path: paths[0], paths: paths, controls: controls, split: false, focused: focused)
      for (action, context) in shown(.viewerBarEnd(order: 0), host(extra: services)) {
        lines.append("focus \(action.title(context)) symbol=\(action.symbol?(context) ?? "")")
      }
    }
    return lines
  }
}

/// Comments on the page with text chosen or not, as the reader screen's tool answers.
@MainActor private struct ChosenText: Commenting {
  let chosen: Bool
  func offersComment(_ context: FileActionContext) -> Bool { chosen }
  func canComment(_ context: FileActionContext) -> Bool { true }
  func comment(_ context: FileActionContext) {}
}
