import Combine
import DocumentReview
import Composition
import Foundation
import ReaderCore
import SwiftData

struct LibraryRootInfo: Sendable {
    let id: UUID
    let displayName: String
}

struct LibraryLocation: Sendable {
    let root: LibraryRootInfo
    let url: URL
}

/// Domain data stays in the app's existing catalog, outside feature configuration.
@MainActor
final class ReaderLibraryData {
    let context: ModelContext
    let defaults: UserDefaults
    /// A scanner given in place of the reader's own walk, as tests do; nil uses the walk.
    let scanner: ReaderLibraryFeatures.Scanner?
    /// The catalog of the reader's plugins, which decides the kind of every file a scan lists.
    let kinds: KindCatalog
    /// The recent folders a person removed from the list, by root identifier.
    static let hiddenRootsKey = "hiddenRecentRoots"
    init(context: ModelContext, defaults: UserDefaults, scanner: ReaderLibraryFeatures.Scanner?, kinds: KindCatalog) {
        self.context = context; self.defaults = defaults; self.scanner = scanner; self.kinds = kinds
    }
}

@MainActor
final class ReaderCatalogFeature {
    private weak var context: FeatureContext?
    private let library: ReaderLibraryData
    private let access: ReaderLocalAccessFeature
    var isActive: Bool { context?.isActive == true }
    init(_ context: FeatureContext, data: ReaderLibraryData, access: ReaderLocalAccessFeature) {
        self.context = context; library = data; self.access = access
    }
    private func data() throws -> ReaderLibraryData {
        guard let context else { throw CompositionError("Folder catalog is unavailable.") }
        try context.checkActive()
        return library
    }
    private func records(_ data: ReaderLibraryData) throws -> [LibraryRootRecord] {
        try data.context.fetch(FetchDescriptor<LibraryRootRecord>(sortBy: [SortDescriptor(\.lastOpenedAt, order: .reverse)]))
    }
    private func info(_ record: LibraryRootRecord) -> LibraryRootInfo { .init(id: record.id, displayName: record.displayName) }
    private func bookmark(_ url: URL) throws -> Data { try ReaderCatalogStore.bookmark(for: url) }
    private func resolve(_ record: LibraryRootRecord, data: ReaderLibraryData) throws -> URL {
        var stale = false
        let url = try ReaderCatalogStore.resolve(record.bookmarkData, root: record.id, isStale: &stale)
        if stale {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let bookmark = try? bookmark(url) { record.bookmarkData = bookmark; try? data.context.save() }
        }
        return url
    }
    func record(_ id: UUID) throws -> LibraryRootInfo? {
        let data = try data()
        return try records(data).first { $0.id == id }.map(info)
    }
    /// A pin needs a bookmark even before the folder has been opened as a library. Leave its history alone.
    func open(_ url: URL, replacing id: UUID? = nil, forPin: Bool = false) throws -> LibraryLocation {
        let data = try data()
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { throw CocoaError(.fileReadUnsupportedScheme) }
        let existing = try records(data).first { record in
            if let id { return record.id == id }
            return (try? resolve(record, data: data).resolvingSymlinksInPath().standardizedFileURL.path)
                == url.resolvingSymlinksInPath().standardizedFileURL.path
        }
        if forPin, let existing { return LibraryLocation(root: info(existing), url: url) }
        let bytes = try bookmark(url)
        let record = existing ?? LibraryRootRecord(id: UUID(), displayName: url.lastPathComponent, bookmarkData: bytes)
        if existing == nil { data.context.insert(record) }
        record.bookmarkData = bytes; record.displayName = url.lastPathComponent; record.lastOpenedAt = .now
        try data.context.save()
        if forPin { try hide(record.id) } else { show(record.id, data: data) }
        return LibraryLocation(root: info(record), url: url)
    }
    private func show(_ id: UUID, data: ReaderLibraryData) {
        let hidden = data.defaults.stringArray(forKey: ReaderLibraryData.hiddenRootsKey) ?? []
        guard hidden.contains(id.uuidString) else { return }
        data.defaults.set(hidden.filter { $0 != id.uuidString }, forKey: ReaderLibraryData.hiddenRootsKey)
    }
    func recent(_ id: UUID) throws -> LibraryLocation {
        let data = try data()
        guard let record = try records(data).first(where: { $0.id == id }) else { throw CompositionError("Folder is no longer in the catalog.") }
        let url = try resolve(record, data: data)
        record.lastOpenedAt = .now; try data.context.save()
        show(id, data: data)
        return LibraryLocation(root: info(record), url: url)
    }
    func authorizedRoot(_ id: UUID, matching url: URL) throws -> URL {
        let data = try data()
        guard let record = try records(data).first(where: { $0.id == id }) else { throw CompositionError("Choose this folder again.") }
        let authorized = try resolve(record, data: data)
        let scoped = authorized.startAccessingSecurityScopedResource()
        defer { if scoped { authorized.stopAccessingSecurityScopedResource() } }
        guard authorized.resolvingSymlinksInPath().standardizedFileURL == url.resolvingSymlinksInPath().standardizedFileURL else {
            throw CompositionError("The folder location changed. Open it again before reading.")
        }
        return authorized
    }
    func activate(_ url: URL, rootID: UUID) throws {
        let authorized = try authorizedRoot(rootID, matching: url)
        try access.activate(authorized, rootID: rootID)
    }
    func hide(_ id: UUID) throws {
        let data = try data()
        var hidden = Set(data.defaults.stringArray(forKey: ReaderLibraryData.hiddenRootsKey) ?? [])
        hidden.insert(id.uuidString); data.defaults.set(Array(hidden), forKey: ReaderLibraryData.hiddenRootsKey)
    }
    /// The paths, relative to a recent folder, that still exist there, in the order given.
    func existingFiles(_ id: UUID, paths: [String]) -> [String] {
        guard !paths.isEmpty, let data = try? data(), let record = try? records(data).first(where: { $0.id == id }),
              let url = try? resolve(record, data: data) else { return [] }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return paths.filter { path in
            guard !path.isEmpty, !path.hasPathPrefix("/"), !path.pathParts().contains("..") else { return false }
            var directory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.appendingPathComponent(path).path, isDirectory: &directory)
                && !directory.boolValue
        }
    }
    func recents() throws -> [RecentFolder] {
        try folders(pinned: []).recent
    }
    func folders(pinned: Set<UUID>) throws -> (recent: [RecentFolder], pinned: [RecentFolder]) {
        let data = try data(), hidden = Set(data.defaults.stringArray(forKey: ReaderLibraryData.hiddenRootsKey) ?? [])
        var seen = Set<String>()
        var recent: [RecentFolder] = [], pins: [RecentFolder] = []
        for record in try records(data) {
            let inHistory = recent.count < 8 && !hidden.contains(record.id.uuidString)
            guard inHistory || pinned.contains(record.id) else { continue }
            let url = try? resolve(record, data: data)
            let key = url?.resolvingSymlinksInPath().standardizedFileURL.path ?? record.id.uuidString
            let scoped = url?.startAccessingSecurityScopedResource() ?? false
            defer { if scoped { url?.stopAccessingSecurityScopedResource() } }
            let available = url.map { FileManager.default.isReadableFile(atPath: $0.path) } ?? false
            let folder = RecentFolder(id: record.id, name: record.displayName,
                                      parentPath: url?.deletingLastPathComponent().path ?? "Location unavailable", available: available,
                                      path: url?.path, opened: record.lastOpenedAt)
            if pinned.contains(record.id) {
                var pin = folder
                pin.resolvedPath = url == nil ? nil : key
                pins.append(pin)
            }
            if inHistory && seen.insert(key).inserted { recent.append(folder) }
        }
        return (recent, pins)
    }
}

