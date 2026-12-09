import AppKit
import Foundation
import ReaderCore

/// The library's side of ReaderCore's `FileActionHost`: what the reader's file actions read and do, answered from the
/// store as its menus, buttons and keys did before they were drawn from the registry. One is made for each place that
/// draws actions; a sidebar row's names the file or folder of its row.
@MainActor
public final class LibraryActionHost: FileActionHost {
  public let store: LibraryStore
  /// The row's file, for a sidebar row's actions.
  public let row: PhotoItem?
  /// Called each time Open Quickly… brings the window forward from the menu bar; the app logs it.
  public let broughtForward: () -> Void

  public init(store: LibraryStore, row: PhotoItem? = nil, broughtForward: @escaping () -> Void = {}) {
    self.store = store; self.row = row; self.broughtForward = broughtForward
  }

  public var targets: [ViewerFile] { store.actionPhotos.map(file) }
  public var shownFile: ViewerFile? { store.selectedPhoto.map(file) }
  public var session: (any ViewerSession)? { nil }
  public var isBusy: Bool { store.isFileOperation }
  public var coversLibrary: Bool { store.startPageCoversLibrary }
  public func confirm(_ question: ActionConfirmation) async -> Bool {
    let alert = NSAlert()
    alert.messageText = question.title
    alert.informativeText = [question.subject, question.message].filter { !$0.isEmpty }.joined(separator: "\n")
    alert.addButton(withTitle: question.confirm); alert.addButton(withTitle: "Cancel")
    return store.window().map { _ in alert.runModal() == .alertFirstButtonReturn } ?? false
  }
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

  /// The scope a place's actions are for: the files chosen, as the menu bar, the top row and the keys act.
  public static func scope(for placement: FileActionPlacement) -> FileActionContext.Scope {
    switch placement {
    case .libraryMenu: .library
    default: .selection
    }
  }

  /// The context of an action drawn at `placement` for the files chosen.
  public func context(_ placement: FileActionPlacement) -> FileActionContext {
    FileActionContext(scope: Self.scope(for: placement), placement: placement, host: self)
  }

  /// The context of a sidebar row's action: its file, or its folder.
  public func context(_ placement: FileActionPlacement, folder path: String) -> FileActionContext {
    FileActionContext(scope: row.map { .row(file($0)) } ?? .folder(path), placement: placement, host: self)
  }

  /// The actions the reader offers where its files are: this Mac's, or the remote realm's with this Mac's after them.
  public var registry: FileActionRegistry { FileActionRegistry(store.previews.fileActions(remote: store.isRemote).entries) }
}

extension LibraryActionHost: FileOpening {
  public func canOpen(_ context: FileActionContext) -> Bool { !store.isFileOperation }
  public func open(_ context: FileActionContext) {
    if let file = rowFile(context) {
      store.showFile(file)
    } else if case .folder(let path)? = context.target {
      // ⌘↓ on a folder's row expands it as well as showing it.
      if case .rowKey = context.placement { store.expandFolder(path) }
      store.selectFolder(path)
    }
  }
}

extension LibraryActionHost: FilePinning {
  public func offersPin(_ context: FileActionContext) -> Bool { true }
  public func canPin(_ context: FileActionContext) -> Bool { store.canFavorite }
  public func isPinned(_ context: FileActionContext) -> Bool { store.allActionPhotosFavorite }
  public func togglePin(_ context: FileActionContext) throws { store.toggleFavorite() }
}

extension LibraryActionHost: FileRemoval {
  public func verb(_ context: FileActionContext) -> String { store.deleteTitle }
  public func offersRemoval(_ context: FileActionContext) -> Bool {
    switch context.placement {
    case .rowMenu: rowFile(context) != nil
    default: true
    }
  }
  public func canRemove(_ context: FileActionContext) -> Bool {
    switch context.placement {
    case .rowMenu: rowFile(context).map(store.canDelete) ?? false
    default: store.canDelete
    }
  }
  public func isChoosing(_ context: FileActionContext) -> Bool { store.isSelecting }
  public func removalHelp(_ context: FileActionContext) -> String? { store.deleteHelp }
  /// Move to Trash and Delete ask nothing: each has Undo.
  public func confirmation(_ context: FileActionContext) -> ActionConfirmation? { nil }
  public func remove(_ context: FileActionContext) throws {
    switch context.placement {
    case .rowMenu:
      if let file = rowFile(context) { store.deleteFile(file) }
    case .rowKey:
      // ⌫ in the tree deletes the selected row only while it is the file on show.
      guard let file = rowFile(context), store.selectionID == file.id else { return }
      store.deleteSelected()
    default: store.deleteSelected()
    }
  }
}

extension LibraryActionHost: FileExporting {
  public func offersExport(_ context: FileActionContext) -> Bool {
    switch context.placement {
    case .rowMenu, .rowDoubleClick: rowFile(context) != nil
    default: true
    }
  }
  public func canExport(_ context: FileActionContext) -> Bool {
    switch context.placement {
    case .rowMenu: rowFile(context).map(store.canExport) ?? false
    default: store.canExport
    }
  }
  public func isExporting(_ context: FileActionContext) -> Bool { store.isExporting }
  public func exportHelp(_ context: FileActionContext) -> String? {
    if case .more = context.placement { return store.exportHelp }
    return nil
  }
  public func export(_ context: FileActionContext) {
    switch context.placement {
    case .rowMenu: if let file = rowFile(context) { store.exportFile(file) }
    case .rowDoubleClick: if let file = rowFile(context) { store.exportIfNoPreview(file) }
    default: store.exportSelected()
    }
  }
}

extension LibraryActionHost: TextFinding {
  public func offersFind(_ context: FileActionContext) -> Bool { true }
  public func canFind(_ context: FileActionContext) -> Bool {
    if case .viewerKey = context.placement { return store.showsSearchableDocument }
    return store.isSearchAvailable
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
