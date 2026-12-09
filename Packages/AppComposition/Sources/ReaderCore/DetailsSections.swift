import Foundation

/// One row of a file's details: a label and its value.
public struct DetailsRow: Identifiable, Hashable, Sendable {
    public var id: String { label }
    public let label: String
    public let value: String
    public let selectable: Bool
    public init(label: String, value: String, selectable: Bool = true) {
        self.label = label; self.value = value; self.selectable = selectable
    }
}

/// What a details section reads: the file, and its bytes through the app's access when it needs them.
public struct DetailsInput: Sendable {
    public let file: ViewerFile
    public let access: any ViewerFileAccess
    public init(file: ViewerFile, access: any ViewerFileAccess) { self.file = file; self.access = access }
}

/// A section of the details rail, such as a picture's generation data or its capture.
public struct DetailsSectionContribution: Identifiable, Sendable {
    public let id: String
    public let order: Int
    public let applies: @Sendable (ViewerFile) -> Bool
    /// nil: its rows join the file's identity rows.
    public let title: String?
    public let rows: @Sendable (DetailsInput) async -> [DetailsRow]
    public init(id: String, order: Int, applies: @escaping @Sendable (ViewerFile) -> Bool, title: String?,
                rows: @escaping @Sendable (DetailsInput) async -> [DetailsRow]) {
        self.id = id; self.order = order; self.applies = applies; self.title = title; self.rows = rows
    }
}
