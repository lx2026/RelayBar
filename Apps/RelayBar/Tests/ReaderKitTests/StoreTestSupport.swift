import ReaderKit
import RemoteHostContracts

/// Readings of the store that only tests make. The app reads the same state through `fileListing(in:)`,
/// `rootFolder`, `actionPhotos`, `selectedGridPhotos` and `remoteHosts`.
@MainActor
extension LibraryStore {
  /// The files the tree lists in a folder: companions are folded into their owner unless Show Sidecar Files is on.
  func treeFiles(in path: String) -> [PhotoItem] {
    fileListing(in: path).shown
  }

  /// Every folder below the root, depth first, when at least one of them holds fewer files than the root.
  var folderChoices: [FolderNode] {
    func flatten(_ node: FolderNode) -> [FolderNode] { node.children.flatMap { [$0] + flatten($0) } }
    guard let rootFolder else { return [] }
    let choices = flatten(rootFolder)
    return choices.contains { $0.photoCount < rootFolder.photoCount } ? choices : []
  }

  /// The bytes of every file the selected grid items carry, each file once.
  var selectedByteCount: Int64 { uniqueMembers(selectedGridPhotos).reduce(0) { $0 + $1.size } }

  /// How many files the file actions would act on, each file once.
  var selectedMemberCount: Int { uniqueMembers(actionPhotos).count }

  private func uniqueMembers(_ items: [PhotoItem]) -> [AssetFile] {
    Array(Dictionary(items.flatMap(\.exportMembers).map { ($0.relativePath, $0) }, uniquingKeysWith: { first, _ in first }).values)
  }

  /// The catalog hosts available to the start page.
  var startHosts: [HostSource] { startPageShowsRemote ? remoteHosts : [] }
}
