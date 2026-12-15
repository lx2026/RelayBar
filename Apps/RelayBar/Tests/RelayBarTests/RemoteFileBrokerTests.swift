import RemoteHostContracts
import ReaderCore
import ReaderKit
import Foundation
import XCTest
@testable import RelayBar

@MainActor final class RemoteFileBrokerTests: XCTestCase {
    private func fixture(kinds: KindCatalog = RelayBarComposition.plugins.catalog) throws
        -> (RemoteFileBroker, RemoteServerCatalog, UserDefaults, BrokerServiceFixture) {
        let name = "RemoteFileBrokerTests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let catalog = RemoteServerCatalog(defaults: defaults)
        _ = try catalog.add(name: "Fixture", sshHost: "fixture.invalid")
        let service = BrokerServiceFixture()
        let broker = RemoteFileBroker(catalog: catalog, kinds: kinds, tunnels: { [] }, makeService: { service })
        return (broker, catalog, defaults, service)
    }
    private func message(_ call: () async throws -> some Any) async -> String? {
        do { _ = try await call(); return nil } catch { return error.localizedDescription }
    }
    /// The typed reason a refusal carries, which is what the reader decides a retry by.
    private func reason(_ call: () async throws -> some Any) async -> HostError.Reason? {
        do { _ = try await call(); return nil } catch { return (error as? HostError)?.reason }
    }
    private func assertRefused(_ note: String = "", _ call: () async throws -> some Any,
                               file: StaticString = #filePath, line: UInt = #line) async {
        if await message(call) == nil { XCTFail("Served: \(note)", file: file, line: line) }
    }
    /// A closed session is refused, and stopping refuses every open one, each with the reason the reader goes by.
    /// Nothing is told: the reader's features have unloaded before RelayBar's session feature or broker go.
    func testAnEndedSessionIsRefusedAndStoppingRefusesEveryOpenSession() async throws {
        let (broker, _, _, _) = try fixture()
        let ended = broker.openSession()
        let open = broker.openSession()
        ended.close()
        do { _ = try ended.catalog(); XCTFail("An ended session was served") } catch {
            XCTAssertEqual(error.message, "RelayBar is closing."); XCTAssertEqual(error.reason, .ended)
        }
        XCTAssertEqual(try open.catalog().sources.count, 1)
        broker.stop()
        for _ in 0..<2 {
            do { _ = try open.catalog(); XCTFail("A session was served after stopping") } catch {
                XCTAssertEqual(error.message, "RelayBar is closing."); XCTAssertEqual(error.reason, .ended)
            }
            broker.stop()
        }
    }
    func testFailedFirstListingDoesNotSaveTheHost() async throws {
        let (broker, _, _, _) = try fixture()
        defer { broker.stop() }
        let session = broker.openSession()
        let before = try session.catalog()
        let failure = await message {
            try await session.connectHost(.address("unavailable.invalid", name: ""), folder: "/failure")
        }
        XCTAssertEqual(failure, "Fixture folder unavailable")
        XCTAssertEqual(try session.catalog().sources, before.sources)
        XCTAssertTrue(try session.catalog().locations.isEmpty)
    }

    func testFirstListingOpensALinkedFolderAtItsPhysicalRoot() async throws {
        let (broker, _, _, service) = try fixture()
        defer { broker.stop() }
        let session = broker.openSession()
        let (location, listing) = try await session.connectHost(.address("link.invalid:/workplace", name: ""), folder: nil)
        XCTAssertEqual(service.listedPaths, ["/workplace", "/projects"])
        XCTAssertEqual(location.path, "/projects")
        XCTAssertEqual(listing.entries.map(\.path), ["/projects/a.jpg"])
        XCTAssertTrue(try session.catalog().sources.contains(location.source))
    }

    func testFirstListingRejectsUnsafeOrRepeatedResolutionWithoutSaving() async throws {
        let (broker, _, _, service) = try fixture()
        defer { broker.stop() }
        let session = broker.openSession()
        let before = try session.catalog()
        for target in ["relative", "/.relaybar", "/workplace", "/another-link"] {
            service.linkTargets = ["/workplace": target, "/another-link": "/projects"]
            service.listedPaths = []
            await assertRefused(target) {
                try await session.connectHost(.address("link.invalid", name: ""), folder: "/workplace")
            }
            XCTAssertEqual(service.listedPaths, target == "/another-link" ? ["/workplace", target] : ["/workplace"])
            XCTAssertEqual(try session.catalog().sources, before.sources)
        }
    }

