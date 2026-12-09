import AppKit
import ReaderCore

/// How RelayBar's reader turns its key events into the actions' keys (`ActionKey`), in one place: the window takes a
/// key by where it sits on the keyboard, whatever has the focus; the focused viewer takes a key by its character,
/// unmodified, both its own keys and the window's character keys; the document takes a modified key by its character,
/// such as ⇧F for Find; the sidebar tree and the contact sheet take their own keys for their selected row or tile.
public enum MediaKeyAction {
  /// Arrow events can include numericPad/function; neither is a user modifier.
  static let userModifiers: NSEvent.ModifierFlags = [.command, .shift, .option, .control]

  public static func modifiers(_ flags: NSEvent.ModifierFlags) -> KeyModifiers {
    let flags = flags.intersection(userModifiers)
    var modifiers: KeyModifiers = []
    if flags.contains(.command) { modifiers.insert(.command) }
    if flags.contains(.shift) { modifiers.insert(.shift) }
    if flags.contains(.option) { modifiers.insert(.option) }
    if flags.contains(.control) { modifiers.insert(.control) }
    return modifiers
  }

  public static func flags(_ modifiers: KeyModifiers) -> NSEvent.ModifierFlags {
    var flags: NSEvent.ModifierFlags = []
    if modifiers.contains(.command) { flags.insert(.command) }
    if modifiers.contains(.shift) { flags.insert(.shift) }
    if modifiers.contains(.option) { flags.insert(.option) }
    if modifiers.contains(.control) { flags.insert(.control) }
    return flags
  }

  public static func conditions(viewing: Bool, selecting: Bool, onFile: Bool = false) -> KeyConditions {
    var held: KeyConditions = []
    if viewing { held.insert(.viewing) }
    held.insert(selecting ? .selecting : .notSelecting)
    if onFile { held.insert(.onFile) }
    return held
  }

  /// The keys that have a code of their own on every layout.
  private static let named: [UInt16: Key] = [51: .delete, 117: .forwardDelete, 49: .space, 36: .return,
                                             53: .escape, 123: .left, 124: .right, 125: .down, 126: .up]
  /// Letters and digits by where they sit on an ANSI keyboard, as the window has always taken F.
  private static let ansi: [UInt16: Character] = [
    0: "a", 1: "s", 2: "d", 3: "f", 4: "h", 5: "g", 6: "z", 7: "x", 8: "c", 9: "v", 11: "b", 12: "q", 13: "w", 14: "e",
    15: "r", 16: "y", 17: "t", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-",
    28: "8", 29: "0", 30: "]", 31: "o", 32: "u", 33: "[", 34: "i", 35: "p", 37: "l", 38: "j", 39: "'", 40: "k", 41: ";",
    42: "\\", 43: ",", 44: "/", 45: "n", 46: "m", 47: "."]

  /// The key at a key code, by its place on the keyboard: how the window, the tree and the grid's named keys are taken.
  public static func key(code: UInt16) -> Key? {
    named[code] ?? ansi[code].map(Key.character)
  }

  /// The key a character names, as the focused viewer and the document take it: " " for Space, "\u{1B}" for Escape.
  public static func key(character: String) -> Key? {
    switch character {
    case " ": .space
    case "\u{1B}": .escape
    case "\r": .return
    case "\u{7F}": .delete
    default: character.lowercased().first.map(Key.character)
    }
  }

  /// A key's character as a menu item's key equivalent.
  public static func keyEquivalent(_ key: Key) -> String {
    switch key {
    case .character(let character): String(character)
    case .space: " "
    case .return: "\r"
    case .escape: "\u{1B}"
    case .delete: "\u{8}"
    case .forwardDelete: "\u{7F}"
    case .up: "\u{F700}"
    case .down: "\u{F701}"
    case .left: "\u{F702}"
    case .right: "\u{F703}"
    }
  }

  /// The key of a grid's or a tree's event: its named key by code, otherwise its character, as each has taken G and F.
  public static func key(_ event: NSEvent) -> Key? {
    named[event.keyCode] ?? event.charactersIgnoringModifiers.flatMap(key(character:))
  }
}

