import Composition
import CompositionFixtures
import CompositionUI
import Foundation
import XCTest
@testable import RelayBar

/// Every offer the Plugins window lists for any plugin has a reader in production, with every plugin on and the reader
/// mounted with its host's realm: a feature that needs or collects it, or code that reads it through the runtime.
@MainActor
final class OfferReadersTests: XCTestCase {
    func testEveryOfferAPluginIsListedWithHasAReader() async throws {
        let fixture = try HostFixture(showsWindows: false)
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        for plugin in RelayBarComposition.plugins.descriptors { try await fixture.app.setPlugin(plugin, enabled: true) }
        await fixture.app.startReaderClosed()
        await fixture.app.runtime.settled()
        let composer = fixture.app.makePluginComposer()
        let offers = composer.plugins.flatMap { plugin in
            composer.report(of: plugin).offers.map {
                OfferReaders.Offer(plugin: plugin.title, service: $0.service, readers: $0.readers)
            }
        }
        XCTAssertFalse(offers.isEmpty)
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let roots = ["Apps/RelayBar/Sources", "Packages/AppComposition/Sources"].map(repository.appendingPathComponent)
        XCTAssertEqual(try OfferReaders.unread(offers, sources: roots), [])
        // An offer nothing reads, such as More Image Formats' former one, is caught.
        let unread = OfferReaders.Offer(plugin: "More Image Formats", service: "MoreImageFormats", readers: 0)
        XCTAssertEqual(try OfferReaders.unread([unread], sources: roots), [unread])
    }
}
