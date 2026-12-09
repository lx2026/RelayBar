import RemoteHostContracts
import Foundation
import XCTest
@testable import RelayBar

@MainActor
final class ReaderHostLifecycleTests: XCTestCase {
    func testShutdownWithdrawsAuthorityAndWaitsForLateOperation() async throws {
        let suite = "ReaderHostLifecycle.\(UUID())", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let catalog = RemoteServerCatalog(defaults: defaults)
        _ = try catalog.add(name: "Fixture", sshHost: "fixture.invalid")
        let service = WaitingBrokerService()
        var available = true
        let broker = RemoteFileBroker(catalog: catalog, available: { available }, makeService: { service })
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

    private func broker(_ service: any RemoteFileServing) throws -> (RemoteFileBroker, UserDefaults, String) {
        let suite = "ReaderHostSession.\(UUID())", defaults = UserDefaults(suiteName: suite)!
        let catalog = RemoteServerCatalog(defaults: defaults)
        _ = try catalog.add(name: "Fixture", sshHost: "fixture.invalid")
        return (RemoteFileBroker(catalog: catalog, makeService: { service }), defaults, suite)
    }

    func testCancellingTheCallerCancelsTheRemoteWork() async throws {
        let service = CountingBrokerService()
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
        let service = CountingBrokerService()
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

    /// With eight hosts held, a ninth is served on its first call when nothing is running: the idle eight are
    /// retired, and their SSH masters gone, first. While work runs it answers busy, and keeps the eight (Task 115).
    func testANinthHostListsOnTheFirstCallWhenIdleAndAnswersBusyWhileWorkRuns() async throws {
        let suite = "ReaderNinthHost.\(UUID())", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let catalog = RemoteServerCatalog(defaults: defaults)
        for index in 1...10 { _ = try catalog.add(name: "Host \(index)", sshHost: "host\(index).invalid") }
        let gate = ListingGate(), ledger = ServiceLedger()
        var made = 0
        let broker = RemoteFileBroker(catalog: catalog, makeService: {
            made += 1; return HeldListingService(gate, ledger, made)
        })
        let session = broker.openSession { _ in }
        let sources = try session.catalog().sources
        XCTAssertEqual(sources.count, 10)
        func list(_ index: Int, _ path: String = "/fixture") async throws -> HostListing {
            try await session.list(sourceID: sources[index].id, path: path, openLibrary: false, recheck: false)
        }
        for index in 0..<8 { _ = try await list(index) }
        XCTAssertEqual(made, 8)

        let running = Task { try await list(0, "/held") }
        for _ in 0..<500 {
            if await gate.waiting { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        let waiting = await gate.waiting
        XCTAssertTrue(waiting)
        do {
            _ = try await list(8)
            XCTFail("A ninth host was served while work ran")
        } catch let error as HostError {
            XCTAssertEqual(error.message, "Remote viewer is busy. Retry shortly.")
            XCTAssertEqual(error.reason, .busy)
        }
        XCTAssertEqual(made, 8, "Busy makes no service")
        XCTAssertFalse(ledger.events.contains { $0.hasPrefix("shutdown") }, "Busy retires nothing while work runs")
        await gate.release()
        _ = try await running.value

        let ninth = try await list(8)
        XCTAssertTrue(ninth.entries.isEmpty)
        XCTAssertEqual(made, 9, "The ninth host is served on its first call")
        let events = ledger.events
        let ninthMade = try XCTUnwrap(events.firstIndex(of: "make 9"))
        for number in 1...8 {
            let closed = try XCTUnwrap(events.firstIndex(of: "closed \(number)"), "Service \(number) was retired")
            XCTAssertLessThan(closed, ninthMade, "Every idle master is gone before the ninth starts")
        }
        _ = try await list(9)
        XCTAssertEqual(made, 10, "A tenth host joins the ninth")
        await broker.shutdown()
    }

    func testAtMostFourCallsRunAtOnce() async throws {
        let service = CountingBrokerService()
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

/// Holds a listing of `/held` until released.
private actor ListingGate {
    private var continuation: CheckedContinuation<Void, Never>?
    var waiting: Bool { continuation != nil }
    func hold() async { await withCheckedContinuation { continuation = $0 } }
    func release() { continuation?.resume(); continuation = nil }
}

/// What the broker did with its services, in order: "make 3", "shutdown 3", "closed 3".
private final class ServiceLedger: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String] = []
    var events: [String] { lock.withLock { stored } }
    func note(_ event: String) { lock.withLock { stored.append(event) } }
}

/// Lists an empty folder, holding a listing of `/held` at the gate, and notes its shutdown in the ledger.
private final class HeldListingService: RemoteFileServing, @unchecked Sendable {
    private let gate: ListingGate, ledger: ServiceLedger, number: Int
    init(_ gate: ListingGate, _ ledger: ServiceLedger, _ number: Int) {
        self.gate = gate; self.ledger = ledger; self.number = number
        ledger.note("make \(number)")
    }
    func readerAsset(server: RemoteServer, input: HostAssetInput) async throws -> HostAssetResult {
        if input.root == "/held" { await gate.hold() }
        var result = HostAssetResult(); result.entries = []; return result
    }
    func list(server: RemoteServer, path: String) async throws -> [RemoteFileEntry] { [] }
    func download(server: RemoteServer, entry: RemoteFileEntry, to destination: URL,
                  progress: @escaping @Sendable (Int64) -> Void) async throws {}
    func prepareOriginal(server: RemoteServer, entry: RemoteFileEntry, maximumBytes: Int64,
                         progress: @escaping @Sendable (Int64) -> Void) async throws -> URL { throw CancellationError() }
    func shutdown() { ledger.note("shutdown \(number)") }
    func shutdownAndWait() async {
        try? await Task.sleep(for: .milliseconds(20))
        ledger.note("closed \(number)")
    }
}

/// Holds every listing until cancelled, and counts both.
private actor CountingBrokerService: RemoteFileServing {
    private(set) var started = 0
    private(set) var cancelled = 0
    func readerAsset(server: RemoteServer, input: HostAssetInput) async throws -> HostAssetResult {
        started += 1
        do { try await Task.sleep(for: .seconds(60)) } catch { cancelled += 1; throw error }
        return HostAssetResult()
    }
    func list(server: RemoteServer, path: String) async throws -> [RemoteFileEntry] { [] }
    func download(server: RemoteServer, entry: RemoteFileEntry, to destination: URL, progress: @escaping @Sendable (Int64) -> Void) async throws {}
    func prepareOriginal(server: RemoteServer, entry: RemoteFileEntry, maximumBytes: Int64,
                         progress: @escaping @Sendable (Int64) -> Void) async throws -> URL { throw CancellationError() }
}

private actor WaitingBrokerService: RemoteFileServing {
    private(set) var started = false
    private var continuation: CheckedContinuation<Void, Never>?
    func readerAsset(server: RemoteServer, input: HostAssetInput) async throws -> HostAssetResult {
        started = true
        await withCheckedContinuation { continuation = $0 }
        var result = HostAssetResult(); result.entries = []; return result
    }
    func finish() { continuation?.resume(); continuation = nil }
    func list(server: RemoteServer, path: String) async throws -> [RemoteFileEntry] { [] }
    func download(server: RemoteServer, entry: RemoteFileEntry, to destination: URL, progress: @escaping @Sendable (Int64) -> Void) async throws {}
    func prepareOriginal(server: RemoteServer, entry: RemoteFileEntry, maximumBytes: Int64,
                         progress: @escaping @Sendable (Int64) -> Void) async throws -> URL { throw CancellationError() }
}
