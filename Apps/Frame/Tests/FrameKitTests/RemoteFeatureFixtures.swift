import BridgeProtocol
import Composition
import XCTest
@testable import FrameKit

struct FixtureRemoteLibrary: RemoteLibraryServing {
    var readCatalog: @Sendable () async throws -> BridgeCatalog = { .fixture() }
    var loader: RemoteFolderIndex.Loader = { _, _ in
        XCTFail("Unexpected fixture listing"); throw BridgeError("Fixture listing unavailable")
    }
    func catalog() async throws -> BridgeCatalog { try await readCatalog() }
    func list(source: BridgeSource, path: String) async throws -> ScanResult { try await loader(source, path) }
    func recheckHelper(_ source: BridgeSource) async {}
}

extension FrameComposition {
    /// A composition whose remote session is a fixture offering only the given capabilities.
    @MainActor
    static func fixture(preferencesURL: URL? = nil, mediaFeatures: FrameMediaFeatures? = nil,
                        library: (any RemoteLibraryServing)? = nil, files: (any RemoteFileReading)? = nil,
                        previews: (any RemotePreviewServing)? = nil, actions: (any RemoteActionServing)? = nil,
                        transfers: (any RemoteTransferServing)? = nil, hosts: (any RemoteHostServing)? = nil) -> FrameComposition {
        FrameComposition(preferencesURL: preferencesURL, mediaFeatures: mediaFeatures,
                         remoteSession: FixedRemoteSession(PartialRemoteSession(library: library, files: files, previews: previews,
                                                                                actions: actions, transfers: transfers, hosts: hosts)))
    }
}

@MainActor
func makeRemoteStore(defaults: UserDefaults = .standard,
                     preferencesURL: URL? = nil,
                     remoteCatalogLoader: @escaping @Sendable () async throws -> BridgeCatalog = { .fixture() },
                     remoteFolderLoader: @escaping RemoteFolderIndex.Loader = { _, _ in throw BridgeError("Fixture listing unavailable") },
                     actions: FixtureRemoteActions = .init(),
                     transfers: FixtureRemoteTransfers? = nil,
                     hosts: FixtureRemoteHosts? = nil) -> LibraryStore {
    let library = FixtureRemoteLibrary(readCatalog: remoteCatalogLoader, loader: remoteFolderLoader)
    let composition = FrameComposition.fixture(preferencesURL: preferencesURL, library: library, actions: actions,
                                               transfers: transfers, hosts: hosts)
    return LibraryStore(defaults: defaults, previews: composition)
}

struct FixtureRemoteActions: RemoteActionServing {
    var mutation: @Sendable (PhotoItem, BridgeChange, String) async throws -> UUID? = { _, _, _ in
        XCTFail("Unexpected fixture mutation"); throw BridgeError("Fixture mutation unavailable")
    }
    var deletion: @Sendable ([PhotoItem], String) async -> [FileActionFailure] = { photos, _ in
        XCTFail("Unexpected fixture deletion"); return photos.map { FileActionFailure(photo: $0, reason: "Fixture deletion unavailable") }
    }
    var archive: @Sendable (BridgeSource, String) async throws -> [PhotoItem] = { _, _ in
        XCTFail("Unexpected fixture archive listing"); throw BridgeError("Fixture archive unavailable")
    }
    func mutate(_ photo: PhotoItem, _ change: BridgeChange, root: String) async throws -> UUID? { try await mutation(photo, change, root) }
    func delete(_ photos: [PhotoItem], root: String) async -> [FileActionFailure] { await deletion(photos, root) }
    func archivedAssets(source: BridgeSource, root: String) async throws -> [PhotoItem] { try await archive(source, root) }
    @MainActor func composition() -> FrameComposition { .fixture(actions: self) }
}

struct FixtureRemoteTransfers: RemoteTransferServing {
    var uploading: @Sendable (URL, BridgeSource, String, Bool, @escaping @Sendable (RemoteTransferProgress) -> Void) async throws -> Void = { _, _, _, _, _ in
        XCTFail("Unexpected fixture upload"); throw BridgeError("Fixture upload unavailable")
    }
    var downloading: @Sendable (BridgeSource, String, Bool, URL, @escaping @Sendable (RemoteTransferProgress) -> Void) async throws -> Void = { _, _, _, _, _ in
        XCTFail("Unexpected fixture download"); throw BridgeError("Fixture download unavailable")
    }
    func upload(_ file: URL, source: BridgeSource, folder: String, replacing: Bool,
                progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
        try await uploading(file, source, folder, replacing, progress)
    }
    func download(source: BridgeSource, path: String, directory: Bool, to destination: URL,
                  progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
        try await downloading(source, path, directory, destination, progress)
    }
}

