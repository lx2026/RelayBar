import Composition
import CompositionFixtures
import CompositionUI
import Foundation
import XCTest

private enum Read: ServiceKey { typealias Value = Int }
private enum Hidden: ServiceKey { typealias Value = Int }
private enum Unread: ServiceKey { typealias Value = Int }
private enum Rows: ContributionKey { typealias Entry = String }

private let offering = PluginDescriptor(id: "offering", title: "Offering", summary: "Offers three things.", symbol: "leaf",
                                        isOnByDefault: true, group: PluginHeading(title: "Test", position: 100), position: 10)

private struct Offers: Feature {
    @Offer(Read.self) var read
    @Offer(Hidden.self) var hidden
    @Offer(Unread.self) var unread
    @Contribute(Rows.self) var rows
    @MainActor func run(_ context: FeatureContext) async throws {
        read.set(1); hidden.set(2); unread.set(3)
        try rows.add("row", id: "row")
    }
}

/// The shared check asks the runtime who resolved what: an offer read by code outside the features where it can be seen
/// counts as read; one asked for in a realm that cannot see it, or never asked for, does not.
@MainActor
final class OfferReadersTests: XCTestCase {
    func testAnOfferCountsAsReadOnlyWhereCodeResolvedItFromItsProvider() async throws {
        let runtime = FeatureRuntime()
        try runtime.set {
            FeatureNode.realm("place", isolating: [Read.self, Hidden.self, Unread.self, Rows.self]) {
                FeatureNode.plugin(offering, enabled: true) { FeatureNode("offers") { Offers() } }
            }
        }
        await runtime.settled()
        let composer = PluginComposer(runtime: runtime, isEnabled: { _ in true }, setEnabled: { _, _ in })
        let offers = OfferReaders.offers(composer)
        XCTAssertEqual(Set(offers.map(\.service)), ["Read", "Hidden", "Unread", "Rows"])
        XCTAssertEqual(Set(OfferReaders.unread(offers, runtime: runtime, appModules: Self.shipped).map(\.service)), ["Read", "Hidden", "Unread", "Rows"],
                       "nothing has read anything yet")

        // A screen of the app (code in another module than this test's) reads `Read` and `Rows` in the realm that
        // offers them, and asks for `Hidden` outside it.
        XCTAssertEqual(runtime.port(Read.self, realm: "place", file: Self.app).value, 1)
        XCTAssertEqual(runtime.contributions(Rows.self, realm: "place", file: Self.app).all.map(\.value), ["row"])
        XCTAssertNil(runtime.service(Hidden.self, file: Self.app))
        XCTAssertEqual(Set(OfferReaders.unread(OfferReaders.offers(composer), runtime: runtime, appModules: Self.shipped).map(\.service)), ["Hidden", "Unread"])
        XCTAssertTrue(runtime.outsideReads.contains(.init(provider: "place/offers", service: "Read")))
        await runtime.shutdown()
    }

    /// Where the app's own code is, for reads these tests make on its behalf: a module the app ships.
    static let app = "SampleApp/Screen.swift"
    /// The modules the sample app ships.
    static let shipped: Set<String> = ["SampleApp"]

    /// An offer read only by the test, its fixture, a helper or a gallery the app does not ship is reported unread:
    /// only code in a module the app ships counts. A read the app made before the test's own, as a port resolved at
    /// launch, still counts.
    func testAnOfferReadOnlyByTheFixtureIsReportedUnread() async throws {
        let runtime = FeatureRuntime()
        // The app resolves `Read` once, as it launches, before the tree is set.
        let launched = runtime.port(Read.self, realm: "place", file: Self.app)
        try runtime.set {
            FeatureNode.realm("place", isolating: [Read.self, Hidden.self, Unread.self, Rows.self]) {
                FeatureNode.plugin(offering, enabled: true) { FeatureNode("offers") { Offers() } }
            }
        }
        await runtime.settled()
        XCTAssertEqual(launched.value, 1)
        let composer = PluginComposer(runtime: runtime, isEnabled: { _ in true }, setEnabled: { _, _ in })
        // The test waits on `Hidden` and reads `Rows`, as a helper that waits for a place to load would.
        _ = runtime.port(Hidden.self, realm: "place")
        _ = runtime.contributions(Rows.self, realm: "place")
        // A gallery that draws the app's screens from fixtures reads `Unread`; it is not what the app ships.
        _ = runtime.service(Unread.self, realm: "place", file: "SampleGallery/Boards.swift")
        XCTAssertEqual(Set(OfferReaders.unread(OfferReaders.offers(composer), runtime: runtime, appModules: Self.shipped).map(\.service)), ["Hidden", "Unread", "Rows"])
        // The app's own code asks for `Rows` where a person opens it: that read counts.
        _ = runtime.contributions(Rows.self, realm: "place", file: Self.app)
        XCTAssertEqual(Set(OfferReaders.unread(OfferReaders.offers(composer), runtime: runtime, appModules: Self.shipped).map(\.service)), ["Hidden", "Unread"])
        await runtime.shutdown()
    }
}
