import Foundation
@testable import ReaderKit

extension LibraryStore {
  /// Puts a library on this Mac on show without the catalog: its folder index, with the services the window gives one.
  /// The copies act only on a library on show, as a person can reach them only there.
  func showLibraryForTest(at root: URL) {
    installLocalTree(LocalFolderIndex(root: root, rootID: UUID(), kinds: previews.kinds))
  }
}