struct FixtureRemoteHosts: RemoteHostServing {
    var adding: @Sendable (String, String) async throws -> BridgeSource = { _, _ in throw BridgeError("Fixture hosts unavailable") }
    var removing: @Sendable (BridgeSource) async throws -> Void = { _ in }
    var recording: @Sendable (BridgeSource, String) async -> Void = { _, _ in }
    var removingRecent: @Sendable (BridgeLocation) async throws -> Void = { _ in }
    var clearing: @Sendable () async throws -> Void = {}
    func addHost(name: String, sshHost: String) async throws -> BridgeSource { try await adding(name, sshHost) }
    func removeHost(_ source: BridgeSource) async throws { try await removing(source) }
    func recordOpen(source: BridgeSource, path: String) async { await recording(source, path) }
    func removeRecent(_ location: BridgeLocation) async throws { try await removingRecent(location) }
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
    private func missing(_ what: String) -> BridgeError { BridgeError("\(what) is unavailable.") }

    func catalog() async throws -> BridgeCatalog {
        guard let library else { throw missing("Remote library") }; return try await library.catalog()
    }
    func list(source: BridgeSource, path: String) async throws -> ScanResult {
        guard let library else { throw missing("Remote library") }; return try await library.list(source: source, path: path)
    }
    func recheckHelper(_ source: BridgeSource) async { await library?.recheckHelper(source) }
    func resolve(_ photo: PhotoItem, includeCompanions: Bool, allowVideo: Bool, priority: Int) async throws -> PhotoItem {
        guard let files else { throw missing("Remote file access") }
        return try await files.resolve(photo, includeCompanions: includeCompanions, allowVideo: allowVideo, priority: priority)
    }
    func documentStats(source: BridgeSource, root: String, paths: [String]) async throws -> [BridgeEntry] {
        guard let files else { throw missing("Remote file access") }
        return try await files.documentStats(source: source, root: root, paths: paths)
    }
    func cachedMedia(_ photo: PhotoItem) async -> PhotoItem? { await files?.cachedMedia(photo) }
    func companionText(_ photo: PhotoItem) async -> [BridgeCompanionText] { await files?.companionText(photo) ?? [] }
    func pin(_ photo: PhotoItem?) async { await files?.pin(photo) }
    func preview(_ photo: PhotoItem, pixels: Int, priority: Int) async throws -> BridgeAssetResult {
        guard let previews else { throw missing("Remote preview") }
        return try await previews.preview(photo, pixels: pixels, priority: priority)
    }
    func mutate(_ photo: PhotoItem, _ change: BridgeChange, root: String) async throws -> UUID? {
        guard let actions else { throw missing("Remote action") }
        return try await actions.mutate(photo, change, root: root)
    }
    func delete(_ photos: [PhotoItem], root: String) async -> [FileActionFailure] {
        guard let actions else { return photos.map { FileActionFailure(photo: $0, reason: "Remote action is unavailable.") } }
        return await actions.delete(photos, root: root)
    }
    func archivedAssets(source: BridgeSource, root: String) async throws -> [PhotoItem] {
        guard let actions else { throw missing("Remote action") }
        return try await actions.archivedAssets(source: source, root: root)
    }
    func upload(_ file: URL, source: BridgeSource, folder: String, replacing: Bool,
                       progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
        guard let transfers else { throw missing("Remote transfer") }
        try await transfers.upload(file, source: source, folder: folder, replacing: replacing, progress: progress)
    }
    func download(source: BridgeSource, path: String, directory: Bool, to destination: URL,
                         progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws {
        guard let transfers else { throw missing("Remote transfer") }
        try await transfers.download(source: source, path: path, directory: directory, to: destination, progress: progress)
    }
    func addHost(name: String, sshHost: String) async throws -> BridgeSource {
        guard let hosts else { throw missing("Adding a host") }
        return try await hosts.addHost(name: name, sshHost: sshHost)
    }
    func removeHost(_ source: BridgeSource) async throws {
        guard let hosts else { throw missing("Removing a host") }
        try await hosts.removeHost(source)
    }
    func recordOpen(source: BridgeSource, path: String) async { await hosts?.recordOpen(source: source, path: path) }
    func removeRecent(_ location: BridgeLocation) async throws {
        guard let hosts else { throw missing("Remote history") }
        try await hosts.removeRecent(location)
    }
    func clearRecents() async throws {
        guard let hosts else { throw missing("Remote history") }
        try await hosts.clearRecents()
    }
}
