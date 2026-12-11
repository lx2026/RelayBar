import PreviewSupport
import AppKit
import Composition
import CompositionFixtures
@testable import CompositionUI
import ReaderCore
@testable import ReaderKit
import SwiftUI
import XCTest
@testable import RelayBar

/// Plugins defined only in this test target, mounted through RelayBar's reader plugins input. No production file or
/// screen names them.
enum ScreenTestPlugins {
    static let heading = PluginHeading(title: "Tests", position: 100)
    static let field = "screen-test-field"

    /// Runs a feature in each place the reader runs, giving one typing field there.
    static let sample = PluginDescriptor(id: "screen-test-sample", title: "Sample Switch",
                                         summary: "A plugin only the tests define.", symbol: "testtube.2",
                                         isOnByDefault: true, group: heading, position: 10)
    /// Adds an extension to the image kind, which stays in effect, while its own feature fails to start.
    static let failing = PluginDescriptor(id: "screen-test-failing", title: "Failing Sample",
                                          summary: "Its feature cannot start.", symbol: "testtube.2",
                                          isOnByDefault: true, group: heading, position: 30)
    static let reason = "The sample feature could not start."
    /// Runs on this Mac and fails in the remote place: its nodes' states differ between places.
    static let split = PluginDescriptor(id: "screen-test-split", title: "Split Sample",
                                        summary: "Runs here and fails on the remote side.", symbol: "testtube.2",
                                        isOnByDefault: true, group: heading, position: 40)
    static let failingExtension = ReaderExtension(
        id: "screen-test-failing", additions: [KindAddition(id: "screen-test-addition", kind: "image", extensions: ["scrtst"])])

    static let plugins: [Plugin] = [
        Plugin(describedBy: sample, nodes: [.at(ReaderSite.self) { place in
            [FeatureNode("screen-test.field") { Field(id: place == .localRoot ? field : "\(field) \(place)") }]
        }]),
        Plugin(describedBy: failing, declares: failingExtension.declarations(), parts: [failingExtension],
               nodes: [.at(ReaderSite.self) { place in
                   place == .localRoot ? [FeatureNode("screen-test.failing") { Failing() }] : []
               }]),
        Plugin(describedBy: split, nodes: [.at(ReaderSite.self) { place in
            [place == .localRoot ? FeatureNode("screen-test.split") { Field(id: "screen-test-split") }
                                 : FeatureNode("screen-test.split") { Failing() }]
        }]),
    ]

    enum Offers: ContributionKey {
        typealias Entry = String
    }

    struct Field: Feature {
        let id: String
        @Contribute(Offers.self) var offers
        @MainActor func run(_ context: FeatureContext) async throws {
            try offers.add(id, id: id)
        }
    }

    struct Failing: Feature {
        @MainActor func run(_ context: FeatureContext) async throws { throw CompositionError(ScreenTestPlugins.reason) }
    }
}

/// The Plugins window as a person sees it: drawn off screen from the app's own composer, with what it drew compared
/// with what the runtime reports, and the reader's plugins listed and switched from the reader's own tree function.
@MainActor
final class PluginsScreenDrawTests: XCTestCase {
    private func fixture(_ extra: [Plugin] = ScreenTestPlugins.plugins) throws -> HostFixture {
        let fixture = try HostFixture(showsWindows: false, plugins: RelayBarComposition.plugins + extra)
        addTeardownBlock { await fixture.close() }
        return fixture
    }

    private func rows(_ composer: PluginComposer) -> [String: PluginRow] {
        let groups = composer.rows(hostRealms: nil, realmTitle: { String($0.split(separator: "/").last ?? Substring($0)) })
        XCTAssertEqual(groups.map(\.title), composer.groups.map(\.title))
        XCTAssertEqual(groups.flatMap(\.rows).map(\.id), composer.plugins.map(\.id))
        return Dictionary(uniqueKeysWithValues: groups.flatMap(\.rows).map { ($0.id, $0) })
    }

