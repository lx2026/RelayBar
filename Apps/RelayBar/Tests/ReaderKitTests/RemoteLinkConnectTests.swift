import Composition
import RemoteHostContracts
import XCTest
@testable import ReaderKit

/// "Connecting…" lasts while the reader's start goes on, however long, and ends in one of three ways: once the session
/// has arrived and what uses it has landed; with the start's own error; or with the unavailable message once the start
/// has come to rest with no session (the second store review's N3). No clock of the reader's ends a start: each load is
/// bounded by itself, and the one fault the wait ends itself is a feature that keeps loading again. Where a test needs
/// time to pass, a feature waits on a clock the test moves by hand.
@MainActor
final class RemoteLinkConnectTests: XCTestCase {
  /// Suspends until cancelled, as a load that never returns would.
  static func never() async {
    let stream = AsyncStream<Void> { _ in }
    for await _ in stream {}
  }

  private func link(runtime: FeatureRuntime? = nil) -> ReaderRemoteLink {
    let link = ReaderRemoteLink()
    link.runtime = runtime
    return link
  }

  private func isUnavailable(_ state: ReaderRemoteLink.State) -> Bool { if case .unavailable = state { true } else { false } }

  /// Waits for a wait for the session to end, failing the test rather than hanging if it never does.
  private func ended(_ connecting: Task<Void, Error>, file: StaticString = #filePath, line: UInt = #line) async throws {
    var done = false
    Task { _ = try? await connecting.value; done = true }
    try await waitUntil(seconds: 60, failing: "connect never returned", file: file, line: line) { done }
    try await connecting.value
  }

  /// A start that fails ends at once with its own error.
  func testAStartThatFailsEndsWithItsError() async throws {
    let link = link()
    link.ensureStarted = { throw HostError("Fixture start failed.") }
    do { try await link.connect(); XCTFail("connect returned") }
    catch { XCTAssertEqual((error as? HostError)?.message, "Fixture start failed.") }
    XCTAssertEqual(link.state, .idle)
  }

  /// A start that comes to rest with no session ends with the unavailable message.
  func testAStartThatRestsWithNoSessionEndsInTheUnavailableMessage() async throws {
    let runtime = FeatureRuntime(), link = link(runtime: runtime)
    do { try await ended(Task { try await link.connect() }); XCTFail("connect returned with no session") }
    catch { XCTAssertEqual((error as? HostError)?.message, ReaderRemoteLink.noSessionMessage) }
    XCTAssertEqual(link.state, .unavailable(ReaderRemoteLink.noSessionMessage))
  }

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

  /// RelayBar's side, whose load takes a minute of its own time before it offers the six contracts, as a slow first
  /// step of the start would.
  private struct MinuteOffer: Feature {
    @Constant var clock: ManualClock
    @Offer(RemoteHostServices.Catalog.self) var catalog
    @Offer(RemoteHostServices.Browsing.self) var browsing
    @Offer(RemoteHostServices.MediaPreview.self) var previews
    @Offer(RemoteHostServices.AssetMutation.self) var mutations
    @Offer(RemoteHostServices.Transfer.self) var transfers
    @Offer(RemoteHostServices.Review.self) var review
    @MainActor func run(_ context: FeatureContext) async throws {
      try await clock.sleep(for: .seconds(60))
      let host = RemoteHost.doubles()
      catalog.set(host.catalog); browsing.set(host.browsing); previews.set(host.previews)
      mutations.set(host.mutations); transfers.set(host.transfers); review.set(host.review)
    }
  }

  /// The ruling's case: one load of 60 seconds, far past the old 20-second count, stays "Connecting…" the whole time
  /// and is never shown as unavailable; once it lands, the session arrives and the wait ends connected.
  func testOneLoadOfSixtySecondsStaysConnectingThenLoads() async throws {
    let runtime = FeatureRuntime(), clock = ManualClock(), link = link(runtime: runtime)
    try runtime.set {
      FeatureNode("host.session") { MinuteOffer(clock: clock) }
      FeatureNode("relay.link") { RemoteSessionFeature(link: link, kinds: BuiltInKinds.catalog) }
    }
    var states: [ReaderRemoteLink.State] = []
    let watch = link.$state.sink { states.append($0) }
    defer { watch.cancel() }
    let connecting = Task { try await link.connect() }
    await clock.waitUntilSleeping(1)
    clock.advance(by: .seconds(59))
    XCTAssertEqual(runtime.status("host.session")?.phase, .loading)
    XCTAssertEqual(link.state, .connecting, "59 seconds in, still connecting")
    clock.advance(by: .seconds(1))
    try await ended(connecting)
    XCTAssertTrue(link.isConnected)
    XCTAssertFalse(states.contains(where: isUnavailable), "never shown as unavailable")
    try runtime.set([])
    await runtime.settled()
  }

