import Composition
import Foundation

// What the reader asks of RelayBar's remote files, in one contract the reader owns and RelayBar implements.
// Every call is checked by RelayBar against the hosts it keeps and the listings it made; a path the reader names must
// be one RelayBar listed. A call that reaches a host is work of the session that answers it: cancelling the caller
// cancels it, and the session ending cancels all of it. Every contract throws only `HostError`, so the reader matches
// on the reason it is given and never casts: an error whose reason is `ended` means the session is over, `cancelled`
// that the call was cancelled, and any other error is about the request.

/// An explicit choice of a catalog entry preserves its connection arguments. A typed address supplies no arguments.
public enum HostTarget: Sendable, Equatable {
  case known(HostSource)
  case address(String, name: String)
}

/// The hosts RelayBar knows, the folders it remembers, and changes to both; folders and the files in them; pictures of
/// listed media made on the host; Archive, Restore and Delete; copies between this Mac and a host; and search and
/// comments in a library a listing opened.
@MainActor public protocol RemoteFilesServing: AnyObject, Sendable {
  func catalog() async throws(HostError) -> HostCatalog
  /// List home or a chosen folder before saving a new address. Return the listing the reader will display.
  func connectHost(_ target: HostTarget, folder: String?) async throws(HostError) -> (HostLocation, HostListing)
  /// Add SSH Host, with the checks of RelayBar's own.
  func addHost(name: String, sshHost: String) async throws(HostError) -> HostSource
  func removeHost(sourceID: String) async throws(HostError)
  /// Records a folder the reader opened, which must have been listed, in RelayBar's one history.
  func recordOpen(sourceID: String, path: String) async throws(HostError)
  func removeRecent(id: UUID) async throws(HostError)
  func clearRecents() async throws(HostError)
  /// The login's home folder on a saved host, as an absolute path. It lists nothing and opens no library.
  func home(sourceID: String) async throws(HostError) -> String
  /// `recheck` tries the host's helper again even though this session found the host has no Python 3 (Refresh,
  /// Retry). `openLibrary` grants search and comments below `path`.
  func list(sourceID: String, path: String, openLibrary: Bool, recheck: Bool) async throws(HostError) -> HostListing
  func documentStats(sourceID: String, root: String, paths: [String]) async throws(HostError) -> [HostEntry]
  func preview(listingID: UUID, name: String, path: String, pixels: Int, fingerprint: String?) async throws(HostError) -> HostPreview
  /// Returns the record an archived asset is kept under.
  func change(_ change: HostChange, sourceID: String, root: String, listingID: UUID, name: String, path: String,
              recordID: UUID?) async throws(HostError) -> UUID?
  func archived(sourceID: String, root: String) async throws(HostError) -> HostArchive
  func delete(sourceID: String, root: String, targets: [HostDeleteTarget]) async throws(HostError) -> [HostDeleteOutcome]
  /// Moves a listed file, within the reader's limit for originals, into `directory` and returns where it is.
  func fetch(listingID: UUID, name: String, path: String, into directory: URL,
             progress: @escaping @Sendable (Int64) -> Void) async throws(HostError) -> URL
  /// Puts one regular file into a listed folder. Without `replacing`, a remote item of the same name refuses it with
  /// the reason `uploadConflict`. `progress` gets the bytes sent and the total.
  func upload(_ file: URL, sourceID: String, folder: String, replacing: Bool,
              progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws(HostError)
  /// Copies a listed file or folder to `destination`, with no size limit; a folder has no total.
  func download(sourceID: String, path: String, directory: Bool, to destination: URL,
                progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws(HostError)
  func names(libraryID: UUID) async throws(HostError) -> HostNames
  func search(libraryID: UUID, query: String) async throws(HostError) -> HostSearchResult
  /// Every regular file the library's search walk reaches, each folder's companions included, for the search text
  /// sources the reader runs on this Mac.
  func searchFiles(libraryID: UUID) async throws(HostError) -> HostSearchFiles
  /// The bytes of files inside the library a search text source reads, each only while it is the file the walk saw;
  /// at most 64 files, 2 MiB each and 4 MiB in all.
  func searchRead(libraryID: UUID, reads: [HostSearchRead]) async throws(HostError) -> [HostSearchReadReply]
  /// Reads a document's comments, or saves `text` when the file is still at `expected` ("none" for no file).
  func comments(libraryID: UUID, document: String, text: String?, expected: String?) async throws(HostError) -> HostComments
}

/// The key RelayBar offers its contract by, and the reader needs it by: present while one session with RelayBar's
/// remote files is.
public enum RemoteHostServices {
  public enum Host: ServiceKey { public typealias Value = any RemoteFilesServing }
}

/// One session's contract, as the reader's client holds it.
public typealias RemoteHost = any RemoteFilesServing
