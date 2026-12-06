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

public struct BridgeRequest: Codable, Equatable, Sendable {
  public var operation: String
  public var sourceID: String?
  public var path: String?
  public var listingID: UUID?
  public var name: String?
  public var jobID: UUID?
  public var root: String?
  public var recordID: UUID?
  public var pixels: Int?
  public var fingerprint: String?
  public var targets: [BridgeDeleteTarget]?
  public var paths: [String]?
  public var openLibrary: Bool?
  public var libraryID: UUID?
  public var query: String?
  public var commentText: String?
  /// Upload and download: the file on this Mac, an absolute path.
  public var localPath: String?
  /// Upload: whether a remote file of the same name may be replaced.
  public var replace: Bool?
  /// Download: whether `path` names a folder.
  public var directory: Bool?
  /// Add SSH Host: the optional name and the host as typed.
  public var hostName: String?
  public var sshHost: String?
  /// List: try the host's helper again even though this session found the host has no Python 3 (Refresh, Retry).
  public var recheck: Bool?
  public init(_ operation: String) { self.operation = operation }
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
public struct BridgeResponse: Codable, Sendable {
  public var error: String?
  public var sessionFailure: BridgeSessionFailure?
  /// A verified directory to retry when an explicitly opened library path contains a symlink.
  public var resolvedFolder: String?
  public var status = "ready"
  public var libraryID: UUID?
  public var sources: [BridgeSource]?
  /// The catalog's hosts that are saved in RelayBar, so the reader can offer Remove Saved Host….
  public var removableSources: [String]?
  public var locations: [BridgeLocation]?
  public var entries: [BridgeEntry]?
  public var listingID: UUID?
  public var jobID: UUID?
  public var cacheRelativePath: String?
  public var completedBytes: Int64?
  public var totalBytes: Int64?
  public var asset: BridgeAssetResult?
  /// List: the host has no Python 3, so this listing came over SFTP alone. Nothing that needs the helper (host
  /// search, comments, archive, thumbnails) is offered for it, and no library is opened.
  public var limited: Bool?
  public init(error: String? = nil, sessionFailure: BridgeSessionFailure? = nil) {
    self.error = error; self.sessionFailure = sessionFailure
  }
  /// An error ends the session only when it says so; a file or helper error leaves it usable.
  public func checked() throws -> BridgeResponse {
    if let error { throw BridgeError(error, sessionFailure: sessionFailure, resolvedFolder: resolvedFolder) }
    return self
  }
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
