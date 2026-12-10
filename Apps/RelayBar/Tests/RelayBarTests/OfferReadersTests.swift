import Composition
import CompositionFixtures
import CompositionUI
import Foundation
@testable import ReaderKit
import RemoteHostContracts
import XCTest
@testable import RelayBar

/// Every offer the Plugins window lists for any plugin has a reader, with every plugin on and the reader running: a
/// feature that needs or collects it, or code outside the features that resolved it from its provider through the
/// runtime (`OfferReaders`, the check both apps share).
@MainActor
final class OfferReadersTests: XCTestCase {
    func testEveryOfferAPluginIsListedWithHasAReader() async throws {
        let fixture = try HostFixture(showsWindows: false)
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        for plugin in RelayBarComposition.plugins.descriptors { try await fixture.app.setPlugin(plugin, enabled: true) }
        await fixture.app.startReaderClosed()
        await fixture.app.runtime.settled()
        let reader = try XCTUnwrap(fixture.app.reader)
        // The comment stores are read when a document is put up for comments, local or remote: the reader's comments
        // controller, which the document screen drives, asks for each.
        let remote = RemoteReviewLibrary(id: UUID(), source: HostSource(id: String(repeating: "c", count: 64), name: "Offer check"), path: "/notes")
        for target in [DocumentComments.Target(root: FileManager.default.temporaryDirectory, rootID: nil, path: "a.md"),
                       DocumentComments.Target(library: remote, path: "a.md", modified: nil)] {
            reader.composition.comments.setTarget(target)
            XCTAssertTrue(reader.composition.comments.isEnabled)
        }
        reader.composition.comments.setTarget(nil)
        let composer = fixture.app.makePluginComposer()
        let offers = OfferReaders.offers(composer)
        XCTAssertFalse(offers.isEmpty)
        XCTAssertEqual(OfferReaders.unread(offers, runtime: fixture.app.runtime, appModules: shippedModules), [])
    }
}

/// The modules RelayBar ships: its app target and the libraries it links. Only their reads count as the app's
/// (`PackageTargetTests` holds the list to the package).
let shippedModules: Set<String> = ["RelayBar", "ReaderKit", "ReaderViews", "RemoteHostContracts"]
