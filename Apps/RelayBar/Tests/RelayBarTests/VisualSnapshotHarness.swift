// Renders the menu window offscreen so a change to the saved list can be
// reviewed in both appearances without a screen-capture permission. Skipped
// unless RELAYBAR_SNAPSHOT_DIR is set, following the opt-in pattern the live
// SSH tests use.
import AppKit
import CompositionFixtures
import CompositionUI
import HouseStyle
import ServerViewers
import SwiftUI
import XCTest
@testable import RelayBar

@MainActor
final class VisualSnapshotHarness: XCTestCase {
    private var outputDirectory: URL {
        URL(fileURLWithPath: ProcessInfo.processInfo.environment["RELAYBAR_SNAPSHOT_DIR"] ?? "")
    }

    func testCaptureKeepAwake() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["RELAYBAR_SNAPSHOT_DIR"] == nil)
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let fixture = switchboardStore(grouped: true)
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let label = appearance == .aqua ? "light" : "dark"
            let session = KeepAwake(power: AwakePower(onAC: { true }, acquire: { _, _ in 1 }, release: { _ in }),
                                    closedLid: ClosedLidMode(read: { appearance == .darkAqua }, authorize: { _ in .failed }))
            defer { session.stop() }
            if appearance == .darkAqua {
                session.setACOnly(true)
                session.select(.display)
            }
            try capture(view: RelayBarRootView().environmentObject(fixture.store).environment(session)
                .environment(\.serverViewerMenu, ServerViewerMenu(viewers: RelayBarComposition.plugins.serverViewers)),
                appearance: appearance, assertHorizontalContainment: true,
                to: outputDirectory.appendingPathComponent("awake-shortcut-\(label).png"))
            try capture(view: KeepAwakePanel(session: session, back: {})
                .frame(width: RelayBarPopoverLayout.width, height: RelayBarPopoverLayout.height)
                .foregroundStyle(HouseColor.ink).background(HouseColor.paper),
                appearance: appearance,
                to: outputDirectory.appendingPathComponent("awake-\(label).png"))
        }
    }

    func testCaptureTunnelListSnapshots() throws {
        try XCTSkipIf(
            ProcessInfo.processInfo.environment["RELAYBAR_SNAPSHOT_DIR"] == nil,
            "Set RELAYBAR_SNAPSHOT_DIR to capture snapshots."
        )

        let suiteName = "RelayBarSnapshot.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = TunnelStore(defaults: defaults)

        let fixtures: [(name: String, group: String?)] = [
            ("Hermes Dashboard", "Work"),
            ("Virtual Desktop", "Work"),
            ("Photos", "Personal"),
            ("Scratch", nil)
        ]
        for (index, fixture) in fixtures.enumerated() {
            store.add(
                Tunnel(
                    name: fixture.name,
                    localPort: 8_000 + index,
                    destinationHost: "localhost",
                    destinationPort: 3_000 + index,
                    sshHost: "preview-\(index + 1).example.com",
                    groupTag: fixture.group
                )
            )
        }

        // A local Unix-socket rule exercises the Task 014 Reveal path.
        store.add(
            Tunnel(
                name: "Socket Forward",
                sshHost: "gateway.example.com",
                rules: [
                    ForwardingRule(
                        kind: .local,
                        listen: .unix(path: "/tmp/relaybar-visual.sock"),
                        destination: .tcp(host: "localhost", port: 5_432)
                    )
                ],
                groupTag: "Work"
            )
        )

        for appearanceName in [NSAppearance.Name.aqua, .darkAqua] {
            let label = appearanceName == .aqua ? "light" : "dark"
            try capture(
                view: RelayBarRootView()
                    .environmentObject(store),
                appearance: appearanceName,
                to: outputDirectory.appendingPathComponent("tunnel-list-\(label).png")
            )
        }
    }

    func testCaptureTask038GroupControlSnapshots() throws {
        try XCTSkipIf(
            ProcessInfo.processInfo.environment["RELAYBAR_SNAPSHOT_DIR"] == nil,
            "Set RELAYBAR_SNAPSHOT_DIR to capture snapshots."
        )

        enum FixtureState: String, CaseIterable {
            case stopped
            case active
            case mixed
            case longName = "long-name"
        }

        for appearanceName in [NSAppearance.Name.aqua, .darkAqua] {
            let appearanceLabel = appearanceName == .aqua ? "light" : "dark"

            for state in FixtureState.allCases {
                let suiteName = "RelayBarTask038.\(UUID().uuidString)"
                let defaults = UserDefaults(suiteName: suiteName)!
                defer { defaults.removePersistentDomain(forName: suiteName) }
                let store = TunnelStore(defaults: defaults)
                let groupName = state == .longName
                    ? "Group " + String(repeating: "🌐", count: 26)
                    : "Work"
                let first = Tunnel(
                    name: "Hermes Dashboard",
                    localPort: 8_000,
                    destinationHost: "localhost",
                    destinationPort: 3_000,
                    sshHost: "preview-1.example.com",
                    groupTag: groupName
                )
                let second = Tunnel(
                    name: "Virtual Desktop",
                    localPort: 8_001,
                    destinationHost: "localhost",
                    destinationPort: 3_001,
                    sshHost: "preview-2.example.com",
                    groupTag: groupName
                )
                store.add(first)
                store.add(second)

                switch state {
                case .stopped, .longName:
                    break
                case .active:
                    store.setPreviewPhase(.running, for: first)
                    store.setPreviewPhase(.starting, for: second)
                case .mixed:
                    store.setPreviewPhase(.running, for: first)
                }

                try capture(
                    view: RelayBarRootView()
                        .environmentObject(store),
                    appearance: appearanceName,
                    assertHorizontalContainment: true,
                    to: outputDirectory.appendingPathComponent(
                        "task-038-group-controls-\(state.rawValue)-\(appearanceLabel).png"
                    )
                )
            }
        }
    }

    /// The popover as the approved mock draws it: grouped and flat lists with
    /// every row state and one hovered row, six rows and two headers fitting
    /// without scrolling, an overflowing list with scroll bars set to Always,
    /// the empty list and the top of the profile editor.
    func testCaptureSwitchboardPopoverSnapshots() throws {
        try XCTSkipIf(
            ProcessInfo.processInfo.environment["RELAYBAR_SNAPSHOT_DIR"] == nil,
            "Set RELAYBAR_SNAPSHOT_DIR to capture snapshots."
        )
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let mixed = switchboardStore(grouped: true)
        let flat = switchboardStore(grouped: false)
        let short = switchboardStore(grouped: true, only: [
            "Photos", "Home Assistant", "Hermes Dashboard", "Virtual Desktop", "PostgreSQL", "Grafana"
        ])
        let empty = switchboardStore(grouped: true, only: [])
        let editTunnel = try XCTUnwrap(mixed.store.tunnels.first { $0.name == "PostgreSQL" })

        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let label = appearance == .aqua ? "light" : "dark"
            func file(_ name: String) -> URL {
                outputDirectory.appendingPathComponent("popover-\(name)-\(label).png")
            }
            for (name, fixture) in [("grouped", mixed), ("flat", flat)] {
                try capture(
                    view: RelayBarRootView()
                        .environmentObject(fixture.store)
                        .environment(\.previewHoveredTunnel, fixture.hovered),
                    appearance: appearance,
                    assertHorizontalContainment: true,
                    to: file(name)
                )
            }
            try capture(
                view: RelayBarRootView().environmentObject(short.store),
                appearance: appearance,
                assertHorizontalContainment: true,
                inspect: { host in
                    let scrollView = try XCTUnwrap(self.firstScrollView(in: host))
                    let document = try XCTUnwrap(scrollView.documentView).bounds.height
                    let layout = RelayBarPopoverLayout.self
                    XCTAssertEqual(
                        document,
                        layout.listTopInset + layout.groupHeaderHeight * 2 + layout.groupSpacing
                            + layout.rowHeight * 6 + layout.listBottomInset,
                        accuracy: 0.5
                    )
                    XCTAssertLessThanOrEqual(
                        document - layout.listBottomInset, scrollView.contentView.bounds.height,
                        "All six rows are inside the viewport"
                    )
                    XCTAssertEqual(scrollView.contentView.bounds.minY, 0, accuracy: 0.5)
                },
                to: file("six-rows")
            )
            for (position, offset) in [("top", nil), ("bottom", 1_000)] as [(String, CGFloat?)] {
                try capture(
                    view: RelayBarRootView()
                        .environmentObject(mixed.store)
                        .environment(\.previewHoveredTunnel, mixed.hovered),
                    appearance: appearance,
                    scrollOffsetY: offset,
                    simulateLegacyScroller: true,
                    assertHorizontalContainment: true,
                    inspect: { host in
                        let scrollView = try XCTUnwrap(self.firstScrollView(in: host))
                        XCTAssertEqual(scrollView.scrollerStyle, .overlay)
                        XCTAssertEqual(scrollView.contentView.bounds.width, scrollView.bounds.width, accuracy: 0.5)
                    },
                    to: file("scroll-bars-always-\(position)")
                )
            }
            try capture(
                view: RelayBarRootView().environmentObject(empty.store),
                appearance: appearance,
                to: file("empty")
            )
            for (name, tunnel) in [("editor-new", nil), ("editor-edit", editTunnel)] as [(String, Tunnel?)] {
                try capture(
                    view: TunnelEditorView(
                        tunnel: tunnel,
                        availableGroups: ["Personal", "Work"],
                        onCancel: {},
                        onSave: { _ in }
                    )
                    .foregroundStyle(HouseColor.ink)
                    .background(HouseColor.paper),
                    appearance: appearance,
                    assertHorizontalContainment: true,
                    to: file(name)
                )
            }
        }
    }

    /// Task 069: the popover with every row state, the profile editor, Settings, Remote Files (a folder and an image
    /// in its well) and the Plugins window, with Paper Appearance on and off, light and dark.
    func testCaptureTask069PaperAppearanceSnapshots() async throws {
        try XCTSkipIf(
            ProcessInfo.processInfo.environment["RELAYBAR_SNAPSHOT_DIR"] == nil,
            "Set RELAYBAR_SNAPSHOT_DIR to capture snapshots."
        )
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        defer { HousePalette.apply(.paper) }

        let mixed = switchboardStore(grouped: true)
        let editTunnel = try XCTUnwrap(mixed.store.tunnels.first { $0.name == "PostgreSQL" })
        let settings = try await settingsFixture()
        let composition = settings.composition

        for form in HouseForm.allCases {
            // Switched through the plugin, as the Plugins window does, so its switch shows the choice too.
            try await composition.setPlugin(PaperAppearance.plugin, enabled: form == .paper)
            XCTAssertEqual(HousePalette.form, form)
            let composer = composition.makePluginComposer()
            composer.selection = "tunnels"
            let plugin = form == .paper ? "on" : "off"
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                let label = appearance == .aqua ? "light" : "dark"
                func file(_ name: String) -> URL {
                    outputDirectory.appendingPathComponent("069-\(name)-paper-\(plugin)-\(label).png")
                }
                try capture(
                    view: RelayBarRootView()
                        .environmentObject(mixed.store)
                        .environment(\.previewHoveredTunnel, mixed.hovered),
                    appearance: appearance,
                    to: file("popover")
                )
                try capture(
                    view: TunnelEditorView(tunnel: editTunnel, availableGroups: ["Personal", "Work"],
                                           onCancel: {}, onSave: { _ in })
                        .foregroundStyle(HouseColor.ink)
                        .background(HouseColor.paper),
                    appearance: appearance,
                    to: file("editor")
                )
                _ = try captureSettingsWindow(settings.controller, appearance: appearance, to: file("settings"))
                try capture(
                    view: PluginsWorkspace(composer: composer, layout: .window),
                    appearance: appearance,
                    size: NSSize(width: 1_180, height: 720),
                    to: file("plugins")
                )
            }
        }
    }

    private struct SwitchboardFixture {
        let store: TunnelStore
        let hovered: UUID?
    }

    /// The mock's tunnels and states. Hermes Dashboard is the hovered row.
    private func switchboardStore(grouped: Bool, only names: [String]? = nil) -> SwitchboardFixture {
        let suiteName = "RelayBarSwitchboard.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let store = TunnelStore(defaults: defaults)

        func web(_ name: String, _ local: Int, _ remote: Int, _ host: String, _ group: String?) -> Tunnel {
            Tunnel(name: name, localPort: local, destinationHost: "localhost", destinationPort: remote,
                   sshHost: host, groupTag: grouped ? group : nil)
        }
        let socks = Tunnel(
            name: "SOCKS Proxy", sshHost: "bastion.example.com",
            rules: [ForwardingRule(kind: .localDynamic, listen: .tcp(bindAddress: "localhost", port: 1_080))],
            groupTag: grouped ? "Work" : nil
        )
        let fixtures: [(Tunnel, TunnelPhase)] = [
            (web("Photos", 8_002, 3_002, "photos.example.com", "Personal"), .failed("Operation timed out")),
            (web("Home Assistant", 8_123, 8_123, "nas.example.com", "Personal"), .stopped),
            (web("Hermes Dashboard", 8_000, 3_000, "preview-1.example.com", "Work"), .running),
            (web("Virtual Desktop", 8_001, 3_001, "preview-2.example.com", "Work"), .retrying(
                attempt: 2, maxAttempts: 10, delay: 4, message: "Connection refused"
            )),
            (web("PostgreSQL", 5_432, 5_432, "bastion.example.com", "Work"), .running),
            (socks, .stopped),
            (web("Grafana", 3_100, 3_000, "bastion.example.com", "Work"), .running),
            (web("Scratch", 9_000, 9_000, "dev.example.com", nil), .stopped),
            (web("Build Cache", 8_080, 8_080, "cache.example.com", nil), .starting)
        ]
        for (tunnel, phase) in fixtures where names?.contains(tunnel.name) ?? true {
            store.add(tunnel)
            store.setPreviewPhase(phase, for: tunnel)
        }
        let hovered = store.tunnels.first { $0.name == "Hermes Dashboard" }?.id
        return SwitchboardFixture(store: store, hovered: names == nil ? hovered : nil)
    }

    /// The Settings window's content at its fixed width in every state that
    /// changes its height. Each capture is exactly the content's fitting
    /// height, so nothing scrolls or clips.
    func testCaptureSettingsWindowSnapshots() async throws {
        try XCTSkipIf(
            ProcessInfo.processInfo.environment["RELAYBAR_SNAPSHOT_DIR"] == nil,
            "Set RELAYBAR_SNAPSHOT_DIR to capture snapshots."
        )
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let standard = try await settingsFixture()
        let approval = try await settingsFixture(loginStatus: .requiresApproval)
        let checked = try await settingsFixture(copied: true)
        checked.composition.updates.checkForUpdates()
        checked.updates.complete(with: .upToDate)
        XCTAssertEqual(checked.composition.updates.state, .upToDate)
        // Also a three-digit retry limit.
        let waiting = try await settingsFixture()
        waiting.updates.deferredInstallTunnelCount = 2
        waiting.composition.updates.refresh()
        try await waiting.composition.setRetryLimit(100)
        // The reader's rows switched off, with the reader closed: remote folders hidden, Images off with its limit dimmed.
        let readerOff = try await settingsFixture()
        try await readerOff.composition.readerPreferences.setShowsRemoteFolders(false)
        try await readerOff.composition.readerPreferences.setEnabled("image", false)

        let fixtures = [
            ("default", standard), ("login-approval", approval),
            ("update-status", checked), ("update-waiting", waiting), ("reader-off", readerOff)
        ]
        var heights: [String: CGFloat] = [:]
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let label = appearance == .aqua ? "light" : "dark"
            for (name, fixture) in fixtures {
                heights[name] = try captureSettingsWindow(
                    fixture.controller,
                    appearance: appearance,
                    to: outputDirectory.appendingPathComponent("settings-\(name)-\(label).png")
                )
            }
        }
        XCTAssertEqual(try XCTUnwrap(heights["reader-off"]), try XCTUnwrap(heights["default"]), accuracy: 0.5,
                       "switching the reader's rows off changes no height")
        let base = try XCTUnwrap(heights["default"])
        for name in ["login-approval", "update-status", "update-waiting"] {
            XCTAssertGreaterThan(try XCTUnwrap(heights[name]), base, "\(name) adds a line or a box to Settings")
        }
    }

    /// Idle, active and failed menu-bar glyphs on the menu bar's light and
    /// dark strips, at actual size and enlarged eight times.
    func testCaptureStatusItemGlyphSnapshots() throws {
        try XCTSkipIf(
            ProcessInfo.processInfo.environment["RELAYBAR_SNAPSHOT_DIR"] == nil,
            "Set RELAYBAR_SNAPSHOT_DIR to capture snapshots."
        )
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let states: [(String, StatusItemGlyph.State)] = [("Idle", .idle), ("Active", .active), ("Failed", .failed)]
        let enlargement: CGFloat = 8, column: CGFloat = 25 * enlargement + 40, inset: CGFloat = 24
        let canvas = NSSize(width: inset * 2 + column * 3, height: 290)
        let strips: [(String, NSColor, NSColor)] = [
            ("light", NSColor(srgbRed: 0.89, green: 0.898, blue: 0.918, alpha: 1),
             NSColor(srgbRed: 0.114, green: 0.114, blue: 0.122, alpha: 1)),
            ("dark", NSColor(srgbRed: 0.165, green: 0.169, blue: 0.188, alpha: 1),
             NSColor(srgbRed: 0.949, green: 0.949, blue: 0.957, alpha: 1))
        ]
        for (label, background, foreground) in strips {
            let rep = try XCTUnwrap(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(canvas.width * 2), pixelsHigh: Int(canvas.height * 2),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ))
            rep.size = canvas
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            background.setFill()
            NSRect(origin: .zero, size: canvas).fill()
            let caption: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12), .foregroundColor: foreground.withAlphaComponent(0.7)
            ]
            for (index, (title, state)) in states.enumerated() {
                let glyph = StatusItemGlyph.makeImage(for: state)
                XCTAssertTrue(glyph.isTemplate)
                let tinted = NSImage(size: glyph.size, flipped: false) { rect in
                    glyph.draw(in: rect)
                    foreground.setFill()
                    rect.fill(using: .sourceAtop)
                    return true
                }
                let x = inset + CGFloat(index) * column
                tinted.draw(in: NSRect(
                    x: x, y: 96,
                    width: glyph.size.width * enlargement, height: glyph.size.height * enlargement
                ))
                tinted.draw(in: NSRect(x: x, y: 52, width: glyph.size.width, height: glyph.size.height))
                (title as NSString).draw(at: NSPoint(x: x, y: 20), withAttributes: caption)
            }
            NSGraphicsContext.restoreGraphicsState()
            let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            try data.write(to: outputDirectory.appendingPathComponent("menu-bar-glyph-\(label).png"))
        }
    }

    private struct SettingsFixture {
        let composition: RelayBarComposition
        let controller: RelaySettingsWindowController
        let updates: SnapshotUpdateService
    }

    private func settingsFixture(
        loginStatus: LoginItemStatus = .enabled,
        copied: Bool = false
    ) async throws -> SettingsFixture {
        let suite = "RelayBarSettingsWindow.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let updates = SnapshotUpdateService()
        let composition = RelayBarComposition(
            defaults: defaults, showsWindows: false,
            makeCatalog: { RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent")) },
            makeTunnels: { TunnelStore(defaults: defaults, persistsRetryLimit: false) },
            makeUpdates: { _ in updates },
            loginService: LoginItemServiceSpy(status: loginStatus),
            recoveryEvents: SilentRecoveryEvents()
        )
        addTeardownBlock {
            await composition.stop()
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        await composition.start()
        XCTAssertNil(composition.errorMessage)
        let controller = RelaySettingsWindowController(
            composition: composition,
            about: previewAboutModel(copied: copied),
            windowType: QuietSettingsWindow.self
        )
        return SettingsFixture(composition: composition, controller: controller, updates: updates)
    }

    /// Writes the window's content and returns its height.
    private func captureSettingsWindow(
        _ controller: RelaySettingsWindowController,
        appearance: NSAppearance.Name,
        to url: URL
    ) throws -> CGFloat {
        let window = try XCTUnwrap(controller.window as? QuietSettingsWindow)
        window.appearance = NSAppearance(named: appearance)
        window.orderInOffscreen()
        defer { window.orderOut(nil) }
        let deadline = Date().addingTimeInterval(1)
        while Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        window.layoutIfNeeded()

        let content = try XCTUnwrap(window.contentView)
        XCTAssertFalse(window.styleMask.contains(.resizable))
        XCTAssertEqual(content.frame.width, SettingsLayout.width)
        XCTAssertEqual(
            content.frame.height, content.fittingSize.height, accuracy: 0.5,
            "The window is exactly as tall as its content"
        )
        XCTAssertNil(firstScrollView(in: content), "Settings never scrolls")

        let rep = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: rep)
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try data.write(to: url)
        XCTAssertGreaterThan(data.count, 2_000, "snapshot looks empty")
        return content.frame.height
    }

    private func previewAboutModel(copied: Bool = false) -> ApplicationAboutModel {
        let model = ApplicationAboutModel(
            metadata: ApplicationMetadata(
                infoDictionary: [
                    "CFBundleName": "RelayBar",
                    "CFBundleShortVersionString": "2.0.0",
                    "CFBundleVersion": "22"
                ]
            ),
            pasteboardWriter: SnapshotPasteboardWriter(),
            announcer: SnapshotAccessibilityAnnouncer(),
            confirmationDuration: .seconds(30)
        )
        if copied { model.copyVersion() }
        return model
    }

    func testCaptureTask025Snapshots() throws {
        try XCTSkipIf(
            ProcessInfo.processInfo.environment["RELAYBAR_SNAPSHOT_DIR"] == nil,
            "Set RELAYBAR_SNAPSHOT_DIR to capture snapshots."
        )

        for appearanceName in [NSAppearance.Name.aqua, .darkAqua] {
            let label = appearanceName == .aqua ? "light" : "dark"
            try capture(
                view: TunnelEditorView(
                    tunnel: nil,
                    availableGroups: ["Personal", "Work"],
                    onCancel: {},
                    onSave: { _ in }
                )
                .background(Color(nsColor: .windowBackgroundColor)),
                appearance: appearanceName,
                size: NSSize(width: 380, height: 440),
                scrollOffsetY: 300,
                assertHorizontalContainment: true,
                to: outputDirectory.appendingPathComponent(
                    "task-025-rule-type-\(label).png"
                )
            )
        }
    }

    private func capture(
        view: some View,
        appearance: NSAppearance.Name,
        size: NSSize = RelayBarPopoverLayout.size,
        scrollOffsetY: CGFloat? = nil,
        simulateLegacyScroller: Bool = false,
        assertHorizontalContainment: Bool = false,
        assertFitsViewport: Bool = false,
        inspect: (NSView) throws -> Void = { _ in },
        to url: URL
    ) throws {
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.appearance = NSAppearance(named: appearance)

        let window = QuietWindow(size: size, styleMask: [.titled])
        window.appearance = NSAppearance(named: appearance)
        window.contentView = hosting
        window.orderInOffscreen()
        hosting.layoutSubtreeIfNeeded()

        if simulateLegacyScroller {
            let scroll = try XCTUnwrap(firstScrollView(in: hosting))
            scroll.scrollerStyle = .legacy
            NotificationCenter.default.post(name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
        }

        // SwiftUI resolves its first layout pass on the run loop.
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }

        if let scrollOffsetY {
            let scrollView = try XCTUnwrap(
                firstScrollableView(in: hosting),
                "Expected the captured view to contain a vertical scroll view."
            )
            let documentView = try XCTUnwrap(scrollView.documentView)
            let maximumOffset = max(
                0,
                documentView.bounds.height - scrollView.contentView.bounds.height
            )
            let offset = min(max(0, scrollOffsetY), maximumOffset)
            let targetY = documentView.isFlipped
                ? documentView.bounds.minY + offset
                : documentView.bounds.minY + maximumOffset - offset
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: targetY))
            scrollView.reflectScrolledClipView(scrollView.contentView)

            let scrollDeadline = Date().addingTimeInterval(0.25)
            while Date() < scrollDeadline {
                RunLoop.current.run(
                    mode: .default,
                    before: Date().addingTimeInterval(0.05)
                )
            }
        }

        if assertHorizontalContainment || assertFitsViewport {
            let scrollView = try XCTUnwrap(
                firstScrollView(in: hosting),
                "Expected the captured view to contain a scroll view."
            )
            let documentView = try XCTUnwrap(scrollView.documentView)
            XCTAssertFalse(scrollView.hasHorizontalScroller)
            XCTAssertEqual(
                scrollView.contentView.bounds.minX,
                0,
                accuracy: 0.5
            )
            XCTAssertLessThanOrEqual(
                documentView.bounds.width,
                scrollView.contentView.bounds.width + 1
            )
            if assertFitsViewport {
                XCTAssertLessThanOrEqual(
                    documentView.bounds.height,
                    scrollView.contentView.bounds.height + 1,
                    "Default Settings should fit without vertical scrolling."
                )
            }
        }

        try inspect(hosting)

        try writeBitmap(of: hosting, to: url)
    }

    private func writeBitmap(of hosting: NSView, to url: URL) throws {
        let rep = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try data.write(to: url)
        XCTAssertGreaterThan(data.count, 2_000, "snapshot looks empty")
    }

    private func firstScrollableView(in view: NSView) -> NSScrollView? {
        if
            let scrollView = view as? NSScrollView,
            let documentView = scrollView.documentView,
            documentView.bounds.height > scrollView.contentView.bounds.height + 1
        {
            return scrollView
        }
        for subview in view.subviews {
            if let match = firstScrollableView(in: subview) {
                return match
            }
        }
        return nil
    }

    private func firstScrollView(in view: NSView) -> NSScrollView? {
        if let scrollView = view as? NSScrollView {
            return scrollView
        }
        for subview in view.subviews {
            if let match = firstScrollView(in: subview) {
                return match
            }
        }
        return nil
    }
}

@MainActor
private final class SnapshotUpdateService: UpdateServicing {
    let isAvailable = true
    var automaticallyChecksForUpdates = false
    var canCheckForUpdates = true
    var deferredInstallTunnelCount: Int?
    var stateDidChange: (@MainActor () -> Void)?
    private var completion: (@MainActor (UpdateCheckResult) -> Void)?

    func start() {}
    func stop() async { completion = nil; stateDidChange = nil }
    func checkForUpdates(
        completion: @escaping @MainActor (UpdateCheckResult) -> Void
    ) {
        self.completion = completion
    }
    func complete(with result: UpdateCheckResult) {
        completion?(result)
        completion = nil
    }
    func prepareForApplicationTermination() -> Bool { false }
}

/// Never delivers an event.
private struct SilentRecoveryEvents: RecoveryEvents {
    func events() -> AsyncStream<Void> {
        AsyncStream { _ in }
    }
}

@MainActor
private struct SnapshotPasteboardWriter: PasteboardWriting {
    func write(_ string: String) -> Bool { true }
}

@MainActor
private struct SnapshotAccessibilityAnnouncer: AccessibilityAnnouncing {
    func announce(_ message: String) {}
}
