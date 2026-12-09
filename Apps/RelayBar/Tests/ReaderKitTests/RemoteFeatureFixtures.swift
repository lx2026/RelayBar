import RemoteHostContracts
import Composition
import XCTest
@testable import ReaderKit

struct FixtureRemoteLibrary: RemoteLibraryServing {
    var readCatalog: @Sendable () async throws -> HostCatalog = { .fixture() }
    var loader: RemoteFolderIndex.Loader = { _, _ in
        XCTFail("Unexpected fixture listing"); throw HostError("Fixture listing unavailable")
    }
    func catalog() async throws -> HostCatalog { try await readCatalog() }
    var readHome: @Sendable (HostSource) async throws -> String = { _ in throw HostError("Fixture home folder unavailable") }
    func list(source: HostSource, path: String) async throws -> ScanResult { try await loader(source, path) }
    func home(_ source: HostSource) async throws -> String { try await readHome(source) }
    func recheckHelper(_ source: HostSource) async {}
}

extension ReaderComposition {
    /// A composition whose remote session is a fixture offering only the given capabilities.
    @MainActor
    static func fixture(preferencesURL: URL? = nil, mediaFeatures: ReaderMediaFeatures? = nil,
                        library: (any RemoteLibraryServing)? = nil, files: (any RemoteFileReading)? = nil,
                        previews: (any RemotePreviewServing)? = nil, actions: (any RemoteActionServing)? = nil,
                        transfers: (any RemoteTransferServing)? = nil, hosts: (any RemoteHostServing)? = nil) -> ReaderComposition {
        ReaderComposition(preferencesURL: preferencesURL, mediaFeatures: mediaFeatures,
                         remoteSession: FixedRemoteSession(PartialRemoteSession(library: library, files: files, previews: previews,
                                                                                actions: actions, transfers: transfers, hosts: hosts)))
    }
}

@MainActor
func makeRemoteStore(defaults: UserDefaults = .standard,
                     preferencesURL: URL? = nil,
                     remoteCatalogLoader: @escaping @Sendable () async throws -> HostCatalog = { .fixture() },
                     remoteFolderLoader: @escaping RemoteFolderIndex.Loader = { _, _ in throw HostError("Fixture listing unavailable") },
                     actions: FixtureRemoteActions = .init(),
                     transfers: FixtureRemoteTransfers? = nil,
                     hosts: FixtureRemoteHosts? = nil) -> LibraryStore {
    let library = FixtureRemoteLibrary(readCatalog: remoteCatalogLoader, loader: remoteFolderLoader)
    let composition = ReaderComposition.fixture(preferencesURL: preferencesURL, library: library, actions: actions,
                                               transfers: transfers, hosts: hosts)
    return LibraryStore(defaults: defaults, previews: composition)
}

struct FixtureRemoteActions: RemoteActionServing {
    var mutation: @Sendable (PhotoItem, HostChange, String) async throws -> UUID? = { _, _, _ in
        XCTFail("Unexpected fixture mutation"); throw HostError("Fixture mutation unavailable")
    }
    var deletion: @Sendable ([PhotoItem], String) async -> [FileActionFailure] = { photos, _ in
        XCTFail("Unexpected fixture deletion"); return photos.map { FileActionFailure(photo: $0, reason: "Fixture deletion unavailable") }
    }
    var archive: @Sendable (HostSource, String) async throws -> [PhotoItem] = { _, _ in
        XCTFail("Unexpected fixture archive listing"); throw HostError("Fixture archive unavailable")
    }
    func mutate(_ photo: PhotoItem, _ change: HostChange, root: String) async throws -> UUID? { try await mutation(photo, change, root) }
    func delete(_ photos: [PhotoItem], root: String) async -> [FileActionFailure] { await deletion(photos, root) }
    func archivedAssets(source: HostSource, root: String) async throws -> [PhotoItem] { try await archive(source, root) }
    @MainActor func composition() -> ReaderComposition { .fixture(actions: self) }
}

struct FixtureRemoteTransfers: RemoteTransferServing {
    var uploading: @Sendable (URL, HostSource, String, Bool, @escaping @Sendable (RemoteTransferProgress) -> Void) async throws -> Void = { _, _, _, _, _ in
        XCTFail("Unexpected fixture upload"); throw HostError("Fixture upload unavailable")
    }
    var downloading: @Sendable (HostSource, String, Bool, URL, @escaping @Sendable (RemoteTransferProgress) -> Void) async throws -> Void = { _, _, _, _, _ in
        XCTFail("Unexpected fixture download"); throw HostError("Fixture download unavailable")
    }
    func upload(_ file: URL, source: HostSource, folder: String, replacing: Bool,
                progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
        try await uploading(file, source, folder, replacing, progress)
    }
    func download(source: HostSource, path: String, directory: Bool, to destination: URL,
                  progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
        try await downloading(source, path, directory, destination, progress)
    }
}

