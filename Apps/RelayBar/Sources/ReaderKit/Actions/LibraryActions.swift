import AppKit
import Composition
import Foundation
import ReaderCore

/// The file actions only RelayBar's reader has: its menu bar's commands, the More menu's own items, Select mode's
/// controls and the viewer's keys for the contact sheet, playback and leaving. Each reads and changes the library
/// through `context.library`; the actions both apps offer are `BuiltInActions`.
public enum LibraryActions {
  // MARK: File

  public static let openQuickly = action(
    "open-quickly", [.appMenu(.file, group: 0, order: 0), .listMenu(order: 0, separatorBefore: false)],
    shortcut: KeyShortcut("o", modifiers: .command), requires: [],
    title: { _, context in context.placement.isAppMenu ? "Open Quickly…" : "Open…" },
    isEnabled: { library, _ in !library.store.isFileOperation },
    perform: { library, context in
      if context.placement.isAppMenu {
        if let window = library.store.window() { ScreenEffects.bringForward(window) }
        library.broughtForward()
      }
      library.store.presentOpenChooser()
    })
  public static let openFolder = action(
    "open-folder", [.appMenu(.file, group: 0, order: 1)], shortcut: KeyShortcut("o", modifiers: [.command, .shift]),
    requires: [], title: { _, _ in "Open Folder…" },
    isEnabled: { library, _ in library.store.canChooseLocalFolder },
    perform: { library, _ in library.store.showsOpenChooser = false; library.store.presentOpenPanel() })
  public static let addPath = action(
    "add-path", [.appMenu(.file, group: 0, order: 2), .listMenu(order: 3, separatorBefore: false)],
    requires: [], title: { _, _ in "Add Path…" },
    isVisible: { library, _ in library.store.showsRemoteFolders },
    isEnabled: { library, context in
      library.store.canAddPath && (!context.placement.isAppMenu || library.store.addPathRequest == nil)
    },
    perform: { library, context in
      if context.placement.isAppMenu { library.store.showsOpenChooser = false }
      library.store.presentAddPath()
    })
  public static let upload = action(
    "upload", [.appMenu(.file, group: 1, order: 0), .listMenu(order: 4, separatorBefore: true)], requires: [.filesInViewOrHidden],
    title: { _, _ in "Upload…" }, isVisible: { library, _ in library.store.isRemote }, isEnabled: { library, _ in library.store.canUpload },
    perform: { library, _ in library.store.uploadFile() })
  public static let downloadFolder = action(
    "download-folder",
    [.appMenu(.file, group: 1, order: 1), .listMenu(order: 5, separatorBefore: false),
     .rowMenu(order: 1, separatorBefore: false)],
    requires: [.filesInViewOrHidden], title: { _, _ in "Download Folder…" },
    isVisible: { library, context in
      guard library.store.isRemote else { return false }
      if case .rowMenu = context.placement { return context.target?.isFolder == true }
      return true
    },
    isEnabled: { library, context in
      if case .rowMenu = context.placement, case .folder(let path)? = context.target {
        return library.store.canDownloadFolder(at: path)
      }
      return library.store.canDownloadFolder
    },
    perform: { library, context in
      if case .rowMenu = context.placement, case .folder(let path)? = context.target {
        library.store.downloadFolder(path)
      } else {
        library.store.downloadFolder()
      }
    })
  public static let close = standard("close", .file, group: 2, order: 0, "Close", .close, KeyShortcut("w", modifiers: .command))

  // MARK: Edit

