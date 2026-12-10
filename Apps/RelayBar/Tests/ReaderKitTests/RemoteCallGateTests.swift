import RemoteHostContracts
import XCTest
@testable import ReaderKit

/// The client's one call gate, on a clock the test moves: every deadline and lane is pinned without real time passing.
final class RemoteCallGateTests: XCTestCase {
  private let source = HostSource(id: String(repeating: "a", count: 64), name: "Fixture")
  private static let timedOut = "Remote request timed out. Retry when the host is available."

  /// A host whose listings and stats never answer until cancelled, counting each.
  private actor Silent {
    private(set) var asked: [String] = []
    private(set) var cancelled = 0
    private var waiters: [(count: Int, wake: CheckedContinuation<Void, Never>)] = []
    func hold(_ what: String) async throws -> Never {
      asked.append(what)
      let ready = waiters.filter { $0.count <= asked.count }
      waiters.removeAll { $0.count <= asked.count }
      ready.forEach { $0.wake.resume() }
      await Self.forever()
      cancelled += 1
      throw CancellationError()
    }
    /// Returns once `count` calls have reached the host. The gate starts a call and its timer together, so a timer
    /// on the clock does not yet mean the call has asked.
    func waitUntilAsked(_ count: Int) async {
      guard asked.count < count else { return }
      await withCheckedContinuation { waiters.append((count, $0)) }
    }
    /// Suspends until the task is cancelled, without any timer.
    private static func forever() async {
      let stream = AsyncStream<Void> { _ in }
      for await _ in stream {}
    }
  }

  private func client(_ silent: Silent, clock: ManualClock, uploads: CallCounter = CallCounter()) -> RelayRemoteClient {
    RelayRemoteClient(kinds: BuiltInKinds.catalog, host: HostDoubleSet(
      browsing: BrowsingDouble(home: { _ in try await silent.hold("home") },
                               list: { _, path, _, _ in try await silent.hold(path) },
                               stats: { _, _ in try await silent.hold("stats") }),
      transfers: TransferDouble(upload: { _, _, _ in await uploads.add(); try await silent.hold("upload") })), clock: clock)
  }

  func testAListingAndAHomeFolderGiveUpAtSeventyFiveSecondsAndOtherCallsAtAHundredAndEighty() async throws {
    XCTAssertEqual(RelayRemoteClient.defaultListingDeadline, .seconds(75))
    XCTAssertEqual(RelayRemoteClient.defaultDeadline, .seconds(180))
    for call in ["listing", "home", "stats"] {
      let clock = ManualClock(), silent = Silent(), client = client(silent, clock: clock)
      let source = source
      let pending = Task {
        switch call {
        case "listing": _ = try await client.list(source: source, path: "/photos")
        case "home": _ = try await client.home(source)
        default: _ = try await client.documentStats(source: source, root: "/photos", paths: ["/photos/a.png"])
        }
      }
      await clock.waitUntilSleeping(1)
      await silent.waitUntilAsked(1)
      let limit: Duration = call == "stats" ? .seconds(180) : .seconds(75)
      clock.advance(by: limit - .milliseconds(1))
      XCTAssertEqual(clock.sleeping, 1, "\(call): still waiting a millisecond before its deadline")
      clock.advance(by: .milliseconds(1))
      do { try await pending.value; XCTFail("\(call) outlived its deadline") }
      catch { XCTAssertEqual(error.localizedDescription, Self.timedOut, call) }
      await client.shutdown()
      let cancelled = await silent.cancelled
      XCTAssertEqual(cancelled, 1, "\(call): the call given up on was cancelled and drained")
    }
  }

  /// The one listing lane: a listing waiting for its turn is not timed, so each gets its full 75 seconds.
  func testTimeQueuedInALaneDoesNotCountTowardTheDeadline() async throws {
    let clock = ManualClock(), silent = Silent(), client = client(silent, clock: clock)
    let source = source
    let first = Task { try await client.list(source: source, path: "/one") }
    await clock.waitUntilSleeping(1)
    await silent.waitUntilAsked(1)
    let second = Task { try await client.list(source: source, path: "/two") }
    // The second is queued, as the gate itself says: the first's is the only timer, and the second never reached the
    // host. Counting queued time would start the second's timer now and show two sleepers below.
    await client.gate.waitUntilQueued(1, in: .listings)
    clock.advance(by: .seconds(74))
    var asked = await silent.asked
    XCTAssertEqual(asked, ["/one"])
    // Two timers here means the queued second is being timed. Stop rather than wait below for a timer it never starts.
    guard clock.sleeping == 1 else {
      XCTFail("The queued listing's time was counted: \(clock.sleeping) timers")
      first.cancel(); second.cancel(); await client.shutdown()
      return
    }
    clock.advance(by: .seconds(1))
    do { _ = try await first.value; XCTFail("The first outlived its deadline") }
    catch { XCTAssertEqual(error.localizedDescription, Self.timedOut) }
    // Its turn now come after 75 seconds queued, the second has its own full 75 seconds.
    await clock.waitUntilSleeping(1)
    await silent.waitUntilAsked(2)
    asked = await silent.asked
    XCTAssertEqual(asked, ["/one", "/two"])
    clock.advance(by: .seconds(74))
    XCTAssertEqual(clock.sleeping, 1, "Queued time was not counted")
    clock.advance(by: .seconds(1))
    do { _ = try await second.value; XCTFail("The second outlived its deadline") }
    catch { XCTAssertEqual(error.localizedDescription, Self.timedOut) }
    await client.shutdown()
  }

  /// A transfer and RelayBar's catalog have no deadline.
  func testATransferHasNoDeadline() async throws {
    let clock = ManualClock(), silent = Silent(), uploads = CallCounter(), client = client(silent, clock: clock, uploads: uploads)
    let source = source
    let local = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderUpload-\(UUID()).txt")
    let upload = Task { try await client.upload(local, source: source, folder: "/photos", replacing: false) { _ in } }
    await uploads.wait(1)
    // The counter goes up before the double records the call; wait for the record itself.
    await silent.waitUntilAsked(1)
    clock.advance(by: .seconds(86_400))
    XCTAssertEqual(clock.sleeping, 0, "Nothing times the transfer")
    let asked = await silent.asked
    XCTAssertEqual(asked, ["upload"], "and it is still running a day later")
    upload.cancel()
    do { try await upload.value; XCTFail("Expected cancellation") } catch {}
    await client.shutdown()
  }
}

actor CallCounter {
  private(set) var value = 0
  private var waiters: [(Int, CheckedContinuation<Void, Never>)] = []
  func add() {
    value += 1
    for waiter in waiters where waiter.0 <= value { waiter.1.resume() }
    waiters.removeAll { $0.0 <= value }
  }
  func wait(_ count: Int) async {
    if value >= count { return }
    await withCheckedContinuation { waiters.append((count, $0)) }
  }
}
