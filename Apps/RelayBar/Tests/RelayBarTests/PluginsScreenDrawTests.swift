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
    /// Gives the sample's field again at this Mac's root: its entry is refused, the sample's comes first.
    static let rival = PluginDescriptor(id: "screen-test-rival", title: "Rival Field",
                                        summary: "Gives a field another plugin already gives.", symbol: "testtube.2",
                                        isOnByDefault: true, group: heading, position: 20)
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
        Plugin(describedBy: rival, nodes: [.at(ReaderSite.self) { place in
            place == .localRoot ? [FeatureNode("screen-test.rival") { Field(id: field) }] : []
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

    struct Field: Feature {
        let id: String
        @Contribute(ReaderKeys.TypingFields.self) var fields
        @MainActor func run(_ context: FeatureContext) async throws {
            try fields.add(TypingFieldEntry(TypingField(identifier: id, leavesOn: [])))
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

    /// Draws the window's layout off screen, as the window hosts it, and returns what it drew.
    private func draw(_ composer: PluginComposer, selection: String? = nil) -> PluginsDrawing {
        let drawing = PluginsDrawing()
        composer.selection = selection
        let host = NSHostingView(rootView: PluginsWorkspace(composer: composer, layout: .window)
            .environment(\.pluginsDrawing, drawing))
        let window = QuietWindow(size: NSSize(width: 1180, height: 720))
        window.contentView = host
        host.frame = NSRect(x: 0, y: 0, width: 1180, height: 720)
        host.layoutSubtreeIfNeeded()
        host.display()
        window.contentView = nil
        return drawing
    }

    /// The row a plugin's report gives: the screen's rows must equal these, for every plugin.
    private func expectedStatus(_ composer: PluginComposer, _ plugin: PluginDescriptor)
        -> (kind: PluginRowStatus.Kind, text: String, node: PluginReport.NodeState?)? {
        let report = composer.report(of: plugin)
        let nodes = report.places.flatMap(\.nodes)
        let chosen = nodes.first { $0.state == .failed || $0.state == .refused } ?? nodes.first { $0.state == .stuck }
            ?? (nodes.contains { $0.state == .running } ? nil : nodes.first { $0.state == .waiting })
            ?? nodes.first { $0.state == .running } ?? nodes.first
        guard let node = chosen else { return composer.isEnabled(plugin) ? nil : (.off, "Off", nil) }
        // RelayBar keeps no host: its words name a place only where the plugin's places differ in state.
        let places = report.places.filter { !$0.nodes.isEmpty }
        let differ = places.count > 1 && Set(places.flatMap(\.nodes).map(\.state)).count > 1
        let realm = places.first { $0.nodes.contains(node) }?.realm
        let place = differ ? realm.map { " on " + ($0.split(separator: "/").last.map(String.init) ?? $0) } ?? " app-wide" : ""
        return (node.state.rowKind, [node.word + place, node.reason].compactMap { $0 }.joined(separator: " · "), node)
    }

    private func assertDrawn(_ drawing: PluginsDrawing, equalsReportOf composer: PluginComposer,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(drawing.groups.map(\.title), composer.groups.map(\.title), file: file, line: line)
        XCTAssertEqual(drawing.groups.flatMap(\.rows).map(\.id), composer.plugins.map(\.id), file: file, line: line)
        // Every plugin the runtime or the trees place is drawn, each once, in the declared order.
        var seen = Set<String>()
        let placed = (composer.declaredPlacements + composer.graph.placements).map(\.plugin).filter { seen.insert($0.id).inserted }
        XCTAssertEqual(Set(drawing.groups.flatMap(\.rows).map(\.id)), Set(placed.map(\.id)), file: file, line: line)
        XCTAssertEqual(drawing.groups.flatMap(\.rows).map(\.plugin),
                       placed.sorted(by: PluginComposer.declaredOrder), file: file, line: line)
        for row in drawing.groups.flatMap(\.rows) {
            let expected = expectedStatus(composer, row.plugin)
            XCTAssertEqual(row.status?.kind, expected?.kind, row.id, file: file, line: line)
            XCTAssertEqual(row.status?.text, expected?.text, row.id, file: file, line: line)
            let report = composer.report(of: row.plugin)
            // Retry only where pressing it can change the outcome: a failure, never a refusal.
            XCTAssertEqual(row.status?.retry, expected?.node?.state == .failed ? expected?.node?.id : nil,
                           row.id, file: file, line: line)
            XCTAssertEqual(row.status?.stillInEffect, expected?.node?.isFailing == true ? report.stillInEffect : nil,
                           row.id, file: file, line: line)
            // No id, key or node path in a row's words.
            for words in [row.status?.text, row.status?.stillInEffect, row.status?.notWorking].compactMap({ $0 }) {
                XCTAssertFalse(words.contains("/") || words.contains("  ") || words.contains("TypingFields"),
                               "\(row.id): \(words)", file: file, line: line)
            }
            XCTAssertEqual(row.isOn, composer.isEnabled(row.plugin), row.id, file: file, line: line)
        }
    }

    /// P11: the window drawn off screen lists exactly the plugins the runtime reports, under their groups, in the
    /// declared order, with each status, Retry and what is still in effect as each plugin's report gives it, and the
    /// inspector lists the offers the report gives, for every plugin, the test-only ones included.
    func testTheWindowDrawsTheRowsGroupsStatusesAndOffersTheRuntimeReports() async throws {
        let app = try fixture().app
        await app.start()
        // Before the reader runs: the reader's plugins from its tree function, with nothing of them running.
        assertDrawn(draw(app.makePluginComposer()), equalsReportOf: app.makePluginComposer())

        await app.startReaderClosed()
        await app.runtime.settled()
        let composer = app.makePluginComposer()
        let drawn = draw(composer)
        assertDrawn(drawn, equalsReportOf: composer)
        let rows = Dictionary(uniqueKeysWithValues: drawn.groups.flatMap(\.rows).map { ($0.id, $0) })

        // Each state as drawn: running, failed with Retry and what is still in effect, refused, off.
        XCTAssertEqual(rows[ScreenTestPlugins.sample.id]?.status?.kind, .running)
        XCTAssertEqual(rows[ScreenTestPlugins.sample.id]?.status?.text, "Running")
        let failed = try XCTUnwrap(rows[ScreenTestPlugins.failing.id]?.status)
        XCTAssertEqual(failed.kind, .failed)
        XCTAssertEqual(failed.text, "Failed · " + ScreenTestPlugins.reason, "one place only: no place named")
        XCTAssertEqual(failed.retry, "reader/screen-test.failing")
        XCTAssertEqual(failed.stillInEffect, "Still in effect: Adds file types .scrtst", "the extension, never the id")
        // V1, V2: a refusal in plain words, naming the other plugin by its title, with its own mark and no Retry.
        let refused = try XCTUnwrap(rows[ScreenTestPlugins.rival.id]?.status)
        XCTAssertEqual(refused.kind, .refused)
        XCTAssertEqual(refused.text, "Refused · Sample Switch already gives the same text field.")
        XCTAssertNil(refused.retry)
        // The technical reason stays on the plugin's page, under the node.
        let rivalNode = try XCTUnwrap(composer.node("reader/screen-test.rival"))
        let detail = try XCTUnwrap(composer.state(of: rivalNode).detail)
        XCTAssertTrue(detail.hasPrefix("TypingFields entry screen-test-field is "), detail)
        XCTAssertTrue(detail.contains("given by reader/screen-test.field"), detail)
        XCTAssertFalse(detail.contains("  "), "no double space: \(detail)")
        // V4: running here and failing on the remote side, the place of the failure is named.
        let split = try XCTUnwrap(rows[ScreenTestPlugins.split.id]?.status)
        XCTAssertEqual(split.text, "Failed on remote · " + ScreenTestPlugins.reason)
        XCTAssertEqual(split.retry, "reader/remote/screen-test.split")
        XCTAssertEqual(rows[PreviewPlugins.websiteLabels.id]?.status?.kind, .off, "Website Labels is off by default")

        // The offers the inspector lists for each plugin's features are those its report gives.
        for plugin in composer.plugins {
            guard let node = composer.members(of: plugin).first(where: { !$0.isContainer }) else { continue }
            let drawing = draw(composer, selection: node.id)
            let report = composer.report(of: plugin).offers.filter { $0.provider == node.id }
            XCTAssertEqual(drawing.offers[[node.id]], report, plugin.id)
        }

        // Switching the test-only plugin off redraws its row as Off, from the same report.
        try await app.setPlugin(ScreenTestPlugins.sample, enabled: false)
        await app.runtime.settled()
        let off = app.makePluginComposer()
        let redrawn = draw(off)
        assertDrawn(redrawn, equalsReportOf: off)
        XCTAssertEqual(redrawn.groups.flatMap(\.rows).first { $0.id == ScreenTestPlugins.sample.id }?.status?.kind, .off)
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

    /// P8: what the window lists for the reader before it runs is read from the reader's own tree function, and equals
    /// the running reader's places in every state: choices changed, the window open, the test-only plugins mounted.
    func testTheReadersListedPlacesAreItsRunningPlacesInEveryState() async throws {
        let app = try fixture().app
        await app.start()
        func readerPlaces(_ placements: [PluginPlacement]) -> [String] {
            let reader = Set(app.listedPlacements().filter { $0.realm?.hasPrefix(RelayBarComposition.readerID) == true }.map(\.plugin.id))
            return placements.filter { reader.contains($0.plugin.id) }
                .map { "\($0.realm ?? "-")#\($0.plugin.id) on:\($0.isEnabled) active:\($0.isActive) \($0.declarations)" }
        }
        await app.startReaderClosed()
        await app.runtime.settled()
        var states = 0
        for change in [{ () async throws -> Void in },
                       { if commentsMounted { try await app.setPlugin(ReaderPlugins.comments, enabled: false) } },
                       { try await app.setPlugin(ScreenTestPlugins.sample, enabled: false) },
                       { try await app.setPlugin(PreviewPlugins.table, enabled: false) },
                       { await app.openReaderNow() }] {
            try await change()
            await app.runtime.settled()
            let listed = readerPlaces(app.listedPlacements())
            XCTAssertFalse(listed.isEmpty)
            XCTAssertEqual(listed, readerPlaces(app.runtime.placements), "state \(states)")
            states += 1
        }
        await app.endReader()?.value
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

    /// Writes the window with the test-only plugins in trouble, from the running app, and the plugin page's sheet,
    /// when `RELAYBAR_SNAPSHOT_DIR` is set.
    func testWritesTroubleAndSheetPicturesWhenAsked() async throws {
        guard let path = ProcessInfo.processInfo.environment["RELAYBAR_SNAPSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set RELAYBAR_SNAPSHOT_DIR to write these pictures.")
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // As the window pictures: overlay scrollers, as on a trackpad Mac. Run alone, so no earlier window in the
        // process has fixed the scroller style first.
        QuietWindow.prepareTestProcess()
        var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        let shownScrollBars = arguments["AppleShowScrollBars"] as? String
        addTeardownBlock {
            var restored = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
            restored["AppleShowScrollBars"] = shownScrollBars
            UserDefaults.standard.setVolatileDomain(restored, forName: UserDefaults.argumentDomain)
        }
        arguments["AppleShowScrollBars"] = "WhenScrolling"
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        let app = try fixture().app
        await app.start()
        let before = app.makePluginComposer()
        try write(PluginSheet(composer: before, plugin: ReaderPlugins.comments, realmTitle: { $0 }, nativeSwitch: true) {},
                  size: NSSize(width: 460, height: 500), to: directory.appendingPathComponent("relaybar-plugins-sheet-light.png"))
        try write(PluginSheet(composer: before, plugin: ReaderPlugins.comments, realmTitle: { $0 }, nativeSwitch: true) {},
                  size: NSSize(width: 460, height: 420), to: directory.appendingPathComponent("relaybar-plugins-sheet-minimum-light.png"))
        try write(PluginSheet(composer: before, plugin: ReaderPlugins.comments, realmTitle: { $0 }, nativeSwitch: true) {},
                  size: NSSize(width: 460, height: 500), appearance: .darkAqua,
                  to: directory.appendingPathComponent("relaybar-plugins-sheet-dark.png"))
        await app.startReaderClosed()
        await app.runtime.settled()
        let composer = app.makePluginComposer()
        for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            composer.selection = "reader/screen-test.failing"
            try write(PluginsWorkspace(composer: composer, layout: .window), size: NSSize(width: 1180, height: 1100),
                      appearance: appearance, to: directory.appendingPathComponent("relaybar-plugins-trouble-\(look).png"))
        }
        composer.selection = nil
        try write(PluginsWorkspace(composer: composer, layout: .window), size: NSSize(width: 1180, height: 720),
                  to: directory.appendingPathComponent("relaybar-plugins-trouble-default-light.png"))
        // The page of a refused plugin and of one failing in one place, with the reader running.
        for (name, plugin) in [("refused", ScreenTestPlugins.rival), ("split", ScreenTestPlugins.split)] {
            for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                try write(PluginSheet(composer: composer, plugin: plugin, realmTitle: { $0 }, nativeSwitch: true) {},
                          size: NSSize(width: 460, height: 700), appearance: appearance,
                          to: directory.appendingPathComponent("relaybar-plugins-sheet-\(name)-\(look).png"))
            }
        }

        // A choice that cannot be saved: the message stays below the list, in sight wherever the list is scrolled.
        let failingSave = PluginComposer(runtime: app.runtime, placements: app.listedPlacements(),
                                         isEnabled: { app.isPluginEnabled($0) },
                                         setEnabled: { _, _ in throw CompositionError("The choice could not be saved.") })
        failingSave.setEnabled(ReaderPlugins.comments, false)
        for _ in 0..<200 where failingSave.errorMessage == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(failingSave.errorMessage, "The choice could not be saved.")
        try write(PluginsWorkspace(composer: failingSave, layout: .window), size: NSSize(width: 1180, height: 720),
                  to: directory.appendingPathComponent("relaybar-plugins-storage-error-light.png"))
    }

    private func write(_ view: some View, size: NSSize, appearance: NSAppearance.Name = .aqua, to url: URL) throws {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        let window = QuietWindow(size: size)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2),
                                                    pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                    bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        window.contentView = nil
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: url)
    }
}