  public static let undo = action(
    "undo", [.appMenu(.edit, group: 0, order: 0)], shortcut: KeyShortcut("z", modifiers: .command),
    title: { library, _ in
      // While a comment is being typed, Command-Z undoes the typing and never the last Trash.
      let store = library.store
      if store.previews.comments.editorHasFocus { return "Undo Typing" }
      if store.canUndoPendingDeletion { return store.undoPendingDeletionTitle }
      return store.undoTitle
    },
    isEnabled: { library, _ in
      let store = library.store
      return store.previews.comments.editorHasFocus || store.canUndoPendingDeletion || store.canUndoTrash
    },
    perform: { library, _ in
      let store = library.store
      if store.previews.comments.editorHasFocus { NSApp.sendAction(Selector(("undo:")), to: nil, from: nil) }
      else if store.canUndoPendingDeletion { store.undoPendingDeletion() }
      else { store.undoTrash() }
    })
  public static let redo = action(
    "redo", [.appMenu(.edit, group: 0, order: 1)], shortcut: KeyShortcut("z", modifiers: [.command, .shift]),
    requires: [], title: { _, _ in "Redo Typing" },
    isVisible: { library, _ in library.store.previews.comments.editorHasFocus }, isEnabled: { library, _ in library.store.previews.comments.editorHasFocus },
    perform: { _, _ in NSApp.sendAction(Selector(("redo:")), to: nil, from: nil) })
  public static let cut = standard("cut", .edit, group: 1, order: 0, "Cut", .cut, KeyShortcut("x", modifiers: .command))
  public static let copy = standard("copy", .edit, group: 1, order: 1, "Copy", .copy, KeyShortcut("c", modifiers: .command))
  public static let paste = standard("paste", .edit, group: 1, order: 2, "Paste", .paste, KeyShortcut("v", modifiers: .command))
  public static let pasteAndMatchStyle = standard("paste-and-match-style", .edit, group: 1, order: 3, "Paste and Match Style",
                                                  .pasteAndMatchStyle, KeyShortcut("v", modifiers: [.command, .option, .shift]))
  public static let deleteText = standard("delete-text", .edit, group: 1, order: 4, "Delete", .delete, nil)
  public static let selectAll = standard("select-all", .edit, group: 1, order: 5, "Select All", .selectAll,
                                         KeyShortcut("a", modifiers: .command))
  public static let searchLibrary = action(
    "search-library", [.appMenu(.edit, group: 3, order: 3)], shortcut: KeyShortcut("f", modifiers: [.command, .shift]),
    title: { _, _ in "Search Library…" }, isEnabled: { library, _ in library.store.isSearchAvailable },
    perform: { library, _ in library.store.revealSearch() })

  // MARK: View

  public static let back = action(
    "back", [.appMenu(.view, group: 0, order: 0)], shortcut: KeyShortcut("[", modifiers: .command),
    title: { _, _ in "Back" }, isEnabled: { library, _ in library.store.canGoBack }, perform: { library, _ in library.store.goBack() })
  public static let parentFolder = action(
    "parent-folder", [.appMenu(.view, group: 0, order: 1), .listMenu(order: 1, separatorBefore: false)],
    shortcut: KeyShortcut(.up, modifiers: .command), requires: [.filesInViewOrHidden], title: { _, _ in "Parent Folder" },
    isVisible: { library, _ in library.store.isRemote },
    isEnabled: { library, _ in library.store.isRemote && library.store.remotePath != "/" && !library.store.isFileOperation },
    perform: { library, _ in library.store.remoteParent() })
  public static let refresh = action(
    "refresh", [.appMenu(.view, group: 0, order: 2), .listMenu(order: 2, separatorBefore: false)],
    shortcut: KeyShortcut("r", modifiers: .command),
    title: { _, context in context.placement.isAppMenu ? "Refresh Folder" : "Refresh" }, isEnabled: { library, _ in library.store.canRefresh },
    perform: { library, _ in library.store.refresh() })

  // MARK: Media