@MainActor
final class ReaderFavoritesFeature {
    private weak var context: FeatureContext?
    private let library: ReaderLibraryData
    var isActive: Bool { context?.isActive == true }
    init(_ context: FeatureContext, data: ReaderLibraryData) { self.context = context; library = data }
    private func model() throws -> ModelContext {
        guard let context else { throw CompositionError("Pins are unavailable.") }
        try context.checkActive()
        return library.context
    }
    // Every read fetches only the library's rows, or the rows asked for by key, never the whole catalog.
    func favorites(rootID: UUID) throws -> Set<PhotoItem.ID> {
        let records = try model().fetch(FetchDescriptor<FavoriteRecord>(predicate: #Predicate { $0.rootID == rootID && $0.isFavorite }))
        return Set(records.map(\.key))
    }
    func set(_ photos: [PhotoItem], favorite: Bool) throws {
        let model = try model(), keys = Array(Set(photos.map(\.favoriteID)))
        let records = try model.fetch(FetchDescriptor<FavoriteRecord>(predicate: #Predicate { keys.contains($0.key) }))
        var byKey = Dictionary(records.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        for photo in photos {
            if let record = byKey[photo.favoriteID] { record.isFavorite = favorite }
            else {
                let record = FavoriteRecord(rootID: photo.rootID, relativePath: photo.relativePath, isFavorite: favorite)
                model.insert(record); byKey[photo.favoriteID] = record
            }
        }
        try model.save()
    }

    // Opened times and folder baselines live beside the favourites, keyed the same way. A catalog made without
    // their models (an older schema) simply has no markers.
    private var tracksOpening: Bool {
        let names = Set(library.context.container.schema.entities.map(\.name))
        return names.contains("OpenedFileRecord") && names.contains("FolderBaselineRecord")
    }
    /// The library's folder baselines by folder path and the files' opened times by key, or nil without the models.
    func changeState(rootID: UUID) throws -> (baselines: [String: Date], opened: [String: Date])? {
        guard tracksOpening else { return nil }
        let model = try model()
        let baselines = try model.fetch(FetchDescriptor<FolderBaselineRecord>(predicate: #Predicate { $0.rootID == rootID }))
        let opened = try model.fetch(FetchDescriptor<OpenedFileRecord>(predicate: #Predicate { $0.rootID == rootID }))
        return (Dictionary(baselines.map { ($0.folderPath, $0.baseline) }, uniquingKeysWith: { first, _ in first }),
                Dictionary(opened.map { ($0.key, $0.openedAt) }, uniquingKeysWith: { first, _ in first }))
    }
    /// Records a folder's baseline the first time it is listed; an existing one is kept. Returns the one in force.
    func recordBaseline(rootID: UUID, folder: String, baseline: Date) throws -> Date? {
        guard tracksOpening else { return nil }
        let model = try model()
        let key = FavoriteRecord.makeKey(rootID: rootID, relativePath: folder)
        var descriptor = FetchDescriptor<FolderBaselineRecord>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        if let record = try model.fetch(descriptor).first { return record.baseline }
        model.insert(FolderBaselineRecord(rootID: rootID, folderPath: folder, baseline: baseline))
        try model.save()
        return baseline
    }
    /// Records the baselines of folders listed for the first time with one fetch of the library's baselines and
    /// one save; an existing baseline is kept. Returns the baselines in force for the folders given.
    func recordBaselines(rootID: UUID, _ baselines: [String: Date]) throws -> [String: Date]? {
        guard tracksOpening else { return nil }
        guard !baselines.isEmpty else { return [:] }
        let model = try model()
        let keys = baselines.keys.map { FavoriteRecord.makeKey(rootID: rootID, relativePath: $0) }
        let records = try model.fetch(FetchDescriptor<FolderBaselineRecord>(predicate: #Predicate { keys.contains($0.key) }))
        var known = Dictionary(records.map { ($0.folderPath, $0.baseline) }, uniquingKeysWith: { first, _ in first })
        for (folder, baseline) in baselines where known[folder] == nil {
            model.insert(FolderBaselineRecord(rootID: rootID, folderPath: folder, baseline: baseline))
            known[folder] = baseline
        }
        if model.hasChanges { try model.save() }
        return known.filter { baselines[$0.key] != nil }
    }
    func markOpened(rootID: UUID, relativePath: String, at date: Date) throws {
        guard tracksOpening else { return }
        let model = try model()
        let key = FavoriteRecord.makeKey(rootID: rootID, relativePath: relativePath)
        if let record = try model.fetch(FetchDescriptor<OpenedFileRecord>(predicate: #Predicate { $0.key == key })).first {
            record.openedAt = date; record.held = false
        } else {
            model.insert(OpenedFileRecord(rootID: rootID, relativePath: relativePath, openedAt: date))
        }
        try model.save()
    }
    /// Keeps these entries while the reader moves their files to the Trash or the Archive.
    func holdOpened(keys: Set<String>) throws {
        guard tracksOpening, !keys.isEmpty else { return }
        let model = try model(), keys = Array(keys)
        for record in try model.fetch(FetchDescriptor<OpenedFileRecord>(predicate: #Predicate { keys.contains($0.key) })) { record.held = true }
        try model.save()
    }
    /// Drops the entries of files deleted for good: those in `keys` always, those in `heldKeys` only while still
    /// held (a released entry belongs to a file listed at that path since). Returns the keys dropped.
    @discardableResult
    func forgetOpened(keys: Set<String>, heldKeys: Set<String>) throws -> [String] {
        guard tracksOpening, !keys.isEmpty || !heldKeys.isEmpty else { return [] }
        let model = try model(), named = Array(keys.union(heldKeys))
        var dropped: [String] = []
        for record in try model.fetch(FetchDescriptor<OpenedFileRecord>(predicate: #Predicate { named.contains($0.key) }))
        where keys.contains(record.key) || (record.held && heldKeys.contains(record.key)) {
            dropped.append(record.key); model.delete(record)
        }
        if model.hasChanges { try model.save() }
        return dropped
    }
    /// Drops the opened times of `folder`'s files that its listing no longer has, except those the reader moved away
    /// itself; an entry whose file is listed again stops being held. Returns the keys dropped.
    @discardableResult
    func pruneOpened(rootID: UUID, folder: String, keeping paths: Set<String>) throws -> [String] {
        guard tracksOpening else { return [] }
        let model = try model()
        let records = try model.fetch(FetchDescriptor<OpenedFileRecord>(predicate: #Predicate { $0.rootID == rootID })).filter {
            ($0.relativePath as NSString).deletingLastPathComponent == folder
        }
        var dropped: [String] = []
        for record in records {
            if paths.contains(record.relativePath) {
                if record.held { record.held = false }
            } else if !record.held {
                dropped.append(record.key); model.delete(record)
            }
        }
        if model.hasChanges { try model.save() }
        return dropped
    }
}

@MainActor
final class ReaderScanningFeature {
    private weak var context: FeatureContext?
    private let library: ReaderLibraryData
    private let catalog: ReaderCatalogFeature
    private let access: ReaderLocalAccessFeature
    private let work: ReaderFeatureWork
    private struct OwnedIndex { let index: LocalFolderIndex; let access: ReaderLocalAccessLease }
    private var indexes: [UUID: OwnedIndex] = [:]
    private var closed = false
    var isActive: Bool { !closed && context?.isActive == true }
    init(_ context: FeatureContext, data: ReaderLibraryData, catalog: ReaderCatalogFeature, access: ReaderLocalAccessFeature) {
        self.context = context; library = data; self.catalog = catalog; self.access = access
        work = ReaderFeatureWork(context, access: access)
    }
    func makeIndex(root: URL, rootID: UUID) throws -> LocalFolderIndex {
        guard let context, !closed else { throw CompositionError("Local scanning is unavailable.") }
        try context.checkActive()
        let url = try catalog.authorizedRoot(rootID, matching: root)
        let access = try access.acquire([url], rootID: rootID)
        let index = LocalFolderIndex(root: root, rootID: rootID, kinds: library.kinds, authorize: { [weak context] in
            guard let context else { throw CancellationError() }
            try context.checkActive()
        })
        let id = UUID()
        indexes[id] = OwnedIndex(index: index, access: access)
        index.didShutdown = { [weak self] in self?.releaseIndex(id) }
        return index
    }
    private func releaseIndex(_ id: UUID) {
        indexes.removeValue(forKey: id)?.access.release()
    }
    /// The whole-library scan behind Subfolders, walked off the main actor under the folder's access. Batches are
    /// handed to `emit` from the walk as they are ready. A scanner given to the store instead (as tests do) runs to
    /// its end and is handed over as one last batch.
    /// Checks the scan's root against the catalog at once, so the walk itself never reads the catalog.
    func authorizeLibraryScan(root: URL, rootID: UUID) throws -> URL {
        guard let context, !closed else { throw CompositionError("Local scanning is unavailable.") }
        try context.checkActive()
        return try catalog.authorizedRoot(rootID, matching: root)
    }
    func scanLibrary(root: URL, authorized: URL, rootID: UUID, starts: [String], limits: LibraryScanLimits,
                     inbox: LibraryScanInbox, emit: @escaping @Sendable (LibraryScanBatch) -> Void) async throws {
        guard let context, !closed else { throw CompositionError("Local scanning is unavailable.") }
        try context.checkActive()
        let scanner = library.scanner, kinds = library.kinds
        try await work.run(roots: [authorized], rootID: rootID) {
            if let scanner {
                inbox.close()
                emit(LibraryScanWalker.batch(from: try await scanner(root, rootID)))
            } else {
                try LibraryScanWalker.walk(rootURL: root, rootID: rootID, kinds: kinds, starts: starts, limits: limits, inbox: inbox, emit: emit)
            }
        }
        guard !closed else { throw CancellationError() }
        try context.checkActive()
    }
    /// Lists folders the whole-library scan listed again, after the file system reported a change in them, under the
    /// folder's access and off the main actor.
    func relist(root: URL, rootID: UUID, folders: [String], known: Set<String>, previous: [String: [String]],
                limit: Int) async throws -> LibraryScanBatch {
        guard let context, !closed else { throw CompositionError("Local scanning is unavailable.") }
        try context.checkActive()
        let authorized = try catalog.authorizedRoot(rootID, matching: root)
        let kinds = library.kinds
        let batch = try await work.run(roots: [authorized], rootID: rootID) {
            try LibraryScanWalker.relist(rootURL: root, rootID: rootID, kinds: kinds, folders: folders, known: known, previous: previous, limit: limit)
        }
        guard !closed else { throw CancellationError() }
        try context.checkActive()
        return batch
    }
    func stop() { closed = true; work.cancel(); for owned in indexes.values { owned.index.stop() } }
    func shutdown() async {
        stop()
        for owned in Array(indexes.values) { await owned.index.shutdown() }
        for id in Array(indexes.keys) { releaseIndex(id) }
    }
}

// The local catalog, favourites and scanning exist once the app's SwiftData catalog is open.

struct CatalogFeature: Feature {
    @Constant var data: ReaderLibraryData
    @Need(ReaderServices.LocalAccess.self) var access
    @Offer(ReaderServices.Catalog.self) var catalog
    @Offer(ReaderServices.Favorites.self) var favorites

    func run(_ context: FeatureContext) async throws {
        catalog.set(ReaderCatalogFeature(context, data: data, access: access))
        favorites.set(ReaderFavoritesFeature(context, data: data))
    }
}

struct ScanningFeature: Feature {
    @Constant var data: ReaderLibraryData
    @Need(ReaderServices.Catalog.self) var catalog
    @Need(ReaderServices.LocalAccess.self) var access
    @Offer(ReaderServices.Scanning.self) var scanning

    func run(_ context: FeatureContext) async throws {
        let feature = ReaderScanningFeature(context, data: data, catalog: catalog, access: access)
        try context.effect("local scanning", cancel: { feature.stop() }) { await feature.shutdown() }
        scanning.set(feature)
    }
}

/// The shell's view of the local library. Each property is present while its feature is loaded.
@MainActor
public final class ReaderLibraryFeatures {
    /// The catalog of the reader's plugins, set by the reader that owns these features before any of them runs.
    var kinds = KindCatalog([])
    public typealias Scanner = @Sendable (URL, UUID) async throws -> ScanResult
    let accessOperations: ReaderSecurityScopeOperations
    /// The open catalog. Its features join the tree once this is bound.
    private(set) var data: ReaderLibraryData?
    private var defaults = UserDefaults.standard
    private var scanner: Scanner?
    private var runtime: FeatureRuntime?
    var access: ReaderLocalAccessFeature? { runtime?.service(ReaderServices.LocalAccess.self) }
    var catalog: ReaderCatalogFeature? { runtime?.service(ReaderServices.Catalog.self) }
    var favorites: ReaderFavoritesFeature? { runtime?.service(ReaderServices.Favorites.self) }
    var scanning: ReaderScanningFeature? { runtime?.service(ReaderServices.Scanning.self) }
    public var canUseCatalog: Bool { catalog?.isActive == true }
    public var canFavorite: Bool { favorites?.isActive == true }
    public var canScan: Bool { scanning?.isActive == true }
    public init() { accessOperations = ReaderSecurityScopeOperations() }
    init(accessOperations: ReaderSecurityScopeOperations) { self.accessOperations = accessOperations }
    func attach(_ runtime: FeatureRuntime) { self.runtime = runtime }
    func closeLocalRoot() { access?.closeRoot() }
    func configure(defaults: UserDefaults, scanner: Scanner?) {
        guard data == nil else { return }
        self.defaults = defaults; self.scanner = scanner
    }
    func bind(_ model: ModelContext) throws {
        if let data {
            guard data.context === model else { throw CompositionError("The library already uses another catalog.") }
        } else { data = ReaderLibraryData(context: model, defaults: defaults, scanner: scanner, kinds: kinds) }
    }
}
