import CoreGraphics
import Composition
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

/// What a kind's files are called where Archive and Delete name the kinds they act on: "image" and "images",
/// "Markdown" and "Markdown".
public struct AssetNoun: Sendable, Equatable {
    public let one: String
    public let many: String
    public init(_ one: String, _ many: String) { self.one = one; self.many = many }
}

/// One kind of file, as an extension declares it: its extensions, its viewer, its words and pictures.
public struct FileKindDefinition: Identifiable, Sendable {
    public let id: FileKindID
    /// Lowercased, without the dot.
    public let extensions: Set<String>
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
    /// Archive and Delete act on the kind's files, each with its companions. The reader, the broker and the host
    /// helper all read this one declaration (`KindCatalog.archivedWithCompanions(name:)`).
    public let archivedWithCompanions: Bool
    /// What the kind's files are called where the reader says which kinds Archive and Delete act on; nil to leave
    /// the kind out of those words.
    public let assetNoun: AssetNoun?
    /// A tile's picture of a local file of this kind drawn from the file itself, at most the given pixels, for a kind
    /// that is neither an image nor a video; nil when the kind has none.
    public let drawsTile: (@Sendable (URL, Int) -> CGImage?)?

    public init(id: FileKindID, extensions: Set<String>, viewer: ViewerID, fallback: FileKindID? = nil, title: String,
                typeName: @escaping @Sendable (String) -> String, words: @escaping @Sendable (String) -> String,
                chip: @escaping @Sendable (String) -> String? = { _ in nil }, symbol: String, listGlyph: String,
                group: FileTypeGroup, pairing: Pairing = .standalone, scanned: Bool = false,
                ownsCaptureDetails: String? = nil, archivedWithCompanions: Bool = false, assetNoun: AssetNoun? = nil,
                drawsTile: (@Sendable (URL, Int) -> CGImage?)? = nil) {
        self.id = id; self.extensions = extensions; self.viewer = viewer; self.fallback = fallback; self.title = title
        self.typeName = typeName; self.words = words; self.chip = chip; self.symbol = symbol; self.listGlyph = listGlyph
        self.group = group; self.pairing = pairing; self.scanned = scanned; self.ownsCaptureDetails = ownsCaptureDetails
        self.archivedWithCompanions = archivedWithCompanions; self.assetNoun = assetNoun; self.drawsTile = drawsTile
    }
}

/// Extensions one extension adds to a kind another declares, such as More Image Formats' WebP, HEIC, GIF, TIFF and
/// BMP to images. A file of such an extension is listed as that kind; while the addition is off it is shown as the
/// kind its extension has without it.
public struct KindAddition: Identifiable, Sendable, Hashable {
    /// The switch that turns it on and off: the plugin's id.
    public let id: String
    public let kind: FileKindID
    public let extensions: Set<String>
    public init(id: String, kind: FileKindID, extensions: Set<String>) {
        self.id = id; self.kind = kind; self.extensions = extensions
    }
}

extension KindAddition {
    /// Every kind addition the apps ship, for what groups files the same way whatever a place's plugins are: archives
    /// written by earlier builds, exports and a host's listing.
    public static let shipped: [KindAddition] = [moreImages]
}

/// Everything a listed file asks of its kind, worked out once per kind and per addition when the catalog is built, so
/// a file holds it and asks no dictionary. Two facts are equal when they are of the same kind and addition.
public final class KindFacts: Hashable, Sendable, CustomStringConvertible {
    public let definition: FileKindDefinition
    /// The addition that gave a file this kind, when only an addition claims its extension.
    public let addition: String?
    public var id: FileKindID { definition.id }
    public let viewer: ViewerID
    public let group: FileTypeGroup
    public let isMedia: Bool
    public let scanned: Bool
    public let symbol: String
    public let listGlyph: String

    init(_ definition: FileKindDefinition, addition: String?) {
        self.definition = definition; self.addition = addition
        viewer = definition.viewer; group = definition.group; isMedia = definition.pairing == .media
        scanned = definition.scanned; symbol = definition.symbol; listGlyph = definition.listGlyph
    }

