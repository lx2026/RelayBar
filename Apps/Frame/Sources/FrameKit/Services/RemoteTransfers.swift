import BridgeProtocol
import Foundation

/// How far an upload or a download has got. A folder's download has no total.
public struct RemoteTransferProgress: Equatable, Sendable {
  public var completed: Int64
  public var total: Int64?
  public init(completed: Int64, total: Int64?) { self.completed = completed; self.total = total }
}

/// Copies between this Mac and a host, with no size limit. A session that cannot transfer does not conform.
public protocol RemoteTransferServing: Sendable {
  /// Puts one regular file into `folder`. Without `replacing`, a remote item of the same name refuses the upload
  /// with `FrameBridgeEnvironment.uploadConflict`.
  func upload(_ file: URL, source: BridgeSource, folder: String, replacing: Bool,
              progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws
  /// Copies the remote file or folder at `path` to `destination`. Nothing is left at `destination`, or beside it,
  /// when the copy is cancelled or fails; a finished copy replaces what was there.
  func download(source: BridgeSource, path: String, directory: Bool, to destination: URL,
                progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws
}

/// The hosts RelayBar keeps and the history it records. A session without them does not conform.
public protocol RemoteHostServing: Sendable {
  /// Saves a host in RelayBar, which checks it as its own Add SSH Host does.
  func addHost(name: String, sshHost: String) async throws -> BridgeSource
  func removeHost(_ source: BridgeSource) async throws
  /// Records a folder the reader opened in RelayBar's one history.
  func recordOpen(source: BridgeSource, path: String) async
  /// Remove from Recents: takes one folder out of RelayBar's history.
  func removeRecent(_ location: BridgeLocation) async throws
  /// Clear Recent Locations: empties RelayBar's history of folders; saved hosts stay.
  func clearRecents() async throws
}

extension RelayRemoteClient: RemoteTransferServing, RemoteHostServing {
  static let staleUpload = "Refresh this remote folder before uploading."
  static let staleDownload = "Refresh this remote folder before downloading."

  public func upload(_ file: URL, source: BridgeSource, folder: String, replacing: Bool,
                     progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
    guard file.isFileURL, FrameBridgeEnvironment.validName(file.lastPathComponent), FrameBridgeEnvironment.validSource(source),
          FrameBridgeEnvironment.validPath(folder) else { throw BridgeError("Choose one local regular file to upload.") }
    var request = BridgeRequest("upload")
    request.sourceID = source.id; request.path = folder; request.localPath = file.path; request.replace = replacing
    try await transfer(request, source: source, listed: folder, stale: Self.staleUpload, progress: progress)
  }

  public func download(source: BridgeSource, path: String, directory: Bool, to destination: URL,
                       progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
    guard destination.isFileURL, FrameBridgeEnvironment.validSource(source), FrameBridgeEnvironment.validPath(path), path != "/" || directory
    else { throw BridgeError("Choose a remote file or folder to download.") }
    var request = BridgeRequest("download")
    request.sourceID = source.id; request.path = path; request.directory = directory; request.localPath = destination.path
    let parent = (path as NSString).deletingLastPathComponent
    try await transfer(request, source: source, listed: directory ? path : (parent.isEmpty ? "/" : parent),
                       stale: Self.staleDownload, progress: progress)
  }

  /// A transfer has no deadline: it reports its bytes until it ends. A listing RelayBar has forgotten is made again
  /// once, as a fetch does.
  private func transfer(_ request: BridgeRequest, source: BridgeSource, listed folder: String, stale: String,
                        progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
    let bytes: @Sendable (Int64, Int64?) -> Void = { progress(RemoteTransferProgress(completed: $0, total: $1)) }
    let response: BridgeResponse
    do { response = try await operation(request, deadline: nil, bytes: bytes) }
    catch let error as BridgeError where error.message == stale {
      try Task.checkCancellation()
      _ = try await list(source: source, path: folder)
      try Task.checkCancellation()
      response = try await operation(request, deadline: nil, bytes: bytes)
    }
    release(response.jobID)
    if let done = response.completedBytes { progress(RemoteTransferProgress(completed: done, total: response.totalBytes)) }
  }

  public func addHost(name: String, sshHost: String) async throws -> BridgeSource {
    var request = BridgeRequest("addHost")
    request.hostName = name; request.sshHost = sshHost
    let response = try await operation(request)
    guard let source = response.sources?.first, FrameBridgeEnvironment.validSource(source) else {
      throw BridgeError("Invalid remote location catalog.")
    }
    return source
  }

  public func removeHost(_ source: BridgeSource) async throws {
    var request = BridgeRequest("removeHost")
    request.sourceID = source.id
    _ = try await operation(request)
  }

  public func recordOpen(source: BridgeSource, path: String) async {
    guard FrameBridgeEnvironment.validPath(path) else { return }
    var request = BridgeRequest("recordOpen")
    request.sourceID = source.id; request.path = path
    _ = try? await operation(request)
  }

  public func removeRecent(_ location: BridgeLocation) async throws {
    guard let id = UUID(uuidString: location.id) else { throw BridgeError("Invalid remote location catalog.") }
    var request = BridgeRequest("removeRecent")
    request.recordID = id
    _ = try await operation(request)
  }

  public func clearRecents() async throws {
    _ = try await operation(BridgeRequest("clearRecents"))
  }
}