  public static let contactSheet = action(
    "contact-sheet", [.appMenu(.media, group: 1, order: 1)], keys: [ActionKey("g", at: .viewer)],
    // G has always left the viewer while a folder is still being read.
    keysActWhileDisabled: true,
    title: { _, _ in "Contact Sheet (G in viewer)" },
    isEnabled: { library, _ in
      let store = library.store
      return !(store.visiblePhotos.isEmpty || store.isScanning || store.isFileOperation
               || (store.viewMode == .contactSheet && store.batchSelection.ids.isEmpty))
    },
    perform: { library, _ in library.store.toggleContactSheet() })
  public static let openViewer = action(
    "open-viewer", [.appMenu(.media, group: 1, order: 2)], title: { _, _ in "Open Viewer (Return)" },
    isEnabled: { library, _ in library.store.canInspect }, perform: { library, _ in library.store.openViewer() })
  public static let fullScreen = action(
    "full-screen", [.appMenu(.media, group: 1, order: 3), .viewerMenu(order: 6, separatorBefore: false)],
    shortcut: KeyShortcut("f", modifiers: [.control, .command], reach: .appMenu),
    title: { _, context in context.placement.isAppMenu ? "Full Screen Viewer" : "Full Screen" }, isEnabled: { library, _ in library.store.canInspect },
    perform: { library, _ in library.store.toggleFullScreen() })
  public static let play = action(
    "play", [.appMenu(.media, group: 1, order: 4)],
    // While files are chosen the window's Space chooses the file on show before the viewer sees the key.
    keys: [ActionKey(.space, at: .viewer, when: .notSelecting)],
    // Space has always fetched a host's video to play it, before the menu's Play can act.
    keysActWhileDisabled: true,
    title: { library, _ in library.store.playback.isPlaying ? "Pause (Space in viewer)" : "Play (Space in viewer)" },
    isVisible: { library, context in
      // Space plays only a video in the viewer; the menu item is always there.
      guard context.placement.role == .key else { return true }
      return library.store.selectedPhoto?.isVideo == true
    },
    isEnabled: { library, _ in library.store.hasAvailableSelection && library.store.playback.player != nil && library.store.viewMode == .inspect },
    perform: { library, _ in library.store.togglePlayback() })
  public static let archive = action(
    "archive", [.appMenu(.media, group: 2, order: 0), .viewerBar(order: 1)],
    title: { library, _ in library.store.filter == .archive ? "Restore Selected Assets" : "Archive Selected Assets" },
    symbol: { library, _ in library.store.filter == .archive ? "arrow.uturn.backward" : "archivebox" },
    tint: { _, _ in .standard },
    help: { library, _ in library.store.groupedActionHelp ?? (library.store.filter == .archive ? "Restore selected groups" : "Move selected groups to Archive") },
    accessibilityLabel: { library, _ in library.store.filter == .archive ? "Restore" : "Archive" },
    isEnabled: { library, _ in library.store.canArchive }, perform: { library, _ in library.store.archiveSelected() })
  /// Escape leaves the viewer, the full-screen viewer or Focus, in the viewer, on the grid, and when nothing with the focus
  /// took it.
  public static let escape = action(
    "escape", [], keys: [ActionKey(.escape, at: .viewer), ActionKey(.escape, at: .fileGrid), ActionKey(.escape, at: .unhandled)],
    requires: [.filesInViewOrHidden], title: { _, _ in "Escape" }, perform: { library, _ in library.store.escape() })
  /// Pin and Next: flags the files chosen as pinned, or clears the flag, and moves to the next file. The menu bar, the top
  /// row, and F in the window and on the grid. Its own action: mobile's Pin adds a pinned place, which is another thing.
  public static let pinAndNext = action(
    "pin-and-next", [.appMenu(.media, group: 1, order: 0), .viewerBar(order: 0)],
    keys: [ActionKey("f", at: .window), ActionKey("f", at: .fileGrid)],
    title: { library, context in
      let pinned = library.store.allActionPhotosFavorite
      if context.placement.isAppMenu { return pinned ? "Unpin and Next (F)" : "Pin and Next (F)" }
      return pinned ? "Unpin" : "Pin"
    },
    symbol: { library, _ in library.store.allActionPhotosFavorite ? "pin.fill" : "pin" },
    tint: { library, _ in library.store.allActionPhotosFavorite ? .highlighted : .muted },
    help: { library, _ in library.store.allActionPhotosFavorite ? "Unpin and next (F)" : "Pin and next (F)" },
    accessibilityLabel: { library, context in
      let pinned = library.store.allActionPhotosFavorite
      if context.placement.role == .viewerBar { return pinned ? "Unpin this item" : "Pin this item" }
      return pinned ? "Unpin" : "Pin"
    },
    isEnabled: { library, _ in library.store.canFavorite }, perform: { library, _ in library.store.toggleFavorite() })

  // MARK: More

