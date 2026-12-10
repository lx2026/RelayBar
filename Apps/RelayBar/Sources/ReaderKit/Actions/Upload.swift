import Composition
import ReaderCore

extension LibraryActions {
  public static let upload = action(
    "upload", [.appMenu(.file, group: 1, order: 0), .listMenu(order: 4, separatorBefore: true)], requires: [.filesInViewOrHidden],
    title: { _, _ in "Upload…" }, isVisible: { library, _ in library.store.isRemote }, isEnabled: { library, _ in library.store.transfers.canUpload },
    perform: { library, _ in library.store.transfers.uploadFile() })
}

extension Plugin {
  public static let upload = Plugin.actions("upload", LibraryActions.upload)
}
