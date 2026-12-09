import Composition
import Foundation
import ReaderCore
import SwiftUI

@testable import MobileCore
@testable import MobileUI

/// The folder screen's rows and the pinned places as their views draw them: each row's context menu read from
/// `FolderScreen.item(_:)`, the route a tap on the row opens, the route each opening choice in the menu opens, what Pin
/// changes, and each pinned place's menu from `PlaceRows`. Nothing here draws a view, and no choice that asks, shares
/// or deletes is run: only Open, Follow log, Open <companion>, Pin, Unpin and Move, whose effects are read back.
@MainActor enum GoldenViews {
  static let reader = ViewReader(opening: ["FileActionButtons", "Entries"]) { _ in "other" }

  /// The file actions of the host's folder rows, as the folder screen is given them.
  static func rowActions(_ core: MobileComposition, _ profile: Profile) -> Contributions<FileActionContribution>? {
    core.runtime.contributions(ReaderKeys.FileActions.self, realm: profile.realm)
  }

  static func describe(core: MobileComposition, profile: Profile, round: String) async -> [String] {
    var lines = ["# view.\(round)"]
    var routes: [String] = []
    let workspace = HostWorkspace(
      core: core, profile: profile, profiles: core.profiles, initialRoute: nil,
      choose: { _ in }, resume: { _, _ in }, add: { _ in }, settings: {}, hosts: {}, questions: ActionQuestions())
    let home = core.profiles.value.homeFolders?[profile.id] ?? "/"
    func pins() -> [String] { core.profiles.value.places(for: profile.id).map(\.path) }
    let files = [DemoHost.report, DemoHost.image, DemoHost.folder + "/train.log", DemoHost.folder + "/weights.bin"]
    let folders = [DemoHost.folder + "/samples", home]
    for removable in [true, false] {
      for path in files + folders + [DemoHost.report + " companions"] {
        let companions = path.hasSuffix(" companions")
        let child = companions ? DemoHost.report : path
        let isFolder = folders.contains(child)
        var row = FileRow(name: (child as NSString).lastPathComponent,
                          stamp: FileStamp(size: 7, modified: 1, directory: isFolder))
        if removable { row.remove = {} }
        if companions { row.companions = ["report.html", "report.pdf"] }
        let parent = (child as NSString).deletingLastPathComponent
        let screen = FolderScreen(
          workspace: workspace, path: parent.isEmpty ? "/" : parent, homePath: home, files: workspace.files, reader: nil,
          limit: 0, history: [], actions: rowActions(core, profile),
          open: { routes.append("\($0.kind):\($0.path)") }, rows: [row])
        let view = screen.item(row)
        let name = (child as NSString).lastPathComponent + (companions ? " (companions)" : "")
          + (removable ? "" : " (fixed)")
        let items = reader.read(view).filter { $0.kind == .button }
        lines.append("viewrow.\(name) " + items.map { control in
          (control.title ?? "?") + (control.destructive ? " destructive" : "") + (control.disabled ? " disabled" : "")
        }.joined(separator: " | "))
        routes = []
        tap(view)
        lines.append("viewtap.\(name) -> " + (routes.isEmpty ? "nothing" : routes.joined(separator: ", ")))
        for control in items where !control.destructive && !control.disabled {
          let title = control.title ?? "?"
          routes = []
          let before = pins()
          control.action?()
          await core.runtime.settled()
          let after = pins()
          if after != before {
            lines.append("viewpress.\(name) \(title) -> pins " + after.map { ($0 as NSString).lastPathComponent }
              .joined(separator: ","))
            try? core.profiles.update { $0.togglePin(Place(path: child, directory: isFolder), host: profile.id) }
            await core.runtime.settled()
          } else {
            lines.append("viewpress.\(name) \(title) -> " + (routes.isEmpty ? "nothing" : routes.joined(separator: ", ")))
          }
        }
      }
    }
    lines += await describePlaces(core: core, profile: profile, workspace: workspace)
    return lines
  }

  /// Each pinned place's menu, and what Move Up, Move Down and Unpin do to the list.
  static func describePlaces(core: MobileComposition, profile: Profile, workspace: HostWorkspace) async -> [String] {
    var lines: [String] = []
    let places = [
      Place(path: DemoHost.folder + "/samples", directory: true), Place(path: DemoHost.report, directory: false),
      Place(path: DemoHost.image, directory: false),
    ]
    func pins() -> String {
      core.profiles.value.places(for: profile.id).map { ($0.path as NSString).lastPathComponent }.joined(separator: ",")
    }
    func menus() -> [[ViewReader.Control]] {
      var result: [[ViewReader.Control]] = []
      for control in ViewReader(opening: ["PlaceRows", "Entries"], colour: { _ in "other" }).read(PlaceRows(workspace: workspace)) {
        if control.kind == .contextMenu { result.append([]) } else if control.kind == .button, !result.isEmpty {
          result[result.count - 1].append(control)
        }
      }
      return result
    }
    guard workspace.canPin else { return ["places hidden"] }
    for place in places where !core.profiles.value.places(for: profile.id).contains(where: { $0.path == place.path }) {
      try? core.profiles.update { $0.togglePin(place, host: profile.id) }
    }
    await core.runtime.settled()
    lines.append("places pins=\(pins())")
    for (index, menu) in menus().enumerated() {
      lines.append("place.\(index + 1) " + menu.map { ($0.title ?? "?") + ($0.disabled ? " disabled" : "") }
        .joined(separator: " | "))
    }
    for index in menus().indices {
      for title in ["Move Up", "Move Down"] {
        guard let control = menus()[index].first(where: { $0.title == title }) else { continue }
        let before = pins()
        control.action?()
        await core.runtime.settled()
        lines.append("placepress.\(index + 1) \(title) -> pins \(pins())")
        // Put the list back by moving the other way.
        let back = title == "Move Up" ? "Move Down" : "Move Up"
        let target = index + (title == "Move Up" ? -1 : 1)
        menus()[target].first { $0.title == back }?.action?()
        await core.runtime.settled()
        if pins() != before { lines.append("placepress.\(index + 1) could not restore \(before)") }
      }
    }
    for place in places {
      guard let index = workspace.pinned.firstIndex(where: { $0.path == place.path }),
            let unpin = menus()[index].first(where: { $0.title == "Unpin" }) else { continue }
      unpin.action?()
      await core.runtime.settled()
      lines.append("placepress.\(index + 1) Unpin -> pins \(pins())")
    }
    // Any place the menus left pinned is taken back as it was added.
    for place in places where core.profiles.value.places(for: profile.id).contains(where: { $0.path == place.path }) {
      try? core.profiles.update { $0.togglePin(place, host: profile.id) }
    }
    await core.runtime.settled()
    return lines
  }

  /// Runs a row's tap: the `open` closure of the line the row's view wraps.
  private static func tap(_ view: Any) {
    var value: Any? = view
    while let current = value {
      let mirror = Mirror(reflecting: current)
      if let open = mirror.children.first(where: { $0.label == "open" })?.value as? () -> Void {
        open()
        return
      }
      value = mirror.children.first { $0.label == "content" }?.value
    }
  }
}
