import AppKit
import Combine
import RemoteHostContracts
import Composition
import XCTest
@testable import ReaderKit

private actor LinkFixture {
    enum Mode { case ready, helperMissing }
    var mode = Mode.ready
    var requests: [String] = []
    var holdList = false
    var holdCatalog = false
    var holdDelete = false
    var pending: CheckedContinuation<Void, Never>?
    let source = HostSource(id: String(repeating: "a", count: 64), name: "Fixture")
    func set(_ mode: Mode) { self.mode = mode }
    func hold() { holdList = true }
    func holdDiscovery() { holdCatalog = true }
    func holdMutation() { holdDelete = true }
    func isWaiting() -> Bool { pending != nil }
    func release() { holdList = false; holdDelete = false; holdCatalog = false; pending?.resume(); pending = nil }
    func count(_ operation: String) -> Int { requests.filter { $0 == operation }.count }
    nonisolated var host: RemoteHost {
        let source = source
        return RemoteHost.doubles(catalog: CatalogDouble(catalog: {
            try await self.answer("catalog")
            return .fixture([source])
        }), browsing: BrowsingDouble(list: { _, _, _, _ in
            try await self.answer("list")
            return HostListing(id: UUID(), entries: [HostEntry(name: "image.png", path: "/images/image.png", directory: false, size: 10, modified: "1")])
        }), previews: PreviewDouble(preview: { _, _, _, _ in
            try await self.answer("preview")
            var asset = HostPreview()
            asset.image = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Wl2+XQAAAAASUVORK5CYII=")
            asset.fingerprint = "fixture"
            return asset
        }), mutations: MutationDouble(change: { _, _, _, _ in
            try await self.answer("archive")
            throw HostError("File is no longer available.")
        }, delete: { _, targets in
            try await self.answer("deleteBatch")
            return targets.map { HostDeleteOutcome(path: $0.path) }
        }))
    }
    /// Records the call, fails it as the fixture's mode says, and holds it when asked.
    func answer(_ operation: String) async throws {
        requests.append(operation)
        if operation == "preview", mode == .helperMissing { throw HostError("Preview helper unavailable.") }
        let held = operation == "list" ? holdList : operation == "deleteBatch" ? holdDelete : operation == "catalog" ? holdCatalog : false
        if held { await withCheckedContinuation { pending = $0 } }
    }
}

/// RelayBar's side of each session the reader is offered: what it was asked, and which sessions have been closed.
@MainActor
private final class SessionCalls {
    private(set) var operations: [String] = []
    private(set) var opened: [UUID] = []
    private(set) var closed: Set<UUID> = []
    let source = HostSource(id: String(repeating: "c", count: 64), name: "Session fixture")
    private(set) lazy var offer = HostOffer(open: { [unowned self] in
        let session = UUID(), source = source
        opened.append(session)
        return (RemoteHost.doubles(catalog: CatalogDouble(catalog: { [weak self] in
            await self?.record("catalog")
            return .fixture([source])
        })), { [weak self] in self?.closed.insert(session) })
    })
    private func record(_ operation: String) { operations.append(operation) }
}