  public static let original = action(
    "original", [.viewerMenu(order: 5, separatorBefore: false)], title: { _, _ in "Original" },
    help: { _, _ in "Download full-resolution original" },
    isVisible: { library, _ in
      guard let photo = library.store.selectedPhoto else { return false }
      return photo.remote != nil && photo.isImage
    },
    isEnabled: { library, _ in !(library.store.isLoadingOriginal || library.store.originalPreview != nil || !library.store.hasAvailableSelection) },
    perform: { library, _ in library.store.loadOriginal() })
  public static let pageBack = pageStep("page-back", order: 7, title: "Back", canStep: { $0.canGoBack }, step: { $0.back() })
  public static let pageForward = pageStep("page-forward", order: 8, title: "Forward", canStep: { $0.canGoForward },
                                           step: { $0.forward() })
  public static let openInDefaultApp = action(
    "open-in-default-app", [.viewerMenu(order: 9, separatorBefore: false), .unavailable(order: 1)],
    title: { _, _ in "Open in Default App" },
    isVisible: { library, context in
      // Where a viewer cannot show a file, a page or a PDF offers it to its default app; an image or a video offers
      // its Finder location instead.
      guard context.placement.role == .unavailable else { return true }
      switch library.store.selectedPhoto?.viewer {
      case .page, .pdf: return true
      case .image, .video, nil: return false
      }
    },
    isEnabled: { library, _ in library.store.canOpenSelectedInDefaultApp },
    perform: { library, _ in library.store.openSelectedInDefaultApp() })
  /// Reveal in Finder, where the viewer cannot show an image or play a video on this Mac: the file on show, which for
  /// an image is the original once it is loaded.
  public static let revealInFinder = action(
    "reveal-in-finder", [.unavailable(order: 2)], title: { _, _ in "Reveal in Finder" },
    isVisible: { library, _ in
      guard let photo = library.store.originalPreview ?? library.store.selectedPhoto, photo.remote == nil else { return false }
      return photo.viewer == .image || photo.viewer == .video
    },
    perform: { library, _ in
      if let photo = library.store.originalPreview ?? library.store.selectedPhoto {
        library.store.revealInFinder(photo.url)
      }
    })
  /// Play original, over the still of a host's video before it is fetched: fetches the original and plays it.
  public static let playOriginal = action(
    "play-original", [.unavailable(order: 3)], title: { _, _ in "Play original" },
    help: { _, _ in "Download original for playback" },
    isVisible: { library, _ in
      let store = library.store, playback = store.playback
      guard let photo = store.selectedPhoto, photo.isVideo, photo.remote != nil else { return false }
      return playback.player == nil && playback.failure == nil && !playback.isPreparing
    },
    perform: { library, _ in
      if let photo = library.store.selectedPhoto { library.store.previews.preparePlayback(photo, downloadOriginal: true) }
    })
  public static let details = action(
    "details", [.viewerMenu(order: 10, separatorBefore: true)], title: { library, _ in library.store.showsInfo ? "Hide Details" : "Show Details" },
    isEnabled: { library, _ in library.store.selectedPhoto != nil }, perform: { library, _ in library.store.toggleInfo() })

  // MARK: Select mode

  /// Select, to start choosing files on the grid, and Done, to stop, on the grid and over the file on show.
  public static let selectMode = action(
    "select-mode", [.choosing(order: 0)], title: { library, _ in library.store.isSelecting ? "Done" : "Select" },
    isVisible: { library, _ in library.store.viewMode == .contactSheet || library.store.isSelecting },
    isEnabled: { library, _ in
      let store = library.store
      return !store.isFileOperation && (store.viewMode != .contactSheet || !store.visiblePhotos.isEmpty)
    },
    isChecked: { library, _ in library.store.isSelecting },
    perform: { library, _ in library.store.toggleSelectMode() })
  public static let toggleSelection = action(
    "toggle-selection", [.choosing(order: 1)], keys: [ActionKey(.space, at: .window, when: .selecting)],
    title: { library, _ in isChosen(library.store) ? "Selected" : "Select" },
    symbol: { library, _ in isChosen(library.store) ? "checkmark.circle.fill" : "circle" },
    tint: { _, _ in .standard },
    help: { _, _ in "Toggle selection (Space)" },
    accessibilityLabel: { library, _ in isChosen(library.store) ? "Selected" : "Select" },
    isVisible: { library, context in
      // The file's own check, over the file on show; never on the grid, where the tiles are chosen.
      if context.placement.role == .choosing { return library.store.isSelecting && library.store.viewMode != .contactSheet }
      return true
    },
    isEnabled: { library, _ in library.store.hasAvailableSelection },
    perform: { library, _ in library.store.toggleCurrentSelection() })