    public static func == (a: KindFacts, b: KindFacts) -> Bool {
        a === b || (a.definition.id == b.definition.id && a.addition == b.addition)
    }
    public func hash(into hasher: inout Hasher) { hasher.combine(definition.id); hasher.combine(addition) }
    public var description: String { addition.map { "\(id)+\($0)" } ?? id.rawValue }
}

/// The kinds of the mounted extensions, in mount order, with `file` last, and the additions they make to each other's
/// kinds. A file is listed with every addition; whether an addition is on, and whether a kind's viewer is on, is
/// applied when the file is shown (`resolve`). The catalog is immutable, so a listing on any thread may ask it.
public final class KindCatalog: Sendable {
    public let definitions: [FileKindDefinition]
    /// The viewers the mounted extensions declare, in mount order; the first with an id is the one used.
    public let viewers: [FileViewerDefinition]
    public let additions: [KindAddition]
    /// The additions and kinds a plugin switches: each is on in a place only while a plugin placed there declares it
    /// (`PlaceKinds`). Every other one is built in and always on.
    public let switchableAdditions: Set<String>
    public let switchableKinds: Set<FileKindID>
    /// The Settings > Previews rows the extensions declare, in their order.
    public let settings: [PreviewSetting]
    /// The extensions the additions under the switch `id` give, which a place reads as its own while that switch is on.
    /// A switch no addition answers to is a mistake, not an empty list: the plugin would turn on and add nothing.
    public func extensions(addedBy id: String) throws -> Set<String> {
        let matching = additions.filter { $0.id == id }
        guard !matching.isEmpty else {
            throw ReaderCoreError("No kind addition answers to “\(id)”, so its plugin would add no file types.")
        }
        return matching.reduce(into: Set<String>()) { $0.formUnion($1.extensions) }
    }
    /// The group of every kind, for counting files by the type filter's groups.
    public let groups: [FileKindID: FileTypeGroup]
    private let facts: [FileKindID: KindFacts]
    private let plain: [String: KindFacts]
    private let listed: [String: KindFacts]
    private let fileFacts: KindFacts

    /// The first kind to claim an extension keeps it; an addition claims only an extension no kind claims. A catalog
    /// always has a `file` kind; one is made if none is given.
    public init(_ definitions: [FileKindDefinition], viewers: [FileViewerDefinition] = [], additions: [KindAddition] = [],
                switchableAdditions: Set<String> = [], switchableKinds: Set<FileKindID> = [],
                settings: [PreviewSetting] = []) {
        self.viewers = viewers
        self.settings = settings.sorted { $0.order < $1.order }
        let file = definitions.first { $0.id == .file } ?? KindCatalog.defaultFile
        let ordered = definitions.filter { $0.id != .file } + [file]
        self.definitions = ordered
        self.additions = additions
        self.switchableAdditions = switchableAdditions
        self.switchableKinds = switchableKinds
        var facts: [FileKindID: KindFacts] = [:], plain: [String: KindFacts] = [:]
        for definition in ordered where facts[definition.id] == nil {
            let made = KindFacts(definition, addition: nil)
            facts[definition.id] = made
            for ext in definition.extensions where plain[ext] == nil { plain[ext] = made }
        }
        var listed = plain
        for addition in additions {
            guard let base = facts[addition.kind] else { continue }
            let made = KindFacts(base.definition, addition: addition.id)
            for ext in addition.extensions where listed[ext] == nil { listed[ext] = made }
        }
        self.facts = facts; self.plain = plain; self.listed = listed
        fileFacts = facts[.file]!
        groups = facts.mapValues(\.group)
    }

    /// The catalog of every kind and addition of `extensions`, in order; those of `switched` are each on in a place only
    /// while a plugin placed there declares it.
    public convenience init(extensions: [ReaderExtension], switched: [ReaderExtension] = []) {
        self.init(extensions.flatMap(\.kinds), viewers: extensions.flatMap(\.viewers), additions: extensions.flatMap(\.additions),
                  switchableAdditions: Set(switched.flatMap(\.additions).map(\.id)),
                  switchableKinds: Set(switched.flatMap(\.kinds).map(\.id)), settings: extensions.flatMap(\.settings))
    }

