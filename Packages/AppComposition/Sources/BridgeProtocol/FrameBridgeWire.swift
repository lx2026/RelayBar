#if os(macOS)
import Foundation

public struct BridgeSource: Codable, Hashable, Identifiable, Sendable {
  public init(id: String, name: String) { self.id = id; self.name = name }
  public let id: String
  public let name: String
}
public struct BridgeLocation: Codable, Hashable, Identifiable, Sendable {
  public init(id: String, source: BridgeSource, path: String) { self.id = id; self.source = source; self.path = path }
  public let id: String
  public let source: BridgeSource
  public let path: String
}
public struct BridgeEntry: Codable, Hashable, Sendable {
  public init(name: String, path: String, directory: Bool, size: Int64, modified: String, fingerprint: String? = nil) { self.name = name; self.path = path; self.directory = directory; self.size = size; self.modified = modified; self.fingerprint = fingerprint }
  public let name: String
  public let path: String
  public let directory: Bool
  public let size: Int64
  public let modified: String
  public var fingerprint: String? = nil
}
public struct BridgeSearchHit: Codable, Sendable {
  public var entry: BridgeEntry
  public var rank: Int
  public var snippet: String?
  public var line: Int?
}

public struct BridgeSearchResult: Codable, Sendable {
  public var hits: [BridgeSearchHit]
  public var files: Int
  public var folders: Int
  public var matched: Int
  public var notice: String?
}

/// Paths are relative to the granted root. Modification times correspond to files by position.
public struct BridgeNames: Codable, Sendable {
  public let files: [String]
  public let modified: [Double]
  public let folders: [String]
  public let notice: String?
}

public struct BridgeComments: Codable, Sendable {
  /// A nil fingerprint means the file does not exist.
  public var fingerprint: String?
  public var text: String?
  public var unreadable: Bool?
  public var conflict: Bool?
  public init() {}
}

public struct BridgeDeleteTarget: Codable, Equatable, Sendable {
  public init(listingID: UUID, path: String, recordID: UUID? = nil) { self.listingID = listingID; self.path = path; self.recordID = recordID }
  public var listingID: UUID
  public var path: String
  public var recordID: UUID?
}
public struct BridgeDeleteOutcome: Codable, Sendable {
  public init(path: String, error: String? = nil) { self.path = path; self.error = error }
  public var path: String
  public var error: String?
}
/// Marks an error that ends the reader's session, such as RelayBar stopping, as opposed to one about a file.
public enum BridgeSessionFailure: String, Codable, Sendable {
  case unavailable
}
/// The hosts RelayBar knows and the folders it remembers.
public struct BridgeCatalog: Sendable {
  public init(sources: [BridgeSource], removableSources: [String], locations: [BridgeLocation]) {
    self.sources = sources; self.removableSources = removableSources; self.locations = locations
  }
  public var sources: [BridgeSource]
  /// The catalog's hosts that are saved in RelayBar, so the reader can offer Remove Saved Host….
  public var removableSources: [String]
  public var locations: [BridgeLocation]
}
/// One folder as RelayBar listed it. Later calls name the listing to say which entries they mean.
public struct BridgeListing: Sendable {
  public init(id: UUID, entries: [BridgeEntry], libraryID: UUID? = nil, limited: Bool = false) {
    self.id = id; self.entries = entries; self.libraryID = libraryID; self.limited = limited
  }
  public var id: UUID
  public var entries: [BridgeEntry]
  /// Set when the listing opened a library for search and comments.
  public var libraryID: UUID?
  /// The host has no Python 3, so this listing came over SFTP alone. Nothing that needs the helper (host search,
  /// comments, archive, thumbnails) is offered for it, and no library is opened.
  public var limited: Bool
}
/// A library's Archive as RelayBar listed it.
public struct BridgeArchive: Sendable {
  public init(listingID: UUID, records: [BridgeStoredAsset]) { self.listingID = listingID; self.records = records }
  public var listingID: UUID
  public var records: [BridgeStoredAsset]
}
/// A change the helper makes to an asset and its companions.
public enum BridgeChange: String, Sendable {
  case archive, restore
}

