import Combine
import Composition
import Foundation
import PreviewSupport
import ReaderCore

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
    var folderPins: [FolderPin] = []
    /// The `recentFiles` key of the library last on show; the start page lists it first.
    var lastLibrary: String?
    var display = ReaderPreferenceValues()
    /// What each part of the reader keeps of its own: each preview format's switch and limit, under `preview.<kind>`.
    /// Only formats the user changed are stored; every other format uses its default.
    var pluginSettings = PluginSettings()
    /// Whether layouts were imported from the earlier app's defaults. Nothing imports them any more. The key is kept,
    /// and set in a new document, because RelayBar 40 requires it and, should it open this document again, would
    /// otherwise import into it.
    var importedDocumentLayouts = true

    /// A format's switch and limit; `limit` is the format's own, which a format the user never changed keeps.
    @MainActor
    func preview(_ kind: String, limit: Int64 = .max) -> Preview {
        pluginSettings.value(owner: Self.owner(kind), default: Preview(maximumBytes: limit))
    }

    @MainActor
    mutating func setPreview(_ kind: String, _ preview: Preview, limit: Int64) {
        pluginSettings.set(preview, owner: Self.owner(kind), default: Preview(maximumBytes: limit))
    }

    /// The owner of a preview format's settings.
    static func owner(_ kind: String) -> String { "preview.\(kind)" }

    /// The limits of the formats build 44 and earlier kept in `previews`, which a former value is read against.
    private static let formerLimits: [String: Int64] = [
        "image": Int64(PreviewLimits.original), "video": .max, "markdown": Int64(PreviewLimits.document),
        "html": Int64(PreviewLimits.document), "text": Int64(PreviewLimits.document), "file": Int64(PreviewLimits.document)
    ]

    /// The descriptor a format runs with: its kind's own extensions and the chosen limit. A place adds the extensions
    /// of the kind additions declared there (`ImagePreviewFormat`).
    @MainActor
    func descriptor(_ base: PreviewDescriptor) -> PreviewDescriptor {
        PreviewDescriptor(id: base.id, title: base.title, extensions: base.extensions,
                          maximumBytes: min(base.maximumBytes, preview(base.id, limit: base.maximumBytes).maximumBytes))
    }

    @MainActor
    func validate(_ descriptors: [PreviewDescriptor]) throws {
        try display.validate()
        // Any plugin may keep settings here. Only a preview format's switch and limit is checked: a `preview.<kind>`
        // value of that shape has a limit above zero and, for a kind this build has but images, within the format's
        // own. Any other owner's settings, or a value of another shape, are kept as they are and never fail the
        // document.
        for owner in pluginSettings.owners where owner.hasPrefix("preview.") {
            guard let preview: Preview = pluginSettings.value(owner: owner, default: nil) else { continue }
            let kind = String(owner.dropFirst("preview.".count))
            guard preview.maximumBytes > 0 else { throw CompositionError("Invalid preview size limit.") }
            guard let base = descriptors.first(where: { $0.id == kind }) else { continue }
            guard kind == "image" || preview.maximumBytes <= base.maximumBytes else {
                throw CompositionError("Invalid preview size limit.")
            }
        }
    }
}

extension ReaderPreferenceDocument {
    private enum CodingKeys: String, CodingKey {
        case recentFiles, folderPins, lastLibrary, display, previews, pluginSettings, importedDocumentLayouts
    }

    /// Reads every key as before. A missing `recentFiles` or `lastLibrary` takes its default, and a key the reader does
    /// not know, such as the `plugins` an earlier version wrote, is ignored. The `previews` that build 44 and earlier
    /// kept each format's switch and limit in are read into the formats' settings.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        recentFiles = try container.decodeIfPresent([String: [String]].self, forKey: .recentFiles) ?? [:]
        folderPins = try container.decodeIfPresent([FolderPin].self, forKey: .folderPins) ?? []
        lastLibrary = try container.decodeIfPresent(String.self, forKey: .lastLibrary)
        display = try container.decode(ReaderPreferenceValues.self, forKey: .display)
        pluginSettings = try container.decodeIfPresent(PluginSettings.self, forKey: .pluginSettings) ?? PluginSettings()
        importedDocumentLayouts = try container.decode(Bool.self, forKey: .importedDocumentLayouts)
        let former = try container.decodeIfPresent([String: Preview].self, forKey: .previews) ?? [:]
        for (kind, preview) in former where !pluginSettings.owners.contains(Self.owner(kind)) {
            pluginSettings.set(preview, owner: Self.owner(kind), default: Preview(maximumBytes: Self.formerLimits[kind] ?? 0))
        }
    }

    /// Writes `previews` empty beside the formats' settings, as `importedDocumentLayouts` is kept: build 44 and earlier
    /// require the key, and would otherwise fail to read the whole document.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(recentFiles, forKey: .recentFiles)
        if !folderPins.isEmpty { try container.encode(folderPins, forKey: .folderPins) }
        try container.encodeIfPresent(lastLibrary, forKey: .lastLibrary)
        try container.encode(display, forKey: .display)
        try container.encode([String: Preview](), forKey: .previews)
        try container.encode(pluginSettings, forKey: .pluginSettings)
        try container.encode(importedDocumentLayouts, forKey: .importedDocumentLayouts)
    }
}

