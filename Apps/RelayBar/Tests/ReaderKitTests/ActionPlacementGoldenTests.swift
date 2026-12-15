import Composition
import Foundation
import ReaderCore
import ReaderKit
import ReaderViews
import XCTest

/// Golden snapshot of every RelayBar menu, toolbar, row menu, list menu, viewer bar/menu, navigation, find bar,
/// unavailable bar, and key-place assignment. Guards static built-in actions and runtime contributions alike.
@MainActor
final class ActionPlacementGoldenTests: XCTestCase {
  private func snapshot(_ registry: FileActionRegistry) -> [String] {
    var lines: [String] = []
    for menu in AppMenu.allCases {
      let items = registry.items(for: .appMenu(menu, group: 0, order: 0)).map { item -> String in
        let shortcut = item.action.shortcut.map(Self.describe) ?? "-"
        return "\(item.action.id)@g\(item.placement.group):\(item.placement.order ?? 0)[\(shortcut)]"
      }
      lines.append("menu.\(menu.rawValue)=\(items.joined(separator: ","))")
    }
    let placements: [(String, FileActionPlacement)] = [
      ("primary", .primary),
      ("rowMenu", .rowMenu(order: 0, separatorBefore: false)),
      ("listMenu", .listMenu(order: 0, separatorBefore: false)),
      ("viewerBar", .viewerBar(order: 0)),
      ("viewerMenu", .viewerMenu(order: 0, separatorBefore: false)),
      ("navigation", .navigation(order: 0)),
      ("choosing", .choosing(order: 0)),
      ("findBar", .findBar(order: 0)),
      ("unavailable", .unavailable(order: 0)),
    ]
    for (name, placement) in placements {
      let items = registry.items(for: placement).map { item -> String in
        let sep = item.placement.separatorBefore ? "|sep" : ""
        let order = item.placement.order.map { ":\($0)" } ?? ""
        return "\(item.action.id)\(order)\(sep)"
      }
      lines.append("\(name)=\(items.joined(separator: ","))")
    }
    let places: [(String, KeyPlace)] = [
      ("window", .window), ("viewer", .viewer), ("document", .document),
      ("fileList", .fileList), ("fileGrid", .fileGrid), ("unhandled", .unhandled),
    ]
    for (name, place) in places {
      let keys = registry.actions.flatMap { action in
        action.keys.filter { $0.place == place }.map { key in
          "\(action.id):\(Self.describe(key))"
        }
      }.sorted()
      lines.append("key.\(name)=\(keys.joined(separator: ","))")
    }
    return lines
  }

  private static func describe(_ shortcut: KeyShortcut) -> String {
    "\(describe(shortcut.modifiers))\(describe(shortcut.key))/\(shortcut.reach == .everywhere ? "all" : "menu")"
  }

  private static func describe(_ key: ActionKey) -> String {
    "\(describe(key.modifiers))\(describe(key.key))(\(key.conditions.rawValue))"
  }

  private static func describe(_ modifiers: KeyModifiers) -> String {
    var s = ""
    if modifiers.contains(.control) { s += "⌃" }
    if modifiers.contains(.option) { s += "⌥" }
    if modifiers.contains(.shift) { s += "⇧" }
    if modifiers.contains(.command) { s += "⌘" }
    return s
  }

  private static func describe(_ key: Key) -> String {
    switch key {
    case .character(let c): String(c)
    case .space: "space"
    case .return: "return"
    case .escape: "escape"
    case .delete: "delete"
    case .forwardDelete: "fwdDel"
    case .up: "up"
    case .down: "down"
    case .left: "left"
    case .right: "right"
    }
  }

  func testAllActionPlacementsAndKeysMatchGolden() async throws {
    try await assertGolden(mountAt: nil)
  }

  /// Matches `ReaderWindow.swift`, which mounts the reader under the `"reader"` path rather than root.
  func testMountedAtPathActionPlacementsAndKeysMatchGolden() async throws {
    try await assertGolden(mountAt: "reader")
  }