public extension LibraryActionHost {
  /// The action and its context the window takes for a key by its key code, if one shows now; none while text is typed.
  func windowKey(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, editingText: Bool)
    -> (action: FileActionContribution, context: FileActionContext)? {
    guard !editingText, let key = MediaKeyAction.key(code: keyCode) else { return nil }
    let pressed = MediaKeyAction.modifiers(modifiers)
    return registry.key(holding: MediaKeyAction.conditions(viewing: store.viewMode == .inspect, selecting: store.isSelecting),
                        context: context, matches: { $0.place == .window && $0.key == key && $0.modifiers == pressed })
  }

  /// The action whose shortcut a press is, among those no menu bar item carries, if it shows for the files chosen and
  /// can act now: the window takes it, wherever the focus is, unless text is typed. One the menu bar carries is the
  /// menu's to take.
  func shortcutKey(_ event: NSEvent) -> (action: FileActionContribution, context: FileActionContext)? {
    guard let key = MediaKeyAction.key(event) else { return nil }
    let pressed = MediaKeyAction.modifiers(event.modifierFlags)
    return registry.screenShortcuts(takenBy: { $0.role == .appMenu }, context: context)
      .first { $0.action.shortcut == KeyShortcut(key, modifiers: pressed) }.map { ($0.action, $0.context) }
  }

  /// The action the focused viewer takes for an unmodified key by its character, if one shows now: the viewer's own
  /// keys, and the window's character keys.
  func viewerKey(_ character: String) -> (action: FileActionContribution, context: FileActionContext)? {
    guard let key = MediaKeyAction.key(character: character) else { return nil }
    return registry.key(holding: MediaKeyAction.conditions(viewing: true, selecting: store.isSelecting), context: context) {
      $0.key == key && $0.modifiers.isEmpty
        && ($0.place == .viewer || ($0.place == .window && { if case .character = $0.key { true } else { false } }($0)))
    }
  }

  /// The document's key for a key by its character and modifiers, such as ⇧F for Find, if one shows and can act now.
  func documentKey(_ character: String?, modifiers: NSEvent.ModifierFlags)
    -> (action: FileActionContribution, context: FileActionContext)? {
    let pressed = MediaKeyAction.modifiers(modifiers)
    guard !pressed.isEmpty, let key = character.flatMap(MediaKeyAction.key(character:)),
          let found = registry.key(holding: MediaKeyAction.conditions(viewing: store.viewMode == .inspect, selecting: store.isSelecting),
                                   context: context, matches: { $0.place == .document && $0.key == key && $0.modifiers == pressed }),
          found.action.isEnabled(found.context) else { return nil }
    return found
  }

  /// The action a key nothing with the focus took runs, such as Escape leaving the viewer, if one shows now.
  func unhandledKey(_ key: Key) -> (action: FileActionContribution, context: FileActionContext)? {
    registry.key(holding: MediaKeyAction.conditions(viewing: store.viewMode == .inspect, selecting: store.isSelecting),
                 context: context, matches: { $0.place == .unhandled && $0.key == key && $0.modifiers.isEmpty })
  }

  /// Whether an action owns `key` at `place`, whatever its conditions: the tree and the grid take such a key even
  /// when it cannot act there now, as each always has.
  func owns(_ key: Key, modifiers: KeyModifiers, at place: KeyPlace) -> Bool {
    !registry.owners(at: place) { $0.key == key && $0.modifiers == modifiers }.isEmpty
  }

  /// The action that takes a key on the grid's current tile, a folder's or the file on show, if one shows now.
  func gridKey(_ key: Key, modifiers: KeyModifiers, folder: String?) -> (action: FileActionContribution, context: FileActionContext)? {
    registry.key(holding: MediaKeyAction.conditions(viewing: false, selecting: store.isSelecting, onFile: folder == nil),
                 context: { context($0, tile: folder) },
                 matches: { $0.place == .fileGrid && $0.key == key && $0.modifiers == modifiers })
  }

  /// The action that takes a key on the tree's selected row, if one shows for it now.
  func listKey(_ key: Key, modifiers: KeyModifiers, folder path: String) -> (action: FileActionContribution, context: FileActionContext)? {
    registry.key(holding: MediaKeyAction.conditions(viewing: store.viewMode == .inspect, selecting: store.isSelecting,
                                                    onFile: row != nil),
                 context: { context($0, folder: path) },
                 matches: { $0.place == .fileList && $0.key == key && $0.modifiers == modifiers })
  }
}
