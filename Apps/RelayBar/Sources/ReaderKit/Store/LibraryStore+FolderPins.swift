import DocumentReview
import Foundation
import ReaderCore
import RemoteHostContracts

/// Local bookmarks belong to the catalog. A remote shortcut outlives the broker's recent-location ID,
/// but only a source in the current catalog can open it.
enum FolderPin: Codable, Equatable {
  case local(UUID)
  case remote(host: String, path: String)

  var localID: UUID? {
    if case .local(let id) = self { return id }
    return nil
  }

  static func == (lhs: Self, rhs: Self) -> Bool {
    switch (lhs, rhs) {
    case (.local(let a), .local(let b)): a == b
    case (.remote(let a, let path), .remote(let b, let other)): a == b && path.isSamePath(other)
    default: false
    }
  }
}

extension LibraryStore {
  var folderPins: [FolderPin] { previews.preferences.store.value.folderPins }

  func updateFolderPins(_ change: (inout [FolderPin]) -> Void) throws {
    let preferences = previews.preferences.store
    let previous = folderPins
    try preferences.update { change(&$0.folderPins) }
    guard previous != folderPins else { return }
    if previous.compactMap(\.localID) != folderPins.compactMap(\.localID) { reloadRecents() }
    else { folderPinsRevision &+= 1 }
  }

  private func toggle(_ pin: FolderPin) throws {
    try updateFolderPins { pins in
      if pins.contains(pin) { pins.removeAll { $0 == pin } }
      else { pins.insert(pin, at: 0) }
    }
  }

  /// Tree rows and tiles use a relative path on this Mac and an absolute path on a host.
  private func knownPin(at path: String) -> FolderPin? {
    if let remoteSource { return .remote(host: remoteSource.id, path: path) }
    if path.isEmpty { return activeRootID.map(FolderPin.local) }
    guard !pinnedLocalFolders.isEmpty, let rootURL else { return nil }
    let full = rootURL.appendingPathComponent(path, isDirectory: true).path
    return pinnedLocalFolders.first { $0.resolvedPath == full }.map { .local($0.id) }
  }

  public func isFolderPinned(_ path: String) -> Bool {
    knownPin(at: path).map(folderPins.contains) ?? false
  }

  func canPinFolder(_ path: String) -> Bool {
    guard !isClosing, !isFileOperation, !rootUnavailable, folderIndex?.contains(path) == true,
          !ReaderReservedNames.isReserved(path: path) else { return false }
    if isRemote { return hasRemoteAuthority && RemoteFileRules.validPath(path) }
    return canOpenLocalFolder && !path.hasPathPrefix("/") && !path.pathParts().contains(".")
  }

  public func toggleFolderPin(_ path: String) {
    guard canPinFolder(path) else { return }
    do {
      if let pin = knownPin(at: path) {
        try toggle(pin)
      } else if let rootURL, let catalog = previews.library.catalog {
        let url = rootURL.appendingPathComponent(path, isDirectory: true)
        guard url.resolvingSymlinksInPath().path.isPath(inside: rootURL.path) else {
          throw CocoaError(.fileReadNoPermission)
        }
        let location = try catalog.open(url, forPin: true)
        try toggle(.local(location.root.id))
      }
    } catch { errorMessage = error.localizedDescription }
  }

  /// The same toggle for a shortcut or a recent library, with nothing open.
  public func toggleFolderPin(_ library: QuickOpenRow.Library) {
    guard !isClosing, !isFileOperation else { return }
    do {
      switch library {
      case .local(let id): try toggle(.local(id))
      case .remote(let location):
        guard showsRemoteFolders, RemoteFileRules.validPath(location.path),
              !ReaderReservedNames.isReserved(path: location.path) else { return }
        try toggle(.remote(host: location.source.id, path: RemoteFolderIndex.normalize(location.path)))
      }
    } catch { errorMessage = error.localizedDescription }
  }
}
