import BridgeProtocol
import Foundation
import XCTest
@testable import RelayBar

@MainActor
final class FrameHostLifecycleTests: XCTestCase {
    func testShutdownWithdrawsAuthorityAndWaitsForLateOperation() async throws {
        let suite = "FrameHostLifecycle.\(UUID())", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let catalog = RemoteServerCatalog(defaults: defaults)
        _ = try catalog.add(name: "Fixture", sshHost: "fixture.invalid")
        let service = WaitingBridgeService()
        var available = true
        let broker = FrameBridgeBroker(catalog: catalog, available: { available }, makeService: { service })
        let session = broker.openSession { _ in }
        let source = try XCTUnwrap(session.catalog().sources.first)
        let call = Task { try await session.list(sourceID: source.id, path: "/fixture", openLibrary: false, recheck: false) }
        for _ in 0..<100 {
            if await service.started { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        let started = await service.started; XCTAssertTrue(started)
        available = false
        XCTAssertThrowsError(try session.catalog(), "Withdrawal must precede asynchronous disposal")
        var finished = false
        let shutdown = Task { await broker.shutdown(); finished = true }
        try await Task.sleep(for: .milliseconds(10))
        XCTAssertFalse(finished)
        XCTAssertThrowsError(try session.catalog())
        await service.finish()
        await shutdown.value
        XCTAssertTrue(finished)
        let outcome = await call.result
        XCTAssertThrowsError(try outcome.get(), "Work cut off by shutdown returns no listing")
        await broker.shutdown()
    }

    private func broker(_ service: any RemoteFileServing) throws -> (FrameBridgeBroker, UserDefaults, String) {
        let suite = "FrameHostSession.\(UUID())", defaults = UserDefaults(suiteName: suite)!
        let catalog = RemoteServerCatalog(defaults: defaults)
        _ = try catalog.add(name: "Fixture", sshHost: "fixture.invalid")
        return (FrameBridgeBroker(catalog: catalog, makeService: { service }), defaults, suite)
    }

    func testCancellingTheCallerCancelsTheRemoteWork() async throws {
        let service = CountingBridgeService()
        let (broker, defaults, suite) = try broker(service)
        defer { defaults.removePersistentDomain(forName: suite) }
        let session = broker.openSession { _ in }
        let source = try XCTUnwrap(session.catalog().sources.first)
        let call = Task { try await session.list(sourceID: source.id, path: "/fixture", openLibrary: false, recheck: false) }
        for _ in 0..<200 {
            if await service.started == 1 { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        call.cancel()
        let outcome = await call.result
        XCTAssertThrowsError(try outcome.get())
        let cancelled = await service.cancelled
        XCTAssertEqual(cancelled, 1, "The call returns only once the remote work has stopped")
        await broker.shutdown()
    }

    func testASessionEndingStopsItsWorkAndLeavesAnotherSessionsWork() async throws {
        let service = CountingBridgeService()
        let (broker, defaults, suite) = try broker(service)
        defer { defaults.removePersistentDomain(forName: suite) }
        let gone = broker.openSession { _ in }, staying = broker.openSession { _ in }
        let source = try XCTUnwrap(gone.catalog().sources.first)
        _ = try staying.catalog()
        let lost = Task { try await gone.list(sourceID: source.id, path: "/fixture", openLibrary: false, recheck: false) }
        let kept = Task { try await staying.list(sourceID: source.id, path: "/fixture", openLibrary: false, recheck: false) }
        for _ in 0..<200 {
            if await service.started == 2 { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        gone.close()
        let outcome = await lost.result
        XCTAssertThrowsError(try outcome.get())
        let cancelled = await service.cancelled
        XCTAssertEqual(cancelled, 1, "The closed session's work is cancelled at once, not after an expiry interval")
        XCTAssertThrowsError(try gone.catalog())
        XCTAssertNoThrow(try staying.catalog())
        await broker.shutdown()
        _ = await kept.result
        let all = await service.cancelled
        XCTAssertEqual(all, 2, "Stopping RelayBar cancels the work left")
    }

    func testAtMostFourCallsRunAtOnce() async throws {
        let service = CountingBridgeService()
        let (broker, defaults, suite) = try broker(service)
        defer { defaults.removePersistentDomain(forName: suite) }
        let session = broker.openSession { _ in }
        let source = try XCTUnwrap(session.catalog().sources.first)
        let calls = (0..<4).map { _ in
            Task { try await session.list(sourceID: source.id, path: "/fixture", openLibrary: false, recheck: false) }
        }
        for _ in 0..<200 {
            if await service.started == 4 { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        do {
            _ = try await session.list(sourceID: source.id, path: "/fixture", openLibrary: false, recheck: false)
            XCTFail("A fifth call ran")
        } catch { XCTAssertEqual(error.localizedDescription, "Remote viewer is busy. Retry shortly.") }
        calls.forEach { $0.cancel() }
        for call in calls { _ = await call.result }
        await broker.shutdown()
    }
}

/// Holds every listing until cancelled, and counts both.
private actor CountingBridgeService: RemoteFileServing {
    private(set) var started = 0
    private(set) var cancelled = 0
    func frameAsset(server: RemoteServer, input: BridgeAssetInput) async throws -> BridgeAssetResult {
        started += 1
        do { try await Task.sleep(for: .seconds(60)) } catch { cancelled += 1; throw error }
        return BridgeAssetResult()
    }
    func list(server: RemoteServer, path: String) async throws -> [RemoteFileEntry] { [] }
    func download(server: RemoteServer, entry: RemoteFileEntry, to destination: URL, progress: @escaping @Sendable (Int64) -> Void) async throws {}
    func prepareOriginal(server: RemoteServer, entry: RemoteFileEntry, maximumBytes: Int64,
                         progress: @escaping @Sendable (Int64) -> Void) async throws -> URL { throw CancellationError() }
}

private actor WaitingBridgeService: RemoteFileServing {
    private(set) var started = false
    private var continuation: CheckedContinuation<Void, Never>?
    func frameAsset(server: RemoteServer, input: BridgeAssetInput) async throws -> BridgeAssetResult {
        started = true
        await withCheckedContinuation { continuation = $0 }
        var result = BridgeAssetResult(); result.entries = []; return result
    }
    func finish() { continuation?.resume(); continuation = nil }
    func list(server: RemoteServer, path: String) async throws -> [RemoteFileEntry] { [] }
    func download(server: RemoteServer, entry: RemoteFileEntry, to destination: URL, progress: @escaping @Sendable (Int64) -> Void) async throws {}
    func prepareOriginal(server: RemoteServer, entry: RemoteFileEntry, maximumBytes: Int64,
                         progress: @escaping @Sendable (Int64) -> Void) async throws -> URL { throw CancellationError() }
}
