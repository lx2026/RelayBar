import AppKit
import Composition
import ReaderCore
import ReaderKit

/// The reader's commands as menus for the app's main menu: File, Edit, View, Media and, in debug builds,
/// Verification. Every item is a file action drawn from the reader's registry at its `.appMenu` placement, so a plugin's
/// action appears here without a change to this file. Each title, enabled state and visibility follows the store
/// whenever AppKit validates an item, which it does before a menu opens and before it performs a key equivalent.
@MainActor
public final class ReaderMenus: NSObject, NSMenuItemValidation, NSMenuDelegate {
  public let store: LibraryStore
  /// Called each time Open Quickly… brings the window forward; the host logs it.
  public var broughtForward: () -> Void = {}
  private var built: [(menu: AppMenu, items: NSMenu)] = []
  private var shown: [String] = []
  private var observations: [ContributionObservation] = []

  public init(store: LibraryStore) {
    self.store = store
  }

  /// File, Edit, View and Media, then Verification in debug builds, in menu bar order.
  public func menus() -> [NSMenuItem] {
    var tops: [AppMenu] = [.file, .edit, .view, .media]
#if DEBUG
    tops.append(.verification)
#endif
    built = tops.map { menu in
      let items = NSMenu(title: Self.title(menu))
      items.delegate = self
      return (menu, items)
    }
    shown = []
    refill()
    // A plugin that starts, stops or is switched changes the actions; the menus follow at once, so a key equivalent
    // works before any menu is opened.
    observations = [false, true].map { remote in
      store.previews.fileActions(remote: remote).observe { [weak self] _ in self?.refill() }
    }
    return built.map { menu, items in
      let top = NSMenuItem(title: items.title, action: nil, keyEquivalent: "")
      top.submenu = items
      return top
    }
  }

  private static func title(_ menu: AppMenu) -> String { menu.rawValue.prefix(1).uppercased() + menu.rawValue.dropFirst() }

  /// The host the actions read: the remote realm's registry holds this Mac's actions and the remote realm's own, so
  /// the menus are drawn from it, and an action the library on show does not offer is hidden as it is validated.
  private var host: LibraryActionHost {
    LibraryActionHost(store: store, broughtForward: { [weak self] in self?.broughtForward() })
  }

  /// The actions the menus draw and validate: the running plugins' once the reader has started; until then those its
  /// plugins that are on declare, so each key works the moment the window is key.
  private func registry(remote: Bool) -> FileActionRegistry {
    FileActionRegistry(store.previews.isStarted ? store.previews.fileActions(remote: remote).entries
                                                : store.previews.declaredFileActions)
  }

  /// Rebuilds each menu's items when the actions or their placements changed.
  private func refill() {
    let registry = self.registry(remote: true)
    let signature = built.flatMap { menu, _ in
      registry.items(for: .appMenu(menu, group: 0, order: 0)).map { "\(menu.rawValue).\($0.action.id).\($0.placement.group)" }
    }
    guard signature != shown else { return }
    shown = signature
    for (menu, items) in built {
      items.removeAllItems()
      var group: Int?
      for (action, placement) in registry.items(for: .appMenu(menu, group: 0, order: 0)) {
        if let group, group != placement.group {
          let separator = NSMenuItem.separator()
          // The separator before a group whose first item hides with it, such as Add Comment's.
          if action.separatorFollowsVisibility { separator.representedObject = action.id }
          items.addItem(separator)
        }
        group = placement.group
        items.addItem(item(action, placement))
      }
    }
  }

  private func item(_ action: FileActionContribution, _ placement: FileActionPlacement) -> NSMenuItem {
    let key = action.shortcut.map { MediaKeyAction.keyEquivalent($0.key) } ?? ""
    let item: NSMenuItem
    if let command = action.standardCommand {
      // A command AppKit sends along the responder chain, as the system's own menus do.
      item = NSMenuItem(title: action.title(host.context(placement)), action: Self.selector(command), keyEquivalent: key)
    } else {
      item = NSMenuItem(title: action.title(host.context(placement)), action: #selector(performCommand(_:)), keyEquivalent: key)
      item.target = self
    }
    item.keyEquivalentModifierMask = key.isEmpty ? [] : MediaKeyAction.flags(action.shortcut?.modifiers ?? [])
    item.representedObject = action.id
    return item
  }

  /// The selector AppKit sends for a standard command, as its own menus send it.
  static func selector(_ command: StandardCommand) -> Selector {
    switch command {
    case .close: #selector(NSWindow.performClose(_:))
    case .cut: #selector(NSText.cut(_:))
    case .copy: #selector(NSText.copy(_:))
    case .paste: #selector(NSText.paste(_:))
    case .pasteAndMatchStyle: #selector(NSTextView.pasteAsPlainText(_:))
    case .delete: #selector(NSText.delete(_:))
    case .selectAll: #selector(NSText.selectAll(_:))
    }
  }

  // MARK: Validation

  public func menuNeedsUpdate(_ menu: NSMenu) {
    refill()
    let registry = self.registry(remote: store.isRemote)
    let host = host
    for separator in menu.items where separator.isSeparatorItem {
      guard let id = separator.representedObject as? String else { continue }
      guard let (action, placement) = Self.found(id, in: registry) else { separator.isHidden = true; continue }
      separator.isHidden = !action.isVisible(host.context(placement))
    }
  }

  private static func found(_ id: String, in registry: FileActionRegistry)
    -> (action: FileActionContribution, placement: FileActionPlacement)? {
    for action in registry.actions where action.id == id {
      if let placement = action.placements.first(where: \.isAppMenu) { return (action, placement) }
    }
    return nil
  }

  public func validateMenuItem(_ item: NSMenuItem) -> Bool {
    guard let id = item.representedObject as? String, let (action, placement) = Self.found(id, in: registry(remote: store.isRemote)) else {
      item.isHidden = item.representedObject is String
      return false
    }
    return validate(action, placement, item)
  }

  /// Sets the item's title and visibility for the store's current state and says whether it is enabled. While the
  /// start page covers a kept folder, no library's files are in view, so each action is as its requirements say:
  /// none acts on the folder behind it.
  private func validate(_ action: FileActionContribution, _ placement: FileActionPlacement, _ item: NSMenuItem) -> Bool {
    let context = host.context(placement)
    item.title = action.title(context)
    item.isHidden = !action.isVisible(context)
    if let checked = action.isChecked { item.state = checked(context) ? .on : .off }
    return action.isEnabled(context)
  }

  // MARK: Actions

  /// Performs the item's command if it is enabled now; a key equivalent is validated first, but a direct call is not.
  @objc public func performCommand(_ sender: NSMenuItem) {
    guard let id = sender.representedObject as? String, let (action, placement) = Self.found(id, in: registry(remote: store.isRemote)),
          validate(action, placement, sender) else { return }
    action.start(host.context(placement))
  }
}