/// What RelayBar offers one reader session, as calls in this process. Every call is checked against the hosts
/// RelayBar keeps and the listings it made; a path the reader names must be one RelayBar listed. A call that reaches a
/// host runs as work the session owns: cancelling the caller cancels it, and closing the session cancels all of it. An
/// error whose `sessionFailure` is set means the session is over; any other error is about the request.
@MainActor public protocol RemoteFileHost: AnyObject, Sendable {
  func catalog() async throws -> BridgeCatalog
  /// `recheck` tries the host's helper again even though this session found the host has no Python 3 (Refresh,
  /// Retry). `openLibrary` grants search and comments below `path`.
  func list(sourceID: String, path: String, openLibrary: Bool, recheck: Bool) async throws -> BridgeListing
  func documentStats(sourceID: String, root: String, paths: [String]) async throws -> [BridgeEntry]
  /// Moves a listed file, of at most 100 MiB, into `directory` and returns where it is.
  func fetch(listingID: UUID, name: String, path: String, into directory: URL,
             progress: @escaping @Sendable (Int64) -> Void) async throws -> URL
  func preview(listingID: UUID, name: String, path: String, pixels: Int, fingerprint: String?) async throws -> BridgeAssetResult
  /// Returns the record an archived asset is kept under.
  func change(_ change: BridgeChange, sourceID: String, root: String, listingID: UUID, name: String, path: String,
              recordID: UUID?) async throws -> UUID?
  func archived(sourceID: String, root: String) async throws -> BridgeArchive
  func delete(sourceID: String, root: String, targets: [BridgeDeleteTarget]) async throws -> [BridgeDeleteOutcome]
  /// Puts one regular file into a listed folder. Without `replacing`, a remote item of the same name refuses it with
  /// `FrameBridgeEnvironment.uploadConflict`. `progress` gets the bytes sent and the total.
  func upload(_ file: URL, sourceID: String, folder: String, replacing: Bool,
              progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws
  /// Copies a listed file or folder to `destination`, with no size limit; a folder has no total.
  func download(sourceID: String, path: String, directory: Bool, to destination: URL,
                progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws
  func addHost(name: String, sshHost: String) async throws -> BridgeSource
  func removeHost(sourceID: String) async throws
  /// Records a folder the reader opened, which must have been listed, in RelayBar's one history.
  func recordOpen(sourceID: String, path: String) async throws
  func removeRecent(id: UUID) async throws
  func clearRecents() async throws
  func names(libraryID: UUID) async throws -> BridgeNames
  func search(libraryID: UUID, query: String) async throws -> BridgeSearchResult
  /// Reads a document's comments, or saves `text` when the file is still at `expected` ("none" for no file).
  func comments(libraryID: UUID, document: String, text: String?, expected: String?) async throws -> BridgeComments
  /// Ends the session: its libraries are forgotten and its work stops now.
  func close()
}
public struct BridgeStoredAsset: Codable, Sendable {
  public init(id: UUID, members: [BridgeEntry], originals: [String]) { self.id = id; self.members = members; self.originals = originals }
  public var id: UUID
  public var members: [BridgeEntry]
  public var originals: [String]
}
public struct BridgeAssetInput: Codable, Sendable {
  public var action: String
  public var root: String
  public var members: [BridgeEntry] = []
  public var recordID: UUID?
  public var pixels: Int?
  public var fingerprint: String?
  public var batch: [BridgeAssetInput]?
  public var paths: [String]?
  public var query: String?
  public var document: String?
  public var commentText: String?
  public init(action: String, root: String) { self.action = action; self.root = root }
}
public struct BridgeAssetResult: Codable, Sendable {
  public var names: BridgeNames?
  public var search: BridgeSearchResult?
  public var comments: BridgeComments?
  public var companions: [BridgeCompanionText]?
  public var entries: [BridgeEntry]?
  public var fingerprint: String?
  public var unchanged: Bool?
  public var image: Data?
  public var metadata: [String: String]?
  public var text: [String: String]?
  public var sidecar: String?
  public var records: [BridgeStoredAsset]?
  public var recordID: UUID?
  public var error: String?
  public var resolvedFolder: String?
  public var outcomes: [BridgeDeleteOutcome]?
  public init() {}
}
public struct BridgeError: LocalizedError, Sendable {
  public let message: String
  public let sessionFailure: BridgeSessionFailure?
  public let resolvedFolder: String?
  public init(_ message: String, sessionFailure: BridgeSessionFailure? = nil, resolvedFolder: String? = nil) {
    self.message = message; self.sessionFailure = sessionFailure; self.resolvedFolder = resolvedFolder
  }
  public var errorDescription: String? { message }
}

public struct BridgeCompanionText: Codable, Hashable, Sendable {
  public var name: String
  public var text: String
  public init(name: String, text: String) { self.name = name; self.text = text }
}

/// The limits and checks both sides of a remote request apply.
public enum FrameBridgeEnvironment {
  public static let maximumBatchAssets = 500
  /// The upload refused because a remote item already has the file's name and replacing was not agreed.
  public static let uploadConflict = "A remote item with this name already exists."
  // Slashes are found byte by byte: a slash followed by a combining mark is one Character, and the file system
  // still splits the path there.
  public static func validPath(_ value: String) -> Bool {
    value.hasPrefix("/") && value.utf8.count <= 16_384
      && !value.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
      && !value.utf8.split(separator: UInt8(ascii: "/")).contains(where: { $0.elementsEqual(".".utf8) || $0.elementsEqual("..".utf8) })
  }
  public static func validName(_ value: String) -> Bool {
    !value.isEmpty && value != "." && value != ".." && !value.utf8.contains(UInt8(ascii: "/")) && value.utf8.count <= 4_096
      && !value.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
  }
  public static func validSource(_ source: BridgeSource) -> Bool {
    source.id.count == 64 && source.id.allSatisfy { "0123456789abcdef".contains($0) }
      && !source.name.isEmpty && source.name.utf8.count <= 4_096
  }
}
#endif