    /// The catalog of every kind and addition the reader parts of `plugins` declare, in list order. The parts of a
    /// plugin a person can switch are switchable.
    public convenience init(plugins: [Plugin]) {
        self.init(extensions: plugins.flatMap { $0.parts(ReaderExtension.self) },
                  switched: plugins.filter { $0.descriptor != nil }.flatMap { $0.parts(ReaderExtension.self) })
    }

    /// What a file with this extension is listed as, with every addition; `file` when nothing claims it.
    public func facts(forExtension ext: String) -> KindFacts { listed[ext.lowercased()] ?? fileFacts }
    /// What a file with this name is listed as.
    public func facts(forName name: String) -> KindFacts { facts(forExtension: (name as NSString).pathExtension) }
    /// Whether Archive and Delete act on a file with this name, with its companions: what its kind declares, with
    /// every addition, as a host's listing and archives group files. The one answer the reader and the broker read.
    public func archivedWithCompanions(name: String) -> Bool { facts(forName: name).definition.archivedWithCompanions }
    /// Every extension whose files Archive and Delete act on, with every addition: the host helper's list.
    public var archivedExtensions: Set<String> {
        Set(listed.filter { $0.value.definition.archivedWithCompanions }.keys)
    }
    /// A kind's facts without an addition; `file`'s for a kind the catalog does not have.
    public func facts(_ id: FileKindID) -> KindFacts { facts[id] ?? fileFacts }

    /// The viewer with this id, if a mounted extension declares one.
    public func viewer(_ id: ViewerID) -> FileViewerDefinition? { viewers.first { $0.id == id } }

    /// The kind of a file with this extension, with every addition.
    public func kind(forExtension ext: String) -> FileKindID { facts(forExtension: ext).id }
    /// The kind a scan finds as media, or nil for a file only listed among the others.
    public func scannedFacts(forExtension ext: String) -> KindFacts? {
        let found = facts(forExtension: ext)
        return found.scanned ? found : nil
    }

    /// The kind a file is shown as. A file listed through an addition that is off is shown as the kind its extension
    /// has without it; then, while a kind's viewer is off, as the kind it falls back to (pdf → file), until a kind
    /// whose viewer is on, or one with no fallback, which stays as it is.
    public func resolve(_ listed: KindFacts, additionIsOn: (String) -> Bool, viewerIsOn: (FileKindID) -> Bool = { _ in true })
        -> KindFacts {
        var current = listed
        if let addition = current.addition, !additionIsOn(addition) {
            current = plainFacts(of: listed)
        }
        var seen: Set<FileKindID> = []
        while !viewerIsOn(current.id), seen.insert(current.id).inserted, let fallback = current.definition.fallback {
            current = facts(fallback)
        }
        return current
    }

    /// The kind of a file with this extension, with only the additions that are on.
    public func kind(forExtension ext: String, additionIsOn: (String) -> Bool) -> FileKindID {
        resolve(facts(forExtension: ext), additionIsOn: additionIsOn).id
    }

    private func plainFacts(of listed: KindFacts) -> KindFacts {
        for addition in additions where addition.id == listed.addition {
            for ext in addition.extensions where self.listed[ext] === listed { return plain[ext] ?? fileFacts }
        }
        return fileFacts
    }

    /// `file`'s definition for a kind the catalog does not have.
    public func definition(_ id: FileKindID) -> FileKindDefinition { facts(id).definition }
    public func contains(_ id: FileKindID) -> Bool { facts[id] != nil }

    /// A kind's extensions with the additions that are on.
    public func extensions(of id: FileKindID, additionIsOn: (String) -> Bool) -> Set<String> {
        additions.filter { $0.kind == id && additionIsOn($0.id) }
            .reduce(definition(id).extensions) { $0.union($1.extensions) }
    }

    /// The extensions of the kinds that own companions, with the additions that are on.
    public func mediaExtensions(additionIsOn: (String) -> Bool) -> Set<String> {
        definitions.filter { $0.pairing == .media }.reduce(into: []) {
            $0.formUnion(extensions(of: $1.id, additionIsOn: additionIsOn))
        }
    }

