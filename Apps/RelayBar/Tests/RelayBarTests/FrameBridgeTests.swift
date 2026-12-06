import BridgeProtocol
import Foundation
import XCTest
@testable import RelayBar

@MainActor final class FrameBridgeTests: XCTestCase {
    private func fixture() throws -> (FrameBridgeBroker, RemoteServerCatalog, UserDefaults, BridgeServiceFixture) {
        let name = "FrameBridgeTests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let catalog = RemoteServerCatalog(defaults: defaults)
        _ = try catalog.add(name: "Fixture", sshHost: "fixture.invalid")
        let service = BridgeServiceFixture()
        let broker = FrameBridgeBroker(catalog: catalog, tunnels: { [] }, makeService: { service })
        return (broker, catalog, defaults, service)
    }
    private func message(_ call: () async throws -> some Any) async -> String? {
        do { _ = try await call(); return nil } catch { return error.localizedDescription }
    }
    private func assertRefused(_ note: String = "", _ call: () async throws -> some Any,
                               file: StaticString = #filePath, line: UInt = #line) async {
        if await message(call) == nil { XCTFail("Served: \(note)", file: file, line: line) }
    }
    func testAnEndedSessionIsRefusedAndStoppingTellsEveryOpenSession() async throws {
        let (broker, _, _, _) = try fixture()
        var told: [String] = []
        let ended = broker.openSession { _ in XCTFail("An ended session is not told again") }
        let open = broker.openSession { told.append($0.localizedDescription) }
        ended.close()
        do { _ = try ended.catalog(); XCTFail("An ended session was served") } catch let error as BridgeError {
            XCTAssertEqual(error.message, "RelayBar is closing."); XCTAssertEqual(error.sessionFailure, .unavailable)
        }
        XCTAssertEqual(try open.catalog().sources.count, 1)
        broker.stop()
        XCTAssertEqual(told, ["RelayBar is closing."])
        XCTAssertThrowsError(try open.catalog())
        broker.stop()
        XCTAssertEqual(told.count, 1, "stopping twice tells a session once")
    }
    func testReviewRootBelongsToTheOpeningSession() async throws {
        let (broker, _, _, service) = try fixture()
        defer { broker.stop() }
        let owner = broker.openSession { _ in }, other = broker.openSession { _ in }
        let source = try XCTUnwrap(owner.catalog().sources.first)
        _ = try other.catalog()
        let listing = try await owner.list(sourceID: source.id, path: "/docs", openLibrary: true, recheck: false)
        let library = try XCTUnwrap(listing.libraryID)
        let unopened = await message { try await other.search(libraryID: library, query: "needle") }
        XCTAssertEqual(unopened, "Reopen the remote library and try again.")
        _ = try await owner.search(libraryID: library, query: "needle")
        await assertRefused { try await other.names(libraryID: library) }
        _ = try await owner.names(libraryID: library)
        for invalid in ["/other/doc.md", "/docs/../doc.md", "/docs/.frame/comments/file.json", "/docs/movie.mp4", "/docs/"] {
            let refused = await message { try await owner.comments(libraryID: library, document: invalid, text: "{}", expected: "none") }
            XCTAssertEqual(refused, "Choose a document inside the opened library.", invalid)
        }
        await assertRefused { try await owner.comments(libraryID: library, document: "/docs/doc.md", text: "{}", expected: "abc") }
        _ = try await owner.comments(libraryID: library, document: "/docs/sub/doc.md", text: "{}", expected: "none")
        XCTAssertEqual(service.actions, ["search", "names", "saveComments"])
        owner.close()
        await assertRefused { try await owner.names(libraryID: library) }
        let reopened = broker.openSession { _ in }
        _ = try reopened.catalog()
        await assertRefused("a library ends with the session that opened it") { try await reopened.names(libraryID: library) }
    }