struct FixtureRemoteHosts: RemoteHostServing {
    var adding: @Sendable (String, String) async throws -> HostSource = { _, _ in throw HostError("Fixture hosts unavailable") }
    var removing: @Sendable (HostSource) async throws -> Void = { _ in }
    var recording: @Sendable (HostSource, String) async -> Void = { _, _ in }
    var removingRecent: @Sendable (HostLocation) async throws -> Void = { _ in }
    var clearing: @Sendable () async throws -> Void = {}
    func addHost(name: String, sshHost: String) async throws -> HostSource { try await adding(name, sshHost) }
    func removeHost(_ source: HostSource) async throws { try await removing(source) }
    func recordOpen(source: HostSource, path: String) async { await recording(source, path) }
    func removeRecent(_ location: HostLocation) async throws { try await removingRecent(location) }
    func clearRecents() async throws { try await clearing() }
}

/// A session assembled from whichever capabilities a fixture supplies.
/// A missing capability reports that it is unavailable.
struct PartialRemoteSession: RemoteAssetServing, RemoteTransferServing, RemoteHostServing {
    private let library: (any RemoteLibraryServing)?
    private let files: (any RemoteFileReading)?
    private let previews: (any RemotePreviewServing)?
    private let actions: (any RemoteActionServing)?
    private let transfers: (any RemoteTransferServing)?
    private let hosts: (any RemoteHostServing)?
    init(library: (any RemoteLibraryServing)? = nil, files: (any RemoteFileReading)? = nil,
                previews: (any RemotePreviewServing)? = nil, actions: (any RemoteActionServing)? = nil,
                transfers: (any RemoteTransferServing)? = nil, hosts: (any RemoteHostServing)? = nil) {
        self.library = library; self.files = files; self.previews = previews; self.actions = actions
        self.transfers = transfers; self.hosts = hosts
    }
    private func missing(_ what: String) -> HostError { HostError("\(what) is unavailable.") }

    func catalog() async throws -> HostCatalog {
        guard let library else { throw missing("Remote library") }; return try await library.catalog()
    }
    func list(source: HostSource, path: String) async throws -> ScanResult {
        guard let library else { throw missing("Remote library") }; return try await library.list(source: source, path: path)
    }
    func home(_ source: HostSource) async throws -> String {
        guard let library else { throw missing("Remote library") }; return try await library.home(source)
    }
    func recheckHelper(_ source: HostSource) async { await library?.recheckHelper(source) }
    func resolve(_ photo: PhotoItem, includeCompanions: Bool, allowVideo: Bool, priority: Int) async throws -> PhotoItem {
        guard let files else { throw missing("Remote file access") }
        return try await files.resolve(photo, includeCompanions: includeCompanions, allowVideo: allowVideo, priority: priority)
    }
    func documentStats(source: HostSource, root: String, paths: [String]) async throws -> [HostEntry] {
        guard let files else { throw missing("Remote file access") }
        return try await files.documentStats(source: source, root: root, paths: paths)
    }
    func cachedMedia(_ photo: PhotoItem) async -> PhotoItem? { await files?.cachedMedia(photo) }
    func companionText(_ photo: PhotoItem) async -> [HostCompanionText] { await files?.companionText(photo) ?? [] }
    func pin(_ photo: PhotoItem?) async { await files?.pin(photo) }
    func preview(_ photo: PhotoItem, pixels: Int, priority: Int) async throws -> HostAssetResult {
        guard let previews else { throw missing("Remote preview") }
        return try await previews.preview(photo, pixels: pixels, priority: priority)
    }
    func mutate(_ photo: PhotoItem, _ change: HostChange, root: String) async throws -> UUID? {
        guard let actions else { throw missing("Remote action") }
        return try await actions.mutate(photo, change, root: root)
    }
    func delete(_ photos: [PhotoItem], root: String) async -> [FileActionFailure] {
        guard let actions else { return photos.map { FileActionFailure(photo: $0, reason: "Remote action is unavailable.") } }
        return await actions.delete(photos, root: root)
    }
    func archivedAssets(source: HostSource, root: String) async throws -> [PhotoItem] {
        guard let actions else { throw missing("Remote action") }
        return try await actions.archivedAssets(source: source, root: root)
    }
    func upload(_ file: URL, source: HostSource, folder: String, replacing: Bool,
                       progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
        guard let transfers else { throw missing("Remote transfer") }
        try await transfers.upload(file, source: source, folder: folder, replacing: replacing, progress: progress)
    }
    func download(source: HostSource, path: String, directory: Bool, to destination: URL,
                         progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
        guard let transfers else { throw missing("Remote transfer") }
        try await transfers.download(source: source, path: path, directory: directory, to: destination, progress: progress)
    }
    func addHost(name: String, sshHost: String) async throws -> HostSource {
        guard let hosts else { throw missing("Adding a host") }
        return try await hosts.addHost(name: name, sshHost: sshHost)
    }
    func removeHost(_ source: HostSource) async throws {
        guard let hosts else { throw missing("Removing a host") }
        try await hosts.removeHost(source)
    }
    func recordOpen(source: HostSource, path: String) async { await hosts?.recordOpen(source: source, path: path) }
    func removeRecent(_ location: HostLocation) async throws {
        guard let hosts else { throw missing("Remote history") }
        try await hosts.removeRecent(location)
    }
    func clearRecents() async throws {
        guard let hosts else { throw missing("Remote history") }
        try await hosts.clearRecents()
    }
}
