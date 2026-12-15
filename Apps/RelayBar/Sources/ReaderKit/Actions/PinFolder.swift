import Composition
import ReaderCore

extension Plugin {
  /// Row menus act on the clicked folder. The library menu acts on the folder currently on show.
  public static let pinFolder = Plugin.actions("pin-folder", LibraryActions.action(
    "pin-folder", [.listMenu(order: 6, separatorBefore: true), .rowMenu(order: 2, separatorBefore: false)],
    title: { library, context in
      library.store.isFolderPinned(context.folderPath(in: library)) ? "Unpin Folder" : "Pin Folder"
    },
    isVisible: { library, context in
      if case .rowMenu = context.placement { return context.target?.isFolder == true }
      return library.store.filter != .archive
    },
    isEnabled: { library, context in library.store.canPinFolder(context.folderPath(in: library)) },
    perform: { library, context in library.store.toggleFolderPin(context.folderPath(in: library)) }))
}

private extension FileActionContext {
  @MainActor func folderPath(in library: LibraryActionHost) -> String {
    if case .folder(let path)? = target { return path }
    return library.store.selectedFolderPath
  }
}