    private func list(_ session: FrameBridgeBroker.Session, source: BridgeSource, path: String) async throws -> BridgeListing {
        try await session.list(sourceID: source.id, path: path, openLibrary: false, recheck: false)
    }
    func testReaderListingsNeverChangeRelayBarHistory() async throws {
        let (broker, catalog, defaults, _) = try fixture()
        defer { broker.stop() }
        let session = broker.openSession { _ in }
        let source = try XCTUnwrap(session.catalog().sources.first)
        let result = try await list(session, source: source, path: "/photos")
        XCTAssertEqual(result.entries.map(\.name), ["a.jpg"])
        XCTAssertTrue(catalog.recentLocations(from: []).isEmpty)
        catalog.recordSuccessfulOpen(try XCTUnwrap(catalog.servers(from: []).first), path: "/photos")
        let originalID = try XCTUnwrap(catalog.recentLocations(from: []).first?.id)
        // More than the 32-listing cache: scanning must not evict useful recents.
        for index in 0..<64 { _ = try await list(session, source: source, path: "/photos/child\(index)") }
        _ = try await list(session, source: source, path: "/photos") // refresh or renewal
        XCTAssertEqual(catalog.recentLocations(from: []).map(\.path), ["/photos"])
        XCTAssertEqual(catalog.recentLocations(from: []).first?.id, originalID)
        let reloaded = RemoteServerCatalog(defaults: defaults)
        XCTAssertEqual(reloaded.recentLocations(from: []).map(\.path), ["/photos"])
        XCTAssertEqual(try session.catalog().locations.first?.path, "/photos")
    }
    func testFailedAndCancelledListingsLeaveExistingHistoryUntouched() async throws {
        let (broker, catalog, _, service) = try fixture()
        defer { broker.stop() }
        let session = broker.openSession { _ in }
        let source = try XCTUnwrap(session.catalog().sources.first)
        catalog.recordSuccessfulOpen(try XCTUnwrap(catalog.servers(from: []).first), path: "/existing")
        do { _ = try await list(session, source: source, path: "/failure"); XCTFail("A failed listing succeeded") } catch let error as BridgeError {
            XCTAssertNil(error.resolvedFolder)
        }
        do { _ = try await list(session, source: source, path: "/workplace"); XCTFail("A linked folder listed") } catch let error as BridgeError {
            XCTAssertEqual(error.resolvedFolder, "/projects")
        }
        let pending = Task { try await self.list(session, source: source, path: "/cancelled") }
        while !service.waiting { await Task.yield() }
        pending.cancel()
        let outcome = await pending.result
        XCTAssertThrowsError(try outcome.get())
        XCTAssertEqual(catalog.recentLocations(from: []).map(\.path), ["/existing"])
    }
    func testUnrecognizedHostAndTraversalRejected() async throws {
        let (broker, _, _, _) = try fixture()
        defer { broker.stop() }
        let session = broker.openSession { _ in }
        let source = try XCTUnwrap(session.catalog().sources.first)
        let unknown = BridgeSource(id: "unknown", name: "Unknown")
        await assertRefused { try await self.list(session, source: unknown, path: "/photos") }
        await assertRefused { try await self.list(session, source: source, path: "/photos/../secrets") }
        await assertRefused { try await self.list(session, source: source, path: "photos") }
    }
    func testReaderMutatesOnlyListedFilesWithoutHistoryChanges() async throws {
        let (broker, catalog, _, service) = try fixture()
        defer { broker.stop() }
        let session = broker.openSession { _ in }
        let source = try XCTUnwrap(session.catalog().sources.first)
        let listing = try await list(session, source: source, path: "/photos")
        let refused = await message {
            try await session.change(.archive, sourceID: source.id, root: "/photos", listingID: listing.id, name: "b.jpg",
                                     path: "/photos/b.jpg", recordID: nil)
        }
        XCTAssertEqual(refused, "Refresh this remote folder before downloading.")
        await assertRefused {
            try await session.change(.archive, sourceID: source.id, root: "/photos", listingID: UUID(), name: "a.jpg",
                                     path: "/photos/a.jpg", recordID: nil)
        }
        for change in [BridgeChange.archive, .restore] {
            _ = try await session.change(change, sourceID: source.id, root: "/photos", listingID: listing.id, name: "a.jpg",
                                         path: "/photos/a.jpg", recordID: UUID())
        }
        XCTAssertEqual(service.actions, ["archive", "restore"])
        XCTAssertTrue(catalog.recentLocations(from: []).isEmpty)
    }
    func testExactSidecarOwnerCannotBeClaimedByAnotherStem() {
        let photo = BridgeEntry(name: "a.jpg", path: "/p/a.jpg", directory: false, size: 1, modified: "1")
        let other = BridgeEntry(name: "a.jpg.png", path: "/p/a.jpg.png", directory: false, size: 1, modified: "1")
        let json = BridgeEntry(name: "a.jpg.json", path: "/p/a.jpg.json", directory: false, size: 1, modified: "1")
        XCTAssertEqual(FrameBridgeBroker.companions(for: photo, entries: [photo, other, json]), [json])
        XCTAssertTrue(FrameBridgeBroker.companions(for: other, entries: [photo, other, json]).isEmpty)
    }
    func testHundredAssetBatchUsesOneHelperInvocationAndPairsJSON() async throws {
        let (broker, catalog, _, service) = try fixture()
        defer { broker.stop() }
        service.assetCount = 100
        let session = broker.openSession { _ in }
        let source = try XCTUnwrap(session.catalog().sources.first)
        let listing = try await list(session, source: source, path: "/photos")
        var targets = listing.entries.filter { $0.name.hasSuffix(".jpg") }.map {
            BridgeDeleteTarget(listingID: listing.id, path: $0.path)
        }
        let outcomes = try await session.delete(sourceID: source.id, root: "/photos", targets: targets)
        XCTAssertEqual(outcomes.count, 100)
        XCTAssertEqual(service.actions, ["deleteBatch"])
        XCTAssertEqual(service.batches.count, 1)
        XCTAssertEqual(service.batches.first?.count, 100)
        XCTAssertTrue(service.batches[0].allSatisfy { $0.members.count == 4 })
        XCTAssertTrue(catalog.recentLocations(from: []).isEmpty)
        targets[0].path = "/elsewhere/no.jpg"
        let stale = await message { try await session.delete(sourceID: source.id, root: "/photos", targets: targets) }
        XCTAssertEqual(stale, "Refresh this remote folder before deleting.")
        await assertRefused { try await session.delete(sourceID: source.id, root: "/photos", targets: [targets[1], targets[1]]) }
        XCTAssertEqual(service.batches.count, 1)
    }
    func testDisposableLoopbackReadOnlyTransfer() async throws {
        guard let fixture = ProcessInfo.processInfo.environment["FRAME_BRIDGE_SFTP_PROOF_DIR"] else {
            throw XCTSkip("Set FRAME_BRIDGE_SFTP_PROOF_DIR to the disposable loopback fixture.")
        }
        let service = SFTPRemoteFileService(executableURL: URL(fileURLWithPath: fixture + "/sftp-fixture"), connectionSharing: false)
        defer { service.shutdown() }
        let server = RemoteServer(id: UUID(), name: "Fixture", sshHost: NSUserName() + "@127.0.0.1", additionalArguments: [
            "-p", "31298", "-i", fixture + "/client_key",
            "-o", "BatchMode=yes", "-o", "IdentitiesOnly=yes",
            "-o", "StrictHostKeyChecking=yes", "-o", "ConnectTimeout=5"
        ])
        let entries = try await service.list(server: server, path: fixture + "/media")
        XCTAssertEqual(Set(entries.map(\.name)), ["fixture.jpg", "fixture.jpg.json"])
        for entry in entries {
            let local = try await service.prepareOriginal(server: server, entry: entry, maximumBytes: .max) { _ in }
            defer { try? FileManager.default.removeItem(at: local.deletingLastPathComponent()) }
            XCTAssertEqual(try Data(contentsOf: local), try Data(contentsOf: URL(fileURLWithPath: fixture + "/media/" + entry.name)))
        }
    }
}

