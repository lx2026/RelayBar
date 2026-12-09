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
    "open-quickly", [.menu(.file, group: 0, order: 0), .libraryMenu(order: 0, separatorBefore: false)],
    shortcut: KeyShortcut(key: "o", modifiers: .command), overStartPage: .available,
    title: { _, context in context.placement.isMenuBar ? "Open Quickly…" : "Open…" },
    isEnabled: { library, _ in !library.store.isFileOperation },
    perform: { library, context in
      if context.placement.isMenuBar {
        library.store.window()?.makeKeyAndOrderFront(nil)
        library.broughtForward()
      }
      library.store.presentOpenChooser()
    })
  public static let openFolder = action(
    "open-folder", [.menu(.file, group: 0, order: 1)], shortcut: KeyShortcut(key: "o", modifiers: [.command, .shift]),
    overStartPage: .available, title: { _, _ in "Open Folder…" },
    isEnabled: { library, _ in library.store.canChooseLocalFolder },
    perform: { library, _ in library.store.showsOpenChooser = false; library.store.presentOpenPanel() })
  public static let addPath = action(
    "add-path", [.menu(.file, group: 0, order: 2), .libraryMenu(order: 3, separatorBefore: false)],
    overStartPage: .available, title: { _, _ in "Add Path…" },
    isVisible: { library, _ in library.store.showsRemoteFolders },
    isEnabled: { library, context in
      library.store.canAddPath && (!context.placement.isMenuBar || library.store.addPathRequest == nil)
    },
    perform: { library, context in
      if context.placement.isMenuBar { library.store.showsOpenChooser = false }
      library.store.presentAddPath()
    })
  public static let upload = action(
    "upload", [.menu(.file, group: 1, order: 0), .libraryMenu(order: 4, separatorBefore: true)], overStartPage: .hidden,
    title: { _, _ in "Upload…" }, isVisible: { library, _ in library.store.isRemote }, isEnabled: { library, _ in library.store.canUpload },
    perform: { library, _ in library.store.uploadFile() })
  public static let downloadFolder = action(
    "download-folder",
    [.menu(.file, group: 1, order: 1), .libraryMenu(order: 5, separatorBefore: false),
     .rowMenu(order: 1, separatorBefore: false)],
    overStartPage: .hidden, title: { _, _ in "Download Folder…" },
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
  public static let close = standard("close", .file, group: 2, order: 0, "Close", "performClose:", KeyShortcut(key: "w", modifiers: .command))

  // MARK: Edit

  public static let undo = action(
    "undo", [.menu(.edit, group: 0, order: 0)], shortcut: KeyShortcut(key: "z", modifiers: .command),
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
    "redo", [.menu(.edit, group: 0, order: 1)], shortcut: KeyShortcut(key: "z", modifiers: [.command, .shift]),
    overStartPage: .available, title: { _, _ in "Redo Typing" },
    isVisible: { library, _ in library.store.previews.comments.editorHasFocus }, isEnabled: { library, _ in library.store.previews.comments.editorHasFocus },
    perform: { _, _ in NSApp.sendAction(Selector(("redo:")), to: nil, from: nil) })
  public static let cut = standard("cut", .edit, group: 1, order: 0, "Cut", "cut:", KeyShortcut(key: "x", modifiers: .command))
  public static let copy = standard("copy", .edit, group: 1, order: 1, "Copy", "copy:", KeyShortcut(key: "c", modifiers: .command))
  public static let paste = standard("paste", .edit, group: 1, order: 2, "Paste", "paste:", KeyShortcut(key: "v", modifiers: .command))
  public static let pasteAndMatchStyle = standard("paste-and-match-style", .edit, group: 1, order: 3, "Paste and Match Style",
                                                  "pasteAsPlainText:", KeyShortcut(key: "v", modifiers: [.command, .option, .shift]))
  public static let deleteText = standard("delete-text", .edit, group: 1, order: 4, "Delete", "delete:", nil)
  public static let selectAll = standard("select-all", .edit, group: 1, order: 5, "Select All", "selectAll:",
                                         KeyShortcut(key: "a", modifiers: .command))
  public static let searchLibrary = action(
    "search-library", [.menu(.edit, group: 3, order: 3)], shortcut: KeyShortcut(key: "f", modifiers: [.command, .shift]),
    title: { _, _ in "Search Library…" }, isEnabled: { library, _ in library.store.isSearchAvailable },
    perform: { library, _ in library.store.revealSearch() })

  // MARK: View

  public static let back = action(
    "back", [.menu(.view, group: 0, order: 0)], shortcut: KeyShortcut(key: "[", modifiers: .command),
    title: { _, _ in "Back" }, isEnabled: { library, _ in library.store.canGoBack }, perform: { library, _ in library.store.goBack() })
  public static let parentFolder = action(
    "parent-folder", [.menu(.view, group: 0, order: 1), .libraryMenu(order: 1, separatorBefore: false)],
    shortcut: KeyShortcut(key: "\u{F700}", modifiers: .command), overStartPage: .hidden, title: { _, _ in "Parent Folder" },
    isVisible: { library, _ in library.store.isRemote },
    isEnabled: { library, _ in library.store.isRemote && library.store.remotePath != "/" && !library.store.isFileOperation },
    perform: { library, _ in library.store.remoteParent() })
  public static let refresh = action(
    "refresh", [.menu(.view, group: 0, order: 2), .libraryMenu(order: 2, separatorBefore: false)],
    shortcut: KeyShortcut(key: "r", modifiers: .command),
    title: { _, context in context.placement.isMenuBar ? "Refresh Folder" : "Refresh" }, isEnabled: { library, _ in library.store.canRefresh },
    perform: { library, _ in library.store.refresh() })

  // MARK: Media

  public static let contactSheet = action(
    "contact-sheet", [.menu(.media, group: 1, order: 1), .viewerKey], viewerKeys: [KeyShortcut(key: "g")],
    title: { _, _ in "Contact Sheet (G in viewer)" },
    isEnabled: { library, _ in
      let store = library.store
      return !(store.visiblePhotos.isEmpty || store.isScanning || store.isFileOperation
               || (store.viewMode == .contactSheet && store.batchSelection.ids.isEmpty))
    },
    perform: { library, _ in library.store.toggleContactSheet() })
  public static let openViewer = action(
    "open-viewer", [.menu(.media, group: 1, order: 2)], title: { _, _ in "Open Viewer (Return)" },
    isEnabled: { library, _ in library.store.canInspect }, perform: { library, _ in library.store.openViewer() })
  public static let fullScreen = action(
    "full-screen", [.menu(.media, group: 1, order: 3), .more(order: 2, separatorBefore: false)],
    shortcut: KeyShortcut(key: "f", modifiers: [.control, .command]),
    title: { _, context in context.placement.isMenuBar ? "Full Screen Viewer" : "Full Screen" }, isEnabled: { library, _ in library.store.canInspect },
    perform: { library, _ in library.store.toggleFullScreen() })
  public static let play = action(
    "play", [.menu(.media, group: 1, order: 4), .viewerKey], viewerKeys: [KeyShortcut(key: " ")],
    title: { library, _ in library.store.playback.isPlaying ? "Pause (Space in viewer)" : "Play (Space in viewer)" },
    isVisible: { library, context in
      // Space plays only a video in the viewer; the menu item is always there.
      guard case .viewerKey = context.placement else { return true }
      return library.store.selectedPhoto?.isVideo == true
    },
    isEnabled: { library, _ in library.store.hasAvailableSelection && library.store.playback.player != nil && library.store.viewMode == .inspect },
    perform: { library, _ in library.store.togglePlayback() })
  public static let archive = action(
    "archive", [.menu(.media, group: 2, order: 0), .toolbar(order: 1)],
    title: { library, _ in library.store.filter == .archive ? "Restore Selected Assets" : "Archive Selected Assets" },
    symbol: { library, _ in library.store.filter == .archive ? "arrow.uturn.backward" : "archivebox" },
    tint: { _, _ in .standard },
    help: { library, _ in library.store.groupedActionHelp ?? (library.store.filter == .archive ? "Restore selected groups" : "Move selected groups to Archive") },
    accessibilityLabel: { library, _ in library.store.filter == .archive ? "Restore" : "Archive" },
    isEnabled: { library, _ in library.store.canArchive }, perform: { library, _ in library.store.archiveSelected() })
  /// Escape in the viewer leaves it.
  public static let escape = action(
    "escape", [.viewerKey], viewerKeys: [KeyShortcut(key: "\u{1B}")], title: { _, _ in "Escape" },
    perform: { library, _ in library.store.escape() })

  // MARK: More

  public static let original = action(
    "original", [.more(order: 1, separatorBefore: false)], title: { _, _ in "Original" },
    help: { _, _ in "Download full-resolution original" },
    isVisible: { library, _ in
      guard let photo = library.store.selectedPhoto else { return false }
      return photo.remote != nil && photo.isImage
    },
    isEnabled: { library, _ in !(library.store.isLoadingOriginal || library.store.originalPreview != nil || !library.store.hasAvailableSelection) },
    perform: { library, _ in library.store.loadOriginal() })
  public static let pageBack = pageStep("page-back", order: 3, title: "Back", canStep: { $0.canGoBack }, step: { $0.back() })
  public static let pageForward = pageStep("page-forward", order: 4, title: "Forward", canStep: { $0.canGoForward },
                                           step: { $0.forward() })
  public static let openInDefaultApp = action(
    "open-in-default-app", [.more(order: 5, separatorBefore: false)], title: { _, _ in "Open in Default App" },
    isEnabled: { library, _ in library.store.canOpenSelectedInDefaultApp },
    perform: { library, _ in library.store.openSelectedInDefaultApp() })
  public static let details = action(
    "details", [.more(order: 6, separatorBefore: true)], title: { library, _ in library.store.showsInfo ? "Hide Details" : "Show Details" },
    isEnabled: { library, _ in library.store.selectedPhoto != nil }, perform: { library, _ in library.store.toggleInfo() })

  // MARK: Select mode

  public static let finishSelecting = action(
    "finish-selecting", [.selection(order: 0)], title: { _, _ in "Done" },
    isVisible: { library, _ in library.store.isSelecting }, isEnabled: { library, _ in !library.store.isFileOperation },
    perform: { library, _ in library.store.toggleSelectMode() })
  public static let toggleSelection = action(
    "toggle-selection", [.selection(order: 1), .viewerKey],
    viewerKeys: [KeyShortcut(key: "", keyCodes: [49], conditions: .selecting)],
    title: { library, _ in isChosen(library.store) ? "Selected" : "Select" },
    symbol: { library, _ in isChosen(library.store) ? "checkmark.circle.fill" : "circle" },
    tint: { _, _ in .standard },
    help: { _, _ in "Toggle selection (Space)" },
    accessibilityLabel: { library, _ in isChosen(library.store) ? "Selected" : "Select" },
    isVisible: { library, context in
      if case .selection = context.placement { return library.store.isSelecting }
      return true
    },
    isEnabled: { library, _ in library.store.hasAvailableSelection },
    perform: { library, _ in library.store.toggleCurrentSelection() })

  // MARK: Verification

#if DEBUG
  public static let verification: [FileActionContribution] = [
    action("verification-library", [.menu(.verification, group: 0, order: 0)], overStartPage: .available,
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
    action("verification-light", [.menu(.verification, group: 0, order: 1)], overStartPage: .available,
           title: { _, _ in "Light Appearance" }, perform: { _, _ in NSApp.appearance = NSAppearance(named: .aqua) }),
    action("verification-dark", [.menu(.verification, group: 0, order: 2)], overStartPage: .available,
           title: { _, _ in "Dark Appearance" }, perform: { _, _ in NSApp.appearance = NSAppearance(named: .darkAqua) }),
    action("verification-system", [.menu(.verification, group: 0, order: 3)], overStartPage: .available,
           title: { _, _ in "System Appearance" }, perform: { _, _ in NSApp.appearance = nil }),
    action("verification-minimum", [.menu(.verification, group: 1, order: 0)], overStartPage: .available,
           title: { _, _ in "Minimum Window" },
           perform: { library, _ in library.store.window()?.setContentSize(NSSize(width: 960, height: 640)) }),
    action("verification-default", [.menu(.verification, group: 1, order: 1)], overStartPage: .available,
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
    escape, original, pageBack, pageForward, openInDefaultApp, details, finishSelecting, toggleSelection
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
    action(id, [.more(order: order, separatorBefore: false)], title: { _, _ in title },
           isVisible: { library, _ in
             let store = library.store
             guard store.viewMode == .inspect, let photo = store.selectedPhoto else { return false }
             return store.previews.showsPageHistory(photo)
           },
           isEnabled: { library, _ in canStep(library.store.documentRenderer) },
           perform: { library, _ in step(library.store.documentRenderer) })
  }

  /// A standard item AppKit sends along the responder chain.
  private static func standard(_ id: String, _ menu: MenuBarMenu, group: Int, order: Int, _ title: String, _ selector: String,
                               _ shortcut: KeyShortcut?) -> FileActionContribution {
    FileActionContribution(id: id, placements: [.menu(menu, group: group, order: order)], shortcut: shortcut,
                           responderAction: selector, title: { _ in title })
  }

  /// The one builder the others call: each closure is given the library the context's host answers for.
  private static func action(
    _ id: String, _ placements: [FileActionPlacement], shortcut: KeyShortcut? = nil, viewerKeys: [KeyShortcut] = [],
    overStartPage: OverStartPage = .disabled,
    title: @escaping @MainActor @Sendable (LibraryActionHost, FileActionContext) -> String,
    symbol: (@MainActor @Sendable (LibraryActionHost, FileActionContext) -> String)? = nil,
    tint: (@MainActor @Sendable (LibraryActionHost, FileActionContext) -> ActionTint)? = nil,
    help: (@MainActor @Sendable (LibraryActionHost, FileActionContext) -> String?)? = nil,
    accessibilityLabel: (@MainActor @Sendable (LibraryActionHost, FileActionContext) -> String)? = nil,
    isVisible: @escaping @MainActor @Sendable (LibraryActionHost, FileActionContext) -> Bool = { _, _ in true },
    isEnabled: @escaping @MainActor @Sendable (LibraryActionHost, FileActionContext) -> Bool = { _, _ in true },
    perform: @escaping @MainActor @Sendable (LibraryActionHost, FileActionContext) -> Void
  ) -> FileActionContribution {
    FileActionContribution(
      id: id, placements: placements, shortcut: shortcut, viewerKeys: viewerKeys, overStartPage: overStartPage,
      title: { context in context.library.map { title($0, context) } ?? "" },
      symbol: symbol.map { symbol in { @MainActor @Sendable context in context.library.map { symbol($0, context) } ?? "" } },
      tint: tint.map { tint in { @MainActor @Sendable context in context.library.map { tint($0, context) } ?? .standard } },
      help: help.map { help in { @MainActor @Sendable context in context.library.flatMap { help($0, context) } } },
      accessibilityLabel: accessibilityLabel.map { label in
        { @MainActor @Sendable context in context.library.map { label($0, context) } ?? "" }
      },
      isVisible: { context in context.library.map { isVisible($0, context) } ?? false },
      isEnabled: { context in context.library.map { isEnabled($0, context) } ?? false },
      act: { context in if let library = context.library { perform(library, context) } })
  }
}

/// Gives the reader's file actions: those both apps offer and RelayBar's own.
struct LibraryActionsFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  func run(_ context: FeatureContext) async throws {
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
