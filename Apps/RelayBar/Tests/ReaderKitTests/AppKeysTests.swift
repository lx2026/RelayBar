import AppKit
import Composition
import CompositionFixtures
import CompositionUI
import ReaderCore
import SwiftUI
import XCTest
@testable import ReaderKit
@testable import ReaderViews

/// RelayBar's keys, against the contract's documentation (`FileActionContribution.shortcut`, `KeyPlace`, `AppSurfaces`).
@MainActor
final class AppKeysTests: XCTestCase {

  /// Whether an item of a SwiftUI menu button, as More is drawn, answers its shortcut as a key equivalent while the
  /// menu is closed: established here in a quiet window. It does not, so More's drawn shortcut is a label beside the
  /// item, and the key reaches the action by the menu bar or the window (`AppSurfaces.relayBar.takesShortcuts`), once.
  func testAMoreItemsShortcutIsNotALiveKeyEquivalent() throws {
    var ran = 0
    let window = QuietWindow(size: NSSize(width: 300, height: 100), styleMask: [.titled])
    defer { window.contentView = nil }
    let hosting = NSHostingView(rootView: Menu("More") {
      Button("Probe") { ran += 1 }.keyboardShortcut("j", modifiers: [.command, .control])
    }.frame(width: 200, height: 40))
    hosting.frame = NSRect(x: 0, y: 0, width: 300, height: 100)
    window.contentView = hosting
    hosting.layoutSubtreeIfNeeded()
    let event = try XCTUnwrap(NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [.command, .control], timestamp: 0, windowNumber: window.windowNumber,
      context: nil, characters: "j", charactersIgnoringModifiers: "j", isARepeat: false, keyCode: 38))
    let taken = window.performKeyEquivalent(with: event)
    XCTAssertFalse(taken, "a closed menu's item takes no key equivalent")
    XCTAssertEqual(ran, 0)
  }

  /// A test-only plugin's keys and shortcut in RelayBar, as the contract says: its viewer key in the viewer, its document
  /// key wherever the focus is but text, its window key in the window, each for the file on show, and its shortcut,
  /// which no menu bar item carries, by the window; a key runs the action only while it is enabled. The app's own
  /// shortcuts that reach only the menu bar are drawn there and nowhere else: Export's, Add Comment's and Full Screen's
  /// in More are not; Find's is.
  func testAPluginsKeysAndShortcutActInTheWindow() async throws {
    let plugin = Plugin(describedBy: MacKeyedAction.descriptor, nodes: [.at(ReaderSite.self) { place in if place == .localRoot { FeatureNode("test-keyed.action") { MacKeyedActionFeature() } } }])
    let store = try await openLibrary(plugins: ReaderTestHost.plugins + [plugin], files: ["plain.txt": Data("text".utf8)])
    try await waitUntil(seconds: 10) {
      store.photos.contains { $0.name == "plain.txt" }
        && store.previews.fileActions(remote: false).entries.contains { $0.id == MacKeyedAction.action.id }
    }
    store.showFile(try XCTUnwrap(store.photos.first { $0.name == "plain.txt" }))
    let host = LibraryActionHost(store: store)
    let window = QuietWindow(size: NSSize(width: 100, height: 100), styleMask: [.titled])
    let shortcut = try Self.event(.character("u"), code: 32, modifiers: [.control, .option, .command], window: window)
    let found: [(String, (action: FileActionContribution, context: FileActionContext)?)] = [
      ("viewer", host.viewerKey("x")),
      ("document", host.documentKey("j", modifiers: [.control, .option, .command])),
      ("window", host.windowKey(keyCode: 16, modifiers: [], editingText: false)),
      ("shortcut", host.shortcutKey(shortcut)),
    ]
    for (place, key) in found {
      XCTAssertEqual(key?.action.id, MacKeyedAction.action.id, place)
    }
    XCTAssertNil(host.windowKey(keyCode: 16, modifiers: [], editingText: true), "not while text is typed")
    let before = MacKeyedAction.runs
    for enabled in [false, true] {
      MacKeyedAction.enabled = enabled
      if let key = host.viewerKey("x") { key.action.press(key.context) }
      XCTAssertEqual(MacKeyedAction.runs, before + (enabled ? 1 : 0), "a disabled action does not run")
    }
    let more = FileActionPlacement.viewerMenu(order: 0, separatorBefore: false)
    for action in ReaderTestHost.plugins.declaredActions where action.shortcut != nil {
      let drawn = AppSurfaces.relayBar.drawnShortcut(action, at: more)
      XCTAssertEqual(drawn == nil, action.shortcut?.reach == .appMenu, action.id)
      if action.placements.contains(where: \.isAppMenu) {
        XCTAssertNotNil(AppSurfaces.relayBar.drawnShortcut(action, at: .appMenu(.file, group: 0, order: 0)), action.id)
      }
    }
    XCTAssertEqual(Set(ReaderTestHost.plugins.declaredActions.filter { $0.shortcut?.reach == .appMenu }.map(\.id)), ["export", "add-comment", "full-screen"])
  }

  /// A made-up action costs one file and one mount line: mounted beside the reader's plugins, it is in the Media menu
  /// for the file on show, and its key equivalent runs it.
  func testAMadeUpActionIsInTheMenuBarAndAnswersItsKey() async throws {
    let store = try await openLibrary(plugins: ReaderTestHost.plugins + [MadeUpAction.plugin], files: ["plain.txt": Data("text".utf8)])
    try await waitUntil(seconds: 10) {
      store.photos.contains { $0.name == "plain.txt" }
        && store.previews.fileActions(remote: false).entries.contains { $0.id == MadeUpAction.action.id }
    }
    store.showFile(try XCTUnwrap(store.photos.first { $0.name == "plain.txt" }))
    let menus = ReaderMenus(store: store)
    let media = try XCTUnwrap(menus.menus().compactMap(\.submenu).first { $0.title == "Media" })
    media.delegate?.menuNeedsUpdate?(media)
    let item = try XCTUnwrap(media.items.first { $0.title == "Made-Up Action" })
    XCTAssertFalse(item.isHidden)
    XCTAssertEqual(item.keyEquivalent, "k")
    let window = QuietWindow(size: NSSize(width: 100, height: 100), styleMask: [.titled])
    let before = MadeUpAction.runs
    XCTAssertTrue(media.performKeyEquivalent(with: try Self.event(.character("k"), code: 40, modifiers: [.control, .option, .command],
                                                                  window: window)))
    XCTAssertEqual(MadeUpAction.runs, before + 1)
  }

  /// The menu bar's keys are there the moment the window opens, before the reader's plugins have loaded, and again in
  /// the menus drawn each time the window opens again.
  func testMenuKeysAreThereBeforeTheReaderStartsAndAfterTheWindowReopens() async throws {
    let suite = "ReaderMenuKeys.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    let store = LibraryStore(defaults: defaults)
    let menus = ReaderMenus(store: store)
    let keys: [(String, NSEvent.ModifierFlags)] = [("o", [.command, .shift]), ("w", .command), ("z", .command)]
    func item(_ key: String, _ modifiers: NSEvent.ModifierFlags, in tops: [NSMenuItem]) -> NSMenuItem? {
      tops.compactMap(\.submenu).flatMap(\.items).first { $0.keyEquivalent == key && $0.keyEquivalentModifierMask == modifiers }
    }
    let first = menus.menus()
    XCTAssertFalse(store.previews.isStarted)
    for (key, modifiers) in keys { XCTAssertNotNil(item(key, modifiers, in: first), "\(key) before the reader starts") }
    XCTAssertTrue(menus.validateMenuItem(try XCTUnwrap(item("o", [.command, .shift], in: first))), "Open Folder… works at once")
    try await store.previews.start()
    let again = menus.menus()
    for (key, modifiers) in keys { XCTAssertNotNil(item(key, modifiers, in: again), "\(key) in the menus drawn again") }
    await store.previews.stop()
  }

  // MARK: Probing

  private static func event(_ key: Key, code: UInt16, modifiers: KeyModifiers, window: NSWindow) throws -> NSEvent {
    var flags = MediaKeyAction.flags(modifiers)
    let characters: String
    switch key {
    case .character(let character): characters = modifiers.contains(.shift) ? String(character).uppercased() : String(character)
    case .space: characters = " "
    case .return: characters = "\r"
    case .escape: characters = "\u{1B}"
    case .delete: characters = "\u{7F}"
    case .forwardDelete: characters = "\u{F728}"; flags.insert(.function)
    case .up: characters = "\u{F700}"; flags.formUnion([.function, .numericPad])
    case .down: characters = "\u{F701}"; flags.formUnion([.function, .numericPad])
    case .left: characters = "\u{F702}"; flags.formUnion([.function, .numericPad])
    case .right: characters = "\u{F703}"; flags.formUnion([.function, .numericPad])
    }
    let unmodified = if case .character(let character) = key { String(character) } else { characters }
    return try XCTUnwrap(NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil,
      characters: characters, charactersIgnoringModifiers: unmodified, isARepeat: false, keyCode: code))
  }

}

/// A test-only plugin with a key at the viewer, at the document and at the window, and a shortcut, on a row's menu only.
enum MacKeyedAction {
  @MainActor static var runs = 0
  @MainActor static var enabled = true
  static let descriptor = PluginDescriptor(
    id: "test-keyed-action", title: "Keyed Action", summary: "Takes keys in the window.", symbol: "testtube.2",
    isOnByDefault: true, group: PluginHeading(title: "Tests", position: 100), position: 10)
  static let action = FileActionContribution(
    id: "test-keyed-action", placements: [.rowMenu(order: 31, separatorBefore: false)],
    shortcut: KeyShortcut("u", modifiers: [.control, .option, .command]),
    keys: [ActionKey("x", at: .viewer), ActionKey("j", modifiers: [.control, .option, .command], at: .document), ActionKey("y", at: .window)],
    title: { _ in "Keyed Action" }, isEnabled: { _ in enabled }, act: { _ in runs += 1 })
}

private struct MacKeyedActionFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws { try actions.add(MacKeyedAction.action.offered(by: context)) }
}
