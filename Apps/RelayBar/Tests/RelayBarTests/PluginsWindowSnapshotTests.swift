import PreviewSupport
import ReaderCore
import AppKit
import CompositionFixtures
import CompositionUI
import SwiftUI
import XCTest
@testable import RelayBar

/// Writes offscreen PNGs of RelayBar's Plugins window, drawn from the running feature tree, when
/// `RELAYBAR_SNAPSHOT_DIR` is set; skipped otherwise.
@MainActor
final class PluginsWindowSnapshotTests: XCTestCase {
    func testWritesPluginsWindowSnapshots() async throws {
        guard let path = ProcessInfo.processInfo.environment["RELAYBAR_SNAPSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set RELAYBAR_SNAPSHOT_DIR to write Plugins window snapshots.")
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        QuietWindow.prepareTestProcess()
        // Render as on a trackpad Mac: overlay scrollers, so no legacy scroller corner is drawn.
        var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        // The argument domain is the whole test process's: put the one setting back afterwards.
        let shownScrollBars = arguments["AppleShowScrollBars"] as? String
        addTeardownBlock {
            var restored = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
            restored["AppleShowScrollBars"] = shownScrollBars
            UserDefaults.standard.setVolatileDomain(restored, forName: UserDefaults.argumentDomain)
        }
        arguments["AppleShowScrollBars"] = "WhenScrolling"
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)

        let suite = "RelayBarPluginsSnapshot.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let app = RelayBarComposition(defaults: defaults, showsWindows: false,
            makeCatalog: { RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent")) },
            makeTunnels: { TunnelStore(defaults: defaults, persistsRetryLimit: false) },
            makeFileService: { IdleFileService() },
            makeUpdates: { _ in UnavailableUpdateService() }, loginService: LoginItemServiceSpy(status: .notRegistered),
            recoveryEvents: SnapshotRecoveryEvents(), serviceProbe: SnapshotProbe())
        addTeardownBlock {
            await app.stop()
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        await app.start()
        XCTAssertNil(app.errorMessage)

        // As installed: the six plugins with their defaults, the reader closed.
        try write(app, selection: nil, appearance: .aqua, to: directory.appendingPathComponent("relaybar-plugins-defaults-light.png"))
        try write(app, selection: nil, appearance: .darkAqua, to: directory.appendingPathComponent("relaybar-plugins-defaults-dark.png"))
        // The window's minimum content size.
        try write(app, selection: nil, appearance: .aqua, size: NSSize(width: 900, height: 540),
                  to: directory.appendingPathComponent("relaybar-plugins-minimum-light.png"))

        // Both plugins on.
        try await app.setPlugin(PreviewPlugins.websiteLabels, enabled: true)
        await app.runtime.settled()
        try write(app, selection: nil, appearance: .aqua, to: directory.appendingPathComponent("relaybar-plugins-all-on-light.png"))
        try write(app, selection: "service-labels", appearance: .aqua,
                  to: directory.appendingPathComponent("relaybar-plugins-services-selected-light.png"))
        try write(app, selection: "tunnels", appearance: .darkAqua,
                  to: directory.appendingPathComponent("relaybar-plugins-tunnels-selected-dark.png"))

        // The reader open: its features are listed under it, and its plugins' features run there.
        await app.openReaderNow()
        let session = try XCTUnwrap(app.reader)
        await session.store.start(modelContext: session.container.mainContext)
        await app.runtime.settled()
        XCTAssertEqual(app.runtime.status("reader/prompt-search")?.phase, .active)
        try write(app, selection: "reader/prompt-search", appearance: .aqua,
                  to: directory.appendingPathComponent("relaybar-plugins-reader-open-light.png"))
        try write(app, selection: "reader/prompt-search", appearance: .darkAqua,
                  to: directory.appendingPathComponent("relaybar-plugins-reader-open-dark.png"))
        await app.endReader()?.value
    }

    /// A real plugin whose node failed, Notebook Preview's `preview.notebook`, with the reader running: its row and its
    /// inspector say what is not working until the node runs again.
    func testWritesTheWindowWithARealPluginsNodeFailed() async throws {
        guard let path = ProcessInfo.processInfo.environment["RELAYBAR_SNAPSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set RELAYBAR_SNAPSHOT_DIR to write Plugins window snapshots.")
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fixture = try HostFixture(
            showsWindows: false,
            plugins: RelayBarComposition.plugins.failing(PreviewPlugins.notebook, node: "preview.notebook"))
        addTeardownBlock { await fixture.close() }
        var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        let shownScrollBars = arguments["AppleShowScrollBars"] as? String
        addTeardownBlock {
            var restored = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
            restored["AppleShowScrollBars"] = shownScrollBars
            UserDefaults.standard.setVolatileDomain(restored, forName: UserDefaults.argumentDomain)
        }
        arguments["AppleShowScrollBars"] = "WhenScrolling"
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        await fixture.app.start()
        await fixture.app.startReaderClosed()
        await fixture.app.runtime.settled()
        XCTAssertNotNil(fixture.app.makePluginComposer().report(of: PreviewPlugins.notebook).notWorking)
        try write(fixture.app, selection: nil, appearance: .aqua,
                  to: directory.appendingPathComponent("relaybar-plugins-notebook-failed-light.png"))
        try write(fixture.app, selection: "reader/preview.notebook", appearance: .aqua,
                  to: directory.appendingPathComponent("relaybar-plugins-notebook-failed-selected-light.png"))
        try write(fixture.app, selection: "reader/preview.notebook", appearance: .darkAqua,
                  to: directory.appendingPathComponent("relaybar-plugins-notebook-failed-selected-dark.png"))
    }

    private func write(_ app: RelayBarComposition, selection: String?, appearance: NSAppearance.Name,
                       size: NSSize = NSSize(width: 1180, height: 720), to url: URL) throws {
        let composer = app.makePluginComposer()
        composer.selection = selection
        let bounds = NSRect(origin: .zero, size: size)
        let host = NSHostingView(rootView: PluginsWorkspace(composer: composer, layout: .window)
            .background(Color(nsColor: .windowBackgroundColor)))
        let window = QuietWindow(size: bounds.size)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        host.frame = bounds
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2),
                                                    pixelsHigh: Int(size.height * 2),
                                                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = bounds.size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: url)
    }
}

/// Never delivers an event.
private struct SnapshotRecoveryEvents: RecoveryEvents {
    func events() -> AsyncStream<Void> {
        AsyncStream { _ in }
    }
}

/// Answers every probe without a network request.
private struct SnapshotProbe: ServiceProbing {
    func probe(_ url: URL) async -> ServiceLabel {
        ServiceLabel(name: "ComfyUI", isResponding: true)
    }
}