    func testFirstListingRejectsAmbiguousEntriesAndDoesNotResurrectARemovedHost() async throws {
        let (broker, catalog, _, service) = try fixture()
        defer { broker.stop() }
        let session = broker.openSession()
        let before = try session.catalog()
        service.extraNames = ["a.jpg"]
        await assertRefused("duplicate entries") {
            try await session.connectHost(.address("unlisted.invalid", name: ""), folder: "/docs")
        }
        XCTAssertEqual(try session.catalog().sources, before.sources)

        let saved = try XCTUnwrap(catalog.servers(from: []).first)
        service.extraNames = []
        service.afterListing = { _ in
            await MainActor.run { catalog.removeSavedServer(id: saved.id) }
        }
        await assertRefused("removed during listing") {
            try await session.connectHost(.address(saved.sshHost, name: ""), folder: "/docs")
        }
        XCTAssertTrue(try session.catalog().sources.isEmpty)
        XCTAssertTrue(try session.catalog().locations.isEmpty)
    }

    func testOpeningAForwardingSuggestionPreservesItsSSHArguments() async throws {
        let profile = Tunnel(name: "Lab", localPort: 8080, destinationHost: "localhost", destinationPort: 80,
                             sshHost: "lab.invalid", additionalArguments: ["-p", "2222"])
        let service = BrokerServiceFixture()
        let broker = RemoteFileBroker(catalog: RemoteServerCatalog(), tunnels: { [profile] }, makeService: { service })
        defer { broker.stop() }
        let session = broker.openSession()
        let choice = try XCTUnwrap(try session.catalog().sources.first)
        XCTAssertNil(service.listedServer)
        let (location, _) = try await session.connectHost(.known(choice), folder: "/docs")
        XCTAssertEqual(service.listedServer?.additionalArguments, ["-p", "2222"])
        XCTAssertEqual(service.listedServer?.sshHost, "lab.invalid")
        XCTAssertEqual(location.source, choice)
        XCTAssertTrue(try session.catalog().removableSources.isEmpty)
    }

    func testReviewRootBelongsToTheOpeningSession() async throws {
        let (broker, _, _, service) = try fixture()
        defer { broker.stop() }
        let owner = broker.openSession(), other = broker.openSession()
        let source = try XCTUnwrap(owner.catalog().sources.first)
        _ = try other.catalog()
        let listing = try await owner.list(sourceID: source.id, path: "/docs", openLibrary: true, recheck: false)
        let library = try XCTUnwrap(listing.libraryID)
        let unopened = await message { try await other.search(libraryID: library, query: "needle") }
        XCTAssertEqual(unopened, "Reopen the remote library and try again.")
        _ = try await owner.search(libraryID: library, query: "needle")
        await assertRefused { try await other.names(libraryID: library) }
        _ = try await owner.names(libraryID: library)
        for invalid in ["/other/doc.md", "/docs/../doc.md", "/docs/.relaybar/comments/file.json", "/docs/movie.mp4", "/docs/"] {
            let refused = await message { try await owner.comments(libraryID: library, document: invalid, text: "{}", expected: "none") }
            XCTAssertEqual(refused, "Choose a document inside the opened library.", invalid)
        }
        await assertRefused { try await owner.comments(libraryID: library, document: "/docs/doc.md", text: "{}", expected: "abc") }
        _ = try await owner.comments(libraryID: library, document: "/docs/sub/doc.md", text: "{}", expected: "none")
        XCTAssertEqual(service.actions, ["search", "names", "saveComments"])
        owner.close()
        await assertRefused { try await owner.names(libraryID: library) }
        let reopened = broker.openSession()
        _ = try reopened.catalog()
        await assertRefused("a library ends with the session that opened it") { try await reopened.names(libraryID: library) }
    }

