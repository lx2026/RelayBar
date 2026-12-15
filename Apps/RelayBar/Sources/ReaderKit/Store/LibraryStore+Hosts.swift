import AppKit
import RemoteHostContracts
import Foundation
import PreviewSupport
import ReaderCore

extension LibraryStore {

  /// Where the reader stops showing a file at its limit, it offers Export Exact Copy… instead.
  public func exceedsViewingLimit(_ photo: PhotoItem) -> Bool {
    guard photo.remote != nil else { return false }
    // As the viewer that shows the file says: never for an image, a video's own limit, the page's limit now, or the
    // limit in Settings of the kind it is shown as, as a PDF's.
    let viewer = previews.viewer(for: photo), kind = previews.kind(for: photo)
    switch viewer.limits.remoteViewing {
    case .none: return false
    case .fixed(let bytes): return photo.fileSize > bytes
    case .viewer: return photo.fileSize > Int64(documentRenderer.documentLimit)
    case .settings:
      return photo.fileSize > (previews.maximumBytes(kind) ?? viewer.limits.maximumBytes[FileKindID(rawValue: kind)] ?? .max)
    }
  }

  // MARK: Hosts

  /// Add SSH Host, from Add Path…: RelayBar checks and saves the host; the catalog is read again.
  public func addHost(name: String, sshHost: String) async throws -> HostSource {
    let feature = try await previews.connectLibrary()
    let source = try await feature.addHost(name: name, sshHost: sshHost)
    await refreshRemoteLocations()
    return source
  }

  /// Remove Saved Host…, on the start page's host rows.
  public func removeHost(_ source: HostSource) async {
    do {
      let feature = try await previews.connectLibrary()
      try await feature.removeHost(source)
      try updateFolderPins { pins in
        pins.removeAll { pin in
          if case .remote(let host, _) = pin { return host == source.id }
          return false
        }
      }
    } catch { if !isClosing { errorMessage = error.localizedDescription } }
    await refreshRemoteLocations()
  }

  /// Remove from Recents on a remote folder: RelayBar's history loses it, and so do the files the reader
  /// remembers reading there.
  public func removeRemoteRecent(_ location: HostLocation) async {
    do {
      let feature = try await previews.connectLibrary()
      try await feature.removeRecent(location)
      forgetRemoteFiles { $0 == Self.remoteRecentKey(location) }
    } catch { if !isClosing { errorMessage = error.localizedDescription } }
    await refreshRemoteLocations()
  }

  /// Clear Recent Locations: RelayBar's history of remote folders is emptied with the files remembered in them.
  /// Saved hosts and folders on this Mac stay.
  public func clearRemoteRecents() async {
    do {
      let feature = try await previews.connectLibrary()
      let keys = Set(remoteLocations.map(Self.remoteRecentKey))
      try await feature.clearRecents()
      forgetRemoteFiles { keys.contains($0) }
    } catch { if !isClosing { errorMessage = error.localizedDescription } }
    await refreshRemoteLocations()
  }

  /// The key Task 094's recent files use for a remote folder.
  static func remoteRecentKey(_ location: HostLocation) -> String {
    RelayRemoteClient.rootID(location.source.id).uuidString + ":" + RemoteFolderIndex.normalize(location.path)
  }

  private func forgetRemoteFiles(_ matches: (String) -> Bool) {
    let preferences = previews.preferences.store
    guard preferences.isLoaded, preferences.value.recentFiles.keys.contains(where: matches) else { return }
    do { try preferences.update { $0.recentFiles = $0.recentFiles.filter { !matches($0.key) } } }
    catch { errorMessage = error.localizedDescription }
  }
}
