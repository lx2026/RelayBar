import Composition
import ReaderCore

extension LibraryActions {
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
        return library.store.transfers.canDownloadFolder(at: path)
      }
      return library.store.transfers.canDownloadFolder
    },
    perform: { library, context in
      if case .rowMenu = context.placement, case .folder(let path)? = context.target {
        library.store.transfers.downloadFolder(path)
      } else {
        library.store.transfers.downloadFolder()
      }
    })
}

extension Plugin {
  public static let downloadFolder = Plugin.actions("download-folder", LibraryActions.downloadFolder)
}