  /// Features landing one after another, with the session last: "Connecting…" until the session arrives.
  func testASlowStartKeepsConnectingUntilTheSessionArrives() async throws {
    let runtime = FeatureRuntime(), link = link(runtime: runtime)
    let first = ListingGate(), offer = ListingGate()
    try runtime.set {
      FeatureNode("first") { Gated(gate: first) }
      FeatureNode("host.session") { GatedOffer(gate: offer) }
      FeatureNode("relay.link") { RemoteSessionFeature(link: link, kinds: BuiltInKinds.catalog) }
    }
    let connecting = Task { try await link.connect() }
    await first.arrived(); await offer.arrived()
    await first.open()
    try await waitUntil(seconds: 60, failing: "the first feature did not land") { runtime.status("first")?.phase == .active }
    XCTAssertEqual(link.state, .connecting)
    await offer.open()
    try await ended(connecting)
    XCTAssertTrue(link.isConnected)
    try runtime.set([])
    await runtime.settled()
  }

  /// A feature that never lands, unrelated to the session, neither fails the start nor holds the wait once the session
  /// and what uses it have landed.
  func testAnotherFeatureStillLoadingNeverHoldsASessionThatArrived() async throws {
    struct Stuck: Feature {
      @MainActor func run(_ context: FeatureContext) async throws { await RemoteLinkConnectTests.never() }
    }
    let runtime = FeatureRuntime(), link = link(runtime: runtime)
    let offer = ListingGate()
    await offer.open()
    try runtime.set {
      FeatureNode("stuck") { Stuck() }
      FeatureNode("host.session") { GatedOffer(gate: offer) }
      FeatureNode("relay.link") { RemoteSessionFeature(link: link, kinds: BuiltInKinds.catalog) }
    }
    try await ended(Task { try await link.connect() })
    XCTAssertTrue(link.isConnected)
    XCTAssertEqual(runtime.status("stuck")?.phase, .loading)
    try runtime.set([])
    await runtime.settled()
  }

  /// A feature that keeps loading again never lets the start come to rest: after a bounded number of loads the start
  /// counts as failed and the views say remote folders are unavailable, while the feature is still loading.
  func testAFeatureThatKeepsLoadingAgainEndsAfterBoundedTries() async throws {
    // A plain value, unlike a `@Constant`, is part of what the runtime compares: a new round loads the feature again.
    struct Again: Feature {
      var round: Int
      @Constant var clock: ManualClock
      @MainActor func run(_ context: FeatureContext) async throws { try await clock.sleep(for: .seconds(3600)) }
    }
    let runtime = FeatureRuntime(), clock = ManualClock(), link = link(runtime: runtime)
    try runtime.set { FeatureNode("again") { Again(round: 0, clock: clock) } }
    let connecting = Task { try await link.connect() }
    var generation: UInt64 = 0
    for round in 1...link.connectRestarts {
      try await waitUntil(seconds: 60, failing: "load \(round) did not begin") {
        runtime.status("again").map { $0.phase == .loading && $0.generation > generation } ?? false
      }
      generation = runtime.status("again")?.generation ?? generation
      XCTAssertEqual(link.state, .connecting, "after \(round) loads the start is still going on")
      try runtime.set { FeatureNode("again") { Again(round: round, clock: clock) } }
    }
    try await waitUntil(seconds: 60, failing: "the start never ended") { self.isUnavailable(link.state) }
    XCTAssertEqual(runtime.status("again")?.phase, .loading, "it ended while the feature was still loading")
    do { try await connecting.value; XCTFail("connect returned with no session") }
    catch { XCTAssertEqual((error as? HostError)?.message, ReaderRemoteLink.noSessionMessage) }
    XCTAssertEqual(link.state, .unavailable(ReaderRemoteLink.noSessionMessage))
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

  /// Two windows over one reader, both asking for a host's folder while RelayBar offers no session: one with no library
  /// on show, one whose library on that host is on show and was asked to show it again. Each says remote folders are
  /// unavailable; when the session arrives, each opens what it asked for, with no Retry.
  func testALateSessionOpensWhatEachOfTwoWindowsAskedFor() async throws {
    let source = HostSource(id: String(repeating: "f", count: 64), name: "Late host")
    let location = HostLocation(id: UUID(), source: source, path: "/docs")
    let entry = HostEntry(name: "a.md", path: "/docs/a.md", directory: false, size: 3, modified: "1")
    let offer = HostOffer(RemoteHost.doubles(catalog: CatalogDouble(catalog: { .fixture([source], locations: [location]) }),
                                             browsing: .listing([entry])))
    let composition = ReaderComposition(offer: offer)
    let first = LibraryStore(defaults: UserDefaults(suiteName: "LateFirst.\(UUID())")!, previews: composition)
    let second = LibraryStore(defaults: UserDefaults(suiteName: "LateSecond.\(UUID())")!, previews: composition)
    addTeardownBlock { await first.shutdown(); await second.shutdown() }
    await second.openRemote(source, path: "/docs")
    XCTAssertEqual(second.photos.map(\.name), ["a.md"])
    offer.withdraw()
    await first.openRemote(source, path: "/docs")
    await second.openRemote(source, path: "/docs")
    XCTAssertEqual(first.remoteError, ReaderRemoteLink.noSessionMessage)
    XCTAssertEqual(second.remoteError, ReaderRemoteLink.noSessionMessage)
    XCTAssertFalse(first.isRemote)
    offer.restore()
    try await waitUntil(seconds: 60, failing: "the windows did not open their folders when the session arrived") {
      first.remoteError == nil && second.remoteError == nil && first.isRemote
        && first.photos.map(\.name) == ["a.md"] && second.photos.map(\.name) == ["a.md"]
    }
  }
}
