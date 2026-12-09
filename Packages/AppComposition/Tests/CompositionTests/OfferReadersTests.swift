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
        XCTAssertEqual(Set(OfferReaders.unread(offers, runtime: runtime).map(\.service)), ["Read", "Hidden", "Unread", "Rows"],
                       "nothing has read anything yet")

        // A screen reads `Read` and `Rows` in the realm that offers them, and asks for `Hidden` outside it.
        XCTAssertEqual(runtime.port(Read.self, realm: "place").value, 1)
        XCTAssertEqual(runtime.contributions(Rows.self, realm: "place").all.map(\.value), ["row"])
        XCTAssertNil(runtime.service(Hidden.self))
        XCTAssertEqual(Set(OfferReaders.unread(in: composer, runtime: runtime).map(\.service)), ["Hidden", "Unread"])
        XCTAssertTrue(runtime.outsideReads.contains(.init(provider: "place/offers", service: "Read")))
        await runtime.shutdown()
    }
}
