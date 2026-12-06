import Combine
import Composition
import Foundation
import PreviewSupport

struct ReaderPreferenceValues: Codable, Equatable, Sendable {
    var showsMediaInfo = true
    var showsRemoteFolders = true
    var localIncludesSubfolders = true
    var thumbnailWidth = ContactSheetMetrics.defaultThumbnailWidth
    var layouts: [String: ReaderViewMode] = [:]

    func validate() throws {
        guard thumbnailWidth.isFinite, thumbnailWidth == ContactSheetMetrics.normalizedWidth(thumbnailWidth),
              layouts.keys.allSatisfy({ UUID(uuidString: $0) != nil }) else {
            throw CompositionError("Invalid display preferences.")
        }
    }

    func layout(for root: UUID) -> ReaderViewMode { layouts[root.uuidString] ?? .inspect }
}

/// Everything the reader stores about the user's choices. Catalog records, bookmarks and favourites stay in their own
/// store; plugin choices are the app's, kept with its own preferences.
struct ReaderPreferenceDocument: Codable, Equatable {
    struct Preview: Codable, Equatable {
        var enabled = true
        var maximumBytes: Int64
    }

    var recentFiles: [String: [String]] = [:]
    /// The `recentFiles` key of the library last on show; the start page lists it first.
    var lastLibrary: String?
    var display = ReaderPreferenceValues()
    /// Only formats the user changed are stored; every other format uses its default.
    var previews: [String: Preview] = [:]
    /// Folders known before layouts were remembered open in the contact sheet. Applied once, when the catalog first opens.
    var importedDocumentLayouts = false

    @MainActor
    func preview(_ kind: String) -> Preview {
        previews[kind] ?? Preview(maximumBytes: ReaderComposition.descriptors.first { $0.id == kind }?.maximumBytes ?? 0)
    }

    /// The descriptor a format runs with: its fixed extensions, with More Image Formats when it is on, and the chosen
    /// limit.
    @MainActor
    func descriptor(_ base: PreviewDescriptor, extendedImages: Bool = true) -> PreviewDescriptor {
        PreviewDescriptor(id: base.id, title: base.title, extensions: base.id == "image" ? PreviewFileTypes.images(extended: extendedImages) : base.extensions,
                          maximumBytes: min(base.maximumBytes, preview(base.id).maximumBytes))
    }

    @MainActor
    func validate() throws {
        try display.validate()
        for (kind, preview) in previews {
            guard let base = ReaderComposition.descriptors.first(where: { $0.id == kind }),
                  preview.maximumBytes > 0, (kind == "image" || preview.maximumBytes <= base.maximumBytes) else {
                throw CompositionError("Invalid preview size limit.")
            }
        }
    }
}

extension ReaderPreferenceDocument {
    /// Reads every key as before. A `plugins` key written by earlier versions is ignored: the app holds those choices.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        recentFiles = try container.decodeIfPresent([String: [String]].self, forKey: .recentFiles) ?? [:]
        lastLibrary = try container.decodeIfPresent(String.self, forKey: .lastLibrary)
        display = try container.decode(ReaderPreferenceValues.self, forKey: .display)
        previews = try container.decode([String: Preview].self, forKey: .previews)
        importedDocumentLayouts = try container.decode(Bool.self, forKey: .importedDocumentLayouts)
    }
}

/// The preference document plus the legacy UserDefaults values it is first created from.
@MainActor
final class ReaderPreferences {
    let store: PreferenceStore<ReaderPreferenceDocument>
    private var legacyDefaults = UserDefaults.standard

    init(url: URL?) {
        store = PreferenceStore(url: url, initial: ReaderPreferenceDocument()) { try $0.validate() }
    }

    /// Names the defaults domain holding pre-document preferences. Ignored once the document exists.
    func configure(defaults: UserDefaults) {
        guard !store.isLoaded else { return }
        legacyDefaults = defaults
    }

    /// The display preferences; before the document is loaded, what the legacy defaults say.
    var value: ReaderPreferenceValues { store.isLoaded ? store.value.display : legacyValues() }

    /// Display preferences each time the document is loaded or saved; nothing before it has loaded.
    var values: AnyPublisher<ReaderPreferenceValues, Never> {
        store.$value.dropFirst().map(\.display).removeDuplicates().eraseToAnyPublisher()
    }

    func load() throws {
        try store.load(importing: { [self] in ReaderPreferenceDocument(display: legacyValues()) })
    }

    /// The oldest preference keys, read only to make the document the first time.
    static let legacyKeys = ["showsMediaInfo", "showsRemoteFolders", "localIncludesSubfolders", "contactSheetThumbnailWidth",
                             "documentLayoutMigrated"]
    static let legacyLayoutPrefix = "layout."

    private func legacyValues() -> ReaderPreferenceValues {
        var value = ReaderPreferenceValues()
        value.showsMediaInfo = legacyDefaults.object(forKey: "showsMediaInfo") as? Bool ?? true
        value.showsRemoteFolders = legacyDefaults.object(forKey: "showsRemoteFolders") as? Bool ?? true
        value.localIncludesSubfolders = legacyDefaults.object(forKey: "localIncludesSubfolders") as? Bool ?? true
        value.thumbnailWidth = ContactSheetMetrics.normalizedWidth(
            legacyDefaults.object(forKey: "contactSheetThumbnailWidth") as? Double ?? ContactSheetMetrics.defaultThumbnailWidth)
        for (key, raw) in legacyDefaults.dictionaryRepresentation() where key.hasPrefix(Self.legacyLayoutPrefix) {
            guard let id = UUID(uuidString: String(key.dropFirst(Self.legacyLayoutPrefix.count))),
                  let raw = raw as? String, let layout = ReaderViewMode(rawValue: raw) else { continue }
            value.layouts[id.uuidString] = layout
        }
        return value
    }

