import Foundation
import PreviewSupport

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
    /// The file's extension, lowercased, as `NSString.pathExtension` reads it: worked out once, for the sources asked
    /// about the file.
    public let fileExtension: String

    public init(file: ViewerFile, isArchived: Bool = false, isCompanion: Bool = false, companions: [ViewerFile] = [],
                groupStamp: String? = nil, fileExtension: String? = nil) {
        self.file = file; self.isArchived = isArchived; self.isCompanion = isCompanion; self.companions = companions
        self.groupStamp = groupStamp
            ?? (companions.isEmpty ? file.stamp : ([file.stamp] + companions.map(\.stamp)).joined(separator: "|"))
        self.fileExtension = fileExtension ?? Self.lowercasedExtension(file.name)
    }

    /// A name's extension, lowercased, as `NSString.pathExtension` gives it for a file's name. An extension of ASCII
    /// letters and digits after a stem that is not only dots, as nearly every name has, is taken without asking
    /// `NSString`; any other name is asked of it, which turns down, for one, an extension with a space.
    public static func lowercasedExtension(_ name: String) -> String {
        let bytes = name.utf8
        if let dot = bytes.lastIndex(of: 46), bytes[..<dot].contains(where: { $0 != 46 }) {
            let ext = bytes[bytes.index(after: dot)...]
            if !ext.isEmpty, ext.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }) {
                return ext.contains(where: { (65...90).contains($0) }) ? String(decoding: ext, as: UTF8.self).lowercased()
                    : String(decoding: ext, as: UTF8.self)
            }
        }
        return (name as NSString).pathExtension.lowercased()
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
    /// The bytes are the caller's own: a document made from them may outlive the read.
    func bytes(of file: ViewerFile, limit: Int) async throws -> Data
    /// The same bytes, lent from a buffer the search keeps for its reads, for a source that is done with them before
    /// its read returns: nothing made from them may keep them. An access that keeps no such buffer gives `bytes`.
    func lentBytes(of file: ViewerFile, limit: Int) async throws -> Data
    /// The file read as UTF-8 text the way search reads text, or nil when it is too large, binary or not UTF-8.
    func text(of file: ViewerFile) async throws -> String?
    /// The bytes of `companion`, one of the companions a host gives for `file`, checked as any file is. Throws when it
    /// could not be read.
    func companionBytes(_ companion: ViewerFile, of file: SearchFile) async throws -> Data
}

extension SearchTextAccess {
    public func lentBytes(of file: ViewerFile, limit: Int) async throws -> Data { try await bytes(of: file, limit: limit) }
}

/// Reads several files under one borrowing of their folder: one result per file, nil for a failed read. Made once per
/// search, so a source can keep scratch buffers for that search alone.
public typealias SearchTextBatch = @Sendable ([SearchFile]) async throws -> [SearchTextResult?]

/// The files a search source can ever read, by their extension or their kind. A search asks a source's `reads` only
/// about the files its filter admits, so a place of many files need not make a search file for every one; a filter
/// must admit every file `reads` accepts.
public struct SearchFileFilter: Sendable, Equatable {
    /// Lowercased, without the dot; nil admits every extension.
    public let extensions: Set<String>?
    /// Nil admits every kind.
    public let kinds: Set<FileKindID>?

    public init(extensions: Set<String>? = nil, kinds: Set<FileKindID>? = nil) {
        self.extensions = extensions; self.kinds = kinds
    }

    /// Every file: what a source that names no filter is asked about.
    public static let every = SearchFileFilter()
    public static func extensions(_ extensions: Set<String>) -> SearchFileFilter { .init(extensions: extensions) }
    public static func kinds(_ kinds: Set<FileKindID>) -> SearchFileFilter { .init(kinds: kinds) }

    public func admits(fileExtension: String, kind: FileKindID) -> Bool {
        (extensions?.contains(fileExtension) ?? true) && (kinds?.contains(kind) ?? true)
    }
    public func admits(_ file: SearchFile) -> Bool { admits(fileExtension: file.fileExtension, kind: file.file.kind) }
}

/// A source of text for library search, such as documents' text, a PDF's pages or an image's prompt.
public struct SearchTextSourceContribution: Identifiable, Sendable {
    /// The search cache's key for its text: each cached text remembers the source it came from.
    public let id: String
    /// Sources are read in this order.
    public let order: Int
    /// Whether it reads this file at all: kind, size, archived, a companion.
    public let reads: @Sendable (SearchFile) -> Bool
    /// The files `reads` can ever accept; a search asks it about no other file.
    public let asks: SearchFileFilter
    /// Whether a read of a file it reads can give any text. A search spends no read, and no part of a budget, on a file
    /// that can give none; its text is empty. Every file it reads, unless the source says otherwise.
    public let givesText: @Sendable (SearchFile) -> Bool
    /// Differs whenever anything its text comes from has changed; a cached text with another stamp is read again.
    public let stamp: @Sendable (SearchFile) -> String
    /// The bytes a read of this file fetches, for a search that keeps a budget of bytes read (mobile's File Search, whose
    /// reads cross the network): the file's size unless the source reads other files instead, as Prompt Search on a
    /// host reads an image's companions and not the image.
    public let cost: @Sendable (SearchFile) -> Int64
    /// The files a read of this file fetches, whose sizes make up its cost: the file itself unless the source reads
    /// other files instead. A file two sources fetch in one pass is read once and counted once in the budgets.
    public let fetches: @Sendable (SearchFile) -> [ViewerFile]
    /// One file's text; nil when there is nothing to search, such as a locked file.
    public let read: @Sendable (SearchFile, any SearchTextAccess) async throws -> SearchTextResult?
    /// A batch reader for one search, where the source reads several files at once; nil reads one at a time.
    public let batch: (@Sendable (any SearchTextAccess) -> SearchTextBatch)?

    public init(id: String, order: Int, reads: @escaping @Sendable (SearchFile) -> Bool, asks: SearchFileFilter = .every,
                givesText: @escaping @Sendable (SearchFile) -> Bool = { _ in true },
                stamp: @escaping @Sendable (SearchFile) -> String = { $0.file.stamp },
                cost: @escaping @Sendable (SearchFile) -> Int64 = { $0.file.size },
                fetches: @escaping @Sendable (SearchFile) -> [ViewerFile] = { [$0.file] },
                read: @escaping @Sendable (SearchFile, any SearchTextAccess) async throws -> SearchTextResult?,
                batch: (@Sendable (any SearchTextAccess) -> SearchTextBatch)? = nil) {
        self.id = id; self.order = order; self.reads = reads; self.asks = asks; self.givesText = givesText; self.stamp = stamp; self.cost = cost
        self.fetches = fetches; self.read = read; self.batch = batch
    }

    /// Whether this source reads `file`: asked only of a file its filter admits, in both apps alike.
    public func isAsked(_ file: SearchFile) -> Bool { asks.admits(file) && reads(file) }
}

/// Both indexes read the same document formats and size. The Mac indexes companions via their owners.
public enum DocumentTextSource {
    public static let asks = SearchFileFilter.extensions(SearchTextMatch.extensions)

    public static func reads(_ file: SearchFile, onHost: Bool) -> Bool {
        file.file.isOnHost == onHost && !file.isArchived && (onHost || !file.isCompanion)
            && file.file.size <= Int64(PreviewLimits.companionBytes) && asks.admits(file)
    }

    public static func text(_ file: SearchFile, using access: any SearchTextAccess) async throws -> SearchTextResult? {
        try await access.text(of: file.file).map { SearchTextResult(text: $0) }
    }
}
