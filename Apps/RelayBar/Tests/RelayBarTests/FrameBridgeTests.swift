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
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BridgeTests-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let broker = FrameBridgeBroker(catalog: catalog, tunnels: { [] }, transferRoot: root, makeService: { service })
        try broker.start()
        return (broker, catalog, defaults, service)
    }
    func testOnlyKnownOperationsAreServed() throws {
        let (broker, _, _, _) = try fixture()
        defer { broker.stop() }
        XCTAssertEqual(broker.handle(BridgeRequest("catalog")).sources?.count, 1)
        for operation in ["upload", "shell", "trash", "rememberOpen", "handoff", "startPage"] {
            XCTAssertNotNil(broker.handle(BridgeRequest(operation)).error, operation)
        }
    }
    func testAnEndedSessionIsRefusedAndStoppingTellsEveryOpenSession() throws {
        let (broker, _, _, _) = try fixture()
        var told: [String] = []
        let ended = broker.openSession { _ in XCTFail("An ended session is not told again") }
        let open = broker.openSession { told.append($0.localizedDescription) }
        broker.endSession(ended)
        XCTAssertEqual(broker.handle(BridgeRequest("catalog"), session: ended).error, "RelayBar is closing.")
        XCTAssertNil(broker.handle(BridgeRequest("catalog"), session: open).error)
        broker.stop()
        XCTAssertEqual(told, ["RelayBar is closing."])
        XCTAssertNotNil(broker.handle(BridgeRequest("catalog"), session: open).error)
    }
    func testReviewRootBelongsToTheOpeningSession() async throws {
        let (broker, _, _, service) = try fixture()
        defer { broker.stop() }
        let catalog = broker.handle(BridgeRequest("catalog"))
        let owner = broker.openSession { _ in }, other = broker.openSession { _ in }
        var listing = BridgeRequest("list"); listing.sourceID = try XCTUnwrap(catalog.sources?.first?.id)
        listing.path = "/docs"; listing.openLibrary = true
        var status = BridgeRequest("status"); status.jobID = try XCTUnwrap(broker.handle(listing, session: owner).jobID)
        XCTAssertNotNil(broker.handle(status, session: other).error)
        let reply = await broker.respond(status, session: owner)
        var request = BridgeRequest("search"); request.libraryID = try XCTUnwrap(reply.libraryID); request.query = "needle"
        XCTAssertNotNil(broker.handle(request, session: other).error)
        status.jobID = try XCTUnwrap(broker.handle(request, session: owner).jobID)
        let search = await broker.respond(status, session: owner)
        XCTAssertNil(search.error)
        request.operation = "names"
        request.root = "/other"
        XCTAssertNotNil(broker.handle(request, session: other).error)
        status.jobID = try XCTUnwrap(broker.handle(request, session: owner).jobID)
        let names = await broker.respond(status, session: owner)
        XCTAssertNil(names.error)
        request.operation = "saveComments"
        request.commentText = "{}"; request.fingerprint = "none"
        for invalid in ["/other/doc.md", "/docs/../doc.md", "/docs/.frame/comments/file.json", "/docs/movie.mp4"] {
            request.path = invalid
            XCTAssertNotNil(broker.handle(request, session: owner).error)
        }
        request.path = "/docs/sub/doc.md"
        status.jobID = try XCTUnwrap(broker.handle(request, session: owner).jobID)
        let save = await broker.respond(status, session: owner)
        XCTAssertNil(save.error)
        XCTAssertEqual(service.actions, ["search", "names", "saveComments"])
        broker.endSession(owner)
        XCTAssertNotNil(broker.handle(request, session: owner).error)
    }

    private func list(_ broker: FrameBridgeBroker, source: BridgeSource, path: String) async throws -> BridgeResponse {
        var request = BridgeRequest("list"); request.sourceID = source.id; request.path = path
        var result = broker.handle(request)
        let job = try XCTUnwrap(result.jobID)
        var status = BridgeRequest("status"); status.jobID = job
        for _ in 0..<100 where result.status == "pending" {
            try await Task.sleep(for: .milliseconds(1))
            result = broker.handle(status)
        }
        XCTAssertEqual(result.status, "ready")
        var release = BridgeRequest("release"); release.jobID = job
        _ = broker.handle(release)
        XCTAssertNotNil(broker.handle(status).error)
        return result
    }
    func testReaderListingsNeverChangeRelayBarHistory() async throws {
        let (broker, catalog, defaults, _) = try fixture()
        defer { broker.stop() }
        let source = try XCTUnwrap(broker.handle(BridgeRequest("catalog")).sources?.first)
        let result = try await list(broker, source: source, path: "/photos")
        XCTAssertNil(result.error)
        XCTAssertEqual(result.entries?.map(\.name), ["a.jpg"])
        XCTAssertTrue(catalog.recentLocations(from: []).isEmpty)
        catalog.recordSuccessfulOpen(try XCTUnwrap(catalog.servers(from: []).first), path: "/photos")
        let originalID = try XCTUnwrap(catalog.recentLocations(from: []).first?.id)
        // More than the 32-listing cache: scanning must not evict useful recents.
        for index in 0..<64 {
            let response = try await list(broker, source: source, path: "/photos/child\(index)")
            XCTAssertNil(response.error)
        }
        _ = try await list(broker, source: source, path: "/photos") // refresh or renewal
        XCTAssertEqual(catalog.recentLocations(from: []).map(\.path), ["/photos"])
        XCTAssertEqual(catalog.recentLocations(from: []).first?.id, originalID)
        let reloaded = RemoteServerCatalog(defaults: defaults)
        XCTAssertEqual(reloaded.recentLocations(from: []).map(\.path), ["/photos"])
        XCTAssertEqual(broker.handle(BridgeRequest("catalog")).locations?.first?.path, "/photos")
    }
    func testFailedAndCancelledListingsLeaveExistingHistoryUntouched() async throws {
        let (broker, catalog, _, _) = try fixture()
        defer { broker.stop() }
        let source = try XCTUnwrap(broker.handle(BridgeRequest("catalog")).sources?.first)
        catalog.recordSuccessfulOpen(try XCTUnwrap(catalog.servers(from: []).first), path: "/existing")
        let failed = try await list(broker, source: source, path: "/failure")
        XCTAssertNotNil(failed.error)
        XCTAssertNil(failed.resolvedFolder)
        let linked = try await list(broker, source: source, path: "/workplace")
        XCTAssertEqual(linked.resolvedFolder, "/projects")
        XCTAssertNil(linked.listingID)
        var request = BridgeRequest("list"); request.sourceID = source.id; request.path = "/cancelled"
        let pending = broker.handle(request)
        var cancel = BridgeRequest("cancel"); cancel.jobID = pending.jobID
        _ = broker.handle(cancel)
        try await Task.sleep(for: .milliseconds(10))
        XCTAssertEqual(catalog.recentLocations(from: []).map(\.path), ["/existing"])
    }
    func testUnrecognizedHostAndTraversalRejected() throws {
        let (broker, _, _, _) = try fixture()
        defer { broker.stop() }
        let source = try XCTUnwrap(broker.handle(BridgeRequest("catalog")).sources?.first)
        var request = BridgeRequest("list"); request.sourceID = "unknown"; request.path = "/photos"
        XCTAssertNotNil(broker.handle(request).error)
        request.sourceID = source.id; request.path = "/photos/../secrets"
        XCTAssertNotNil(broker.handle(request).error)
    }
    func testReaderMutatesWithoutHistoryChanges() async throws {
        let (broker, catalog, _, service) = try fixture()
        defer { broker.stop() }
        let source = try XCTUnwrap(broker.handle(BridgeRequest("catalog")).sources?.first)
        let response = try await list(broker, source: source, path: "/photos")
        for operation in ["archive", "delete", "restore"] {
            var request = BridgeRequest(operation)
            request.listingID = response.listingID; request.root = "/photos"; request.name = "a.jpg"
            request.sourceID = source.id; request.recordID = UUID()
            var result = broker.handle(request)
            XCTAssertNil(result.error)
            var status = BridgeRequest("status"); status.jobID = try XCTUnwrap(result.jobID)
            for _ in 0..<100 where result.status == "pending" {
                try await Task.sleep(for: .milliseconds(1)); result = broker.handle(status)
            }
            XCTAssertEqual(result.status, "ready"); XCTAssertNil(result.error)
        }
        XCTAssertEqual(service.actions, ["archive", "delete", "restore"])
        XCTAssertTrue(catalog.recentLocations(from: []).isEmpty)
        XCTAssertNotNil(broker.handle(BridgeRequest("trash")).error)
        XCTAssertNotNil(broker.handle(BridgeRequest("authorizeWrites")).error)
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
        let source = try XCTUnwrap(broker.handle(BridgeRequest("catalog")).sources?.first)
        let listing = try await list(broker, source: source, path: "/photos")
        var request = BridgeRequest("deleteBatch")
        request.sourceID = source.id; request.root = "/photos"
        request.targets = try listing.entries?.filter { $0.name.hasSuffix(".jpg") }.map {
            BridgeDeleteTarget(listingID: try XCTUnwrap(listing.listingID), path: $0.path)
        }
        var response = broker.handle(request)
        var status = BridgeRequest("status"); status.jobID = try XCTUnwrap(response.jobID)
        for _ in 0..<100 where response.status == "pending" {
            try await Task.sleep(for: .milliseconds(1)); response = broker.handle(status)
        }
        XCTAssertNil(response.error)
        XCTAssertEqual(response.asset?.outcomes?.count, 100)
        XCTAssertEqual(service.actions, ["deleteBatch"])
        XCTAssertEqual(service.batches.count, 1)
        XCTAssertEqual(service.batches.first?.count, 100)
        XCTAssertTrue(service.batches[0].allSatisfy { $0.members.count == 4 })
        XCTAssertTrue(catalog.recentLocations(from: []).isEmpty)
        request.targets?[0].path = "/elsewhere/no.jpg"
        XCTAssertNotNil(broker.handle(request).error)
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
    func frameAsset(server: RemoteServer, input: BridgeAssetInput) async throws -> BridgeAssetResult {
        if ["search", "names", "saveComments"].contains(input.action) {
            actions.append(input.action)
            XCTAssertEqual(input.root, "/docs")
            return BridgeAssetResult()
        }
        if input.action == "deleteBatch" {
            actions.append(input.action); batches.append(input.batch ?? [])
            var result = BridgeAssetResult()
            result.outcomes = input.batch?.map { BridgeDeleteOutcome(path: $0.members[0].path) }
            return result
        }
        if ["archive", "delete", "restore"].contains(input.action) {
            actions.append(input.action)
            if input.action != "restore" { XCTAssertEqual(input.members.map(\.name), ["a.jpg"]) }
            return BridgeAssetResult()
        }
        guard input.action == "list" else { throw BridgeError("No asset action expected") }
        let entries = try await list(server: server, path: input.root)
        var result = BridgeAssetResult()
        result.entries = entries.filter { $0.kind != .symbolicLink }.map {
            BridgeEntry(name: $0.name, path: $0.path, directory: $0.isDirectory, size: $0.size ?? 0, modified: $0.modificationText)
        }
        return result
    }
    func list(server: RemoteServer, path: String) async throws -> [RemoteFileEntry] {
        if path == "/failure" { throw BridgeError("Fixture folder unavailable") }
        if path == "/workplace" { throw BridgeError("Linked directory", resolvedFolder: "/projects") }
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
