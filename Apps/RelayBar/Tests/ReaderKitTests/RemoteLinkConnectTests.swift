import Composition
import RemoteHostContracts
import XCTest
@testable import ReaderKit

/// "Connecting…" lasts while the reader's start goes on, however long, and ends: at once when the session arrives,
/// with the unavailable message when everything has settled without one, or at the one fault, a start that stops
/// moving (the third review's T6; the store review's H8). Every wait is on a clock the test moves by hand.
@MainActor
final class RemoteLinkConnectTests: XCTestCase {
  /// Suspends until cancelled, as a start or a feature's load that never returns would.
  private static func never() async {
    let stream = AsyncStream<Void> { _ in }
    for await _ in stream {}
  }

  private func link(_ clock: ManualClock, runtime: FeatureRuntime? = nil) -> ReaderRemoteLink {
    let link = ReaderRemoteLink()
    link.runtime = runtime
    link.connectSleep = { try await clock.sleep(for: $0) }
    return link
  }

  private func assertEndsAsUnavailable(_ link: ReaderRemoteLink, _ clock: ManualClock, once ready: () async -> Void = {},
                                       file: StaticString = #filePath, line: UInt = #line) async throws {
    let connecting = Task { try await link.connect() }
    await ready()
    await clock.waitUntilSleeping(1)
    XCTAssertEqual(link.state, .connecting, file: file, line: line)
    XCTAssertEqual(link.message, "Connecting…", file: file, line: line)
    clock.advance(by: .seconds(19))
    XCTAssertEqual(link.state, .connecting, file: file, line: line)
    clock.advance(by: .seconds(1))
    do {
      try await connecting.value
      XCTFail("connect returned with no session", file: file, line: line)
    } catch {
      XCTAssertEqual((error as? HostError)?.message, ReaderRemoteLink.noSessionMessage, file: file, line: line)
    }
    XCTAssertEqual(link.state, .unavailable(ReaderRemoteLink.noSessionMessage), file: file, line: line)
  }

  /// The reader's start never returns and nothing in it moves.
  func testAStartThatNeverReturnsEndsInTheUnavailableMessage() async throws {
    let clock = ManualClock(), link = link(clock)
    link.ensureStarted = { await Self.never() }
    try await assertEndsAsUnavailable(link, clock)
  }

  /// A feature's load never returns, so the runtime never settles, and nothing else moves.
  func testAFeatureThatNeverLandsEndsInTheUnavailableMessage() async throws {
    struct Stuck: Feature {
      @MainActor func run(_ context: FeatureContext) async throws { await RemoteLinkConnectTests.never() }
    }
    let runtime = FeatureRuntime(), clock = ManualClock(), link = link(clock, runtime: runtime)
    try runtime.set { FeatureNode("stuck") { Stuck() } }
    try await assertEndsAsUnavailable(link, clock, once: {
      try? await waitUntil(seconds: 60, failing: "the stuck feature did not begin") { runtime.status("stuck")?.phase == .loading }
    })
    try runtime.set([])
  }

  /// A start that fails still ends at once with its own error, as before.
  func testAStartThatFailsEndsWithItsError() async throws {
    let link = link(ManualClock())
    link.ensureStarted = { throw HostError("Fixture start failed.") }
    do { try await link.connect(); XCTFail("connect returned") }
    catch { XCTAssertEqual((error as? HostError)?.message, "Fixture start failed.") }
    XCTAssertEqual(link.state, .idle)
  }

  // MARK: A slow start

  /// A feature that lands when the test opens its gate, offering RelayBar's six contracts if it is the session's side.
  private struct Gated: Feature {
    @Constant var gate: ListingGate
    @MainActor func run(_ context: FeatureContext) async throws { await gate.wait() }
  }
  private struct GatedOffer: Feature {
    @Constant var gate: ListingGate
    @Offer(RemoteHostServices.Catalog.self) var catalog
    @Offer(RemoteHostServices.Browsing.self) var browsing
    @Offer(RemoteHostServices.MediaPreview.self) var previews
    @Offer(RemoteHostServices.AssetMutation.self) var mutations
    @Offer(RemoteHostServices.Transfer.self) var transfers
    @Offer(RemoteHostServices.Review.self) var review
    @MainActor func run(_ context: FeatureContext) async throws {
      await gate.wait()
      let host = RemoteHost.doubles()
      catalog.set(host.catalog); browsing.set(host.browsing); previews.set(host.previews)
      mutations.set(host.mutations); transfers.set(host.transfers); review.set(host.review)
    }
  }

