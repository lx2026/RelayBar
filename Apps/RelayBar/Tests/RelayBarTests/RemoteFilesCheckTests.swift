import AssetGrouping
import Foundation
import PreviewSupport
import RemoteFileProtocol
import XCTest
@testable import RelayBar

/// `RelayBar --check-remote-files`: the reader's remote file work against a host, with no app, no window and no saved
/// state. A host on this Mac answers over SFTP alone; a host that does not resolve answers nothing.
@MainActor
final class RemoteFilesCheckTests: XCTestCase {
    func testTheCheckPassesAndLeavesTheFolderAndTheMacAsTheyWere() async throws {
        let root = try temporaryFolder()
        let host = try NoPythonHost(folder: root.appendingPathComponent("host"))
        let docs = root.appendingPathComponent("host/docs")
        let before = try contents(of: docs), leftovers = try checkFolders()
        var lines: [String] = []
        let passed = await RemoteFilesCheck.run(sshHost: "fixture.invalid", folder: "/docs", makeService: { host }) {
            lines.append($0)
        }
        XCTAssertTrue(passed, lines.joined(separator: " / "))
        XCTAssertEqual(lines.map { String($0.prefix { $0 != " " }) },
                       ["list", "upload", "find", "fetch", "download", "delete", "gone", "passed:"])
        guard lines.count == 8 else { return }
        XCTAssertTrue(lines.dropLast().allSatisfy { $0.contains(" passed ") && $0.contains(" s ") }, lines.joined(separator: "\n"))
        XCTAssertTrue(lines[0].hasSuffix("answered over SFTP alone"), lines[0])
        XCTAssertEqual(try contents(of: docs), before, "the remote folder is as it was")
        XCTAssertEqual(try checkFolders(), leftovers, "no local file is left")
        let actions = await host.takeActions()
        let changes = actions.filter { ["put ", "get ", "download ", "rm "].contains(where: $0.hasPrefix) }
        XCTAssertEqual(changes.count, 4, actions.joined(separator: "\n"))
        XCTAssertTrue(changes.allSatisfy { $0.contains("/docs/relaybar-check-") }, "only the file it made")
        XCTAssertTrue(AssetCompanionNames.isDocument(RemoteFilesCheck.Steps.fileName()),
                      "a file the reader's delete takes through the helper as well as over SFTP")
    }

