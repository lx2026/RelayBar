import Foundation
import PreviewSupport

/// What a file is: decided from its name once, at listing, by the kinds the mounted extensions declare. An open
/// identifier in place of the closed lists the two apps had (`PhotoFormat` on the Mac, `Format` on mobile).
public struct FileKindID: RawRepresentable, Hashable, Codable, Sendable, ExpressibleByStringLiteral,
    CustomStringConvertible {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public var description: String { rawValue }

    /// The fallback every catalog has: a file nothing else claims.
    public static let file: FileKindID = "file"

    /// The names build 44 and earlier gave a kind. The Mac's `PhotoFormat` was `Codable` with these raw values; the
    /// mobile `Format`'s raw values are already the new identifiers.
    public static let legacy: [String: FileKindID] = [
        "JPEG": "image", "PNG": "image", "Image": "image", "MP4": "video", "MOV": "video", "M4V": "video",
        "Markdown": "markdown", "HTML": "html", "Text": "text", "File": "file", "PDF": "pdf"
    ]

    /// Reads the new identifier, or a legacy name.
    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = Self.legacy[value] ?? FileKindID(rawValue: value)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// A dictionary keyed by kind decodes from one keyed by the legacy names too.
extension FileKindID: CodingKeyRepresentable {
    public var codingKey: CodingKey { Key(stringValue: rawValue) }
    public init?<T: CodingKey>(codingKey: T) { self = Self.legacy[codingKey.stringValue] ?? FileKindID(rawValue: codingKey.stringValue) }
    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }
}

/// The groups of the file type filter.
public enum FileTypeGroup: String, Sendable, CaseIterable { case images, videos, documents, other }

/// Whether a kind's files own companions (a generation sidecar, notes) or stand alone.
public enum Pairing: Sendable { case media, standalone }

/// One kind of file, as an extension declares it: its extensions, its viewer, its words and pictures.
public struct FileKindDefinition: Identifiable, Sendable {
    public let id: FileKindID
    /// Lowercased, without the dot.
    public let extensions: Set<String>
    /// Added while More Image Formats is on (images only).
    public let extendedExtensions: Set<String>
    public let viewer: ViewerID
    /// The kind it reads as when its viewer is off: pdf → file, notebook → file, table → text.
    public let fallback: FileKindID?
    /// Its name in a list of preview formats, such as mobile's registrations ("Markdown", "Json", "PDF").
    public let title: String
    /// The details' Type row: "PDF", "Markdown", "JPEG".
    public let typeName: @Sendable (_ ext: String) -> String
    /// The kind in words, from its chip: "PDF file", "Markdown document", "PNG image".
    public let words: @Sendable (_ chip: String) -> String
    /// The chip for an extension; nil keeps the default rule (`KindCatalog.defaultChip`).
    public let chip: @Sendable (_ ext: String) -> String?
    /// The symbol of RelayBar's rows, tiles and Quick Open.
    public let symbol: String
    /// The glyph of mobile's folder rows.
    public let listGlyph: String
    public let group: FileTypeGroup
    public let pairing: Pairing
    /// Found by a scan as media, rather than only listed among the other files.
    public let scanned: Bool
    /// The details rail's header over capture rows ("Video", "Capture"); nil when the kind has none of its own.
    public let ownsCaptureDetails: String?

    public init(id: FileKindID, extensions: Set<String>, extendedExtensions: Set<String> = [], viewer: ViewerID,
                fallback: FileKindID? = nil, title: String, typeName: @escaping @Sendable (String) -> String,
                words: @escaping @Sendable (String) -> String, chip: @escaping @Sendable (String) -> String? = { _ in nil },
                symbol: String, listGlyph: String, group: FileTypeGroup, pairing: Pairing = .standalone,
                scanned: Bool = false, ownsCaptureDetails: String? = nil) {
        self.id = id; self.extensions = extensions; self.extendedExtensions = extendedExtensions; self.viewer = viewer
        self.fallback = fallback; self.title = title; self.typeName = typeName; self.words = words; self.chip = chip
        self.symbol = symbol; self.listGlyph = listGlyph; self.group = group; self.pairing = pairing
        self.scanned = scanned; self.ownsCaptureDetails = ownsCaptureDetails
    }

