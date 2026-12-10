import AppKit
import Composition
import CompositionFixtures
import CompositionUI
import ReaderCore
import SwiftUI
import XCTest
@testable import ReaderKit
@testable import ReaderViews

/// RelayBar's keys, against the contract's documentation (`FileActionContribution.shortcut`, `KeyPlace`, `AppSurfaces`,
/// `AppKeys`). The menu bar's own key equivalents are walked in `ReaderHostTests`, which installs the real menu bar.
@MainActor
final class AppKeysTests: XCTestCase {
  /// What RelayBar claims: the shared table, and its actions' own keys.
  private var claimed: Set<String> { AppKeys.claims.union(ReaderTestHost.plugins.declaredActions.flatMap { $0.claims }) }

  /// The keys the shared table holds are refused for a plugin, in RelayBar as in mobile, with the reason the Plugins
  /// screen shows: every probe of `KeyProbe` is accepted or refused as both apps' tests expect, so the two Plugins
  /// screens agree. A key neither app answers is accepted.
  func testAPluginGetsTheSameAnswerAboutAKeyInBothApps() async throws {
    let probes = KeyProbe.allCases.map { probe in
      Plugin(describedBy: probe.descriptor, nodes: [.at(ReaderSite.self) { place in if place == .localRoot { FeatureNode("\(probe.descriptor.id).action") { ProbeFeature(probe: probe) } } }])
    }
    let store = try await openLibrary(plugins: ReaderTestHost.plugins + probes, files: ["plain.txt": Data("text".utf8)])
    let runtime = store.previews.runtime
    await runtime.settled()
    let composer = PluginComposer(runtime: runtime, isEnabled: { _ in true },
                                  setEnabled: { _, _ in })
    let given = Set(store.previews.fileActions(remote: false).entries.map(\.id))
    for probe in KeyProbe.allCases {
      if probe.reason == "is already given by" { XCTAssertTrue(probe.claimsAnAppKey(ReaderTestHost.plugins), "\(probe): the shared table holds its key") }
      let trouble = composer.trouble(of: probe.descriptor)
      if probe.refused {
        guard case .failed(let reason)? = trouble?.phase else { XCTFail("\(probe) is accepted"); continue }
        XCTAssertTrue(reason.contains(probe.reason ?? "-"), "\(probe): \(reason)")
        XCTAssertFalse(given.contains(probe.action.id))
      } else {
        XCTAssertNil(trouble, "\(probe): \(String(describing: trouble?.phase))")
        XCTAssertTrue(given.contains(probe.action.id))
      }
    }
  }

  /// RelayBar gives the keys it keeps (`[Plugin].reservedKeys`), less what its actions hold, ahead of every plugin; each
  /// plugin gives exactly the actions it declares; and every action a mounted plugin gives claims only keys the table
  /// or a plugin RelayBar mounts declares.
  func testRelayBarGivesTheAppsKeysAndEveryPluginsKeysAreDeclared() async throws {
    let store = try await openLibrary(plugins: ReaderTestHost.plugins, files: ["plain.txt": Data("text".utf8)])
    await store.previews.runtime.settled()
    let entries = store.previews.fileActions(remote: false).entries
    let reservation = try XCTUnwrap(entries.first { $0.isReservation }, "the app gives its keys")
    let actions = entries.filter { !$0.isReservation }
    XCTAssertEqual(reservation.claims, ReaderTestHost.plugins.reservedKeys.subtracting(actions.flatMap { $0.claims }))
    XCTAssertEqual(Set(actions.filter { $0.claims != [] }.map(\.id)),
                   Set(ReaderTestHost.plugins.declaredActions.filter { $0.claims != [] }.map(\.id)),
                   "each plugin gives the keyed actions it declares")
    let declared = AppKeys.claims.union(ReaderTestHost.plugins.declaredActions.flatMap(\.claims))
    for action in actions + store.previews.fileActions(remote: true).entries.filter({ !$0.isReservation }) {
      let outside = action.claims.subtracting(declared)
      XCTAssertTrue(outside.isEmpty, "\(action.id) claims \(outside.sorted().prefix(2)), which no declaration holds")
    }
    XCTAssertEqual(entries.filter { $0.isReservation }.count, 1)
    XCTAssertFalse(FileActionRegistry(entries).actions.contains { $0.isReservation }, "never drawn, never run")
  }

