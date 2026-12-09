import Foundation

/// Where a search source reads: files on this Mac, files on a host.
public enum SearchPlace: Hashable, Sendable { case local, host }

/// A source of text for library search, such as documents' text, a PDF's pages or an image's prompt.
public struct SearchTextSourceContribution: Identifiable, Sendable {
    /// The search cache's key for its text.
    public let id: String
    /// Sources are read in this order.
    public let order: Int
    /// Whether it reads this file at all: kind, size, archived, a companion.
    public let reads: @Sendable (ViewerFile) -> Bool
    public let places: Set<SearchPlace>
    /// The read cap per file.
    public let maximumBytes: Int64
    public let maximumCharacters: Int
    /// The file's text; nil when there is nothing to search, such as a locked file.
    public let text: @Sendable (SearchTextInput) async throws -> String?

    public init(id: String, order: Int, reads: @escaping @Sendable (ViewerFile) -> Bool, places: Set<SearchPlace>,
                maximumBytes: Int64, maximumCharacters: Int, text: @escaping @Sendable (SearchTextInput) async throws -> String?) {
        self.id = id; self.order = order; self.reads = reads; self.places = places; self.maximumBytes = maximumBytes
        self.maximumCharacters = maximumCharacters; self.text = text
    }
}

public struct SearchTextInput: Sendable {
    public let file: ViewerFile
    /// A bounded read through the app's file access, checked as the file was listed.
    public let bytes: @Sendable (Int) async throws -> Data
    public init(file: ViewerFile, bytes: @escaping @Sendable (Int) async throws -> Data) { self.file = file; self.bytes = bytes }
}
