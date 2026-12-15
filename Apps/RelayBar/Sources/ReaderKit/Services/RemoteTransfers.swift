import RemoteHostContracts
import Foundation

/// How far an upload or a download has got. A folder's download has no total.
public struct RemoteTransferProgress: Equatable, Sendable {
  public var completed: Int64
  public var total: Int64?
  public init(completed: Int64, total: Int64?) { self.completed = completed; self.total = total }
}

/// Copies between this Mac and a host, with no size limit.
public protocol RemoteTransferring: Sendable {
  /// Puts one regular file into `folder`. Without `replacing`, a remote item of the same name refuses the upload
  /// with `RemoteFileRules.uploadConflict`.
  func upload(_ file: URL, source: HostSource, folder: String, replacing: Bool,
              progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws
  /// Copies the remote file or folder at `path` to `destination`. Nothing is left at `destination`, or beside it,
  /// when the copy is cancelled or fails; a finished copy replaces what was there.
  func download(source: HostSource, path: String, directory: Bool, to destination: URL,
                progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws
}

/// The hosts RelayBar keeps and the history it records.
public protocol RemoteHostServing: Sendable {
  func connectHost(_ target: HostTarget, folder: String?) async throws -> (HostLocation, ScanResult)
  /// Saves a host in RelayBar, which checks it as its own Add SSH Host does.
  func addHost(name: String, sshHost: String) async throws -> HostSource
  func removeHost(_ source: HostSource) async throws
  /// Records a folder the reader opened in RelayBar's one history.
  func recordOpen(source: HostSource, path: String) async
  /// Remove from Recents: takes one folder out of RelayBar's history.
  func removeRecent(_ location: HostLocation) async throws
  /// Clear Recent Locations: empties RelayBar's history of folders; saved hosts stay.
  func clearRecents() async throws
}

extension RelayRemoteClient: RemoteTransferring, RemoteHostServing {
  public func upload(_ file: URL, source: HostSource, folder: String, replacing: Bool,
                     progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
    guard file.isFileURL, RemoteFileRules.validName(file.lastPathComponent),
          RemoteFileRules.validPath(folder) else { throw HostError("Choose one local regular file to upload.") }
    try await transfer(source: source, listed: folder, stale: .staleUpload) { host in
      try await host.upload(file, sourceID: source.id, folder: folder, replacing: replacing) {
        progress(RemoteTransferProgress(completed: $0, total: $1))
      }
    }
  }

  public func download(source: HostSource, path: String, directory: Bool, to destination: URL,
                       progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
    guard destination.isFileURL, RemoteFileRules.validPath(path), path != "/" || directory
    else { throw HostError("Choose a remote file or folder to download.") }
    let parent = (path as NSString).deletingLastPathComponent
    try await transfer(source: source, listed: directory ? path : (parent.isEmpty ? "/" : parent), stale: .staleDownload) { host in
      try await host.download(sourceID: source.id, path: path, directory: directory, to: destination) {
        progress(RemoteTransferProgress(completed: $0, total: $1))
      }
    }
  }

  /// A transfer has no deadline: it reports its bytes until it ends. A folder RelayBar has not yet listed in this
  /// session is listed once first.
  private func transfer(source: HostSource, listed folder: String, stale: HostError.Reason,
                        _ body: @escaping @MainActor @Sendable (RemoteHost) async throws -> Void) async throws {
    if case .failure(let refusal) = try await attempt(bounded: false, body) {
      guard refusal.reason == stale else { throw refusal }
      try Task.checkCancellation()
      let asked = Date()
      listings.record(try await list(source: source, path: folder), source: source.id, path: folder, askedAt: asked)
      try Task.checkCancellation()
      try await call(bounded: false, body)
    }
  }

  /// RelayBar names the saved host by a digest of how it reaches it, so the source is valid by construction.
  public func connectHost(_ target: HostTarget, folder: String?) async throws -> (HostLocation, ScanResult) {
    let (location, listing) = try await call(lane: .listings) { try await $0.connectHost(target, folder: folder) }
    guard RemoteFileRules.validSource(location.source), RemoteFileRules.validPath(location.path) else {
      throw HostError("Invalid host or folder response.")
    }
    return (location, try scan(listing, source: location.source, path: location.path, openLibrary: true))
  }

  public func addHost(name: String, sshHost: String) async throws -> HostSource {
    try await call { try await $0.addHost(name: name, sshHost: sshHost) }
  }

  public func removeHost(_ source: HostSource) async throws {
    try await call { try await $0.removeHost(sourceID: source.id) }
  }

  public func recordOpen(source: HostSource, path: String) async {
    guard RemoteFileRules.validPath(path) else { return }
    try? await call { try await $0.recordOpen(sourceID: source.id, path: path) }
  }

  public func removeRecent(_ location: HostLocation) async throws {
    try await call { try await $0.removeRecent(id: location.id) }
  }

  public func clearRecents() async throws {
    try await call { try await $0.clearRecents() }
  }
}