  /// The review's case: a start slower than the old 20 seconds, its features landing one after another, is never
  /// shown as a failure; the views say "Connecting…" until the session arrives.
  func testASlowStartKeepsConnectingUntilTheSessionArrives() async throws {
    let runtime = FeatureRuntime(), clock = ManualClock(), link = link(clock, runtime: runtime)
    let first = ListingGate(), offer = ListingGate()
    try runtime.set {
      FeatureNode("first") { Gated(gate: first) }
      FeatureNode("host.session") { GatedOffer(gate: offer) }
      FeatureNode("relay.link") { RemoteSessionFeature(link: link, kinds: BuiltInKinds.catalog) }
    }
    var states: [ReaderRemoteLink.State] = []
    let watch = link.$state.sink { states.append($0) }
    defer { watch.cancel() }
    let connecting = Task { try await link.connect() }
    await first.arrived(); await offer.arrived()
    await clock.waitUntilSleeping(1)
    clock.advance(by: .seconds(15))
    await first.open()
    try await waitUntil(seconds: 60, failing: "the first feature did not land") { runtime.status("first")?.phase == .active }
    await clock.waitUntilSleeping(1)
    clock.advance(by: .seconds(15))
    XCTAssertEqual(link.state, .connecting, "30 seconds in, the start is still going on")
    await offer.open()
    try await connecting.value
    XCTAssertTrue(link.isConnected)
    XCTAssertFalse(states.contains { if case .unavailable = $0 { true } else { false } }, "never shown as unavailable")
    try runtime.set([])
    await runtime.settled()
  }

  /// A session that has arrived is never failed by another feature of the start that is still loading: once nothing
  /// moves for the limit, the wait ends with the session.
  func testAnotherFeatureStillLoadingNeverFailsASessionThatArrived() async throws {
    let runtime = FeatureRuntime(), clock = ManualClock(), link = link(clock, runtime: runtime)
    let slow = ListingGate(), offer = ListingGate()
    await offer.open()
    try runtime.set {
      FeatureNode("slow") { Gated(gate: slow) }
      FeatureNode("host.session") { GatedOffer(gate: offer) }
      FeatureNode("relay.link") { RemoteSessionFeature(link: link, kinds: BuiltInKinds.catalog) }
    }
    let connecting = Task { try await link.connect() }
    try await waitUntil(seconds: 60, failing: "the session did not arrive") { link.isConnected }
    await clock.waitUntilSleeping(1)
    clock.advance(by: .seconds(20))
    try await connecting.value
    XCTAssertTrue(link.isConnected)
    XCTAssertEqual(runtime.status("slow")?.phase, .loading)
    await slow.open()
    try runtime.set([])
    await runtime.settled()
  }

  // MARK: A late arrival

  /// The review's case: the window said "Remote folders are unavailable." because RelayBar offered no session; when one
  /// arrives, the folders load by themselves, with no Retry.
  func testASessionArrivingAfterTheUnavailableMessageLoadsTheFoldersWithoutRetry() async throws {
    let source = HostSource(id: String(repeating: "e", count: 64), name: "Late host")
    let location = HostLocation(id: UUID(), source: source, path: "/docs")
    let offer = HostOffer(RemoteHost.doubles(catalog: CatalogDouble(catalog: { .fixture([source], locations: [location]) })))
    let composition = ReaderComposition(offer: offer)
    offer.withdraw()
    let store = LibraryStore(defaults: UserDefaults(suiteName: "LateSession.\(UUID())")!, previews: composition)
    addTeardownBlock { await store.shutdown() }
    await store.refreshRemoteLocations()
    XCTAssertEqual(store.remoteCatalogError, ReaderRemoteLink.noSessionMessage)
    XCTAssertEqual(store.remoteLocations, [])
    offer.restore()
    try await waitUntil(seconds: 60, failing: "the folders did not load when the session arrived") {
      store.remoteCatalogError == nil && store.remoteLocations == [location]
    }
  }
}
