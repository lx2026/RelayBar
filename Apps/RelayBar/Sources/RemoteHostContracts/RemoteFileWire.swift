import DocumentReview
import Foundation

public struct HostSource: Codable, Hashable, Identifiable, Sendable {
  public init(id: String, name: String) { self.id = id; self.name = name }
  public let id: String
  public let name: String
}
public struct HostLocation: Codable, Hashable, Identifiable, Sendable {
  public init(id: UUID, source: HostSource, path: String) { self.id = id; self.source = source; self.path = path }
  /// RelayBar's id for a remembered folder; a folder the reader names itself has a new one that RelayBar does not know.
  public let id: UUID
  public let source: HostSource
  public let path: String
}
public struct HostEntry: Codable, Hashable, Sendable {
  public init(name: String, path: String, directory: Bool, size: Int64, modified: String, fingerprint: String? = nil) {
    self.init(name: name, path: path, directory: directory, size: size, modified: modified, date: HostTime.parse(modified), fingerprint: fingerprint)
  }
  /// An entry whose time is already a date: the text shown and the date compared are made together, not parsed back.
  public init(name: String, path: String, directory: Bool, size: Int64, modified: String, date: Date?, fingerprint: String? = nil) {
    self.name = name; self.path = path; self.directory = directory; self.size = size; self.modified = modified
    self.date = date; self.fingerprint = fingerprint
  }
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(name: try container.decode(String.self, forKey: .name), path: try container.decode(String.self, forKey: .path),
              directory: try container.decode(Bool.self, forKey: .directory), size: try container.decode(Int64.self, forKey: .size),
              modified: try container.decode(String.self, forKey: .modified),
              fingerprint: try container.decodeIfPresent(String.self, forKey: .fingerprint))
  }
  private enum CodingKeys: String, CodingKey { case name, path, directory, size, modified, fingerprint }
  public let name: String
  public let path: String
  public let directory: Bool
  public let size: Int64
  /// The host's time as text, shown as it came.
  public let modified: String
  /// The same time as a date, parsed once when the entry was made; nil when the text is not an ISO 8601 time.
  public let date: Date?
  public var fingerprint: String? = nil
}

/// Remote listings give ISO 8601 times, with or without fractional seconds; six-digit fractions are read to the
/// millisecond.
public enum HostTime {
  /// A date as a listing gives it, to the millisecond.
  public static func format(_ date: Date) -> String { fractional.string(from: date) }
  public static func parse(_ text: String) -> Date? {
    if let date = fractional.date(from: text) { return date }
    if let date = whole.date(from: text) { return date }
    guard let dot = text.firstIndex(of: "."), let end = text[dot...].firstIndex(where: { !$0.isNumber && $0 != "." }) else { return nil }
    let digits = text[text.index(after: dot)..<end]
    return fractional.date(from: String(text[..<dot]) + "." + String(digits.prefix(3)) + String(text[end...]))
  }
  private static let fractional: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter
  }()
  private static let whole: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter
  }()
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

/// Every regular file of each folder a search walk reached, companions included, for the search text sources RelayBar's
/// remote realm gives: what they need to decide what to read (each file's name, size, time and inode).
public struct HostSearchFiles: Codable, Sendable {
  public let folders: [HostSearchFolder]
  public let notice: String?
  public init(folders: [HostSearchFolder], notice: String? = nil) { self.folders = folders; self.notice = notice }
}

/// One folder of a search walk: its path relative to the library ("" for the library itself) and its regular files.
public struct HostSearchFolder: Codable, Sendable, Equatable {
  public let folder: String
  public let files: [HostSearchFile]
  public init(folder: String, files: [HostSearchFile]) { self.folder = folder; self.files = files }
  public init(from decoder: any Decoder) throws {
    var row = try decoder.unkeyedContainer()
    folder = try row.decode(String.self); files = try row.decode([HostSearchFile].self)
  }
  public func encode(to encoder: any Encoder) throws {
    var row = encoder.unkeyedContainer()
    try row.encode(folder); try row.encode(files)
  }
}

/// A regular file as the walk saw it: its name, its size, its modification time in nanoseconds and its inode, which
/// a read names so that the host reads it only while it is that file.
public struct HostSearchFile: Codable, Sendable, Hashable {
  public let name: String
  public let size: Int64
  public let modified: Int64
  public let inode: UInt64
  public init(name: String, size: Int64, modified: Int64, inode: UInt64) {
    self.name = name; self.size = size; self.modified = modified; self.inode = inode
  }
  public init(from decoder: any Decoder) throws {
    var row = try decoder.unkeyedContainer()
    name = try row.decode(String.self); size = try row.decode(Int64.self)
    modified = try row.decode(Int64.self); inode = try row.decode(UInt64.self)
  }
  public func encode(to encoder: any Encoder) throws {
    var row = encoder.unkeyedContainer()
    try row.encode(name); try row.encode(size); try row.encode(modified); try row.encode(inode)
  }
}

/// One file a search text source asks the host for: its path and the file the walk saw there.
public struct HostSearchRead: Codable, Sendable, Hashable {
  public let path: String
  public let size: Int64
  public let modified: Int64
  public let inode: UInt64
  public init(path: String, size: Int64, modified: Int64, inode: UInt64) {
    self.path = path; self.size = size; self.modified = modified; self.inode = inode
  }
}