private final class BridgeServiceFixture: RemoteFileServing, @unchecked Sendable {
    var actions: [String] = []
    var assetCount = 1
    var batches: [[BridgeAssetInput]] = []
    /// A listing of `/cancelled` waits here until it is cancelled.
    var waiting = false
    func frameAsset(server: RemoteServer, input: BridgeAssetInput) async throws -> BridgeAssetResult {
        var result = BridgeAssetResult()
        switch input.action {
        case "search", "names", "saveComments":
            actions.append(input.action)
            XCTAssertEqual(input.root, "/docs")
            let reply: String = switch input.action {
            case "search": #"{"search":{"hits":[],"files":0,"folders":0,"matched":0}}"#
            case "names": #"{"names":{"files":[],"modified":[],"folders":[]}}"#
            default: #"{"comments":{"fingerprint":"none"}}"#
            }
            return try JSONDecoder().decode(BridgeAssetResult.self, from: Data(reply.utf8))
        case "deleteBatch":
            actions.append(input.action); batches.append(input.batch ?? [])
            result.outcomes = input.batch?.map { BridgeDeleteOutcome(path: $0.members[0].path) }
        case "archive", "restore":
            actions.append(input.action)
            if input.action == "archive" { XCTAssertEqual(input.members.map(\.name), ["a.jpg"]) }
        case "list":
            let entries = try await list(server: server, path: input.root)
            result.entries = entries.filter { $0.kind != .symbolicLink }.map {
                BridgeEntry(name: $0.name, path: $0.path, directory: $0.isDirectory, size: $0.size ?? 0, modified: $0.modificationText)
            }
        default: throw BridgeError("No asset action expected")
        }
        return result
    }
    func list(server: RemoteServer, path: String) async throws -> [RemoteFileEntry] {
        if path == "/failure" { throw BridgeError("Fixture folder unavailable") }
        if path == "/workplace" { throw BridgeError("Linked directory", resolvedFolder: "/projects") }
        if path == "/cancelled" {
            waiting = true
            try await Task.sleep(for: .seconds(30))
        }
        if assetCount > 1 {
            return (0..<assetCount).flatMap { index in
                ["\(index).jpg", "\(index).prompt.json", "\(index).xyz.json", "\(index).qqq.txt"].map {
                    RemoteFileEntry(name: $0, path: path + "/" + $0, kind: .file, size: 12, modificationText: "fixture")
                }
            }
        }
        return [RemoteFileEntry(name: "a.jpg", path: path + "/a.jpg", kind: .file, size: 12, modificationText: "fixture"),
         RemoteFileEntry(name: "link.jpg", path: path + "/link.jpg", kind: .symbolicLink, size: 12, modificationText: "fixture")]
    }
    func download(server: RemoteServer, entry: RemoteFileEntry, to destination: URL, progress: @escaping @Sendable (Int64) -> Void) async throws {
        XCTFail("No download expected"); throw BridgeError("No download expected")
    }
    func prepareOriginal(server: RemoteServer, entry: RemoteFileEntry, maximumBytes: Int64,
                         progress: @escaping @Sendable (Int64) -> Void) async throws -> URL {
        XCTFail("No preview expected"); throw BridgeError("No preview expected")
    }
}
