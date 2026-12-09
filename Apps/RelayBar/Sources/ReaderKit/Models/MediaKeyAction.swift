import AppKit
import ReaderCore

/// The keys the reader takes for its file actions, read from each action's `viewerKeys`: the window takes a key named by
/// its key code whatever has the focus, the focused viewer takes an unmodified key by its character, and a modified key
/// named by its character is the document's, such as ⇧F for Find.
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

  public static func conditions(viewing: Bool, selecting: Bool) -> KeyConditions {
    var held: KeyConditions = []
    if viewing { held.insert(.viewing) }
    if selecting { held.insert(.selecting) }
    return held
  }

  /// The id of the action the window takes for a key by its key code, among `actions`; none while text is typed.
  public static func resolve(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, viewing: Bool, editingText: Bool,
                             selecting: Bool = false, actions: [FileActionContribution] = LibraryActions.reader) -> String? {
    windowAction(in: actions, keyCode: keyCode, modifiers: modifiers, viewing: viewing, editingText: editingText,
                 selecting: selecting).first?.id
  }

  /// The actions, in order, whose window key this is, before asking whether each shows now.
  public static func windowAction(in actions: [FileActionContribution], keyCode: UInt16, modifiers flags: NSEvent.ModifierFlags,
                                  viewing: Bool, editingText: Bool, selecting: Bool) -> [FileActionContribution] {
    guard !editingText else { return [] }
    let held = conditions(viewing: viewing, selecting: selecting), pressed = modifiers(flags)
    return actions.filter { action in
      action.placements.contains(.viewerKey) && action.viewerKeys.contains { key in
        !key.keyCodes.isEmpty && key.keyCodes.contains(keyCode) && key.modifiers == pressed && held.isSuperset(of: key.conditions)
      }
    }
  }

  /// Whether `key` is taken by character, unmodified, by the focused viewer: `character` is the key pressed, such as
  /// " " for Space and "\u{1B}" for Escape.
  public static func viewerTakes(_ key: KeyShortcut, character: String) -> Bool {
    !key.key.isEmpty && key.modifiers.isEmpty && key.key == character.lowercased()
  }

  /// Whether `key` is a document's key, taken by character with its modifiers, such as ⇧F for Find.
  public static func documentTakes(_ key: KeyShortcut, character: String?, modifiers flags: NSEvent.ModifierFlags) -> Bool {
    key.keyCodes.isEmpty && !key.key.isEmpty && !key.modifiers.isEmpty && key.modifiers == modifiers(flags)
      && key.key == character?.lowercased()
  }
}

public extension LibraryActionHost {
  /// The action and its context the window takes for a key by its key code, if one shows now.
  func windowKey(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, editingText: Bool)
    -> (action: FileActionContribution, context: FileActionContext)? {
    let context = context(.viewerKey)
    let candidates = MediaKeyAction.windowAction(in: registry.items(for: .viewerKey).map(\.action), keyCode: keyCode,
      modifiers: modifiers, viewing: store.viewMode == .inspect, editingText: editingText, selecting: store.isSelecting)
    return candidates.first { $0.isVisible(context) }.map { ($0, context) }
  }

  /// The action the focused viewer takes for an unmodified key by its character, if one shows now.
  func viewerKey(_ character: String) -> (action: FileActionContribution, context: FileActionContext)? {
    registry.key(at: .viewerKey, holding: MediaKeyAction.conditions(viewing: true, selecting: store.isSelecting),
                 context: context, matches: { MediaKeyAction.viewerTakes($0, character: character) })
  }

  /// The document's key for a key by its character and modifiers, such as ⇧F for Find, if one shows and can act now.
  func documentKey(_ character: String?, modifiers: NSEvent.ModifierFlags)
    -> (action: FileActionContribution, context: FileActionContext)? {
    guard let found = registry.key(at: .viewerKey, holding: MediaKeyAction.conditions(viewing: store.viewMode == .inspect,
                                                                                        selecting: store.isSelecting),
                                   context: context, matches: { MediaKeyAction.documentTakes($0, character: character, modifiers: modifiers) }),
          found.action.isEnabled(found.context) else { return nil }
    return found
  }
}
