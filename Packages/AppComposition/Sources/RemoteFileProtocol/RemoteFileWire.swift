#if os(macOS)
import Foundation

public struct HostSource: Codable, Hashable, Identifiable, Sendable {
  public init(id: String, name: String) { self.id = id; self.name = name }
  public let id: String
  public let name: String
}
public struct HostLocation: Codable, Hashable, Identifiable, Sendable {
  public init(id: String, source: HostSource, path: String) { self.id = id; self.source = source; self.path = path }
  public let id: String
  public let source: HostSource
  public let path: String
}
public struct HostEntry: Codable, Hashable, Sendable {
  public init(name: String, path: String, directory: Bool, size: Int64, modified: String, fingerprint: String? = nil) { self.name = name; self.path = path; self.directory = directory; self.size = size; self.modified = modified; self.fingerprint = fingerprint }
  public let name: String
  public let path: String
  public let directory: Bool
  public let size: Int64
  public let modified: String
  public var fingerprint: String? = nil
}
public struct HostSearchHit: Codable, Sendable {
  public var entry: HostEntry
  public var rank: Int
  public var snippet: String?
  public var line: Int?
}

public struct HostSearchResult: Codable, Sendable {
  public var hits: [HostSearchHit]
  public var files: Int
  public var folders: Int
  public var matched: Int
  public var notice: String?
}

/// Paths are relative to the granted root. Modification times correspond to files by position.
public struct HostNames: Codable, Sendable {
  public let files: [String]
  public let modified: [Double]
  public let folders: [String]
  public let notice: String?
}

public struct HostComments: Codable, Sendable {
  /// A nil fingerprint means the file does not exist.
  public var fingerprint: String?
  public var text: String?
  public var unreadable: Bool?
  public var conflict: Bool?
  public init() {}
}

public struct HostDeleteTarget: Codable, Equatable, Sendable {
  public init(listingID: UUID, path: String, recordID: UUID? = nil) { self.listingID = listingID; self.path = path; self.recordID = recordID }
  public var listingID: UUID
  public var path: String
  public var recordID: UUID?
}
public struct HostDeleteOutcome: Codable, Sendable {
  public init(path: String, error: String? = nil) { self.path = path; self.error = error }
  public var path: String
  public var error: String?
}
/// Marks an error that ends the reader's session, such as RelayBar stopping, as opposed to one about a file.
public enum HostSessionFailure: String, Codable, Sendable {
  case unavailable
}
/// The hosts RelayBar knows and the folders it remembers.
public struct HostCatalog: Sendable {
  public init(sources: [HostSource], removableSources: [String], locations: [HostLocation], opened: [String: Date] = [:]) {
    self.sources = sources; self.removableSources = removableSources; self.locations = locations; self.opened = opened
  }
  public var sources: [HostSource]
  /// The catalog's hosts that are saved in RelayBar, so the reader can offer Remove Saved Host….
  public var removableSources: [String]
  public var locations: [HostLocation]
  /// When each of `locations` was last opened, by its id; a folder remembered before RelayBar kept the time has none.
  public var opened: [String: Date]
}
/// One folder as RelayBar listed it. Later calls name the listing to say which entries they mean.
public struct HostListing: Sendable {
  public init(id: UUID, entries: [HostEntry], libraryID: UUID? = nil, limited: Bool = false) {
    self.id = id; self.entries = entries; self.libraryID = libraryID; self.limited = limited
  }
  public var id: UUID
  public var entries: [HostEntry]
  /// Set when the listing opened a library for search and comments.
  public var libraryID: UUID?
  /// The host has no Python 3, so this listing came over SFTP alone. Nothing that needs the helper (host search,
  /// comments, archive, thumbnails) is offered for it, and no library is opened.
  public var limited: Bool
}
/// A library's Archive as RelayBar listed it.
public struct HostArchive: Sendable {
  public init(listingID: UUID, records: [HostStoredAsset]) { self.listingID = listingID; self.records = records }
  public var listingID: UUID
  public var records: [HostStoredAsset]
}
/// A change the helper makes to an asset and its companions.
public enum HostChange: String, Sendable {
  case archive, restore
}

