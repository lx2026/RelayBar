import RemoteHostContracts
import Foundation
import XCTest
@testable import ReaderKit
@testable import RelayBar

/// The reader reaches RelayBar's remote files through a session with the broker in the same process: requests are
/// calls, not messages on a socket, and the same checks and limits apply.
@MainActor
final class ReaderSessionTests: XCTestCase {
    private struct Fixture {
        let broker: RemoteFileBroker
        let service: ScriptedReaderService
        let source: HostSource
        let root: URL
    }

    private func fixture() throws -> Fixture {
        let suite = "ReaderSession.\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        addTeardownBlock { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let catalog = RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent"))
        let server = try catalog.add(name: "Fixture", sshHost: "fixture.invalid")
        let service = ScriptedReaderService(folder: root.appendingPathComponent("host"))
        let broker = RemoteFileBroker(catalog: catalog, makeService: { service })
        addTeardownBlock { await broker.shutdown() }
        return Fixture(broker: broker, service: service, source: broker.source(server), root: root)
    }

    /// Add Path…'s home folder comes the same way on a host with Python 3: one `pwd` over SFTP and no helper call. A
    /// host RelayBar does not keep is refused.
    func testTheHomeFolderComesOverSFTPOnAHostWithTheHelper() async throws {
        let fixture = try fixture()
        let session = fixture.broker.openSession { _ in }
        let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost(session), cacheRoot: fixture.root.appendingPathComponent("cache"))
        let home = try await client.home(fixture.source)
        XCTAssertEqual(home, "/home/fixture")
        let actions = await fixture.service.actions
        XCTAssertEqual(actions, ["pwd"])
        do {
            _ = try await session.home(sourceID: String(repeating: "0", count: 64))
            XCTFail("A host RelayBar does not keep was asked")
        } catch {
            XCTAssertEqual((error as? HostError)?.message, "Choose a saved host.")
        }
        await client.shutdown()
        session.close()
    }

    func testTheReaderListsFetchesSearchesCommentsAndDeletesThroughTheBrokerInProcess() async throws {
        let fixture = try fixture()
        var ended: [String] = []
        let session = fixture.broker.openSession { ended.append($0.localizedDescription) }
        let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost(session), cacheRoot: fixture.root.appendingPathComponent("cache"))

        // Listing opens the library the reader searches and comments in.
        let listed = try await client.openReviewLibrary(source: fixture.source, path: "/docs")
        XCTAssertEqual(listed.photos.map(\.name).sorted(), ["a.jpg", "notes.md"])
        let library = try XCTUnwrap(listed.reviewLibrary)

        // Fetching moves the original from where the service left it into the reader's cache.
        let notes = try XCTUnwrap(listed.photos.first { $0.name == "notes.md" })
        let local = try await client.resolve(notes)
        XCTAssertEqual(try String(contentsOf: local.url, encoding: .utf8), "# Notes")
        XCTAssertTrue(local.url.path.hasPrefix(fixture.root.appendingPathComponent("cache").path))
        let left = try FileManager.default.subpathsOfDirectory(atPath: fixture.service.folder.path)
        XCTAssertEqual(left, [], "the original was moved, not copied, and the service's folder for it removed")

        let found = try await client.searchLibrary(library, query: "notes")
        XCTAssertEqual(found.nameHits.map(\.photo.name), ["notes.md"])

        let empty = try await client.comments(library, path: "notes.md", text: nil, expected: nil)
        XCTAssertNil(empty.fingerprint)
        let saved = try await client.comments(library, path: "notes.md", text: "{}", expected: "none")
        XCTAssertEqual(saved.fingerprint, ScriptedReaderService.fingerprint)
        let read = try await client.comments(library, path: "notes.md", text: nil, expected: nil)
        XCTAssertEqual(read.text, "{}")

        let image = try XCTUnwrap(listed.photos.first { $0.name == "a.jpg" })
        let failures = await client.delete([image], root: "/docs")
        XCTAssertTrue(failures.isEmpty, failures.map(\.reason).joined(separator: "\n"))

        let actions = await fixture.service.actions
        XCTAssertEqual(actions.filter { $0 != "stat" }, ["list", "search", "readComments", "saveComments", "readComments", "deleteBatch"])
        XCTAssertTrue(ended.isEmpty)
        await client.shutdown()
        session.close()
    }

    func testClosingTheSessionStopsItsWorkAndForgetsItsLibraries() async throws {
        let fixture = try fixture()
        let session = fixture.broker.openSession { _ in XCTFail("The reader ended it; it is not told") }
        let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost(session))
        let opened = try await client.openReviewLibrary(source: fixture.source, path: "/docs")
        let library = try XCTUnwrap(opened.reviewLibrary)
        let source = fixture.source
        let held = Task { try await client.list(source: source, path: "/held") }
        for _ in 0..<200 {
            if await fixture.service.holding { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        let holding = await fixture.service.holding
        XCTAssertTrue(holding)

        session.close()
        for _ in 0..<200 {
            if await fixture.service.cancelled == 1 { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        let cancelled = await fixture.service.cancelled
        XCTAssertEqual(cancelled, 1, "closing the reader stops its transfer at once")
        do { _ = try await held.value; XCTFail("The held listing finished after its session closed") } catch {}
        do {
            _ = try await client.searchLibrary(library, query: "notes")
            XCTFail("A closed session's library still answered")
        } catch {}
        await client.shutdown()
    }
}

/// A host that answers the reader's requests from memory: two files in any folder, `/held` waits until cancelled.
actor ScriptedReaderService: RemoteFileServing {
    static let fingerprint = String(repeating: "a", count: 64)
    let folder: URL
    private(set) var actions: [String] = []
    private(set) var holding = false
    private(set) var cancelled = 0
    private var comments: String?
    /// Copies go through this real service when it is set, so its staging and cleanup are the ones tested.
    private let transfers: SFTPRemoteFileService?
    /// What the host holds after uploads, by name; an upload without replacing refuses a name that is here.
    private(set) var remoteNames: Set<String> = ["notes.md", "a.jpg"]
    private(set) var uploads: [String] = []
    private var failures = 0
    private var holdsUploads = false

    init(folder: URL, transfers: SFTPRemoteFileService? = nil) { self.folder = folder; self.transfers = transfers }
    func failNextUploads(_ count: Int) { failures = count }
    func holdUploads() { holdsUploads = true }

    /// Its SFTP starts in `/home/fixture`.
    func home(server: RemoteServer) async throws -> String {
        actions.append("pwd")
        return "/home/fixture"
    }

    func readerAsset(server: RemoteServer, input: HostAssetInput) async throws -> HostAssetResult {
        actions.append(input.action)
        var result = HostAssetResult()
        switch input.action {
        case "list":
            if input.root == "/held" {
                holding = true
                do { try await Task.sleep(for: .seconds(60)) } catch { cancelled += 1; throw error }
            }
            result.entries = [
                HostEntry(name: "notes.md", path: input.root + "/notes.md", directory: false, size: 7, modified: "fixture",
                            fingerprint: "1"),
                HostEntry(name: "a.jpg", path: input.root + "/a.jpg", directory: false, size: 3, modified: "fixture",
                            fingerprint: "2")
            ]
            if input.root == "/big" {
                // A video larger than the reader's 512 MiB limit, by its listed size only: nothing that large is written.
                result.entries?.append(HostEntry(name: "take.mov", path: "/big/take.mov", directory: false,
                                                   size: 600 * 1_024 * 1_024, modified: "fixture", fingerprint: "3"))
            }
        case "stat":
            break
        case "search":
            let entry = try JSONSerialization.jsonObject(with: JSONEncoder().encode(
                HostEntry(name: "notes.md", path: input.root + "/notes.md", directory: false, size: 7, modified: "fixture")))
            let reply: [String: Any] = ["hits": [["entry": entry, "rank": 0]], "files": 2, "folders": 1, "matched": 1]
            result.search = try JSONDecoder().decode(HostSearchResult.self, from: JSONSerialization.data(withJSONObject: reply))
        case "readComments":
            var reply = HostComments()
            if let comments { reply.text = comments; reply.fingerprint = Self.fingerprint }
            result.comments = reply
        case "saveComments":
            comments = input.commentText
            var reply = HostComments(); reply.fingerprint = Self.fingerprint
            result.comments = reply
        case "deleteBatch":
            result.outcomes = input.batch?.map { HostDeleteOutcome(path: $0.members[0].path) }
        default:
            throw HostError("No \(input.action) expected")
        }
        return result
    }

    func list(server: RemoteServer, path: String) async throws -> [RemoteFileEntry] { [] }
    func download(server: RemoteServer, entry: RemoteFileEntry, to destination: URL,
                  progress: @escaping @Sendable (Int64) -> Void) async throws {
        actions.append("download")
        if let transfers { return try await transfers.download(server: server, entry: entry, to: destination, progress: progress) }
        if entry.isDirectory {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            try Data("inside".utf8).write(to: destination.appendingPathComponent("inside.txt"))
        } else {
            try Data("copy of \(entry.name)".utf8).write(to: destination)
        }
        progress(entry.size ?? 6)
    }

    func uploadWithProgress(server: RemoteServer, localFile: URL, remoteDirectory: String, replaceExisting: Bool,
                            update: @escaping @Sendable (RemoteUploadUpdate) -> Void) async throws {
        let name = localFile.lastPathComponent
        actions.append("upload"); uploads.append("\(remoteDirectory)/\(name)\(replaceExisting ? " replacing" : "")")
        let size = Int64((try? localFile.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        update(RemoteUploadUpdate(phase: .staging, completedBytes: size / 2, totalBytes: size))
        if holdsUploads {
            holding = true
            do { try await Task.sleep(for: .seconds(60)) } catch { cancelled += 1; throw error }
        }
        if failures > 0 { failures -= 1; throw RemoteFileError.commandFailed("Permission denied") }
        if remoteNames.contains(name), !replaceExisting { throw RemoteFileError.uploadConflict }
        remoteNames.insert(name)
        update(RemoteUploadUpdate(phase: .publishing, completedBytes: size, totalBytes: size, isStagingComplete: true))
    }

    /// The original as the SFTP service leaves it: alone in a folder of its own.
    func prepareOriginal(server: RemoteServer, entry: RemoteFileEntry, maximumBytes: Int64,
                         progress: @escaping @Sendable (Int64) -> Void) async throws -> URL {
        let directory = folder.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent(entry.name)
        try Data((entry.name == "notes.md" ? "# Notes" : "jpg").utf8).write(to: file)
        return file
    }
}