    /// Runs once, when the catalog is first available: every folder that existed before layouts were
    /// remembered, including those outside the recent menu, keeps opening in the contact sheet.
    func importDocumentLayouts(roots: [UUID]) throws {
        guard store.isLoaded, !store.value.importedDocumentLayouts else { return }
        let alreadyMigrated = legacyDefaults.bool(forKey: "documentLayoutMigrated")
        try store.update { document in
            if !alreadyMigrated {
                for root in roots where document.display.layouts[root.uuidString] == nil {
                    document.display.layouts[root.uuidString] = .contactSheet
                }
            }
            document.importedDocumentLayouts = true
        }
    }
}

/// The reader's settings, readable and changeable whether or not the reader is open. The app keeps one for its whole
/// run and hands it to each opening of the reader, so the reader's preference document has one owner and one writer.
/// While the reader is open a change goes through it and applies to its features at once; while it is closed the
/// change is only stored, and applies when the reader next opens.
@MainActor
public final class ReaderSettings: ObservableObject {
    let preferences: ReaderPreferences
    /// The app's plugin choices. The reader's plugins, and More Image Formats, follow these.
    @Published public var plugins: PluginChoices
    /// The open reader, from its start until it begins to stop.
    weak var composition: ReaderComposition?
    private var observation: AnyCancellable?

    /// `url` is the reader's preference document; nil keeps it in memory. `defaults` holds the oldest preferences,
    /// read once when the document is first made.
    public init(url: URL?, defaults: UserDefaults = .standard, plugins: PluginChoices = PluginChoices()) {
        preferences = ReaderPreferences(url: url)
        preferences.configure(defaults: defaults)
        self.plugins = plugins
        observation = preferences.store.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    /// Reads the saved document the first time; later calls do nothing.
    public func load() throws { try preferences.load() }

    /// Whether the reader reads `key` from its `UserDefaults`: the recent folders a person hid, and the oldest
    /// preferences the document is first made from.
    public static func readsDefaultsKey(_ key: String) -> Bool {
        key == ReaderLibraryData.hiddenRootsKey || ReaderPreferences.legacyKeys.contains(key)
            || key.hasPrefix(ReaderPreferences.legacyLayoutPrefix)
    }

    /// Writes a preference document saved by an earlier version of the reader to `url`, in the reader's own form and
    /// with the checks every load makes. An existing file at `url` is never replaced.
    public static func writeDocument(_ saved: Data, to url: URL) throws {
        struct Earlier: Decodable {
            var version: Int
            var preferences: ReaderPreferenceDocument
        }
        let earlier = try JSONDecoder().decode(Earlier.self, from: saved)
        guard earlier.version == 1 else { throw CompositionError("Preferences were saved by a different version (\(earlier.version)).") }
        guard !FileManager.default.fileExists(atPath: url.path) else { throw CocoaError(.fileWriteFileExists) }
        let document = PreferenceStore(url: url, initial: ReaderPreferenceDocument()) { try $0.validate() }
        try document.load(importing: { earlier.preferences })
    }

    /// The plugin choices a preference document from an earlier version held, which the app now keeps.
    public static func pluginChoices(in saved: Data) throws -> [String: Bool] {
        struct Earlier: Decodable {
            struct Preferences: Decodable { var plugins: PluginChoices? }
            var preferences: Preferences
        }
        return try JSONDecoder().decode(Earlier.self, from: saved).preferences.plugins?.overrides ?? [:]
    }

    public var showsRemoteFolders: Bool { preferences.value.showsRemoteFolders }

    public func isEnabled(_ kind: String) -> Bool { preferences.store.value.preview(kind).enabled }

    public func maximumBytes(_ kind: String) -> Int64? {
        ReaderComposition.descriptors.first(where: { $0.id == kind }).map { preferences.store.value.descriptor($0).maximumBytes }
    }

    public func setShowsRemoteFolders(_ value: Bool) async throws {
        if let composition { return try await composition.updatePreferences { $0.showsRemoteFolders = value } }
        try load()
        try preferences.store.update { $0.display.showsRemoteFolders = value }
    }

    public func setEnabled(_ kind: String, _ enabled: Bool) async throws {
        if let composition { return try await composition.setEnabled(kind, enabled) }
        try updatePreview(kind) { $0.enabled = enabled }
    }

    public func setMaximumBytes(_ kind: String, _ bytes: Int64) async throws {
        guard let descriptor = ReaderComposition.descriptors.first(where: { $0.id == kind }), bytes > 0, bytes <= descriptor.maximumBytes else {
            throw CompositionError("Invalid preview size limit.")
        }
        if let composition { return try await composition.setMaximumBytes(kind, bytes) }
        try updatePreview(kind) { $0.maximumBytes = bytes }
    }

    /// Validated by the document itself, as every write is.
    private func updatePreview(_ kind: String, _ change: (inout ReaderPreferenceDocument.Preview) -> Void) throws {
        guard ReaderComposition.descriptors.contains(where: { $0.id == kind }) else { throw CompositionError("Unknown preview format.") }
        try load()
        try preferences.store.update { document in
            var preview = document.preview(kind)
            change(&preview)
            document.previews[kind] = preview
        }
    }
}