    /// Against the host in `RELAYBAR_LIVE_SSH_HOST`, through its helper: every step passes and the folder lists the
    /// same entries afterwards.
    func testTheCheckPassesOnALiveHost() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["RELAYBAR_LIVE_TEST"] == "1", let host = environment["RELAYBAR_LIVE_SSH_HOST"],
              let folder = environment["RELAYBAR_LIVE_REMOTE_PATH"] else {
            throw XCTSkip("Set RELAYBAR_LIVE_TEST=1, RELAYBAR_LIVE_SSH_HOST and RELAYBAR_LIVE_REMOTE_PATH to run.")
        }
        let before = try await entries(host: host, folder: folder)
        var lines: [String] = []
        let passed = await RemoteFilesCheck.run(sshHost: host, folder: folder) { lines.append($0) }
        XCTAssertTrue(passed, lines.joined(separator: " / "))
        XCTAssertTrue(lines.first?.hasSuffix("answered through the helper") == true, lines.first ?? "")
        XCTAssertEqual(lines.count, 8, lines.joined(separator: " / "))
        let after = try await entries(host: host, folder: folder)
        XCTAssertEqual(after, before, "the folder is as it was")
    }

    /// The folder's entries as a fresh session lists them, by name and kind. A live host's own files may change their
    /// size or time meanwhile; which entries there are is what the check could change.
    private func entries(host: String, folder: String) async throws -> [String] {
        let broker = RemoteFileBroker(catalog: RemoteServerCatalog(defaults: nil))
        let session = broker.openSession { _ in }
        let source = try session.addHost(name: host, sshHost: host)
        let listing = try await session.list(sourceID: source.id, path: folder, openLibrary: false, recheck: false)
        session.close()
        await broker.shutdown()
        return listing.entries.map { "\($0.name) \($0.directory)" }.sorted()
    }

    /// A copy back that fails after the upload still ends with the uploaded file deleted, and the run fails.
    func testAFailedStepStillDeletesWhatItUploaded() async throws {
        let root = try temporaryFolder()
        let host = try NoPythonHost(folder: root.appendingPathComponent("host"))
        let service = CopyFails(host: host)
        let docs = root.appendingPathComponent("host/docs")
        let before = try contents(of: docs)
        var lines: [String] = []
        let passed = await RemoteFilesCheck.run(sshHost: "fixture.invalid", folder: "/docs", makeService: { service }) {
            lines.append($0)
        }
        XCTAssertFalse(passed)
        XCTAssertEqual(lines.map { String($0.prefix { $0 != " " }) }, ["list", "upload", "find", "fetch", "clean"])
        guard lines.count == 5 else { return }
        XCTAssertTrue(lines[3].hasPrefix("fetch     failed") && lines[3].hasSuffix("Copy refused."), lines[3])
        XCTAssertTrue(lines[4].hasPrefix("clean up  passed") && lines[4].hasSuffix("deleted the uploaded file"), lines[4])
        XCTAssertEqual(try contents(of: docs), before)
    }

    /// A host that does not resolve gives one line and a failed run, and nothing is tried after the listing.
    func testAHostThatDoesNotAnswerGivesOneLine() async throws {
        var lines: [String] = []
        let passed = await RemoteFilesCheck.run(sshHost: "relaybar-check.invalid", folder: "/tmp") { lines.append($0) }
        XCTAssertFalse(passed)
        XCTAssertEqual(lines.count, 1, lines.joined(separator: "\n"))
        XCTAssertTrue(lines[0].hasPrefix("list failed in ") && lines[0].contains("the host did not answer"), lines[0])
        XCTAssertFalse(lines[0].contains(where: \.isNewline), "one line")
    }

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("RemoteFilesCheck-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    /// Every item below `folder` with its bytes, links as their targets.
    private func contents(of folder: URL) throws -> [String: Data] {
        var result: [String: Data] = [:]
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(atPath: folder.path))
        while let name = enumerator.nextObject() as? String {
            let path = folder.appendingPathComponent(name).path
            if let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path) {
                result[name] = Data(("link " + target).utf8)
            } else {
                result[name] = FileManager.default.contents(atPath: path) ?? Data("folder".utf8)
            }
        }
        return result
    }

    private func checkFolders() throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)
            .filter { $0.hasPrefix("relaybar-check-") })
    }
}

/// A host whose copies back to the Mac fail; everything else is the host it wraps.
private final class CopyFails: RemoteFileServing, @unchecked Sendable {
    let host: NoPythonHost
    init(host: NoPythonHost) { self.host = host }

    func readerAsset(server: RemoteServer, input: HostAssetInput) async throws -> HostAssetResult {
        try await host.readerAsset(server: server, input: input)
    }
    func loadPath(server: RemoteServer, path: String) async throws -> RemotePathLoadResult {
        try await host.loadPath(server: server, path: path)
    }
    func list(server: RemoteServer, path: String) async throws -> [RemoteFileEntry] {
        try await host.list(server: server, path: path)
    }
    func download(server: RemoteServer, entry: RemoteFileEntry, to destination: URL,
                  progress: @escaping @Sendable (Int64) -> Void) async throws {
        throw HostError("Copy refused.")
    }
    func prepareOriginal(server: RemoteServer, entry: RemoteFileEntry, maximumBytes: Int64,
                         progress: @escaping @Sendable (Int64) -> Void) async throws -> URL {
        throw HostError("Copy refused.")
    }
    func uploadWithProgress(server: RemoteServer, localFile: URL, remoteDirectory: String, replaceExisting: Bool,
                            update: @escaping @Sendable (RemoteUploadUpdate) -> Void) async throws {
        try await host.uploadWithProgress(server: server, localFile: localFile, remoteDirectory: remoteDirectory,
                                          replaceExisting: replaceExisting, update: update)
    }
    func delete(server: RemoteServer, entry: RemoteFileEntry) async throws {
        try await host.delete(server: server, entry: entry)
    }
}
