import BridgeProtocol
import Foundation
@testable import RelayBar

/// What a test's file service leaves out: it refuses what it was not written to answer. These apply only to services
/// declared in the tests; RelayBar's own service answers every call itself.
extension RemoteFileServing {
    func frameAsset(server: RemoteServer, input: BridgeAssetInput) async throws -> BridgeAssetResult {
        throw BridgeError("No \(input.action) expected.")
    }
    func loadPath(server: RemoteServer, path: String) async throws -> RemotePathLoadResult {
        .directory(try await list(server: server, path: path))
    }
    func uploadWithProgress(server: RemoteServer, localFile: URL, remoteDirectory: String, replaceExisting: Bool,
                            update: @escaping @Sendable (RemoteUploadUpdate) -> Void) async throws {
        throw BridgeError("No upload expected.")
    }
    func delete(server: RemoteServer, entry: RemoteFileEntry) async throws { throw BridgeError("No delete expected.") }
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