/// The reader's preference document, readable and changeable whether or not the reader is open. The app keeps one for
/// its whole run and hands it to each opening of the reader, so the document has one owner and one writer. An open
/// reader observes it and applies each change to its features at once; a closed one reads it when it next opens.
@MainActor
public final class ReaderPreferences: ObservableObject {
    let store: PreferenceStore<ReaderPreferenceDocument>
    /// The open reader, from its start until it begins to stop. While it is open a change from Settings goes through
    /// it and applies to its features at once, and an error in applying it comes back to Settings, as in build 44.
    weak var composition: ReaderComposition?
    private var observation: AnyCancellable?
    /// The Settings > Previews rows of the mounted plugins, in order (`ReaderComposition.descriptors(_:)`).
    public let descriptors: [PreviewDescriptor]

    /// `url` is the reader's preference document; nil keeps it in memory. `kinds` is the catalog of the mounted
    /// plugins, whose Settings > Previews rows the document keeps.
    public init(url: URL?, kinds: KindCatalog) {
        let descriptors = ReaderComposition.descriptors(kinds)
        self.descriptors = descriptors
        store = PreferenceStore(url: url, initial: ReaderPreferenceDocument()) { try $0.validate(descriptors) }
        observation = store.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    /// The display preferences; before the document is loaded, the defaults.
    var value: ReaderPreferenceValues { store.value.display }

    /// Display preferences each time the document is loaded or saved; nothing before it has loaded.
    var values: AnyPublisher<ReaderPreferenceValues, Never> {
        store.$value.dropFirst().map(\.display).removeDuplicates().eraseToAnyPublisher()
    }

    /// Reads the saved document the first time; later calls do nothing.
    public func load() throws { try store.load() }

    public var showsRemoteFolders: Bool { value.showsRemoteFolders }

    public func isEnabled(_ kind: String) -> Bool { store.value.preview(kind).enabled }

    public func maximumBytes(_ kind: String) -> Int64? {
        descriptors.first(where: { $0.id == kind }).map { store.value.descriptor($0).maximumBytes }
    }

    public func setShowsRemoteFolders(_ value: Bool) async throws {
        if let composition { return try await composition.updatePreferences { $0.showsRemoteFolders = value } }
        try setShowsRemoteFoldersStored(value)
    }

    public func setEnabled(_ kind: String, _ enabled: Bool) async throws {
        if let composition { return try await composition.setEnabled(kind, enabled) }
        try setEnabledStored(kind, enabled)
    }

    public func setMaximumBytes(_ kind: String, _ bytes: Int64) async throws {
        if let composition { return try await composition.setMaximumBytes(kind, bytes) }
        try setMaximumBytesStored(kind, bytes)
    }

    func setShowsRemoteFoldersStored(_ value: Bool) throws {
        try load()
        try store.update { $0.display.showsRemoteFolders = value }
    }

    func setEnabledStored(_ kind: String, _ enabled: Bool) throws {
        try updatePreview(kind) { $0.enabled = enabled }
    }

    func setMaximumBytesStored(_ kind: String, _ bytes: Int64) throws {
        guard let descriptor = descriptors.first(where: { $0.id == kind }), bytes > 0, bytes <= descriptor.maximumBytes else {
            throw CompositionError("Invalid preview size limit.")
        }
        try updatePreview(kind) { $0.maximumBytes = bytes }
    }

    /// Validated by the document itself, as every write is.
    private func updatePreview(_ kind: String, _ change: (inout ReaderPreferenceDocument.Preview) -> Void) throws {
        guard let limit = descriptors.first(where: { $0.id == kind })?.maximumBytes else {
            throw CompositionError("Unknown preview format.")
        }
        try load()
        try store.update { document in
            var preview = document.preview(kind, limit: limit)
            change(&preview)
            document.setPreview(kind, preview, limit: limit)
        }
    }
}
