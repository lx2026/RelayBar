import AppKit
import Foundation
import ReaderCore

/// The library's side of ReaderCore's `FileActionHost`: what the reader's file actions read and do, answered from the
/// store as its menus, buttons and keys did before they were drawn from the registry. One is made for each place that
/// draws actions; a sidebar row's names the file or folder of its row. This is where RelayBar maps each role to its own
/// surfaces: the window's menus and top row, the sidebar tree (`list`) and the contact sheet (`grid`).
@MainActor
public final class LibraryActionHost: FileActionHost {
  /// Which of the window's views the actions are drawn in or keyed from.
  public enum Surface: Sendable { case window, list, grid }
  public let store: LibraryStore
  /// The row's file, for a sidebar row's actions.
  public let row: PhotoItem?
  public let surface: Surface
  /// Expands the row's folder in the sidebar's tree, as its disclosure chevron does; the tree gives it.
  public let expand: (() -> Void)?
  /// Called each time Open Quickly… brings the window forward from the menu bar; the app logs it.
  public let broughtForward: () -> Void

  public init(store: LibraryStore, row: PhotoItem? = nil, surface: Surface = .window, expand: (() -> Void)? = nil,
              broughtForward: @escaping () -> Void = {}) {
    self.store = store; self.row = row; self.surface = surface; self.expand = expand; self.broughtForward = broughtForward
  }

  public var targets: [ViewerFile] { store.actionPhotos.map(file) }
  public var shownFile: ViewerFile? { store.selectedPhoto.map(file) }
  /// The session of the viewer showing the file on show; none while the contact sheet is.
  public var session: (any ViewerSession)? {
    guard store.viewMode != .contactSheet, let photo = store.selectedPhoto else { return nil }
    return store.previews.session(for: photo)
  }
  public var isBusy: Bool { store.fileWork.isFileOperation }
  /// The Mac has a menu bar. A library's files are out of view where the start page covers them: from the menu bar and
  /// for a key nothing with the focus took, which reach past the start page. The window's own surfaces, its rows, top
  /// row and viewer, are behind the start page then, and ask nothing of it.
  public func holds(_ condition: ActionCondition, at placement: FileActionPlacement) -> Bool {
    switch condition {
    case .filesInView: !(store.startPageCoversLibrary && (placement.isAppMenu || placement == .key(.unhandled)))
    default: false
    }
  }
  /// Asks as the reader's other confirmations ask, through its panels: an alert with the action's button first.
  public func confirm(_ question: ActionConfirmation) async -> Bool { store.transfers.panels.confirmAction(question) }
  public func report(_ error: Error) { store.errorMessage = error.localizedDescription }
  public func service<Service>(_ type: Service.Type) -> Service? { self as? Service }

  /// A file as the actions see it.
  func file(_ photo: PhotoItem) -> ViewerFile {
    let place: ViewerFile.Place = photo.remote.map { .host(source: $0.source.id, path: $0.entry.path) }
      ?? .local(rootID: photo.rootID, root: store.rootURL ?? photo.url.deletingLastPathComponent(), path: photo.relativePath)
    return ViewerFile(id: photo.id, name: photo.name, kind: photo.kind, place: place, size: photo.fileSize,
                      modified: photo.modifiedAt, stamp: photo.contentID)
  }

  /// The row's file when the action is for it.
  func rowFile(_ context: FileActionContext) -> PhotoItem? {
    guard case .row(let file) = context.scope, let row, row.id == file.id else { return nil }
    return row
  }

  /// The scope a place's actions are for: the files chosen, as the menu bar, the top row and the keys act; the
  /// library, for the library menu.
  public static func scope(for placement: FileActionPlacement) -> FileActionContext.Scope {
    switch placement {
    case .listMenu: .library
    default: .selection
    }
  }

  /// The context of an action drawn at `placement` for the files chosen.
  public func context(_ placement: FileActionPlacement) -> FileActionContext {
    FileActionContext(scope: Self.scope(for: placement), placement: placement, host: self)
  }

  /// The context of a sidebar row's or a tile's action: its file, or its folder.
  public func context(_ placement: FileActionPlacement, folder path: String) -> FileActionContext {
    FileActionContext(scope: row.map { .row(file($0)) } ?? .folder(path), placement: placement, host: self)
  }

  /// The context of a tile's action: the file on show, or a folder's tile.
  public func context(_ placement: FileActionPlacement, tile folder: String?) -> FileActionContext {
    FileActionContext(scope: folder.map { .folder($0) } ?? .shown, placement: placement, host: self)
  }

  /// The actions the reader offers where its files are: this Mac's, or the remote realm's with this Mac's after them.
  public var registry: FileActionRegistry { FileActionRegistry(store.previews.fileActions(remote: store.isRemote).entries) }
}

extension LibraryActionHost: FileOpening {
  public func openTitle(_ context: FileActionContext) -> String { "Open" }
  public func canOpen(_ context: FileActionContext) -> Bool { !store.fileWork.isFileOperation }
  public func open(_ context: FileActionContext) {
    switch (surface, context.placement) {
    case (.list, .primary):
      // A double click on a file's row in the tree: a file the reader cannot show offers Export Exact Copy…, as the
      // Remote Files window offered its download. The single click before it already showed the file.
      if let file = rowFile(context) { store.exportIfNoPreview(file) }
    case (.grid, _):
      // A tile: a folder's opens it; a file's opens the viewer on the file on show.
      if case .folder(let path)? = context.target { store.selectFolder(path) }
      else if let photo = store.selectedPhoto { store.inspect(photo) }
    default:
      if let file = rowFile(context) {
        store.showFile(file)
      } else if case .folder(let path)? = context.target {
        // ⌘↓ on a folder's row expands it as well as showing it.
        if context.placement.role == .key { if let expand { expand() } else { store.expandFolder(path) } }
        store.selectFolder(path)
      }
    }
  }
}

