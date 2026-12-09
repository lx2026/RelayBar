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

/// A file a section lists, such as a picture's sidecar; choosing it opens it.
public struct DetailsFileLink: Identifiable, Hashable, Sendable {
    public let file: ViewerFile
    /// The kind chip drawn before its name.
    public let chip: String
    public init(file: ViewerFile, chip: String) { self.file = file; self.chip = chip }
    public var id: String { file.id }
}

/// One part of a section, drawn in order.
public enum DetailsBlock: Hashable, Sendable {
    /// Long text in its own box, such as a prompt, under a small label.
    case text(label: String, value: String)
    /// Label and value pairs in two columns.
    case rows([DetailsRow])
    /// Files to open, each a row with its chip.
    case files([DetailsFileLink])
    /// Rows behind a disclosure, closed at first.
    case disclosure(title: String, rows: [DetailsRow])
}

/// What a section shows for the file on show.
public struct DetailsContent: Hashable, Sendable {
    /// nil: its blocks join the file's identity rows.
    public let title: String?
    public let blocks: [DetailsBlock]
    /// The text its Copy button puts on the pasteboard; nil: the section has no Copy button.
    public let copyText: String?
    public init(title: String?, blocks: [DetailsBlock], copyText: String? = nil) {
        self.title = title; self.blocks = blocks; self.copyText = copyText
    }
    public var isEmpty: Bool {
        blocks.allSatisfy {
            switch $0 {
            case .text(_, let value): value.isEmpty
            case .rows(let rows), .disclosure(_, let rows): rows.isEmpty
            case .files(let files): files.isEmpty
            }
        }
    }
}

/// What the app read of a file's metadata, once for every section: its embedded generation data, its capture, its
/// sidecar's text and the rest.
public struct FileMetadata: Hashable, Sendable {
    public var prompt: String?
    public var negativePrompt: String?
    public var identity: [DetailsRow]
    public var generation: [DetailsRow]
    public var capture: [DetailsRow]
    public var embedded: [DetailsRow]
    /// The text of the file's JSON sidecar, if it has one.
    public var sidecarText: String?
    public init(prompt: String? = nil, negativePrompt: String? = nil, identity: [DetailsRow] = [],
                generation: [DetailsRow] = [], capture: [DetailsRow] = [], embedded: [DetailsRow] = [],
                sidecarText: String? = nil) {
        self.prompt = prompt; self.negativePrompt = negativePrompt; self.identity = identity
        self.generation = generation; self.capture = capture; self.embedded = embedded; self.sidecarText = sidecarText
    }
}

/// What a details section reads: the file, its companions, its bytes through the app's access, and the metadata the
/// app's helper read for it.
public struct DetailsInput: Sendable {
    public let file: ViewerFile
    public let companions: [DetailsFileLink]
    public let access: any ViewerFileAccess
    /// The app's metadata helper, read once for the file on show and shared by every section.
    public let metadata: @Sendable () async -> FileMetadata
    public init(file: ViewerFile, companions: [DetailsFileLink] = [], access: any ViewerFileAccess,
                metadata: @escaping @Sendable () async -> FileMetadata) {
        self.file = file; self.companions = companions; self.access = access; self.metadata = metadata
    }
}

/// A section of the details rail, such as a picture's generation data or its sidecar files.
public struct DetailsSectionContribution: Identifiable, Sendable {
    public let id: String
    public let order: Int
    public let applies: @Sendable (ViewerFile) -> Bool
    /// The section's content, or nil when it has nothing for this file.
    public let content: @Sendable (DetailsInput) async -> DetailsContent?
    public init(id: String, order: Int, applies: @escaping @Sendable (ViewerFile) -> Bool,
                content: @escaping @Sendable (DetailsInput) async -> DetailsContent?) {
        self.id = id; self.order = order; self.applies = applies; self.content = content
    }

    /// A section of label and value rows alone.
    public init(id: String, order: Int, applies: @escaping @Sendable (ViewerFile) -> Bool, title: String?,
                rows: @escaping @Sendable (DetailsInput) async -> [DetailsRow]) {
        self.init(id: id, order: order, applies: applies) { input in
            let found = await rows(input)
            return found.isEmpty ? nil : DetailsContent(title: title, blocks: [.rows(found)])
        }
    }
}
