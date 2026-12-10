import AppKit
import CompositionFixtures
import XCTest
@testable import ReaderKit
@testable import RelayBar

/// Pictures of the Settings window, whose Previews section lists each kind with its switch and size limit, light and
/// dark, drawn off screen. Opted in with `RELAYBAR_SNAPSHOT_DIR`; the PDF stage changes that section, so its pictures
/// are compared with the same window drawn at `8e6d4d5`.
@MainActor
final class SettingsPictureTests: XCTestCase {
    func testPictureTheSettingsWindow() async throws {
        guard let path = ProcessInfo.processInfo.environment["RELAYBAR_SNAPSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set RELAYBAR_SNAPSHOT_DIR to picture the Settings window.")
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true).appendingPathComponent("settings")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let suite = "RelayBarSettingsPicture.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let composition = RelayBarComposition(
            defaults: defaults, showsWindows: false,
            makeCatalog: { RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent")) },
            makeTunnels: { TunnelStore(defaults: defaults, persistsRetryLimit: false) },
            makeUpdates: { _ in UnavailableUpdateService() },
            loginService: LoginItemServiceSpy(status: .enabled),
            recoveryEvents: SilentRecoveryEvents()
        )
        addTeardownBlock {
            await composition.stop()
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        await composition.start()
        XCTAssertNil(composition.errorMessage)
        let about = ApplicationAboutModel(
            metadata: ApplicationMetadata(infoDictionary: [
                "CFBundleName": "RelayBar", "CFBundleShortVersionString": "2.0.0", "CFBundleVersion": "22"
            ]),
            pasteboardWriter: PictureClipboard(), announcer: PictureAnnouncer(), confirmationDuration: .seconds(30))
        let controller = RelaySettingsWindowController(composition: composition, about: about, windowType: QuietSettingsWindow.self)
        let window = try XCTUnwrap(controller.window as? QuietSettingsWindow)
        window.orderInOffscreen()
        defer { window.orderOut(nil) }
        let content = try XCTUnwrap(window.contentView)

        func capture() throws -> Data {
            window.layoutIfNeeded()
            let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: bitmap)
            return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        }
        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            window.appearance = NSAppearance(named: appearance)
            // Drawn once the window is as tall as its page and nothing changes between two captures.
            var last = try capture()
            let deadline = ContinuousClock.now + .seconds(20)
            while true {
                try await Task.sleep(for: .milliseconds(20))
                let next = try capture()
                let fitted = abs(content.frame.height - content.fittingSize.height) < 0.5
                if fitted, next == last { break }
                last = next
                guard ContinuousClock.now < deadline else { return XCTFail("Settings did not settle within 20 seconds") }
            }
            XCTAssertEqual(content.frame.width, SettingsLayout.width)
            try last.write(to: directory.appendingPathComponent("settings-\(suffix).png"))
        }
    }
}

private struct SilentRecoveryEvents: RecoveryEvents {
    func events() -> AsyncStream<Void> { AsyncStream { _ in } }
}

@MainActor
private struct PictureClipboard: PasteboardWriting {
    func write(_ string: String) -> Bool { true }
}

@MainActor
private struct PictureAnnouncer: AccessibilityAnnouncing {
    func announce(_ message: String) {}
}