  // MARK: Verification

#if DEBUG
  public static let verification: [FileActionContribution] = [
    action("verification-library", [.appMenu(.verification, group: 0, order: 0)], requires: [],
           title: { _, _ in "Open Bundled Verification Library" }, perform: { library, _ in
             guard let source = Bundle.main.resourceURL?.appendingPathComponent("VerificationLibrary"),
                   FileManager.default.fileExists(atPath: source.path) else { return }
             let target = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderVerification-\(UUID())")
             do {
               try FileManager.default.copyItem(at: source, to: target)
               let store = library.store
               Task { await store.openRoot(target) }
             } catch { library.store.errorMessage = error.localizedDescription }
           }),
    action("verification-light", [.appMenu(.verification, group: 0, order: 1)], requires: [],
           title: { _, _ in "Light Appearance" }, perform: { _, _ in NSApp.appearance = NSAppearance(named: .aqua) }),
    action("verification-dark", [.appMenu(.verification, group: 0, order: 2)], requires: [],
           title: { _, _ in "Dark Appearance" }, perform: { _, _ in NSApp.appearance = NSAppearance(named: .darkAqua) }),
    action("verification-system", [.appMenu(.verification, group: 0, order: 3)], requires: [],
           title: { _, _ in "System Appearance" }, perform: { _, _ in NSApp.appearance = nil }),
    action("verification-minimum", [.appMenu(.verification, group: 1, order: 0)], requires: [],
           title: { _, _ in "Minimum Window" },
           perform: { library, _ in library.store.window()?.setContentSize(NSSize(width: 960, height: 640)) }),
    action("verification-default", [.appMenu(.verification, group: 1, order: 1)], requires: [],
           title: { _, _ in "Default Window" },
           perform: { library, _ in library.store.window()?.setContentSize(NSSize(width: 1280, height: 800)) })
  ]
#else
  public static let verification: [FileActionContribution] = []
#endif

  /// Every action the reader offers: those both apps offer, then RelayBar's own.
  public static var reader: [FileActionContribution] { BuiltInActions.all + all }

  /// Every action only RelayBar has, in the order the reader contributes them.
  public static let all: [FileActionContribution] = [
    openQuickly, openFolder, addPath, upload, downloadFolder, close, undo, redo, cut, copy, paste, pasteAndMatchStyle,
    deleteText, selectAll, searchLibrary, back, parentFolder, refresh, contactSheet, openViewer, fullScreen, play, archive,
    escape, pinAndNext, original, pageBack, pageForward, openInDefaultApp, revealInFinder, playOriginal, details, selectMode,
    toggleSelection
  ] + verification

  /// The reader's actions, RelayBar's own and those both apps offer, as the built-in plugin RelayBar mounts at the
  /// reader's root; the remote realm sees them too.
  public static let plugin = ReaderPlugin(shared: ReaderExtension(id: "file-actions"), appFeatures: { place in
    place == .localRoot ? [FeatureNode("file-actions") { LibraryActionsFeature() }] : []
  })

  // MARK: Building

  @MainActor private static func isChosen(_ store: LibraryStore) -> Bool { store.batchSelection.ids.contains(store.selectionID ?? "") }

  private static func pageStep(_ id: String, order: Int, title: String,
                               canStep: @escaping @MainActor @Sendable (DocumentRenderer) -> Bool,
                               step: @escaping @MainActor @Sendable (DocumentRenderer) -> Void) -> FileActionContribution {
    action(id, [.viewerMenu(order: order, separatorBefore: false)], title: { _, _ in title },
           isVisible: { library, _ in
             let store = library.store
             guard store.viewMode == .inspect, let photo = store.selectedPhoto else { return false }
             return store.previews.showsPageHistory(photo)
           },
           isEnabled: { library, _ in canStep(library.store.documentRenderer) },
           perform: { library, _ in step(library.store.documentRenderer) })
  }

