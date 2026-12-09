import AppKit
import ReaderKit

/// The reader's commands as menus for the app's main menu: File, Edit, View, Media and, in debug builds,
/// Verification. Each title, enabled state and visibility follows the store whenever AppKit validates an item,
/// which it does before a menu opens and before it performs a key equivalent.
@MainActor
public final class ReaderMenus: NSObject, NSMenuItemValidation, NSMenuDelegate {
  public enum Command: Int, CaseIterable {
    case openQuickly = 1, openFolder
    case undo, redo, addComment
    case find, findNext, findPrevious, searchLibrary
    case previous, next, pin, contactSheet, openViewer, fullScreen, play, archive, delete, export
    case parentFolder, refresh, upload, downloadFolder, addPath, back
#if DEBUG
    case bundledVerification, lightAppearance, darkAppearance, systemAppearance
    case minimumWindow, defaultWindow
#endif
  }

  public let store: LibraryStore
  /// Called each time Open Quickly… brings the window forward; the host logs it.
  public var broughtForward: () -> Void = {}
  private static let commentSeparator = 9_001

  public init(store: LibraryStore) {
    self.store = store
  }

  /// File, Edit, View and Media, then Verification in debug builds, in menu bar order.
  public func menus() -> [NSMenuItem] {
    var menus = [
      top("File", [item(.openQuickly, "Open Quickly…", "o"), item(.openFolder, "Open Folder…", "o", [.command, .shift]),
                   item(.addPath, "Add Path…"), .separator(), item(.upload, "Upload…"), item(.downloadFolder, "Download Folder…"),
                   .separator(), standard("Close", #selector(NSWindow.performClose(_:)), "w")]),
      top("Edit", editItems(), delegate: self),
      top("View", [item(.back, "Back", "["), item(.parentFolder, "Parent Folder", "\u{F700}"),
                   item(.refresh, "Refresh Folder", "r")]),
      top("Media", mediaItems())
    ]
#if DEBUG
    menus.append(top("Verification", [
      item(.bundledVerification, "Open Bundled Verification Library"),
      item(.lightAppearance, "Light Appearance"), item(.darkAppearance, "Dark Appearance"),
      item(.systemAppearance, "System Appearance"), .separator(),
      item(.minimumWindow, "Minimum Window"), item(.defaultWindow, "Default Window")
    ]))
#endif
    return menus
  }

  private func editItems() -> [NSMenuItem] {
    let separator = NSMenuItem.separator()
    separator.tag = Self.commentSeparator
    return [
      item(.undo, "Undo", "z"), item(.redo, "Redo Typing", "z", [.command, .shift]), .separator(),
      standard("Cut", #selector(NSText.cut(_:)), "x"), standard("Copy", #selector(NSText.copy(_:)), "c"),
      standard("Paste", #selector(NSText.paste(_:)), "v"),
      standard("Paste and Match Style", #selector(NSTextView.pasteAsPlainText(_:)), "v", [.command, .option, .shift]),
      standard("Delete", #selector(NSText.delete(_:)), ""), standard("Select All", #selector(NSText.selectAll(_:)), "a"),
      // Edit's one Find group, in place of the system's text-editing items.
      separator, item(.addComment, "Add Comment", "m", [.command, .option]), .separator(),
      item(.find, "Find…", "f"), item(.findNext, "Find Next", "g"), item(.findPrevious, "Find Previous", "g", [.command, .shift]),
      item(.searchLibrary, "Search Library…", "f", [.command, .shift])
    ]
  }

  private func mediaItems() -> [NSMenuItem] {
    // Unmodified shortcuts belong to the focused viewer, never the app menu.
    [item(.previous, "Previous File (← in viewer)"), item(.next, "Next File (→ in viewer)"), .separator(),
     item(.pin, "Pin and Next (F)"), item(.contactSheet, "Contact Sheet (G in viewer)"), item(.openViewer, "Open Viewer (Return)"),
     item(.fullScreen, "Full Screen Viewer", "f", [.control, .command]), item(.play, "Play (Space in viewer)"), .separator(),
     item(.archive, "Archive Selected Assets"), item(.delete, "Delete Assets"),
     item(.export, "Export Exact Copy…", "e", [.command, .shift])]
  }

  private func top(_ title: String, _ items: [NSMenuItem], delegate: NSMenuDelegate? = nil) -> NSMenuItem {
    let menu = NSMenu(title: title)
    menu.delegate = delegate
    for item in items { menu.addItem(item) }
    let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    top.submenu = menu
    return top
  }

  private func item(_ command: Command, _ title: String, _ key: String = "",
                    _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: #selector(performCommand(_:)), keyEquivalent: key)
    item.keyEquivalentModifierMask = key.isEmpty ? [] : modifiers
    item.target = self
    item.tag = command.rawValue
    return item
  }

  /// An item AppKit sends along the responder chain, as the system's own menus do.
  private func standard(_ title: String, _ action: Selector, _ key: String,
                        _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
    item.keyEquivalentModifierMask = key.isEmpty ? [] : modifiers
    return item
  }

  // MARK: Validation

  public func menuNeedsUpdate(_ menu: NSMenu) {
    menu.item(withTag: Self.commentSeparator)?.isHidden = !commentsShown
  }

  private var commentsShown: Bool { store.previews.offersComments }

  public func validateMenuItem(_ item: NSMenuItem) -> Bool {
    guard let command = Command(rawValue: item.tag) else { return false }
    return validate(command, item)
  }

  /// Sets the item's title and visibility for the store's current state and says whether it is enabled. While the
  /// start page covers a kept folder, the commands are those of the start page: none acts on the folder behind it.
  private func validate(_ command: Command, _ item: NSMenuItem) -> Bool {
    let enabled = validateShown(command, item)
    guard store.startPageCoversLibrary else { return enabled }
    switch command {
    case .openQuickly, .openFolder, .addPath, .redo: return enabled
    case .parentFolder, .upload, .downloadFolder: item.isHidden = true; return false
#if DEBUG
    case .bundledVerification, .lightAppearance, .darkAppearance, .systemAppearance,
         .minimumWindow, .defaultWindow: return enabled
#endif
    default: return false
    }
  }

  private func validateShown(_ command: Command, _ item: NSMenuItem) -> Bool {
    let store = store, comments = store.previews.comments, find = store.documentRenderer.find
    item.isHidden = false
    switch command {
    case .openQuickly: return !store.mutations.isFileOperation
    case .openFolder: return store.canChooseLocalFolder
    case .undo:
      // While a comment is being typed, Command-Z undoes the typing and never the last Trash.
      if comments.editorHasFocus { item.title = "Undo Typing"; return true }
      if store.mutations.canUndoPendingDeletion { item.title = store.mutations.undoPendingDeletionTitle; return true }
      item.title = store.mutations.undoTitle
      return store.mutations.canUndoTrash
    case .redo:
      item.isHidden = !comments.editorHasFocus
      return comments.editorHasFocus
    case .addComment:
      item.isHidden = !commentsShown
      return commentsShown && comments.canAdd
    case .find, .searchLibrary: return store.searchState.isSearchAvailable
    case .findNext, .findPrevious: return store.showsSearchableDocument && find.canStep
    case .previous, .next: return store.hasAvailableSelection
    case .pin:
      item.title = store.allActionPhotosFavorite ? "Unpin and Next (F)" : "Pin and Next (F)"
      return store.canFavorite
    case .contactSheet:
      return !(store.visiblePhotos.isEmpty || store.scans.isScanning || store.mutations.isFileOperation
               || (store.viewMode == .contactSheet && store.batchSelection.ids.isEmpty))
    case .openViewer, .fullScreen: return store.canInspect
    case .play:
      item.title = store.playback.isPlaying ? "Pause (Space in viewer)" : "Play (Space in viewer)"
      return store.hasAvailableSelection && store.playback.player != nil && store.viewMode == .inspect
    case .archive:
      item.title = store.filter == .archive ? "Restore Selected Assets" : "Archive Selected Assets"
      return store.mutations.canArchive
    case .delete:
      item.title = "\(store.mutations.deleteTitle) \(store.actionPhotos.count) Assets"
      return store.mutations.canDelete
    case .export: return store.transfers.canExport
    case .parentFolder:
      item.isHidden = !store.isRemote
      return store.isRemote && store.remotePath != "/" && !store.mutations.isFileOperation
    case .refresh: return store.canRefresh
    case .addPath:
      item.isHidden = !store.showsRemoteFolders
      return store.canAddPath && store.addPathRequest == nil
    case .back: return store.canGoBack
    case .upload:
      item.isHidden = !store.isRemote
      return store.transfers.canUpload
    case .downloadFolder:
      item.isHidden = !store.isRemote
      return store.transfers.canDownloadFolder
#if DEBUG
    case .bundledVerification, .lightAppearance, .darkAppearance, .systemAppearance,
         .minimumWindow, .defaultWindow: return true
#endif
    }
  }

  // MARK: Actions

  /// Performs the item's command if it is enabled now; a key equivalent is validated first, but a direct call is not.
  @objc public func performCommand(_ sender: NSMenuItem) {
    guard let command = Command(rawValue: sender.tag), validate(command, sender) else { return }
    let store = store, comments = store.previews.comments
    switch command {
    case .openQuickly:
      store.window()?.makeKeyAndOrderFront(nil)
      broughtForward()
      store.presentOpenChooser()
    case .openFolder: store.showsOpenChooser = false; store.presentOpenPanel()
    case .undo:
      if comments.editorHasFocus { NSApp.sendAction(Selector(("undo:")), to: nil, from: sender) }
      else if store.mutations.canUndoPendingDeletion { store.mutations.undoPendingDeletion() }
      else { store.mutations.undoTrash() }
    case .redo: NSApp.sendAction(Selector(("redo:")), to: nil, from: sender)
    case .addComment: comments.beginAdding()
    case .find: store.revealFind()
    case .findNext: store.documentRenderer.find.step(1)
    case .findPrevious: store.documentRenderer.find.step(-1)
    case .searchLibrary: store.revealSearch()
    case .previous: store.navigate(by: -1)
    case .next: store.navigate(by: 1)
    case .pin: store.toggleFavorite()
    case .contactSheet: store.toggleContactSheet()
    case .openViewer: store.openViewer()
    case .fullScreen: store.toggleFullScreen()
    case .play: store.togglePlayback()
    case .archive: store.mutations.archiveSelected()
    case .delete: store.mutations.deleteSelected()
    case .export: store.transfers.exportSelected()
    case .parentFolder: store.remoteParent()
    case .refresh: store.refresh()
    case .upload: store.transfers.uploadFile()
    case .downloadFolder: store.transfers.downloadFolder()
    case .addPath: store.showsOpenChooser = false; store.presentAddPath()
    case .back: store.goBack()
#if DEBUG
    case .bundledVerification:
      guard let source = Bundle.main.resourceURL?.appendingPathComponent("VerificationLibrary"),
            FileManager.default.fileExists(atPath: source.path) else { return }
      let target = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderVerification-\(UUID())")
      do {
        try FileManager.default.copyItem(at: source, to: target)
        Task { await store.openRoot(target) }
      } catch { store.errorMessage = error.localizedDescription }
    case .lightAppearance: NSApp.appearance = NSAppearance(named: .aqua)
    case .darkAppearance: NSApp.appearance = NSAppearance(named: .darkAqua)
    case .systemAppearance: NSApp.appearance = nil
    case .minimumWindow: store.window()?.setContentSize(NSSize(width: 960, height: 640))
    case .defaultWindow: store.window()?.setContentSize(NSSize(width: 1280, height: 800))
#endif
    }
  }
}
