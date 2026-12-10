import Composition
import SwiftData
import XCTest
@testable import ReaderKit

/// The reader's preference document: made at the first start, never applied or replaced when another version wrote
/// it, and the one place display preferences are kept.
@MainActor
final class PreferenceDocumentTests: XCTestCase {
    private func fixture() throws -> (URL, UserDefaults, URL) {
        let name = "ReaderPreferences.\(UUID())"
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock {
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: root)
        }
        return (root, defaults, root.appendingPathComponent("preferences.json"))
    }

    private func container() throws -> ModelContainer {
        try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    func testFailedFirstSaveStartsNothingAndCanRetry() async throws {
        let (root, defaults, storage) = try fixture()
        let composition = ReaderComposition(preferencesURL: storage)
        let store = LibraryStore(defaults: defaults, previews: composition)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: root.path)
        do { try await composition.start(); XCTFail("The first save should fail") } catch {}
        XCTAssertTrue(composition.runtime.statuses.isEmpty, "Nothing loads from preferences that were not saved")
        XCTAssertFalse(FileManager.default.fileExists(atPath: storage.path))
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        try await composition.start()
        XCTAssertTrue(FileManager.default.fileExists(atPath: storage.path))
        XCTAssertEqual(composition.preferences.value, ReaderPreferenceValues(), "a new document starts from the defaults")
        XCTAssertTrue(store.showsRemoteFolders)
        XCTAssertEqual(store.thumbnailWidth, ContactSheetMetrics.defaultThumbnailWidth)
        await store.shutdown()
    }

    func testNewerDocumentIsNeverAppliedOrOverwritten() async throws {
        let (_, _, storage) = try fixture()
        let future = Data(#"{"version":99,"preferences":{"appearance":"new"}}"#.utf8)
        try future.write(to: storage)
        let composition = ReaderComposition(preferencesURL: storage)
        do { try await composition.start(); XCTFail("A newer document was accepted") } catch {}
        XCTAssertTrue(composition.runtime.statuses.isEmpty)
        XCTAssertEqual(try Data(contentsOf: storage), future)
        await composition.stop()
    }

    func testPendingNavigationSavesTheCorrectRoot() async throws {
        let (root, defaults, storage) = try fixture(), model = try container()
        let first = root.appendingPathComponent("first"), second = root.appendingPathComponent("second")
        for url in [first, second] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try Data().write(to: url.appendingPathComponent("image.jpg"))
        }
        let composition = ReaderComposition(preferencesURL: storage)
        let store = LibraryStore(defaults: defaults, previews: composition)
        try await composition.start()
        await store.start(modelContext: model.mainContext)
        await store.openRoot(first)
        let firstID = try XCTUnwrap(store.activeRootID)
        let scanner = composition.active("library.scanning")?.generation
        let media = composition.active("thumbnails")?.generation
        store.setViewMode(.contactSheet)
        await store.openRoot(second)
        let secondID = try XCTUnwrap(store.activeRootID)
        XCTAssertNotEqual(firstID, secondID, "A queued refresh must not supersede navigation")
        store.setViewMode(.contactSheet)
        store.setViewMode(.inspect)
        store.toggleInfo(); store.toggleInfo()
        await store.scans.setIncludesSubfolders(false)
        await store.settlePreferences()
        XCTAssertNil(store.errorMessage)
        XCTAssertTrue(store.showsMediaInfo)
        XCTAssertEqual(composition.preferences.value.layout(for: firstID), .contactSheet)
        XCTAssertEqual(composition.preferences.value.layout(for: secondID), .inspect)
        XCTAssertNotNil(scanner)
        XCTAssertEqual(composition.active("library.scanning")?.generation, scanner, "Display preferences never reload a feature")
        XCTAssertEqual(composition.active("thumbnails")?.generation, media)
        await store.openRecent(firstID)
        XCTAssertEqual(store.viewMode, .contactSheet)
        store.setViewMode(.inspect)
        await store.shutdown() // Accepted navigation preferences drain before composition shutdown.
        let reopened = ReaderComposition(preferencesURL: storage)
        try await reopened.start()
        XCTAssertEqual(reopened.preferences.value.layout(for: firstID), .inspect)
        XCTAssertFalse(reopened.preferences.value.localIncludesSubfolders)
        await reopened.stop()
    }
}
