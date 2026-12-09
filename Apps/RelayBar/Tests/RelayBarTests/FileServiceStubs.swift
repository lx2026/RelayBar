import RemoteHostContracts
import Foundation
@testable import RelayBar

/// What a test's file service leaves out: it refuses what it was not written to answer. These apply only to services
/// declared in the tests; RelayBar's own service answers every call itself.
extension RemoteFileServing {
    func readerAsset(server: RemoteServer, input: HostAssetInput) async throws -> HostAssetResult {
        throw HostError("No \(input.action) expected.")
    }
    func home(server: RemoteServer) async throws -> String { throw HostError("No home folder expected.") }
    func statFile(server: RemoteServer, path: String) async throws -> RemoteFileEntry? {
        _ = try await list(server: server, path: path)
        return nil
    }
    func uploadWithProgress(server: RemoteServer, localFile: URL, remoteDirectory: String, replaceExisting: Bool,
                            update: @escaping @Sendable (RemoteUploadUpdate) -> Void) async throws {
        throw HostError("No upload expected.")
    }
    func delete(server: RemoteServer, entry: RemoteFileEntry) async throws { throw HostError("No delete expected.") }
    func shutdown() {}
    func shutdownAndWait() async { shutdown() }
}

/// A file service for a reader that is opened but never browsed.
final class IdleFileService: RemoteFileServing, @unchecked Sendable {
    func list(server: RemoteServer, path: String) async throws -> [RemoteFileEntry] { [] }
    func download(server: RemoteServer, entry: RemoteFileEntry, to destination: URL,
                  progress: @escaping @Sendable (Int64) -> Void) async throws {}
    func prepareOriginal(server: RemoteServer, entry: RemoteFileEntry, maximumBytes: Int64,
                         progress: @escaping @Sendable (Int64) -> Void) async throws -> URL {
        throw RemoteFileError.previewTooLarge
    }
}
