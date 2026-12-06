import CompositionFixtures
import Composition
import XCTest
@testable import RelayBar

@MainActor
final class RelayBarCompositionTests: XCTestCase {
    func testPreferencesImportOnceAndFailedSaveLeavesLiveUpdaterUnchanged() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("RelayPreferences-\(UUID())")
        let suite = "RelayPreferences.\(UUID())", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        defaults.set(7, forKey: "sshRetryLimit.v1")
        defaults.set(true, forKey: "SUEnableAutomaticChecks")
        let url = root.appendingPathComponent("preferences.json")
        let backup = url.appendingPathExtension("previous")
        let updater = PreferencesUpdateService()
        func makeApp() -> RelayBarComposition {
            RelayBarComposition(defaults: defaults, preferencesURL: url, showsWindows: false,
                makeCatalog: { RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent")) },
                makeUpdates: { _ in updater }, loginService: CompositionLoginService())
        }
        let app = makeApp()
        await app.start()
        XCTAssertNil(app.errorMessage)
        XCTAssertEqual(app.store?.maxRetryAttempts, 7)
        XCTAssertTrue(app.updates.automaticallyChecksForUpdates)
        XCTAssertEqual(updater.changes, [true])
        let generation = try XCTUnwrap(app.runtime.status("updates")?.generation)
        let model = app.updates

        // A save that fails changes neither the document nor any live service.
        try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
        do { try await app.setAutomaticUpdates(false); XCTFail("Save should fail") } catch {}
        XCTAssertTrue(app.updates.automaticallyChecksForUpdates)
        XCTAssertEqual(updater.changes, [true])
        XCTAssertTrue(app.updates === model)
        try FileManager.default.removeItem(at: backup)

        try await app.setAutomaticUpdates(false)
        try await app.setRetryLimit(3)
        XCTAssertEqual(updater.changes, [true, false], "Unrelated commits must not reset the update cycle")
        XCTAssertEqual(app.runtime.status("updates")?.generation, generation)
        XCTAssertEqual(updater.starts, 1)
        XCTAssertEqual(app.store?.maxRetryAttempts, 3)
        XCTAssertEqual(defaults.integer(forKey: "sshRetryLimit.v1"), 7, "The preference document owns the limit")
        do { try await app.setRetryLimit(500); XCTFail("Invalid limit accepted") } catch {}
        XCTAssertEqual(app.store?.maxRetryAttempts, 3)

        // Only choices are stored: no grants, no saved profiles, and no feature wiring.
        let text = try String(contentsOf: url, encoding: .utf8)
        for forbidden in ["readAccess", "savedTunnels", "tunnels", "frame.host", "remote.files", "updates.schedule"] {
            XCTAssertFalse(text.contains(forbidden), forbidden)
        }
        await app.stop()
        XCTAssertNil(app.store)

        defaults.set(99, forKey: "sshRetryLimit.v1")
        let reopened = makeApp()
        await reopened.start()
        XCTAssertNil(reopened.errorMessage)
        XCTAssertEqual(reopened.store?.maxRetryAttempts, 3)
        XCTAssertFalse(reopened.updates.automaticallyChecksForUpdates)
        await reopened.stop()
        await reopened.start()
        XCTAssertEqual(reopened.store?.maxRetryAttempts, 3, "A stopped composition can start again")
        await reopened.stop()
    }

    func testPreferencesFromANewerVersionAreNeverAppliedOrOverwritten() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("RelayFuture-\(UUID())")
        let suite = "RelayFuture.\(UUID())", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("preferences.json")
        let future = Data(#"{"version":99,"preferences":{"layout":"new"}}"#.utf8)
        try future.write(to: url)
        let app = RelayBarComposition(defaults: defaults, preferencesURL: url, showsWindows: false,
            makeUpdates: { _ in UnavailableUpdateService() }, loginService: CompositionLoginService())
        await app.start()
        XCTAssertNotNil(app.errorMessage)
        XCTAssertNil(app.store, "Nothing starts from preferences this version cannot read")
        XCTAssertEqual(try Data(contentsOf: url), future)
        await app.stop()
    }