/// The host's answer for one read: the file's bytes, or why it gave none (it changed, could not be read, or is over
/// the read's limit).
public struct HostSearchReadReply: Codable, Sendable, Equatable {
  public let data: Data?
  public let failed: String?
  public init(data: Data? = nil, failed: String? = nil) { self.data = data; self.failed = failed }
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
/// The hosts RelayBar knows and the folders it remembers.
public struct HostCatalog: Sendable {
  public init(sources: [HostSource], removableSources: [String], locations: [HostLocation], opened: [UUID: Date] = [:]) {
    self.sources = sources; self.removableSources = removableSources; self.locations = locations; self.opened = opened
  }
  public var sources: [HostSource]
  /// The catalog's hosts that are saved in RelayBar, so the reader can offer Remove Saved Host….
  public var removableSources: [String]
  public var locations: [HostLocation]
  /// When each of `locations` was last opened, by its id; a folder remembered before RelayBar kept the time has none.
  public var opened: [UUID: Date]
}
/// Keeps a broker snapshot alive for the items and operations that still use its ID.
/// The broker alone owns and validates the entries.
public final class HostListingLease: Hashable, Sendable {
  public init() {}
  public static func == (lhs: HostListingLease, rhs: HostListingLease) -> Bool { lhs === rhs }
  public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

/// One folder as RelayBar listed it. Later calls name the listing to say which entries they mean.
public struct HostListing: Sendable {
  /// The broker checks this before saving a new host. The reader checks every listing it receives.
  public func validateEntries(in expectedParent: String) throws {
    guard Set(entries.map(\.name)).count == entries.count,
          entries.allSatisfy({ RemoteFileRules.validName($0.name) && $0.size >= 0
            && $0.path == (expectedParent == "/" ? "/" : expectedParent + "/") + $0.name }) else {
      throw HostError("The remote listing contains invalid or ambiguous paths.")
    }
  }

  public let lease = HostListingLease()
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
  public let lease = HostListingLease()
  public init(listingID: UUID, records: [HostStoredAsset]) { self.listingID = listingID; self.records = records }
  public var listingID: UUID
  public var records: [HostStoredAsset]
}
/// A change the helper makes to an asset and its companions.
public enum HostChange: String, Sendable {
  case archive, restore
}

public struct HostStoredAsset: Codable, Sendable {
  public init(id: UUID, members: [HostEntry], originals: [String]) { self.id = id; self.members = members; self.originals = originals }
  public var id: UUID
  public var members: [HostEntry]
  public var originals: [String]
}
/// A picture of a media file the host made, with what the helper read beside it. `unchanged` says the picture the
/// caller named by `fingerprint` still stands, and then there are no bytes.
public struct HostPreview: Codable, Sendable {
  public var fingerprint: String?
  public var unchanged: Bool?
  public var image: Data?
  public var metadata: [String: String]?
  public var text: [String: String]?
  public var sidecar: String?
  public init(fingerprint: String? = nil, unchanged: Bool? = nil, image: Data? = nil, metadata: [String: String]? = nil,
              text: [String: String]? = nil, sidecar: String? = nil) {
    self.fingerprint = fingerprint; self.unchanged = unchanged; self.image = image; self.metadata = metadata
    self.text = text; self.sidecar = sidecar
  }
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
    /// The session is over, as when RelayBar is closing; the error is not about the file asked for.
    case ended
    /// The call was cancelled: its caller went, or its session ended while it ran. The reader treats it as its own
    /// cancellation, never as a failure to show.
    case cancelled
  }
  public let message: String
  /// What RelayBar says when it ends the reader's session, as when it is closing.
  public static let closing = "RelayBar is closing."
  public let reason: Reason?
  public let resolvedFolder: String?
  public init(_ message: String, reason: Reason? = nil, resolvedFolder: String? = nil) {
    self.message = message; self.reason = reason; self.resolvedFolder = resolvedFolder
  }
  public var errorDescription: String? { message }

  /// What RelayBar lets across the seam for any error of its own: a refusal of its own as it is, a cancellation as
  /// `cancelled`, and anything else (a file service's, the file system's) with the words a person read before.
  public init(wrapping error: any Error) {
    switch error {
    case let refusal as HostError: self = refusal
    case is CancellationError: self.init("The remote call was cancelled.", reason: .cancelled)
    default: self.init(error.localizedDescription)
    }
  }

  /// Runs `body` and lets only a `HostError` out of it, wrapping any other error.
  public static func across<Value>(isolation: isolated (any Actor)? = #isolation,
                                   _ body: () async throws -> Value) async throws(HostError) -> Value {
    do { return try await body() } catch { throw HostError(wrapping: error) }
  }

  /// `across` for a call that does not wait.
  public static func acrossNow<Value>(_ body: () throws -> Value) throws(HostError) -> Value {
    do { return try body() } catch { throw HostError(wrapping: error) }
  }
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
  // still splits the path there. That holds for the leading slash too, before a name at the host root. The rules are
  // the shared `isValidRemotePath` and `isValidRemoteName`, which the mobile app checks its host's paths by too.
  public static let validPath: @Sendable (String) -> Bool = { $0.isValidRemotePath }
  public static let validName: @Sendable (String) -> Bool = { $0.isValidRemoteName }
  public static func validSource(_ source: HostSource) -> Bool {
    source.id.count == 64 && source.id.allSatisfy { "0123456789abcdef".contains($0) }
      && !source.name.isEmpty && source.name.utf8.count <= 4_096
  }
}