    /// The extensions it claims, with More Image Formats on or off.
    public func extensions(extendedImages: Bool) -> Set<String> {
        extendedImages ? extensions.union(extendedExtensions) : extensions
    }
}

/// The kinds of the mounted extensions, in mount order, with `file` last. Lookups are a dictionary by extension, built
/// once. The catalog is immutable, so a listing on any thread may ask it.
public final class KindCatalog: Sendable {
    public let definitions: [FileKindDefinition]
    private let byID: [FileKindID: FileKindDefinition]
    private let byExtension: [String: FileKindID]
    private let extendedByExtension: [String: FileKindID]
    private let fileDefinition: FileKindDefinition

    /// The first kind to claim an extension keeps it. A catalog always has a `file` kind; one is made if none is given.
    public init(_ definitions: [FileKindDefinition]) {
        let file = definitions.first { $0.id == .file } ?? KindCatalog.defaultFile
        let ordered = definitions.filter { $0.id != .file } + [file]
        self.definitions = ordered
        fileDefinition = file
        byID = Dictionary(ordered.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var plain: [String: FileKindID] = [:], extended: [String: FileKindID] = [:]
        for definition in ordered {
            for ext in definition.extensions where plain[ext] == nil { plain[ext] = definition.id }
            for ext in definition.extensions(extendedImages: true) where extended[ext] == nil { extended[ext] = definition.id }
        }
        byExtension = plain; extendedByExtension = extended
    }

    /// The catalog of every kind of `extensions`, in order.
    public convenience init(extensions: [ReaderExtension]) { self.init(extensions.flatMap(\.kinds)) }

    /// The kind of a file with this extension; `file` when no kind claims it.
    public func kind(forExtension ext: String, extendedImages: Bool) -> FileKindID {
        let ext = ext.lowercased()
        return (extendedImages ? extendedByExtension[ext] : byExtension[ext]) ?? .file
    }

    /// The kind a scan finds as media, or nil for a file only listed among the others.
    public func scannedKind(forExtension ext: String, extendedImages: Bool) -> FileKindID? {
        let kind = kind(forExtension: ext, extendedImages: extendedImages)
        return definition(kind).scanned ? kind : nil
    }

    /// `file`'s definition for a kind the catalog does not have.
    public func definition(_ id: FileKindID) -> FileKindDefinition { byID[id] ?? fileDefinition }
    public func contains(_ id: FileKindID) -> Bool { byID[id] != nil }

    /// The extensions of the kinds that own companions.
    public func mediaExtensions(extendedImages: Bool) -> Set<String> {
        definitions.filter { $0.pairing == .media }.reduce(into: []) { $0.formUnion($1.extensions(extendedImages: extendedImages)) }
    }

    public func extensions(group: FileTypeGroup, extendedImages: Bool = true) -> Set<String> {
        definitions.filter { $0.group == group }.reduce(into: []) { $0.formUnion($1.extensions(extendedImages: extendedImages)) }
    }

    /// The short kind label of a file: the kind's own, else the extension in capitals (at most five letters), FILE
    /// with none, JPG for JPEG and HTML for HTM.
    public func chip(forName name: String, kind: FileKindID) -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        if ext.isEmpty { return "FILE" }
        return definition(kind).chip(ext) ?? Self.defaultChip(ext)
    }

    public static func defaultChip(_ ext: String) -> String {
        switch ext {
        case "": "FILE"
        case "htm": "HTML"
        case "jpeg": "JPG"
        default: String(ext.uppercased().prefix(5))
        }
    }

    /// The fallback kind when no extension declares one.
    public static let defaultFile = FileKindDefinition(
        id: .file, extensions: [], viewer: "page", title: "Other files", typeName: { _ in "File" },
        words: { "\($0) file" }, symbol: "doc", listGlyph: "doc", group: .other)
}
