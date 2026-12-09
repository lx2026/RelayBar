import Composition
import Foundation
import ReaderCore
import Testing

@testable import MobileCore
@testable import MobileUI

/// Every place the mobile app offers a file action, recorded for files and folders of a host with the optional plugins
/// off and on: a row's menu, a tap on the row, the reader's bar and its More menu, the find bar and the folder
/// navigation. Each item is written with its title, symbol, role, shortcut and enabled state, in order, and compared with
/// `Tests/Golden/file-actions.txt`, recorded from the app as it was before its actions were drawn from one registry.
/// Nothing here performs an action, so no sheet, share sheet or file picker can open.
@Test(.timeLimit(.minutes(2))) @MainActor func everyMobilePlaceOffersTheSameActionsAsRecorded() async throws {
  let golden = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Golden/file-actions.txt")
  let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: dir) }
  let demo = try DemoHost()
  let core = try MobileComposition(
    directory: dir, cache: dir.appending(path: "cache"), readerPlugins: MobileComposition.readerPlugins, keys: DemoKeys()
  ) { _, _, _ in demo }
  var lines: [String] = []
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
    }
    lines += MobileActionSurfaces.describeReader()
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
        let host = MobileActionHost(questions: ActionQuestions(), remove: removable ? { _, _ in } : nil, failure: { _ in })
        let scope: FileActionContext.Scope =
          isFolder ? .folder(path) : .row(MobileActionHost.file(path, kinds: core.kinds, host: profile.id, size: 7, modified: 1))
        let name = (path as NSString).lastPathComponent + (removable ? "" : " (fixed)")
        let menu = FileActionPlacement.mobileFileMenu(order: 0)
        let context = FileActionContext(scope: scope, placement: menu, host: host)
        for item in registry.items(for: menu) where item.action.isVisible(context) {
          lines.append("row.\(name) " + item.action.title(context) + (item.action.role == .destructive ? " destructive" : "")
                       + (item.action.isEnabled(context) ? "" : " disabled"))
        }
        let tap = RowTap.item(registry, FileActionContext(scope: scope, placement: .mobileRow, host: host))
        lines.append("tap.\(name) \(tap.map { $0.action.title(FileActionContext(scope: scope, placement: $0.placement, host: host)) } ?? "none")")
      }
    }
    for path in [DemoHost.image, DemoHost.report] {
      let host = MobileActionHost(shown: MobileActionHost.file(path, kinds: core.kinds, host: profile.id), questions: ActionQuestions(),
                                  failure: { _ in })
      let bar = FileActionPlacement.mobileReaderBar(order: 0)
      let context = FileActionContext(scope: .shown, placement: bar, host: host)
      for item in registry.items(for: bar) where item.action.isVisible(context) {
        guard let symbol = item.action.symbol else { continue }
        lines.append("bar.\((path as NSString).lastPathComponent) \(item.action.title(context)) symbol=\(symbol(context))")
      }
    }
    return lines
  }

  /// The reader's More menu, its find bar, its folder navigation and Focus, as `ReaderScreen` draws them for each viewer.
  static func describeReader() -> [String] {
    var lines = ["# reader"]
    for viewer in ["page", "pdf", "image", "video"] {
      for marks in [false, true] {
        for selection in [false, true] {
          var items: [String] = []
          if viewer == "page" || viewer == "pdf" { items.append("Find in Document [⌘f]") }
          if marks { items.append("Clear search highlights") }
          if selection { items.append("Comment on selection") }
          items += ["Share file", "Save to Files"]
          lines.append("more.\(viewer) marks=\(marks) selection=\(selection) " + items.joined(separator: " | "))
        }
      }
    }
    lines.append("more label=Document actions symbol=ellipsis.circle disabled-while-preparing")
    lines.append("find Previous match symbol=chevron.up [⇧⌘g] enabled=canStep")
    lines.append("find Next match symbol=chevron.down [⌘g] enabled=canStep")
    for (index, count) in [(0, 3), (1, 3), (2, 3)] {
      lines.append("nav wide position=\(index + 1) of \(count) Previous file symbol=chevron.up" + (index == 0 ? " disabled" : "")
                   + " | Next file symbol=chevron.down" + (index + 1 == count ? " disabled" : ""))
      lines.append("nav menu position=\(index + 1) of \(count) Back to <folder> | Previous file" + (index == 0 ? " disabled" : "")
                   + " | Next file" + (index + 1 == count ? " disabled" : ""))
    }
    lines.append("focus Focus symbol=arrow.up.left.and.arrow.down.right")
    lines.append("focus Leave Focus symbol=arrow.up.left.and.arrow.down.right")
    return lines
  }
}
