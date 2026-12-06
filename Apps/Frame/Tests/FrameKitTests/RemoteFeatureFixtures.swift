import BridgeProtocol
import Composition
import XCTest
@testable import FrameKit

struct FixtureRemoteLibrary: RemoteLibraryServing {
    var readCatalog: @Sendable () async throws -> BridgeResponse = { BridgeResponse() }
    var loader: RemoteFolderIndex.Loader = { _, _ in
        XCTFail("Unexpected fixture listing"); throw BridgeError("Fixture listing unavailable")
    }
    func catalog() async throws -> BridgeResponse { try await readCatalog() }
    func list(source: BridgeSource, path: String) async throws -> ScanResult { try await loader(source, path) }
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
                     remoteCatalogLoader: @escaping @Sendable () async throws -> BridgeResponse = { BridgeResponse() },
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
    var mutation: @Sendable (PhotoItem, String, String) async throws -> UUID? = { _, _, _ in
        XCTFail("Unexpected fixture mutation"); throw BridgeError("Fixture mutation unavailable")
    }
    var deletion: @Sendable ([PhotoItem], String) async -> [FileActionFailure] = { photos, _ in
        XCTFail("Unexpected fixture deletion"); return photos.map { FileActionFailure(photo: $0, reason: "Fixture deletion unavailable") }
    }
    var archive: @Sendable (BridgeSource, String) async throws -> [PhotoItem] = { _, _ in
        XCTFail("Unexpected fixture archive listing"); throw BridgeError("Fixture archive unavailable")
    }
    func mutate(_ photo: PhotoItem, action: String, root: String) async throws -> UUID? { try await mutation(photo, action, root) }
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
