import BridgeProtocol
import Foundation
import XCTest
@testable import FrameKit
@testable import RelayBar

/// The reader reaches RelayBar's remote files through a session with the broker in the same process: requests are
/// calls, not messages on a socket, and the same checks and limits apply.
@MainActor
final class ReaderSessionTests: XCTestCase {
    private struct Fixture {
        let broker: FrameBridgeBroker
        let service: ScriptedReaderService
        let source: BridgeSource
        let root: URL
    }

    private func fixture() throws -> Fixture {
        let suite = "ReaderSession.\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        addTeardownBlock { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let catalog = RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent"))
        let server = try catalog.add(name: "Fixture", sshHost: "fixture.invalid")
        let service = ScriptedReaderService(folder: root.appendingPathComponent("host"))
        let broker = FrameBridgeBroker(catalog: catalog, transferRoot: root.appendingPathComponent("transfers"),
                                       makeService: { service })
        try broker.start()
        addTeardownBlock { await broker.shutdown() }
        return Fixture(broker: broker, service: service, source: broker.source(server), root: root)
    }

    func testTheReaderListsFetchesSearchesCommentsAndDeletesThroughTheBrokerInProcess() async throws {
        let fixture = try fixture()
        var ended: [String] = []
        let connection = fixture.broker.connection { ended.append($0.localizedDescription) }
        let transfers = fixture.broker.transferRoot
        let client = RelayRemoteClient(transport: connection.transport, cacheRoot: fixture.root.appendingPathComponent("cache"),
                                       transferRoot: { transfers })

        // Listing opens the library the reader searches and comments in.
        let listed = try await client.openReviewLibrary(source: fixture.source, path: "/docs")
        XCTAssertEqual(listed.photos.map(\.name).sorted(), ["a.jpg", "notes.md"])
        let library = try XCTUnwrap(listed.reviewLibrary)

        // Fetching moves the original out of RelayBar's transfer folder into the reader's cache.
        let notes = try XCTUnwrap(listed.photos.first { $0.name == "notes.md" })
        let local = try await client.resolve(notes)
        XCTAssertEqual(try String(contentsOf: local.url, encoding: .utf8), "# Notes")
        XCTAssertTrue(local.url.path.hasPrefix(fixture.root.appendingPathComponent("cache").path))
        let leftInTransfers = try FileManager.default.subpathsOfDirectory(atPath: transfers.path)
            .filter { $0.hasSuffix("notes.md") }
        XCTAssertEqual(leftInTransfers, [], "the original was moved, not copied")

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
        connection.close()
    }

    func testClosingTheSessionStopsItsWorkAndForgetsItsLibraries() async throws {
        let fixture = try fixture()
        let connection = fixture.broker.connection { _ in XCTFail("The reader ended it; it is not told") }
        let client = RelayRemoteClient(transport: connection.transport)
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

        connection.close()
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

    init(folder: URL) { self.folder = folder }

    func frameAsset(server: RemoteServer, input: BridgeAssetInput) async throws -> BridgeAssetResult {
        actions.append(input.action)
        var result = BridgeAssetResult()
        switch input.action {
        case "list":
            if input.root == "/held" {
                holding = true
                do { try await Task.sleep(for: .seconds(60)) } catch { cancelled += 1; throw error }
            }
            result.entries = [
                BridgeEntry(name: "notes.md", path: input.root + "/notes.md", directory: false, size: 7, modified: "fixture",
                            fingerprint: "1"),
                BridgeEntry(name: "a.jpg", path: input.root + "/a.jpg", directory: false, size: 3, modified: "fixture",
                            fingerprint: "2")
            ]
        case "stat":
            break
        case "search":
            let entry = try JSONSerialization.jsonObject(with: JSONEncoder().encode(
                BridgeEntry(name: "notes.md", path: input.root + "/notes.md", directory: false, size: 7, modified: "fixture")))
            let reply: [String: Any] = ["hits": [["entry": entry, "rank": 0]], "files": 2, "folders": 1, "matched": 1]
            result.search = try JSONDecoder().decode(BridgeSearchResult.self, from: JSONSerialization.data(withJSONObject: reply))
        case "readComments":
            var reply = BridgeComments()
            if let comments { reply.text = comments; reply.fingerprint = Self.fingerprint }
            result.comments = reply
        case "saveComments":
            comments = input.commentText
            var reply = BridgeComments(); reply.fingerprint = Self.fingerprint
            result.comments = reply
        case "deleteBatch":
            result.outcomes = input.batch?.map { BridgeDeleteOutcome(path: $0.members[0].path) }
        default:
            throw BridgeError("No \(input.action) expected")
        }
        return result
    }

    func list(server: RemoteServer, path: String) async throws -> [RemoteFileEntry] { [] }
    func download(server: RemoteServer, entry: RemoteFileEntry, to destination: URL,
                  progress: @escaping @Sendable (Int64) -> Void) async throws {}

    /// The original as the SFTP service leaves it: alone in a folder of its own.
    func preparePreview(server: RemoteServer, entry: RemoteFileEntry) async throws -> URL {
        let directory = folder.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent(entry.name)
        try Data((entry.name == "notes.md" ? "# Notes" : "jpg").utf8).write(to: file)
        return file
    }
}