/// What RelayBar offers one reader session, as calls in this process. Every call is checked against the hosts
/// RelayBar keeps and the listings it made; a path the reader names must be one RelayBar listed. A call that reaches a
/// host runs as work the session owns: cancelling the caller cancels it, and closing the session cancels all of it. An
/// error whose `sessionFailure` is set means the session is over; any other error is about the request.
@MainActor public protocol RemoteFileHost: AnyObject, Sendable {
  func catalog() async throws -> HostCatalog
  /// The login's home folder on a saved host, as an absolute path. It lists nothing and opens no library.
  func home(sourceID: String) async throws -> String
  /// `recheck` tries the host's helper again even though this session found the host has no Python 3 (Refresh,
  /// Retry). `openLibrary` grants search and comments below `path`.
  func list(sourceID: String, path: String, openLibrary: Bool, recheck: Bool) async throws -> HostListing
  func documentStats(sourceID: String, root: String, paths: [String]) async throws -> [HostEntry]
  /// Moves a listed file, of at most 100 MiB, into `directory` and returns where it is.
  func fetch(listingID: UUID, name: String, path: String, into directory: URL,
             progress: @escaping @Sendable (Int64) -> Void) async throws -> URL
  func preview(listingID: UUID, name: String, path: String, pixels: Int, fingerprint: String?) async throws -> HostAssetResult
  /// Returns the record an archived asset is kept under.
  func change(_ change: HostChange, sourceID: String, root: String, listingID: UUID, name: String, path: String,
              recordID: UUID?) async throws -> UUID?
  func archived(sourceID: String, root: String) async throws -> HostArchive
  func delete(sourceID: String, root: String, targets: [HostDeleteTarget]) async throws -> [HostDeleteOutcome]
  /// Puts one regular file into a listed folder. Without `replacing`, a remote item of the same name refuses it with
  /// `RemoteFileRules.uploadConflict`. `progress` gets the bytes sent and the total.
  func upload(_ file: URL, sourceID: String, folder: String, replacing: Bool,
              progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws
  /// Copies a listed file or folder to `destination`, with no size limit; a folder has no total.
  func download(sourceID: String, path: String, directory: Bool, to destination: URL,
                progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws
  func addHost(name: String, sshHost: String) async throws -> HostSource
  func removeHost(sourceID: String) async throws
  /// Records a folder the reader opened, which must have been listed, in RelayBar's one history.
  func recordOpen(sourceID: String, path: String) async throws
  func removeRecent(id: UUID) async throws
  func clearRecents() async throws
  func names(libraryID: UUID) async throws -> HostNames
  func search(libraryID: UUID, query: String) async throws -> HostSearchResult
  /// Reads a document's comments, or saves `text` when the file is still at `expected` ("none" for no file).
  func comments(libraryID: UUID, document: String, text: String?, expected: String?) async throws -> HostComments
  /// Ends the session: its libraries are forgotten and its work stops now.
  func close()
}
public struct HostStoredAsset: Codable, Sendable {
  public init(id: UUID, members: [HostEntry], originals: [String]) { self.id = id; self.members = members; self.originals = originals }
  public var id: UUID
  public var members: [HostEntry]
  public var originals: [String]
}
public struct HostAssetInput: Codable, Sendable {
  public var action: String
  public var root: String
  public var members: [HostEntry] = []
  public var recordID: UUID?
  public var pixels: Int?
  public var fingerprint: String?
  public var batch: [HostAssetInput]?
  public var paths: [String]?
  public var query: String?
  public var document: String?
  public var commentText: String?
  public init(action: String, root: String) { self.action = action; self.root = root }
}
public struct HostAssetResult: Codable, Sendable {
  public var names: HostNames?
  public var search: HostSearchResult?
  public var comments: HostComments?
  public var companions: [HostCompanionText]?
  public var entries: [HostEntry]?
  public var fingerprint: String?
  public var unchanged: Bool?
  public var image: Data?
  public var metadata: [String: String]?
  public var text: [String: String]?
  public var sidecar: String?
  public var records: [HostStoredAsset]?
  public var recordID: UUID?
  public var error: String?
  public var resolvedFolder: String?
  public var outcomes: [HostDeleteOutcome]?
  public init() {}
}
public struct HostError: LocalizedError, Sendable {
  /// Why RelayBar refused a call, for the refusals the reader answers with a retry or a question. The reader decides by
  /// this, never by `message`, which is only what a person reads.
  public enum Reason: Sendable {
    /// The listing a delete named is gone: the whole request was refused before anything was deleted.
    case staleDelete
    /// The listing a fetch, preview, archive or download named is gone.
    case staleDownload
    /// The folder an upload names has not been listed lately.
    case staleUpload
    /// A remote item already has the uploaded file's name and replacing was not agreed.
    case uploadConflict
    /// RelayBar is running all the work it takes at once.
    case busy
  }
  public let message: String
  public let reason: Reason?
  public let sessionFailure: HostSessionFailure?
  public let resolvedFolder: String?
  public init(_ message: String, reason: Reason? = nil, sessionFailure: HostSessionFailure? = nil, resolvedFolder: String? = nil) {
    self.message = message; self.reason = reason; self.sessionFailure = sessionFailure; self.resolvedFolder = resolvedFolder
  }
  public var errorDescription: String? { message }
}

public struct HostCompanionText: Codable, Hashable, Sendable {
  public var name: String
  public var text: String
  public init(name: String, text: String) { self.name = name; self.text = text }
}

/// The limits and checks both sides of a remote request apply.
public enum RemoteFileRules {
  public static let maximumBatchAssets = 500
  /// The upload refused because a remote item already has the file's name and replacing was not agreed.
  public static let uploadConflict = "A remote item with this name already exists."
  // Slashes are found byte by byte: a slash followed by a combining mark is one Character, and the file system
  // still splits the path there. That holds for the leading slash too, before a name at the host root.
  public static func validPath(_ value: String) -> Bool {
    value.utf8.first == UInt8(ascii: "/") && value.utf8.count <= 16_384
      && !value.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
      && !value.utf8.split(separator: UInt8(ascii: "/")).contains(where: { $0.elementsEqual(".".utf8) || $0.elementsEqual("..".utf8) })
  }
  public static func validName(_ value: String) -> Bool {
    !value.isEmpty && value != "." && value != ".." && !value.utf8.contains(UInt8(ascii: "/")) && value.utf8.count <= 4_096
      && !value.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
  }
  public static func validSource(_ source: HostSource) -> Bool {
    source.id.count == 64 && source.id.allSatisfy { "0123456789abcdef".contains($0) }
      && !source.name.isEmpty && source.name.utf8.count <= 4_096
  }
}
#endif