  private func assertGolden(mountAt path: String?) async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ActionGolden-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    let runtime = FeatureRuntime()
    let composition = ReaderComposition(
      runtime: runtime, at: path, plugins: ReaderPlugins.mounted,
      preferencesURL: dir.appendingPathComponent("prefs.json"))
    try await composition.start()
    XCTAssertFalse(runtime.graph.nodes.contains { $0.id.hasPrefix("actions.") }, "Static built-in actions spawn no runtime fibers")
    let local = snapshot(FileActionRegistry(composition.fileActions(remote: false).entries))
    let remote = snapshot(FileActionRegistry(composition.fileActions(remote: true).entries))
    await composition.stop()
    XCTAssertEqual(local, remote)

    let expected: [String] = [
      "menu.file=open-quickly@g0:0[⌘o/all],open-folder@g0:1[⇧⌘o/all],add-path@g0:2[-],upload@g1:0[-],download-folder@g1:1[-],close@g2:0[⌘w/all]",
      "menu.edit=undo@g0:0[⌘z/all],redo@g0:1[⇧⌘z/all],cut@g1:0[⌘x/all],copy@g1:1[⌘c/all],paste@g1:2[⌘v/all],paste-and-match-style@g1:3[⌥⇧⌘v/all],delete-text@g1:4[-],select-all@g1:5[⌘a/all],add-comment@g2:0[⌥⌘m/menu],find@g3:0[⌘f/all],find-next@g3:1[⌘g/all],find-previous@g3:2[⇧⌘g/all],search-library@g3:3[⇧⌘f/all]",
      "menu.view=back@g0:0[⌘[/all],parent-folder@g0:1[⌘up/all],refresh@g0:2[⌘r/all]",
      "menu.media=previous@g0:0[-],next@g0:1[-],pin-and-next@g1:0[-],contact-sheet@g1:1[-],open-viewer@g1:2[-],full-screen@g1:3[⌃⌘f/menu],play@g1:4[-],archive@g2:0[-],delete@g2:1[-],export@g2:2[⇧⌘e/menu]",
      "menu.verification=verification-library@g0:0[-],verification-light@g0:1[-],verification-dark@g0:2[-],verification-system@g0:3[-],verification-minimum@g1:0[-],verification-default@g1:1[-]",
      "primary=open",
      "listMenu=open-quickly:0,parent-folder:1,refresh:2,add-path:3,upload:4|sep,download-folder:5,pin-folder:6|sep",
      "viewerBar=pin-and-next:0,archive:1,delete:2",
      "viewerMenu=find:0,add-comment:2,export:4,original:5,full-screen:6,page-back:7,page-forward:8,open-in-default-app:9,details:10|sep",
      "navigation=previous:0,next:1",
      "choosing=select-mode:0,toggle-selection:1",
      "findBar=find-previous:0,find-next:1",
      "unavailable=export:0,open-in-default-app:1,reveal-in-finder:2,play-original:3",
      "key.window=delete:delete(0),delete:fwdDel(0),delete:⌘delete(0),delete:⌘fwdDel(0),next:right(1),pin-and-next:f(0),previous:left(1),toggle-selection:space(2)",
      "key.viewer=contact-sheet:g(0),escape:escape(0),play:space(8)",
      "key.document=find:⇧f(0)",
      "key.fileList=delete:delete(0),delete:fwdDel(0),delete:⌘delete(0),delete:⌘fwdDel(0),open:⌘down(0)",
      "key.fileGrid=escape:escape(0),open:g(4),open:return(0),pin-and-next:f(0)",
      "key.unhandled=escape:escape(0)",
    ]
    // Compare rowMenu as a set of (id:order|sep) since export (file-only) and download-folder (folder-only) share order 1.
    let localWithoutRow = local.filter { !$0.hasPrefix("rowMenu=") }
    XCTAssertEqual(localWithoutRow, expected)
    let rowMenu = local.first { $0.hasPrefix("rowMenu=") } ?? ""
    XCTAssertTrue(rowMenu == "rowMenu=download-folder:1,export:1,pin-folder:2,delete:3|sep" || rowMenu == "rowMenu=export:1,download-folder:1,pin-folder:2,delete:3|sep", rowMenu)
  }
}