    /// P11: the window's rows give each plugin's status, Retry and what is still in effect as its report gives it, the
    /// test-only plugins included.
    func testTheWindowsRowsGiveTheStatusesTheRuntimeReports() async throws {
        let app = try fixture().app
        await app.start()
        await app.startReaderClosed()
        await app.runtime.settled()
        let composer = app.makePluginComposer()
        let rows = rows(composer)

        // Each state: running, failed with Retry and what is still in effect, off.
        XCTAssertEqual(rows[ScreenTestPlugins.sample.id]?.status?.kind, .running)
        XCTAssertEqual(rows[ScreenTestPlugins.sample.id]?.status?.text, "Running")
        let failed = try XCTUnwrap(rows[ScreenTestPlugins.failing.id]?.status)
        XCTAssertEqual(failed.kind, .failed)
        XCTAssertEqual(failed.text, "Failed · " + ScreenTestPlugins.reason, "one place only: no place named")
        XCTAssertEqual(failed.retry, "reader/screen-test.failing")
        XCTAssertEqual(failed.stillInEffect, "Still in effect: Adds file types .scrtst", "the extension, never the id")
        // V4: running here and failing on the remote side, the place of the failure is named.
        let split = try XCTUnwrap(rows[ScreenTestPlugins.split.id]?.status)
        XCTAssertEqual(split.text, "Failed on remote · " + ScreenTestPlugins.reason)
        XCTAssertEqual(split.retry, "reader/remote/screen-test.split")
        XCTAssertEqual(rows[PreviewPlugins.websiteLabels.id]?.status?.kind, .off, "Website Labels is off by default")

        // Switching the test-only plugin off gives its row Off.
        try await app.setPlugin(ScreenTestPlugins.sample, enabled: false)
        await app.runtime.settled()
        XCTAssertEqual(self.rows(app.makePluginComposer())[ScreenTestPlugins.sample.id]?.status?.kind, .off)
    }

    /// P9: a plugin added only through the reader plugins input can be switched and saved before the reader mounts,
    /// and the reader honours the choice when it mounts.
    func testAPluginOnlyTheReaderInputAddsCanBeSwitchedBeforeTheReaderMounts() async throws {
        let app = try fixture().app
        await app.start()
        XCTAssertNil(app.reader)
        XCTAssertTrue(app.makePluginComposer().plugins.contains(ScreenTestPlugins.sample))
        try await app.setPlugin(ScreenTestPlugins.sample, enabled: false)
        XCTAssertFalse(app.preferences.value.plugins.isEnabled(ScreenTestPlugins.sample))
        await app.startReaderClosed()
        await app.runtime.settled()
        XCTAssertEqual(app.runtime.placements.filter { $0.plugin == ScreenTestPlugins.sample }.map(\.isEnabled), [false, false])
        XCTAssertTrue(app.runtime.graph.nodes.filter { $0.plugin == ScreenTestPlugins.sample.id }.isEmpty)
        try await app.setPlugin(ScreenTestPlugins.sample, enabled: true)
        await app.runtime.settled()
        XCTAssertEqual(app.runtime.graph.nodes.filter { $0.plugin == ScreenTestPlugins.sample.id }.map(\.id),
                       ["reader/screen-test.field", "reader/remote/screen-test.field"])
        // A plugin no tree places is still refused.
        let stranger = PluginDescriptor(id: "screen-test-stranger", title: "Stranger", summary: "", symbol: "testtube.2",
                                        isOnByDefault: true, group: ScreenTestPlugins.heading, position: 90)
        do { try await app.setPlugin(stranger, enabled: false); XCTFail("an unlisted plugin was saved") } catch {}
    }

    /// P13: the plugin page's sheet closes on Escape, the cancel action, as a key equivalent reaches it from the
    /// window; drawn off screen, with no key window and no real key press.
    func testThePluginSheetClosesOnEscape() async throws {
        let app = try fixture().app
        await app.start()
        var closed = false
        let sheet = PluginSheet(composer: app.makePluginComposer(), plugin: ReaderPlugins.comments, realmTitle: { $0 },
                                nativeSwitch: true) { closed = true }
        let window = QuietWindow(size: NSSize(width: 460, height: 500))
        let host = NSHostingView(rootView: sheet)
        window.contentView = host
        host.frame = NSRect(x: 0, y: 0, width: 460, height: 500)
        host.layoutSubtreeIfNeeded()
        host.display()
        // The sheet asks for no more height than the window's smallest content area gives it.
        XCTAssertLessThanOrEqual(host.fittingSize.height, 540 - 28)
        let escape = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        XCTAssertTrue(window.performKeyEquivalent(with: escape))
        XCTAssertTrue(closed)
        window.contentView = nil
    }
}