    /// The extensions of a group's kinds, with every addition unless `additionIsOn` says otherwise.
    public func extensions(group: FileTypeGroup, additionIsOn: (String) -> Bool = { _ in true }) -> Set<String> {
        definitions.filter { $0.group == group }.reduce(into: []) {
            $0.formUnion(extensions(of: $1.id, additionIsOn: additionIsOn))
        }
    }

    /// The short kind label of a file: the kind's own, else the extension in capitals (at most five letters), FILE
    /// with none, JPG for JPEG and HTML for HTM.
    public func chip(forName name: String, kind: FileKindID) -> String { Self.chip(forName: name, definition: definition(kind)) }

    public static func chip(forName name: String, definition: FileKindDefinition) -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        if ext.isEmpty { return "FILE" }
        return definition.chip(ext) ?? defaultChip(ext)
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

/// What the reader's plugins declare about kinds in a place, known the moment the tree is planned
/// (`PluginDeclaration`). Each plugin's file declares its own.
public enum ReaderDeclarations {
    /// A kind addition that is on in the place, by its id.
    public enum KindAdditions: DeclarationKey {
        public typealias Value = String
        public static func describe(_ value: String) -> String { "Adds file types (\(value))" }
    }
    /// A kind a plugin brings, whose viewer is on in the place.
    public enum Kinds: DeclarationKey {
        public typealias Value = FileKindID
        public static func describe(_ value: FileKindID) -> String { "Shows \(value.rawValue) files" }
    }
    /// An extension a plugin renders in the place rather than reading it as text (the Mac's Notebook and Table
    /// Preview).
    public enum Rendered: DeclarationKey {
        public typealias Value = String
        public static func describe(_ value: String) -> String { "Renders .\(value) files" }
    }
    /// Comments are offered on the place's documents.
    public enum Comments: DeclarationKey {
        public typealias Value = Bool
        public static func describe(_ value: Bool) -> String { "Offers comments" }
    }
}

/// The kinds of one place: the catalog of the plugins the app mounts, with each switchable addition and kind on only
/// while a plugin placed there declares it. What a list asks, "what kind is this file", on its first paint.
public struct PlaceKinds: Sendable, Equatable {
    public let catalog: KindCatalog
    public let additionsOn: Set<String>
    public let kindsOn: Set<FileKindID>

    /// The place's kinds as its declarations say.
    public init(_ catalog: KindCatalog, _ declarations: PlaceDeclarations) {
        self.catalog = catalog
        additionsOn = Set(declarations.values(ReaderDeclarations.KindAdditions.self))
        kindsOn = Set(declarations.values(ReaderDeclarations.Kinds.self))
    }

    /// Every addition and kind on: what a file is listed as before anything is switched.
    public static func all(_ catalog: KindCatalog) -> PlaceKinds {
        PlaceKinds(catalog, additionsOn: catalog.switchableAdditions, kindsOn: catalog.switchableKinds)
    }

    /// The place's kinds from the additions and kinds declared there, as a feature reads them.
    public init(_ catalog: KindCatalog, additionsOn: Set<String>, kindsOn: Set<FileKindID>) {
        self.catalog = catalog; self.additionsOn = additionsOn; self.kindsOn = kindsOn
    }

    public func additionIsOn(_ id: String) -> Bool { !catalog.switchableAdditions.contains(id) || additionsOn.contains(id) }
    public func kindIsOn(_ id: FileKindID) -> Bool { !catalog.switchableKinds.contains(id) || kindsOn.contains(id) }

    /// What a file of this name is shown as here: listed with every addition, then shown as the kind its extension has
    /// without an addition that is off.
    public func facts(forName name: String) -> KindFacts {
        catalog.resolve(catalog.facts(forName: name), additionIsOn: additionIsOn)
    }

    /// A kind's extensions with the additions on here.
    public func extensions(of kind: FileKindID) -> Set<String> { catalog.extensions(of: kind, additionIsOn: additionIsOn) }

    /// The extensions of the kinds that own companions, with the additions on here.
    public var mediaExtensions: Set<String> { catalog.mediaExtensions(additionIsOn: additionIsOn) }

    public static func == (a: PlaceKinds, b: PlaceKinds) -> Bool {
        a.catalog === b.catalog && a.additionsOn == b.additionsOn && a.kindsOn == b.kindsOn
    }
}