  /// Every binding of the text system (`StandardKeyBinding.dict`), which any field takes while text is typed, is a
  /// claim, as is every key a field types.
  func testEveryTextEditingKeyIsAClaim() throws {
    let url = URL(fileURLWithPath: "/System/Library/Frameworks/AppKit.framework/Resources/StandardKeyBinding.dict")
    let bindings = try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: Any])
    XCTAssertGreaterThan(bindings.count, 100)
    var checked = 0
    for binding in bindings.keys {
      guard let (key, modifiers) = Self.press(binding) else { continue }
      checked += 1
      let missing = Self.claims(key, modifiers, in: [.typing]).subtracting(claimed)
      XCTAssertTrue(missing.isEmpty, "\(FileActionContribution.describe(key, modifiers)) (\(binding.debugDescription)) is not claimed")
    }
    // 79 of the 233 on macOS 26 name a key an action can name; the rest are Tab, Home, End, Page Up and Down, the
    // function keys and the numeric keypad.
    XCTAssertGreaterThan(checked, 60)
  }

  /// Each of RelayBar's own views that takes keys answers only claims: each takes every key with every modifier, and
  /// each it keeps (one that never reaches the next responder) must be a claim in its part of the screen. The tree and
  /// the results with their rows, the grid with none, and the comment editor's key equivalents. All in a quiet window.
  func testEveryKeyTheReadersOwnViewsAnswerIsAClaim() throws {
    let window = QuietWindow(size: NSSize(width: 400, height: 300), styleMask: [.titled])
    defer { window.contentView = nil }
    let rows = Rows()
    let outline = FileOutline(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    outline.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name")))
    outline.dataSource = rows
    outline.reloadData()
    let results = SearchResultsTable(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    results.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("result")))
    results.dataSource = rows
    results.reloadData()
    let grid = MediaCollectionView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    grid.collectionViewLayout = NSCollectionViewFlowLayout()
    grid.register(NSCollectionViewItem.self, forItemWithIdentifier: Rows.tile)
    grid.dataSource = rows
    grid.reloadData()
    let probed: [(NSView, PressRegion)] = [(outline, .fileList), (results, .typing), (grid, .fileGrid)]
    for (view, region) in probed {
      window.contentView = view
      XCTAssertTrue(window.makeFirstResponder(view))
      let kept = try kept(by: view, in: window) { view.keyDown(with: $0) }
      XCTAssertFalse(kept.isEmpty, "\(region): the probe reached the view")
      for (key, modifiers) in kept {
        let missing = Self.claims(key, modifiers, in: [region]).subtracting(claimed)
        XCTAssertTrue(missing.isEmpty, "\(region) keeps \(FileActionContribution.describe(key, modifiers)), which is not claimed")
      }
    }
    let (scroll, editor) = CommentTextView.make()
    window.contentView = scroll
    XCTAssertTrue(window.makeFirstResponder(editor))
    let equivalents = try kept(by: editor, in: window) { event in
      if !editor.performKeyEquivalent(with: event) { editor.nextResponder?.keyDown(with: event) }
    }.filter { $0.1.contains(.command) }
    XCTAssertFalse(equivalents.isEmpty)
    for (key, modifiers) in equivalents {
      let missing = Self.claims(key, modifiers, in: [.typing]).subtracting(claimed)
      XCTAssertTrue(missing.isEmpty, "the comment editor keeps \(FileActionContribution.describe(key, modifiers)), which is not claimed")
    }
  }

  /// Every place in RelayBar's sources and the shared package's that answers a key is named here with what it answers,
  /// and each answer is a claim. The views probed above answer what the probe found.
  func testEveryKeyHandlerIsNamed() throws {
    let typing = AppKey("a text field", AppKey.every(Key.all, with: KeyModifiers.every.filter { !$0.contains(.command) }), in: [.typing])
    let views = "Apps/RelayBar/Sources/ReaderViews/Views/", kit = "Apps/RelayBar/Sources/ReaderKit/"
    let app = "Apps/RelayBar/Sources/RelayBar/"
    let elsewhere = "RelayBar's popover, Settings and tunnel editor: other windows, which no reader key reaches"
    let sites: [KeyHandlerScan.Site] = [
      .init(kit + "Comments/CommentTextView.swift", "", answers: [typing, AppKey("the editor's own", [
        KeyShortcut("z", modifiers: .command), KeyShortcut("z", modifiers: [.command, .shift]), KeyShortcut(.return, modifiers: .command),
      ], in: [.typing])], because: "the comment editor, probed"),
      .init(kit + "Models/FieldTypeAhead.swift", "addLocalMonitorForEvents", answers: [typing],
            because: "letters held for a field about to take the focus"),
      .init(views + "ContactSheetWorkspace.swift", "override func keyDown", answers: [], because: "the grid, probed"),
      .init(views + "SearchResultsList.swift", "override func keyDown", answers: [typing], because: "the results, probed"),
      .init(views + "FolderSidebar.swift", "override func keyDown", answers: [], because: "the tree, probed"),
      .init(views + "FolderSidebar.swift", "performKeyEquivalent(with event: NSEvent) -> Bool { false }", answers: [],
            because: "answers nothing"),
      .init(views + "ReaderRootView.swift", ".keyboardShortcut(.defaultAction)", answers: [],
            because: "a dialog's Done, while it is up no action's key runs"),
      .init(views + "ReaderRootView.swift", "cancelOperation", answers: [typing], because: "Escape in the search field"),
      .init(views + "MediaKeyboardShortcuts.swift", "addLocalMonitorForEvents", answers: [], because: "the actions' own keys"),
      .init(views + "ReaderSearchField.swift", "", answers: [typing], because: "the search field"),
      .init(views + "QuickOpenPalette.swift", "cancelOperation", answers: [typing], because: "Escape in Open Quickly's field"),
      .init(views + "DocumentFindBar.swift", "cancelOperation", answers: [typing], because: "Escape in the find field"),
      .init(views + "MainWorkspace.swift", ".onKeyPress", answers: [], because: "the viewer's keys, the actions' own"),
      .init(views + "StartPageView.swift", "", answers: [typing],
            because: "the start page and its sheets: its fields, and its dialogs' buttons; no action's key reaches it"),
      .init(views + "PlacedActions.swift", ".keyboardShortcut(AppSurfaces.relayBar.drawnShortcut", answers: [],
            because: "an action's shortcut drawn in More, the action's own claim"),
      .init(app + "SettingsView.swift", "", answers: [], because: elsewhere),
      .init(app + "RelayBarRootView.swift", "", answers: [], because: elsewhere),
      .init(app + "TunnelEditorView.swift", "", answers: [], because: elsewhere),
      .init("Packages/AppComposition/Sources/CompositionUI/PluginsWorkspace.swift", ".keyboardShortcut(.cancelAction)", answers: [],
            because: "Done on a plugin's sheet in the Plugins window, which no reader key reaches"),
      .init("Packages/AppComposition/Sources/CompositionFixtures/KeyProbes.swift", "public static let pattern", answers: [],
            because: "the scan's own pattern"),
    ]
    let found = try KeyHandlerScan.unnamed(under: ["Apps/RelayBar/Sources", "Packages/AppComposition/Sources"], sites: sites)
    XCTAssertEqual(found, [], "a place answers a key no site names")
    for site in sites {
      for answer in site.answers {
        let missing = answer.claims.subtracting(claimed)
        XCTAssertTrue(missing.isEmpty, "\(site.reason): \(missing.sorted().prefix(3))")
      }
    }
  }

  /// The roles RelayBar's screens draw are those the contract says (`AppSurfaces.relayBar`).
  func testRelayBarDrawsTheRolesTheContractSays() throws {
    let drawn = try PlacementScan.drawnRoles(under: ["Apps/RelayBar/Sources/ReaderViews", "Apps/RelayBar/Sources/ReaderKit"])
    XCTAssertEqual(drawn, Set(AppSurfaces.relayBar.roles.map { "\($0)" }))
  }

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

  /// Each press of every key with every modifier that `send` keeps from the next responder.
  private func kept(by view: NSResponder, in window: NSWindow, _ send: (NSEvent) -> Void) throws -> [(Key, KeyModifiers)] {
    let recorder = Recorder()
    var kept: [(Key, KeyModifiers)] = []
    for code in UInt16(0)..<128 {
      guard let key = MediaKeyAction.key(code: code) else { continue }
      for modifiers in KeyModifiers.every {
        view.nextResponder = recorder
        recorder.reached = false
        send(try Self.event(key, code: code, modifiers: modifiers, window: window))
        if !recorder.reached { kept.append((key, modifiers)) }
      }
    }
    return kept
  }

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

  /// A press of the text system's key bindings (`^` control, `~` option, `$` shift, `@` command), when it names a key
  /// an action can name.
  private static func press(_ binding: String) -> (Key, KeyModifiers)? {
    var modifiers: KeyModifiers = []
    var rest = Substring(binding)
    while let first = rest.first, rest.count > 1, "^~$@#".contains(first) {
      switch first {
      case "^": modifiers.insert(.control)
      case "~": modifiers.insert(.option)
      case "$": modifiers.insert(.shift)
      case "@": modifiers.insert(.command)
      default: return nil
      }
      rest = rest.dropFirst()
    }
    guard rest.count == 1, let character = rest.first else { return nil }
    let key: Key? = switch character {
    case " ": .space
    case "\r": .return
    case "\u{1B}": .escape
    case "\u{7F}": .delete
    case "\u{F728}": .forwardDelete
    case "\u{F700}": .up
    case "\u{F701}": .down
    case "\u{F702}": .left
    case "\u{F703}": .right
    default: Key.characters.contains(Character(character.lowercased())) ? .character(Character(character.lowercased())) : nil
    }
    guard let key else { return nil }
    if case .character = key, character.isUppercase { modifiers.insert(.shift) }
    return (key, modifiers)
  }

  /// The claims of a press in `regions`, in every state.
  private static func claims(_ key: Key, _ modifiers: KeyModifiers, in regions: [PressRegion]) -> Set<String> {
    AppKey("probe", [KeyShortcut(key, modifiers: modifiers)], in: regions).claims
  }
}