  /// A standard command the view with the focus carries out, as the system's own menus send it.
  private static func standard(_ id: String, _ menu: AppMenu, group: Int, order: Int, _ title: String, _ command: StandardCommand,
                               _ shortcut: KeyShortcut?) -> FileActionContribution {
    FileActionContribution(id: id, placements: [.appMenu(menu, group: group, order: order)], shortcut: shortcut,
                           standardCommand: command, title: { _ in title })
  }

  /// The one builder the others call: each closure is given the library the context's host answers for.
  private static func action(
    _ id: String, _ placements: [FileActionPlacement], shortcut: KeyShortcut? = nil, keys: [ActionKey] = [],
    keysActWhileDisabled: Bool = false, requires: [ActionRequirement] = [.filesInView],
    title: @escaping @MainActor @Sendable (LibraryActionHost, FileActionContext) -> String,
    symbol: (@MainActor @Sendable (LibraryActionHost, FileActionContext) -> String)? = nil,
    tint: (@MainActor @Sendable (LibraryActionHost, FileActionContext) -> ActionTint)? = nil,
    help: (@MainActor @Sendable (LibraryActionHost, FileActionContext) -> String?)? = nil,
    accessibilityLabel: (@MainActor @Sendable (LibraryActionHost, FileActionContext) -> String)? = nil,
    isVisible: @escaping @MainActor @Sendable (LibraryActionHost, FileActionContext) -> Bool = { _, _ in true },
    isEnabled: @escaping @MainActor @Sendable (LibraryActionHost, FileActionContext) -> Bool = { _, _ in true },
    isChecked: (@MainActor @Sendable (LibraryActionHost, FileActionContext) -> Bool)? = nil,
    perform: @escaping @MainActor @Sendable (LibraryActionHost, FileActionContext) -> Void
  ) -> FileActionContribution {
    FileActionContribution(
      id: id, placements: placements, shortcut: shortcut, keys: keys, keysActWhileDisabled: keysActWhileDisabled,
      requires: requires,
      title: { context in context.library.map { title($0, context) } ?? "" },
      symbol: symbol.map { symbol in { @MainActor @Sendable context in context.library.map { symbol($0, context) } ?? "" } },
      tint: tint.map { tint in { @MainActor @Sendable context in context.library.map { tint($0, context) } ?? .standard } },
      help: help.map { help in { @MainActor @Sendable context in context.library.flatMap { help($0, context) } } },
      accessibilityLabel: accessibilityLabel.map { label in
        { @MainActor @Sendable context in context.library.map { label($0, context) } ?? "" }
      },
      isVisible: { context in context.library.map { isVisible($0, context) } ?? false },
      isEnabled: { context in context.library.map { isEnabled($0, context) } ?? false },
      isChecked: isChecked.map { checked in { @MainActor @Sendable context in context.library.map { checked($0, context) } ?? false } },
      act: { context in if let library = context.library { perform(library, context) } })
  }
}

/// Gives the reader's file actions: those both apps offer and RelayBar's own.
struct LibraryActionsFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws {
    // The keys RelayBar and mobile answer themselves first, less what the actions given here hold.
    try actions.add(.appKeys(besides: LibraryActions.reader))
    for action in LibraryActions.reader { try actions.add(action.offered(by: context)) }
  }
}

public extension ReaderComposition {
  /// The file actions where a library's files are: this Mac's, or the remote realm's with this Mac's after them.
  func fileActions(remote: Bool) -> Contributions<FileActionContribution> {
    runtime.contributions(ReaderKeys.FileActions.self, realm: remote ? remoteRealm : nil)
  }

  /// Back and Forward within a page in More: a page, and a PDF while PDF is off in Settings.
  func showsPageHistory(_ photo: PhotoItem) -> Bool {
    switch photo.viewer {
    case .page: true
    case .pdf: !showsPDF(photo)
    case .image, .video: false
    }
  }
}