    private func list(_ session: RemoteFileBroker.Session, source: HostSource, path: String) async throws -> HostListing {
        try await session.list(sourceID: source.id, path: path, openLibrary: false, recheck: false)
    }
    func testReaderListingsNeverChangeRelayBarHistory() async throws {
        let (broker, catalog, defaults, _) = try fixture()
        defer { broker.stop() }
        let session = broker.openSession()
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
        let session = broker.openSession()
        let source = try XCTUnwrap(session.catalog().sources.first)
        catalog.recordSuccessfulOpen(try XCTUnwrap(catalog.servers(from: []).first), path: "/existing")
        do { _ = try await list(session, source: source, path: "/failure"); XCTFail("A failed listing succeeded") } catch let error as HostError {
            XCTAssertNil(error.resolvedFolder)
        }
        do { _ = try await list(session, source: source, path: "/workplace"); XCTFail("A linked folder listed") } catch let error as HostError {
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
        let session = broker.openSession()
        let source = try XCTUnwrap(session.catalog().sources.first)
        let unknown = HostSource(id: "unknown", name: "Unknown")
        await assertRefused { try await self.list(session, source: unknown, path: "/photos") }
        await assertRefused { try await self.list(session, source: source, path: "/photos/../secrets") }
        await assertRefused { try await self.list(session, source: source, path: "photos") }
    }
    func testReaderMutatesOnlyListedFilesWithoutHistoryChanges() async throws {
        let (broker, catalog, _, service) = try fixture()
        defer { broker.stop() }
        let session = broker.openSession()
        let source = try XCTUnwrap(session.catalog().sources.first)
        let listing = try await list(session, source: source, path: "/photos")
        let refused = await message {
            try await session.change(.archive, sourceID: source.id, root: "/photos", listingID: listing.id, name: "b.jpg",
                                     path: "/photos/b.jpg", recordID: nil)
        }
        XCTAssertEqual(refused, "Refresh this remote folder before downloading.")
        let refusedReason = await reason {
            try await session.change(.archive, sourceID: source.id, root: "/photos", listingID: listing.id, name: "b.jpg",
                                     path: "/photos/b.jpg", recordID: nil)
        }
        XCTAssertEqual(refusedReason, .staleDownload, "The reader lists again and archives by this reason")
        await assertRefused {
            try await session.change(.archive, sourceID: source.id, root: "/photos", listingID: UUID(), name: "a.jpg",
                                     path: "/photos/a.jpg", recordID: nil)
        }
        for change in [HostChange.archive, .restore] {
            _ = try await session.change(change, sourceID: source.id, root: "/photos", listingID: listing.id, name: "a.jpg",
                                         path: "/photos/a.jpg", recordID: UUID())
        }
        XCTAssertEqual(service.actions, ["archive", "restore"])
        XCTAssertTrue(catalog.recentLocations(from: []).isEmpty)
    }
    /// A kind declared only in this test, whose files Archive and Delete act on: a broker given the reader's catalog with
    /// it archives and deletes its file, which as a kind standing alone owns no companion; given the catalog without it,
    /// it refuses the file as it
    /// refuses any other the kinds leave out. The broker keeps no list of its own.
    func testTheBrokerActsOnTheFilesTheKindsDeclare() async throws {
        let name = "a." + SampleArchivedKind.ext
        for declared in [true, false] {
            let plugins = RelayBarComposition.plugins.catalog.definitions + (declared ? [SampleArchivedKind.definition] : [])
            let (broker, _, _, service) = try fixture(kinds: KindCatalog(plugins))
            defer { broker.stop() }
            service.extraNames = [name, name + ".json"]
            service.archivedName = name
            let session = broker.openSession()
            let source = try XCTUnwrap(session.catalog().sources.first)
            let listing = try await list(session, source: source, path: "/photos")
            let target = HostDeleteTarget(listingID: listing.id, path: "/photos/" + name)
            if declared {
                _ = try await session.change(.archive, sourceID: source.id, root: "/photos", listingID: listing.id, name: name,
                                             path: "/photos/" + name, recordID: UUID())
                let outcomes = try await session.delete(sourceID: source.id, root: "/photos", targets: [target])
                XCTAssertEqual(outcomes.map(\.path), ["/photos/" + name])
                XCTAssertEqual(service.actions, ["archive", "deleteBatch"])
                XCTAssertEqual(service.batches.first?.first?.members.map(\.name), [name])
            } else {
                let archiveRefused = await reason {
                    try await session.change(.archive, sourceID: source.id, root: "/photos", listingID: listing.id, name: name,
                                             path: "/photos/" + name, recordID: UUID())
                }
                XCTAssertEqual(archiveRefused, .staleDownload)
                let deleteRefused = await reason { try await session.delete(sourceID: source.id, root: "/photos", targets: [target]) }
                XCTAssertEqual(deleteRefused, .staleDelete)
                XCTAssertEqual(service.actions, [])
            }
        }
    }
    func testExactSidecarOwnerCannotBeClaimedByAnotherStem() {
        let photo = HostEntry(name: "a.jpg", path: "/p/a.jpg", directory: false, size: 1, modified: "1")
        let other = HostEntry(name: "a.jpg.png", path: "/p/a.jpg.png", directory: false, size: 1, modified: "1")
        let json = HostEntry(name: "a.jpg.json", path: "/p/a.jpg.json", directory: false, size: 1, modified: "1")
        XCTAssertEqual(RemoteFileBroker.companions(for: photo, entries: [photo, other, json]), [json])
        XCTAssertTrue(RemoteFileBroker.companions(for: other, entries: [photo, other, json]).isEmpty)
    }
    func testHundredAssetBatchUsesOneHelperInvocationAndPairsJSON() async throws {
        let (broker, catalog, _, service) = try fixture()
        defer { broker.stop() }
        service.assetCount = 100
        let session = broker.openSession()
        let source = try XCTUnwrap(session.catalog().sources.first)
        let listing = try await list(session, source: source, path: "/photos")
        var targets = listing.entries.filter { $0.name.hasSuffix(".jpg") }.map {
            HostDeleteTarget(listingID: listing.id, path: $0.path)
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
        let staleReason = await reason { try await session.delete(sourceID: source.id, root: "/photos", targets: targets) }
        XCTAssertEqual(staleReason, .staleDelete)
        await assertRefused { try await session.delete(sourceID: source.id, root: "/photos", targets: [targets[1], targets[1]]) }
        XCTAssertEqual(service.batches.count, 1)
    }
    /// A held selection stays valid during the session even after the path cache has moved on.
    func testHeldListingsRemainAvailableForTheWholeSessionAndEndWithIt() async throws {
        let (broker, _, _, service) = try fixture()
        defer { broker.stop() }
        let owner = broker.openSession()
        let other = broker.openSession()
        let source = try XCTUnwrap(owner.catalog().sources.first)
        _ = try other.catalog()
        let first = try await list(owner, source: source, path: "/photos")
        defer { withExtendedLifetime(first.lease) {} }
        for index in 0...RemoteFileBroker.maximumFolders {
            _ = try await list(owner, source: source, path: "/photos/sub\(index)")
        }
        // The path cache has evicted the original directory.
        let outcomes = try await owner.delete(
            sourceID: source.id, root: "/photos",
            targets: [HostDeleteTarget(listingID: first.id, path: "/photos/a.jpg")])
        XCTAssertEqual(outcomes.map(\.path), ["/photos/a.jpg"])
        XCTAssertEqual(service.actions, ["deleteBatch"])
        // Another session cannot use owner's listing.
        let crossSession = await reason {
            try await other.delete(
                sourceID: source.id, root: "/photos",
                targets: [HostDeleteTarget(listingID: first.id, path: "/photos/a.jpg")])
        }
        XCTAssertEqual(crossSession, .staleDelete)
        // Closing owner releases its listings so neither owner nor another session can use them.
        owner.close()
        let afterClose = await reason {
            try await owner.delete(
                sourceID: source.id, root: "/photos",
                targets: [HostDeleteTarget(listingID: first.id, path: "/photos/a.jpg")])
        }
        XCTAssertEqual(afterClose, .ended)
    }

    func testRepeatedRefreshesReleaseOldSnapshotsAndUseLatestSize() async throws {
        let (broker, _, _, service) = try fixture()
        defer { broker.stop() }
        let session = broker.openSession()
        let source = try XCTUnwrap(session.catalog().sources.first)
        let original = try await list(session, source: source, path: "/photos")
        defer { withExtendedLifetime(original.lease) {} }
        for size in 1...200 {
            service.fileSize = Int64(size)
            _ = try await list(session, source: source, path: "/photos")
        }
        XCTAssertEqual(broker.listingCounts.snapshots, 2)
        service.expectedSize = 200
        try await session.download(sourceID: source.id, path: "/photos/a.jpg", directory: false,
                                   to: FileManager.default.temporaryDirectory.appendingPathComponent("unused")) { _, total in
            XCTAssertEqual(total, 200)
        }
        _ = try await session.delete(sourceID: source.id, root: "/photos",
                                     targets: [HostDeleteTarget(listingID: original.id, path: "/photos/a.jpg")])
        XCTAssertEqual(service.batches.last?.first?.members.first?.size, 12)
        session.close()
        XCTAssertEqual(broker.listingCounts.snapshots, 0)
    }

    func testLateReplyCannotSupersedeANewerListing() async throws {
        let (broker, _, _, service) = try fixture()
        defer { broker.stop() }
        let session = broker.openSession()
        let source = try XCTUnwrap(session.catalog().sources.first)
        let (started, ready) = AsyncStream<Void>.makeStream()
        let (hold, release) = AsyncStream<Void>.makeStream()
        defer { release.finish() }
        service.afterListing = { size in
            if size == 12 {
                ready.finish()
                for await _ in hold {}
            }
        }
        let slow = Task { try await list(session, source: source, path: "/photos") }
        for await _ in started {}
        service.fileSize = 48
        _ = try await list(session, source: source, path: "/photos")
        release.finish()
        let old = try await slow.value
        XCTAssertEqual(old.entries.first?.size, 12)
        service.expectedSize = 48
        try await session.download(sourceID: source.id, path: "/photos/a.jpg", directory: false,
                                   to: FileManager.default.temporaryDirectory.appendingPathComponent("unused")) { _, _ in }
    }

    func testBudgetDropsUnusedListingsButPreservesReaderItems() async throws {
        let (broker, _, _, service) = try fixture()
        defer { broker.stop() }
        let session = broker.openSession()
        let source = try XCTUnwrap(session.catalog().sources.first)
        let client = RelayRemoteClient(kinds: RelayBarComposition.plugins.catalog, host: session)
        let result = try await client.list(source: source, path: "/kept")
        let photo = try XCTUnwrap(result.photos.first)
        for index in 0..<200 { _ = try await list(session, source: source, path: "/small\(index)") }
        XCTAssertLessThanOrEqual(broker.listingCounts.snapshots, RemoteFileBroker.maximumFolders + 1)
        service.assetCount = 1000
        for index in 0..<16 { _ = try await list(session, source: source, path: "/large\(index)") }
        let kept = broker.listingCounts
        XCTAssertLessThanOrEqual(kept.entries, RemoteFileBroker.maximumEntries + 1)
        print("Broker retained \(kept.snapshots) snapshots, \(kept.entries) entries, \(kept.entries * MemoryLayout<HostEntry>.stride) inline bytes")
        let prefix = String(repeating: "/abcdefghij", count: 85)
        for index in 0..<5 { _ = try await list(session, source: source, path: prefix + "/deep\(index)") }
        XCTAssertLessThan(broker.listingCounts.entries, 20_000, "Long names should hit the byte budget first")
        let failures = await client.delete([photo], root: "/kept")
        XCTAssertTrue(failures.isEmpty)
        XCTAssertEqual(service.batches.last?.first?.members.first?.path, "/kept/a.jpg")
        await client.shutdown()
    }

    /// A kept listing's companions are worked out on first use and kept, not worked out again for every file.
    func testAListingsCompanionsAreWorkedOutOnce() async throws {
        let (broker, _, _, service) = try fixture()
        defer { broker.stop() }
        service.assetCount = 3
        let session = broker.openSession()
        let source = try XCTUnwrap(session.catalog().sources.first)
        let listing = try await list(session, source: source, path: "/photos")
        for entry in listing.entries where entry.name.hasSuffix(".jpg") {
            _ = try await session.delete(sourceID: source.id, root: "/photos",
                                         targets: [HostDeleteTarget(listingID: listing.id, path: entry.path)])
        }
        XCTAssertEqual(service.batches.map { $0.map(\.members.count) }, [[4], [4], [4]])
        XCTAssertEqual(broker.groupingsMade, 1)
    }
    func testDisposableLoopbackReadOnlyTransfer() async throws {
        guard let fixture = ProcessInfo.processInfo.environment["READER_SFTP_PROOF_DIR"] else {
            throw XCTSkip("Set READER_SFTP_PROOF_DIR to the disposable loopback fixture.")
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
            let local = try await RemoteFileBroker.original(service, server: server, entry: entry, maximumBytes: .max) { _ in }
            defer { try? FileManager.default.removeItem(at: local.deletingLastPathComponent()) }
            XCTAssertEqual(try Data(contentsOf: local), try Data(contentsOf: URL(fileURLWithPath: fixture + "/media/" + entry.name)))
        }
    }
}

private final class BrokerServiceFixture: RemoteFileServing, @unchecked Sendable {
    var actions: [String] = []
    var assetCount = 1
    var fileSize: Int64 = 12
    var expectedSize: Int64?
    var afterListing: (@Sendable (Int64?) async -> Void)?
    var batches: [[HostAssetInput]] = []
    /// Files listed beside `a.jpg`, and the one file an archive is expected to name.
    var extraNames: [String] = []
    var listedServer: RemoteServer?
    var listedPaths: [String] = []
    var linkTargets = ["/workplace": "/projects"]
    var archivedName = "a.jpg"
    /// A listing of `/cancelled` waits here until it is cancelled.
    var waiting = false
    func readerAsset(server: RemoteServer, input: HostAssetInput) async throws -> HostAssetResult {
        var result = HostAssetResult()
        switch input.action {
        case "search", "names", "saveComments":
            actions.append(input.action)
            XCTAssertEqual(input.root, "/docs")
            let reply: String = switch input.action {
            case "search": #"{"search":{"hits":[],"files":0,"folders":0,"matched":0}}"#
            case "names": #"{"names":{"files":[],"modified":[],"folders":[]}}"#
            default: #"{"comments":{"fingerprint":"none"}}"#
            }
            return try JSONDecoder().decode(HostAssetResult.self, from: Data(reply.utf8))
        case "deleteBatch":
            actions.append(input.action); batches.append(input.batch ?? [])
            result.outcomes = input.batch?.map { HostDeleteOutcome(path: $0.members[0].path) }
        case "archive", "restore":
            actions.append(input.action)
            if input.action == "archive" { XCTAssertEqual(input.members.map(\.name), [archivedName]) }
        case "list":
            let entries = try await list(server: server, path: input.root)
            await afterListing?(entries.first?.size)
            result.entries = entries.filter { $0.kind != .symbolicLink }.map {
                HostEntry(name: $0.name, path: $0.path, directory: $0.isDirectory, size: $0.size ?? 0, modified: $0.modificationText)
            }
        default: throw HostError("No asset action expected")
        }
        return result
    }
    func list(server: RemoteServer, path: String) async throws -> [RemoteFileEntry] {
        listedServer = server
        listedPaths.append(path)
        if path == "/failure" { throw HostError("Fixture folder unavailable") }
        if let target = linkTargets[path] { throw HostError("Linked directory", resolvedFolder: target) }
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
        return [RemoteFileEntry(name: "a.jpg", path: path + "/a.jpg", kind: .file, size: fileSize, modificationText: "fixture"),
         RemoteFileEntry(name: "link.jpg", path: path + "/link.jpg", kind: .symbolicLink, size: 12, modificationText: "fixture")]
            + extraNames.map { RemoteFileEntry(name: $0, path: path + "/" + $0, kind: .file, size: 12, modificationText: "fixture") }
    }
    func download(server: RemoteServer, entry: RemoteFileEntry, to destination: URL, maximumBytes: Int64?,
                  progress: @escaping @Sendable (Int64) -> Void) async throws {
        guard let expectedSize else { XCTFail("No download expected"); throw HostError("No download expected") }
        XCTAssertEqual(entry.size, expectedSize)
        progress(expectedSize)
    }
}

/// A kind no plugin ships, declaring that Archive and Delete act on its files.
enum SampleArchivedKind {
    static let ext = "smpk"
    static let definition = FileKindDefinition(
        id: "test-only-sample", extensions: [ext], viewer: .page, title: "Samples", typeName: { _ in "Sample" },
        words: { _ in "sample" }, symbol: "doc", listGlyph: "doc", group: .other, archivedWithCompanions: true,
        assetNoun: AssetNoun("sample", "samples"))
}