@MainActor
final class RemoteCompositionTests: XCTestCase {
    func testRepeatedWithdrawalAndProviderRemovalDrainCachedReadersBeforeCleanup() async throws {
        // The session ends either because RelayBar withdrew it or because the link itself was removed.
        for removedEntry in [nil, "relay.link"] as [String?] {
            let sourceVideo = Bundle.module.resourceURL!.appendingPathComponent("Fixtures/landscape.mp4")
            let bytes = try Data(contentsOf: sourceVideo)
            let source = HostSource(id: String(repeating: "a", count: 64), name: "Cached read fixture")
            let offer = HostOffer(RemoteHost.doubles(catalog: CatalogDouble(catalog: { .fixture([source]) }), browsing: BrowsingDouble(list: { _, _, _, _ in
                HostListing(id: UUID(), entries: [HostEntry(name: "video.mp4", path: "/media/video.mp4", directory: false,
                                                                size: Int64(bytes.count), modified: "1")])
            }), transfers: TransferDouble(fetch: { _, name, _, directory, _ in
                let file = directory.appendingPathComponent(name)
                try bytes.write(to: file)
                return file
            })))
            let gate = CachedReadGate()
            addTeardownBlock { await gate.release() }
            var operations = ReaderMediaOperations()
            operations.metadata = { photo, client, preview, reader in
                if let local = await client?.cachedMedia(photo) { await gate.wait(local.url) }
                return await ImageMetadataReader.read(photo: photo, remoteClient: client, remotePreview: preview, videoMetadata: reader)
            }
            let features = ReaderComposition(offer: offer, mediaFeatures: ReaderMediaFeatures(operations: operations))
            let link = features.link
            _ = try await features.client.catalog()
            let photo = try await features.client.list(source: source, path: "/media").photos[0]
            let local = try await features.client.resolve(photo, includeCompanions: false, allowVideo: true, priority: 0)
            let feature = try XCTUnwrap(features.media.remoteMetadata)
            let read = Task { try await feature.read(photo) }
            for _ in 0..<500 {
                if await gate.url != nil { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            let heldURL = await gate.url
            XCTAssertEqual(heldURL, local.url)
            var drained = false
            let retirement: Task<Void, Error>
            if let removedEntry {
                retirement = Task {
                    try await features.exclude(removedEntry, true)
                    drained = true
                }
            } else {
                offer.withdraw()
                offer.withdraw() // Repeated before the runtime catches up.
                retirement = Task { await link.settle(); drained = true }
            }
            for _ in 0..<100 where feature.isActive { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertFalse(feature.isActive)
            XCTAssertFalse(drained)
            XCTAssertEqual(try? Data(contentsOf: local.url), bytes, "A dependent decoder still owns these cached bytes")
            await gate.release()
            do { _ = try await read.value; XCTFail("Retired cached reader escaped withdrawal") } catch {}
            try await retirement.value
            XCTAssertFalse(FileManager.default.fileExists(atPath: local.url.path))
            XCTAssertNil(features.active("remote/metadata"))
            if let removedEntry {
                try await features.exclude(removedEntry, false)
            } else {
                offer.restore()
            }
            try await link.connect()
            XCTAssertNotNil(features.media.remoteMetadata)
            let reopened = try await features.client.list(source: source, path: "/media").photos[0]
            let fresh = try await features.client.resolve(reopened, includeCompanions: false, allowVideo: true, priority: 0)
            XCTAssertEqual(try Data(contentsOf: fresh.url), bytes)
            XCTAssertNotEqual(fresh.url, local.url)
            await features.stop()
            XCTAssertFalse(FileManager.default.fileExists(atPath: fresh.url.path))
        }
    }

    func testVisibilitySaveFailurePreservesSessionAndSuccessfulSaveWithdrawsAuthority() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderVisibility-\(UUID())")
        let suite = "ReaderVisibility.\(UUID())", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let storage = root.appendingPathComponent("preferences.json")
        let fixture = LinkFixture()
        let composition = ReaderComposition(host: fixture.host, preferencesURL: storage), link = composition.link
        let store = LibraryStore(defaults: defaults, previews: composition)
        await store.openRemote(fixture.source, path: "/images")
        let photo = try XCTUnwrap(store.selectedPhoto)
        let session = try XCTUnwrap(composition.active("remote/source")?.generation)
        let local = try XCTUnwrap(composition.active("preview.image")?.generation)
        // Opening the library saves its recent identifier and rotates the previous preferences.
        let previous = storage.appendingPathExtension("previous")
        try FileManager.default.removeItem(at: previous)
        try FileManager.default.createDirectory(at: previous, withIntermediateDirectories: true)
        await store.setShowsRemoteFolders(false)
        XCTAssertNotNil(store.errorMessage)
        XCTAssertTrue(store.showsRemoteFolders)
        XCTAssertTrue(link.isConnected)
        XCTAssertEqual(store.selectedPhoto?.id, photo.id)
        XCTAssertEqual(composition.active("remote/source")?.generation, session)
        try FileManager.default.removeItem(at: storage.appendingPathExtension("previous"))
        store.errorMessage = nil
        await store.setShowsRemoteFolders(false)
        XCTAssertNil(store.errorMessage)
        XCTAssertFalse(store.showsRemoteFolders)
        XCTAssertFalse(link.isConnected)
        XCTAssertNil(store.selectedPhoto)
        do { _ = try await composition.image(photo, pixels: 128); XCTFail("Hidden remote preference retained authority") } catch {}
        await link.settle()
        XCTAssertNil(composition.active("remote/source"))
        XCTAssertEqual(composition.active("preview.image")?.generation, local)
        await store.shutdown()
        let reopened = LibraryStore(defaults: defaults, previews: ReaderComposition(preferencesURL: storage))
        try await reopened.previews.start()
        XCTAssertFalse(reopened.showsRemoteFolders)
        XCTAssertEqual(reopened.previews.link.state, .hidden)
        await reopened.shutdown()
    }

    func testShutdownDrainsDiscoveryAndLateRequestsCannotReopenComposition() async throws {
        let fixture = LinkFixture()
        addTeardownBlock { await fixture.release() }
        let features = ReaderComposition(host: fixture.host), link = features.link
        try await features.start()
        try await link.connect()
        await fixture.holdDiscovery()
        let connect = Task { _ = try await features.client.catalog() }
        for _ in 0..<500 {
            if await fixture.isWaiting() { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let entered = await fixture.isWaiting(); XCTAssertTrue(entered)
        var drained = false
        let shutdown = Task { await features.stop(); drained = true }
        for _ in 0..<500 where features.active("metadata") != nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNil(features.active("metadata"))
        XCTAssertFalse(drained)
        await fixture.release()
        do { try await connect.value; XCTFail("Discovery survived shutdown") } catch {}
        await shutdown.value
        XCTAssertTrue(features.runtime.statuses.isEmpty)
        do { _ = try await features.client.catalog(); XCTFail("Late catalog reopened composition") } catch {}
        XCTAssertTrue(features.runtime.statuses.isEmpty)
        try await features.start() // Explicit composition restart remains supported.
        try await link.connect()
        XCTAssertTrue(link.isConnected)
        await features.stop()
        XCTAssertTrue(features.runtime.statuses.isEmpty)
    }

    func testSubmittedDeleteWithdrawsWithoutClaimingUndoOrReplayingOnReconnect() async throws {
        let fixture = LinkFixture(), offer = HostOffer(fixture.host)
        addTeardownBlock { await fixture.release() }
        let composition = ReaderComposition(offer: offer), store = LibraryStore(previews: composition), link = composition.link
        await store.openRemote(fixture.source, path: "/images")
        XCTAssertTrue(store.mutations.canDelete)
        await fixture.holdMutation()
        let deletion = Task { await store.mutations.deleteSelection() }
        for _ in 0..<100 {
            if await fixture.isWaiting() { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        let waiting = await fixture.isWaiting(); XCTAssertTrue(waiting)
        offer.withdraw()
        var drained = false
        let retirement = Task { await link.settle(); drained = true }
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertFalse(drained)
        XCTAssertFalse(store.mutations.canDelete)
        await fixture.release()
        await deletion.value
        await retirement.value
        XCTAssertEqual(store.mutations.fileActionFailures.count, 1)
        XCTAssertTrue(store.mutations.fileActionFailures.first?.reason.contains("Refresh") == true)
        XCTAssertEqual(store.photos.count, 1, "Uncertain deletion must not be presented as a confirmed success")
        XCTAssertFalse(store.mutations.canUndoTrash)
        offer.restore()
        await store.openRemote(fixture.source, path: "/images")
        XCTAssertTrue(store.mutations.canDelete)
        let calls = await fixture.count("deleteBatch")
        XCTAssertEqual(calls, 1)
        await store.shutdown()
    }

    func testAuthenticatedCapabilitiesWithdrawAndReactivateWithoutAffectingLocalPreviews() async throws {
        let fixture = LinkFixture(), offer = HostOffer(fixture.host)
        let features = ReaderComposition(offer: offer), link = features.link
        try await features.start()
        // The session is there from the start while RelayBar offers it; opening it asks nothing of the host.
        await link.settle()
        XCTAssertNotNil(features.active("remote/library"))
        let catalogAtStart = await fixture.count("catalog")
        XCTAssertEqual(catalogAtStart, 0)
        let localID = try XCTUnwrap(features.active("preview.image")).generation
        _ = try await features.client.catalog()
        let firstID = try XCTUnwrap(features.active("remote/library")).generation
        let scan = try await features.client.list(source: fixture.source, path: "/images")
        let photo = try XCTUnwrap(scan.photos.first)
        let preview = try await features.image(photo, pixels: 128)
        XCTAssertNotNil(preview.content.image)
        offer.withdraw()
        let catalogBeforeThumbnail = await fixture.count("catalog")
        do { _ = try await features.image(photo, pixels: 128); XCTFail("Thumbnail reconnected on its own") } catch {}
        let catalogAfterThumbnail = await fixture.count("catalog")
        XCTAssertEqual(catalogBeforeThumbnail, catalogAfterThumbnail)
        do { _ = try await features.client.preview(photo, pixels: 128); XCTFail("Stale remote authority survived") } catch {}
        await link.settle()
        XCTAssertTrue(preview.isClosed)
        XCTAssertTrue(features.remoteRegistry.descriptors.isEmpty)
        XCTAssertNil(features.active("remote/library"))
        XCTAssertEqual(features.active("preview.image")?.generation, localID)
        offer.restore()
        _ = try await features.client.catalog()
        XCTAssertNotEqual(features.active("remote/library")?.generation, firstID)
        XCTAssertEqual(features.active("preview.image")?.generation, localID)
        await features.stop()
        XCTAssertTrue(features.runtime.statuses.isEmpty)
    }

    func testWithdrawalDrainsDelayedReadRejectsLateResultAndDoesNotReplayMutation() async throws {
        let fixture = LinkFixture(), offer = HostOffer(fixture.host)
        let features = ReaderComposition(offer: offer), link = features.link
        _ = try await features.client.catalog()
        let scan = try await features.client.list(source: fixture.source, path: "/images")
        let photo = try XCTUnwrap(scan.photos.first)
        await fixture.hold()
        let read = Task { try await features.client.list(source: fixture.source, path: "/images") }
        for _ in 0..<100 {
            if await fixture.isWaiting() { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        let waiting = await fixture.isWaiting(); XCTAssertTrue(waiting)
        offer.withdraw()
        var drained = false
        let retirement = Task { await link.settle(); drained = true }
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertFalse(drained)
        do { _ = try await features.client.mutate(photo, .archive, root: "/images"); XCTFail("Mutation accepted while withdrawn") } catch {}
        await fixture.release()
        do { _ = try await read.value; XCTFail("Late read escaped withdrawal") } catch {}
        await retirement.value
        offer.restore()
        _ = try await features.client.catalog()
        let mutationCount = await fixture.count("archive")
        XCTAssertEqual(mutationCount, 0)
        await features.stop()
    }

    /// One session each time RelayBar offers it: RelayBar withdrawing it is the withdrawal, with no polling, and
    /// offering it again opens a new one. Stopping the reader closes its session.
    func testTheAppEndingTheSessionWithdrawsItWithoutPollingAndReconnects() async throws {
        let calls = SessionCalls()
        let features = ReaderComposition(offer: calls.offer), link = features.link
        try await features.start()
        try await link.connect()
        XCTAssertTrue(link.isConnected)
        XCTAssertNotNil(features.active("remote/library"))
        let local = try XCTUnwrap(features.active("thumbnails")?.generation)
        _ = try await features.client.catalog()
        let before = calls.operations

        // The app ends the session. Nothing is requested; being told is the signal.
        calls.offer.withdraw()
        XCTAssertFalse(link.isConnected)
        XCTAssertFalse(features.remoteAvailable)
        await link.settle()
        XCTAssertNil(features.active("remote/library"))
        XCTAssertEqual(features.active("thumbnails")?.generation, local, "Local features are untouched")
        XCTAssertEqual(calls.operations, before, "No request was needed to notice")
        XCTAssertEqual(calls.closed, Set(calls.opened), "The ended session's connection was closed")

        // RelayBar offering it again opens a new session.
        calls.offer.restore()
        try await link.connect()
        XCTAssertTrue(link.isConnected)
        XCTAssertNotNil(features.active("remote/library"))
        XCTAssertEqual(calls.opened.count, 2)

        // The reader stopping closes its session.
        await features.stop()
        for _ in 0..<500 where calls.closed.count < 2 { try await Task.sleep(for: .milliseconds(2)) }
        XCTAssertEqual(calls.closed, Set(calls.opened))
    }

    func testEndedSessionHiddenFoldersAndHelperAbsence() async throws {
        let fixture = LinkFixture(), offer = HostOffer(fixture.host)
        let features = ReaderComposition(offer: offer), link = features.link
        _ = try await features.client.catalog()
        let scan = try await features.client.list(source: fixture.source, path: "/images")
        let photo = try XCTUnwrap(scan.photos.first)
        await fixture.set(.helperMissing)
        do { _ = try await features.client.preview(photo, pixels: 128); XCTFail("Missing helper produced preview") } catch {}
        XCTAssertTrue(link.isConnected)
        XCTAssertNotNil(features.runtime.service(ReaderServices.RemoteAccess.self), "The session offers the shell its access")
        _ = try await features.client.list(source: fixture.source, path: "/images")
        offer.withdraw()
        do { _ = try await features.client.catalog(); XCTFail("Ended session accepted") } catch {}
        await link.settle()
        XCTAssertFalse(link.isConnected)
        XCTAssertNil(features.runtime.service(ReaderServices.RemoteAccess.self))
        offer.restore()
        _ = try await features.client.catalog()
        try await features.updatePreferences { $0.showsRemoteFolders = false }
        await link.settle()
        let prior = await fixture.count("catalog")
        do { _ = try await features.client.catalog(); XCTFail("Hidden remote folders reconnected") } catch {}
        let after = await fixture.count("catalog"); XCTAssertEqual(prior, after)
        try await features.updatePreferences { $0.showsRemoteFolders = true }
        _ = try await features.client.catalog()
        XCTAssertTrue(link.isConnected)
        await features.stop()
    }
}

private actor CachedReadGate {
    private(set) var url: URL?
    private var continuation: CheckedContinuation<Void, Never>?
    func wait(_ url: URL) async {
        self.url = url
        await withCheckedContinuation { continuation = $0 }
    }
    func release() { continuation?.resume(); continuation = nil }
}

/// Holds a listing, ignoring cancellation, until the test completes it.
private actor LateReplyFixture {
    private var continuation: CheckedContinuation<Void, Never>?
    var isWaiting: Bool { continuation != nil }
    nonisolated var host: RemoteHost {
        RemoteHost.doubles(browsing: BrowsingDouble(list: { _, path, _, _ in
            await self.hold()
            return HostListing(id: UUID(), entries: [HostEntry(name: "late.png", path: path + "/late.png", directory: false, size: 1, modified: "1")])
        }))
    }
    private func hold() async { await withCheckedContinuation { continuation = $0 } }
    func complete() { continuation?.resume(); continuation = nil }
}

extension RemoteCompositionTests {
    func testACancelledCallNeverReturnsAReplyThatArrivesLate() async throws {
        let fixture = LateReplyFixture()
        let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: fixture.host)
        let task = Task { try await client.list(source: HostSource(id: String(repeating: "a", count: 64), name: "Fixture"), path: "/images") }
        for _ in 0..<100 {
            if await fixture.isWaiting { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        let waiting = await fixture.isWaiting; XCTAssertTrue(waiting)
        task.cancel()
        await fixture.complete()
        do { _ = try await task.value; XCTFail("Cancelled request returned content") } catch {}
        await client.shutdown()
    }
}

extension RemoteCompositionTests {
    /// When RelayBar says the session is over, the reader says so in RelayBar's words, as the separate reader app did,
    /// not that remote folders are unavailable.
    func testASessionRelayBarEndsIsShownInRelayBarsWords() async throws {
        let offer = HostOffer(.doubles(catalog: CatalogDouble(catalog: {
            throw HostError("RelayBar is closing.", reason: .ended)
        })))
        let features = ReaderComposition(offer: offer), link = features.link
        var told: [String] = []
        link.didWithdraw = { told.append($0) }
        try await link.connect()
        XCTAssertTrue(link.isConnected)
        do { _ = try await features.client.catalog(); XCTFail("An ended session has no catalog") }
        catch { XCTAssertEqual(error.localizedDescription, "RelayBar is closing.") }
        XCTAssertFalse(link.isConnected)
        XCTAssertEqual(link.message, "RelayBar is closing.")
        XCTAssertEqual(told, ["RelayBar is closing."])
        // Asked again, the reader can open no session, and says so as it did when RelayBar had none to give.
        do { try await link.connect(); XCTFail("The ended session is not offered again") }
        catch { XCTAssertEqual(error.localizedDescription, "Remote folders are unavailable.") }
        // Once the reader stops, the session is gone and the link says so as it always has.
        await features.stop()
        XCTAssertEqual(link.message, "Remote folders are unavailable. Retry in a moment.")
    }
    /// RelayBar withdrawing its contracts while the reader has its session is shown at once in RelayBar's words, with
    /// no call needed to notice, as when RelayBar told the reader its session had ended; RelayBar's side coming back
    /// opens a new session, and the reader stopping is the reader's own doing.
    func testRelayBarWithdrawingTheSessionIsShownAtOnceInItsWords() async throws {
        let fixture = LinkFixture(), offer = HostOffer(fixture.host)
        let features = ReaderComposition(offer: offer), link = features.link
        var told: [String] = []
        link.didWithdraw = { told.append($0) }
        try await link.connect()
        XCTAssertTrue(link.isConnected)
        let before = await fixture.count("catalog")
        offer.withdraw()
        XCTAssertFalse(link.isConnected)
        XCTAssertEqual(link.message, "RelayBar is closing.")
        XCTAssertEqual(told, ["RelayBar is closing."])
        await link.settle()
        let after = await fixture.count("catalog")
        XCTAssertEqual(after, before, "No call was needed to notice")
        do { try await link.connect(); XCTFail("No session while RelayBar's side is gone") }
        catch { XCTAssertEqual(error.localizedDescription, "Remote folders are unavailable.") }
        offer.restore()
        var states: [ReaderRemoteLink.State] = []
        let watch = link.$state.sink { states.append($0) }
        defer { watch.cancel() }
        try await link.connect()
        XCTAssertEqual(states, [.unavailable("Remote folders are unavailable."), .connecting, .connected],
                       "While it waits for its session the reader says Connecting…")
        XCTAssertTrue(link.isConnected, "RelayBar's side back, a new session opens")
        await features.stop()
        XCTAssertEqual(told, ["RelayBar is closing.", "Remote folders are unavailable. Retry in a moment."])
        XCTAssertEqual(link.message, "Remote folders are unavailable. Retry in a moment.")
    }
}
