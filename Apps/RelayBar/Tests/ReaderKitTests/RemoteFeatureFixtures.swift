import RemoteHostContracts
import Composition
import XCTest
@testable import ReaderKit

struct FixtureRemoteLibrary: RemoteLibraryServing {
    let listings = RemoteListings()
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
                        transfers: (any RemoteTransferring)? = nil, hosts: (any RemoteHostServing)? = nil) -> ReaderComposition {
        ReaderComposition(preferencesURL: preferencesURL, mediaFeatures: mediaFeatures,
                         remoteSession: SessionDoubles(library: library, files: files, previews: previews,
                                                                 actions: actions, transfers: transfers, hosts: hosts))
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

struct FixtureRemoteTransfers: RemoteTransferring {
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
    var connecting: @Sendable (HostTarget, String?) async throws -> (HostLocation, ScanResult) = { _, _ in throw HostError("Fixture hosts unavailable") }
    func connectHost(_ target: HostTarget, folder: String?) async throws -> (HostLocation, ScanResult) {
        try await connecting(target, folder)
    }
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