/// The end of a view's responder chain in a probe: notes whether a key went past the view.
private final class Recorder: NSResponder {
  var reached = false
  override func keyDown(with event: NSEvent) { reached = true }
  override func doCommand(by selector: Selector) { reached = true }
  override func noResponder(for eventSelector: Selector) { reached = true }
  override func insertText(_ insertString: Any) { reached = true }
}

/// Three rows, the first with two of its own.
private final class Rows: NSObject, NSOutlineViewDataSource, NSTableViewDataSource, NSCollectionViewDataSource {
  static let tile = NSUserInterfaceItemIdentifier("tile")
  func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { 3 }
  func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
    let item = collectionView.makeItem(withIdentifier: Self.tile, for: indexPath)
    item.view = NSView()
    return item
  }
  func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { item == nil ? 3 : 2 }
  func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
    "\((item as? String).map { $0 + "/" } ?? "")row \(index)"
  }
  func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { (item as? String) == "row 0" }
  func outlineView(_ outlineView: NSOutlineView, objectValueFor tableColumn: NSTableColumn?, byItem item: Any?) -> Any? { item }
  func numberOfRows(in tableView: NSTableView) -> Int { 3 }
  func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? { "row \(row)" }
}

private struct ProbeFeature: Feature {
  let probe: KeyProbe
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws { try actions.add(probe.action.offered(by: context)) }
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

extension KeyProbe {
  /// The test-only plugin around the probe, as both apps' tests describe it.
  var descriptor: PluginDescriptor {
    PluginDescriptor(id: pluginID, title: "Probe", summary: "Takes a key, to see whether the app lets it.",
                     symbol: "testtube.2", isOnByDefault: true, group: PluginHeading(title: "Tests", position: 100), position: 10)
  }
}