    func testPackageFeatureJoinsLeavesAndReturnsWithOnlyANode() async throws {
        let suite = "RelayFeature.\(UUID())", defaults = UserDefaults(suiteName: suite)!
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: file) }
        let fixture = [FeatureNode("fixture") { FileProbe(file: file, notification: suite) }]
        let app = RelayBarComposition(defaults: defaults, showsWindows: false,
            makeUpdates: { _ in UnavailableUpdateService() }, loginService: CompositionLoginService(),
            additionalFeatures: fixture)
        await app.start()
        XCTAssertNil(app.errorMessage)
        let generation = app.runtime.status("tunnels")?.generation
        NotificationCenter.default.post(name: Notification.Name(suite), object: nil)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "observed")
        try await app.setAdditionalFeatures([])
        NotificationCenter.default.post(name: Notification.Name(suite), object: nil)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        try await app.setAdditionalFeatures(fixture)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "active")
        try await app.setAdditionalFeatures([])
        NotificationCenter.default.post(name: Notification.Name(suite), object: nil)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(app.runtime.status("tunnels")?.generation, generation)
        await app.stop()
    }

    func testAFeatureThatFailsIsReportedWithItsReasonAndOthersKeepRunning() async throws {
        struct Broken: Feature {
            func run(_ context: FeatureContext) async throws { throw CompositionError("socket path is occupied") }
        }
        let suite = "RelayBroken.\(UUID())", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = RelayBarComposition(defaults: defaults, showsWindows: false,
            makeUpdates: { _ in UnavailableUpdateService() }, loginService: CompositionLoginService(),
            additionalFeatures: [FeatureNode("fixture.broken") { Broken() }])
        await app.start()
        XCTAssertEqual(app.errorMessage, "fixture.broken: socket path is occupied")
        XCTAssertNotNil(app.store)
        XCTAssertEqual(app.runtime.unavailable.map(\.id), ["fixture.broken"])
        await app.stop()
    }

    /// A document saved while RelayBar kept its own preview limits still holds them; it loads as it is, and the next
    /// save leaves them out.
    func testADocumentThatStillHoldsPreviewLimitsLoads() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("RelayOldPreviews-\(UUID())")
        let suite = "RelayOldPreviews.\(UUID())", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("preferences.json")
        func makeApp() -> RelayBarComposition {
            RelayBarComposition(defaults: defaults, preferencesURL: url, showsWindows: false,
                makeUpdates: { _ in UnavailableUpdateService() }, loginService: CompositionLoginService())
        }
        let first = makeApp()
        await first.start()
        try await first.setRetryLimit(4)
        await first.stop()

        var document = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var preferences = try XCTUnwrap(document["preferences"] as? [String: Any])
        preferences["previews"] = ["json": ["enabled": false, "maximumBytes": 1_024],
                                   "video": ["enabled": true, "maximumBytes": 2_048]]
        document["preferences"] = preferences
        try JSONSerialization.data(withJSONObject: document).write(to: url)

        let app = makeApp()
        await app.start()
        XCTAssertNil(app.errorMessage)
        XCTAssertEqual(app.store?.maxRetryAttempts, 4)
        try await app.setRetryLimit(5)
        XCTAssertFalse(try String(contentsOf: url, encoding: .utf8).contains("previews"))
        await app.stop()
    }
}

private struct CompositionLoginService: LoginItemServicing {
    var status: LoginItemStatus { .notRegistered }
    func register() throws {}
    func unregister() throws {}
    func openLoginItemsSettings() {}
}

@MainActor
private final class PreferencesUpdateService: UpdateServicing {
    let isAvailable = true
    let canCheckForUpdates = true
    let deferredInstallTunnelCount: Int? = nil
    var stateDidChange: (@MainActor () -> Void)?
    var changes: [Bool] = []
    var starts = 0
    var automaticallyChecksForUpdates = false { didSet { changes.append(automaticallyChecksForUpdates) } }
    func start() { starts += 1 }
    func stop() async { stateDidChange = nil }
    func checkForUpdates(completion: @escaping @MainActor (UpdateCheckResult) -> Void) { completion(.upToDate) }
    func prepareForApplicationTermination() -> Bool { false }
}
