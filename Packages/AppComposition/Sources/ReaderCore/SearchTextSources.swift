import Foundation

/// Where a search source reads: files on this Mac, files on a host.
public enum SearchPlace: Hashable, Sendable { case local, host }

/// A file as library search sees it: the file, and what it is to the files beside it.
public struct SearchFile: Hashable, Sendable, Identifiable {
    public let file: ViewerFile
    /// Inside an archive the library keeps: search reads only its name.
    public let isArchived: Bool
    /// A companion of another file, such as a picture's JSON beside it; searched through the file it belongs to.
    public let isCompanion: Bool
    /// The file's own companions, in the order the library lists them.
    public let companions: [ViewerFile]
    /// Differs whenever the file or any of its companions changes size, time or identity, or a companion is added,
    /// removed or renamed.
    public let groupStamp: String

    public init(file: ViewerFile, isArchived: Bool = false, isCompanion: Bool = false, companions: [ViewerFile] = [],
                groupStamp: String? = nil) {
        self.file = file; self.isArchived = isArchived; self.isCompanion = isCompanion; self.companions = companions
        self.groupStamp = groupStamp ?? ([file.stamp] + companions.map(\.stamp)).joined(separator: "|")
    }
    public var id: String { file.id }
}

/// What a source read for one file. Text that could only be read in part is matched but not cached, so it is read
/// again next time.
public struct SearchTextResult: Hashable, Sendable {
    public let text: String
    public let isComplete: Bool
    public init(text: String, isComplete: Bool = true) { self.text = text; self.isComplete = isComplete }
}

/// How a source reaches bytes and text, through the app's own file access: every check that a file is as it was
/// listed, and every read from a host, stays in the app's implementation.
public protocol SearchTextAccess: Sendable {
    /// At most `limit` bytes of `file`, checked against the file as listed. Throws when it changed or was cancelled.
    func bytes(of file: ViewerFile, limit: Int) async throws -> Data
    /// The file read as UTF-8 text the way search reads text, or nil when it is too large, binary or not UTF-8.
    func text(of file: ViewerFile) async throws -> String?
    /// The text of each companion a host gives for `file`, nil for one it could not read; empty on this Mac.
    func hostCompanionText(of file: SearchFile) async -> [String?]
}

/// Reads several files under one borrowing of their folder: one result per file, nil for a failed read. Made once per
/// search, so a source can keep scratch buffers for that search alone.
public typealias SearchTextBatch = @Sendable ([SearchFile]) async throws -> [SearchTextResult?]

/// A source of text for library search, such as documents' text, a PDF's pages or an image's prompt.
public struct SearchTextSourceContribution: Identifiable, Sendable {
    /// The search cache's key for its text: each cached text remembers the source it came from.
    public let id: String
    /// Sources are read in this order.
    public let order: Int
    public let places: Set<SearchPlace>
    /// Whether it reads this file at all: kind, size, archived, a companion.
    public let reads: @Sendable (SearchFile) -> Bool
    /// Differs whenever anything its text comes from has changed; a cached text with another stamp is read again.
    public let stamp: @Sendable (SearchFile) -> String
    /// One file's text; nil when there is nothing to search, such as a locked file.
    public let read: @Sendable (SearchFile, any SearchTextAccess) async throws -> SearchTextResult?
    /// A batch reader for one search, where the source reads several files at once; nil reads one at a time.
    public let batch: (@Sendable (any SearchTextAccess) -> SearchTextBatch)?

    public init(id: String, order: Int, places: Set<SearchPlace>, reads: @escaping @Sendable (SearchFile) -> Bool,
                stamp: @escaping @Sendable (SearchFile) -> String = { $0.file.stamp },
                read: @escaping @Sendable (SearchFile, any SearchTextAccess) async throws -> SearchTextResult?,
                batch: (@Sendable (any SearchTextAccess) -> SearchTextBatch)? = nil) {
        self.id = id; self.order = order; self.places = places; self.reads = reads; self.stamp = stamp
        self.read = read; self.batch = batch
    }
}