// The Delete action's contract, ReaderCore's; ReaderKit's own `FileRemoval` (`LibraryServices.swift`) is what a
// library removes files through.
extension LibraryActionHost: ReaderCore.FileRemoval {
  public func verb(_ context: FileActionContext) -> String { store.mutations.deleteTitle }
  public func removalTitle(_ context: FileActionContext) -> String {
    context.placement.isAppMenu ? "\(store.mutations.deleteTitle) \(targets.count) Assets" : store.mutations.deleteTitle
  }
  public func offersRemoval(_ context: FileActionContext) -> Bool {
    switch context.placement {
    case .rowMenu: rowFile(context) != nil
    default: true
    }
  }
  public func canRemove(_ context: FileActionContext) -> Bool {
    switch context.placement {
    case .rowMenu: rowFile(context).map(store.mutations.canDelete) ?? false
    default: store.mutations.canDelete
    }
  }
  public func isChoosing(_ context: FileActionContext) -> Bool { store.isSelecting }
  public func removalHelp(_ context: FileActionContext) -> String? { store.mutations.deleteHelp }
  /// Move to Trash and Delete ask nothing: each has Undo.
  public func confirmation(_ context: FileActionContext) -> ActionConfirmation? { nil }
  public func remove(_ context: FileActionContext) throws {
    switch context.placement {
    case .rowMenu:
      if let file = rowFile(context) { store.mutations.deleteFile(file) }
    case .key(.fileList):
      // ⌫ in the tree deletes the selected row only while it is the file on show.
      guard let file = rowFile(context), store.selectionID == file.id else { return }
      store.mutations.deleteSelected()
    default: store.mutations.deleteSelected()
    }
  }
}

// The export action's contract, ReaderCore's; ReaderKit's own `FileExporting` (`LibraryServices.swift`) is what a
// library exports through.
extension LibraryActionHost: ReaderCore.FileExporting {
  public func exportTitle(_ context: FileActionContext) -> String {
    context.placement.role == .viewerMenu && store.fileWork.isExporting ? "Exporting…" : "Export Exact Copy…"
  }
  public func offersExport(_ context: FileActionContext) -> Bool {
    switch context.placement {
    case .rowMenu: rowFile(context) != nil
    // The viewer's message offers it for a host's file too large to show; a video's only once it failed to play, not
    // over its still before it is fetched.
    case .unavailable:
      store.selectedPhoto.map { store.exceedsViewingLimit($0) && (!$0.isVideo || store.playback.failure != nil) } ?? false
    default: true
    }
  }
  public func canExport(_ context: FileActionContext) -> Bool {
    switch context.placement {
    case .rowMenu: rowFile(context).map(store.transfers.canExport) ?? false
    default: store.transfers.canExport
    }
  }
  public func isExporting(_ context: FileActionContext) -> Bool { store.fileWork.isExporting }
  public func exportHelp(_ context: FileActionContext) -> String? {
    context.placement.role == .viewerMenu ? store.exportHelp : nil
  }
  public func export(_ context: FileActionContext) {
    switch context.placement {
    case .rowMenu: if let file = rowFile(context) { store.transfers.exportFile(file) }
    default: store.transfers.exportSelected()
    }
  }
}

extension LibraryActionHost: TextFinding {
  public func offersFind(_ context: FileActionContext) -> Bool { true }
  public func canFind(_ context: FileActionContext) -> Bool {
    if context.placement.role == .key { return store.showsSearchableDocument }
    return store.searchState.isSearchAvailable
  }
  public func find(_ context: FileActionContext) { store.revealFind() }
  public func canStepMatch(_ context: FileActionContext) -> Bool {
    let find = store.documentRenderer.find
    if case .findBar = context.placement { return find.canStep }
    return store.showsSearchableDocument && find.canStep
  }
  public func stepMatch(_ context: FileActionContext, by offset: Int) { store.documentRenderer.find.step(offset) }
}

extension LibraryActionHost: FileStepping {
  public var stepsVertically: Bool { false }
  public func canStep(_ context: FileActionContext, by offset: Int) -> Bool { store.hasAvailableSelection }
  public func step(_ context: FileActionContext, by offset: Int) { store.navigate(by: offset) }
}

extension LibraryActionHost: Commenting {
  public func offersComment(_ context: FileActionContext) -> Bool { store.previews.offersComments }
  public func canComment(_ context: FileActionContext) -> Bool { store.previews.comments.canAdd }
  public func comment(_ context: FileActionContext) { store.previews.comments.beginAdding() }
}

public extension FileActionContext {
  /// The library the action is for, on the Mac; nil elsewhere.
  @MainActor var library: LibraryActionHost? { host.service(LibraryActionHost.self) }
}

extension LibraryStore {
  /// Expands a folder's row in the sidebar's tree, as its disclosure chevron does.
  func expandFolder(_ path: String) {
    if remoteFolders != nil {
      setRemoteFolderExpanded(path, true)
    } else if let tree = localFolders, !tree.expanded.contains(path) {
      tree.toggle(path)
    }
  }
}
