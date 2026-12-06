import CryptoKit
import Foundation
import SwiftData
import XCTest
import Composition
import PreviewSupport
@testable import FrameKit
@testable import RelayBar

/// What a person had in the reader's earlier, separate app is copied once into RelayBar's own stores, from fixtures
/// laid out as that app's containers were: the originals are never changed, a destination is never replaced, a failed
/// part is tried again, and the log carries no name or path.
@MainActor
final class ReaderCarryOverTests: XCTestCase {
    private struct Fixture {
        let root: URL
        let appData: URL
        let group: URL
        let support: URL
        let defaults: UserDefaults
        let studio: URL
        let studioID = UUID(), goneID = UUID(), brokenID = UUID()
        /// The earlier app's bookmarks, which the catalog's own form does not resolve.
        var bookmarks: [UUID: Data] = [:]
        let remoteID = RelayRemoteClient.rootID("5f1c0ffee5f1c0ffee5f1c0ffee5f1c0ffee5f1c0ffee5f1c0ffee5f1c0ffee0")
        /// Every name and path the fixture holds; none may reach the log.
        var secrets: [String]
        var lines: [String] = []

        var storage: ReaderStorage { .inApplicationSupport(support, caches: root.appendingPathComponent("Caches"), defaults: defaults) }
        var relayPreferences: URL { support.appendingPathComponent("preferences.json") }
        var framePreferences: URL { appData.appendingPathComponent("Library/Application Support/com.lx2026.Frame/preferences.json") }
        var frameDefaults: URL { appData.appendingPathComponent("Library/Preferences/com.lx2026.Frame.plist") }
        var groupStore: URL { group.appendingPathComponent("Library/Application Support/default.store") }
        var folders: URL { root.appendingPathComponent("Library Folders", isDirectory: true) }
    }

    // MARK: The whole carry-over

    func testEveryPartIsCarriedOnceWithRelayBarChoicesWinningAndTheOriginalsUntouched() async throws {
        var fixture = try makeFixture()
        let before = try snapshot(fixture.root.appendingPathComponent("Earlier"))
        // No folder the person chose is looked at: the carry-over runs while none of them is there.
        let away = fixture.root.appendingPathComponent("Away", isDirectory: true)
        try FileManager.default.moveItem(at: fixture.folders, to: away)
        XCTAssertNil(run(&fixture))
        try FileManager.default.moveItem(at: away, to: fixture.folders)
        let after = try snapshot(fixture.root.appendingPathComponent("Earlier"))
        XCTAssertEqual(after, before, "the earlier app's files were changed: \(Set(after.keys).union(before.keys).filter { after[$0] != before[$0] }.sorted())")

        // Preferences: the reader's document, in its own form, with no plugins key.
        let reader = ReaderSettings(url: fixture.storage.preferencesURL, defaults: fixture.defaults)
        try reader.load()
        let document = reader.preferences.store.value
        XCTAssertEqual(document.recentFiles, [fixture.studioID.uuidString: ["Notes/plan.md", "cover.png"],
                                              fixture.remoteID.uuidString: ["/srv/media/brief.md"]])
        XCTAssertEqual(document.lastLibrary, fixture.studioID.uuidString)
        XCTAssertFalse(document.display.showsMediaInfo)
        XCTAssertEqual(document.display.layouts, [fixture.studioID.uuidString: .contactSheet])
        XCTAssertEqual(document.previews["video"]?.enabled, false)
        let written = try String(contentsOf: try XCTUnwrap(fixture.storage.preferencesURL), encoding: .utf8)
        XCTAssertFalse(written.contains("plugins"), written)

        // Plugins: the gaps are filled, RelayBar's stored choice wins, and the retired plugin's choice is gone.
        let app = makeApp(fixture)
        await app.start()
        XCTAssertNil(app.errorMessage)
        XCTAssertTrue(app.isPluginEnabled(RelayPlugins.comments), "RelayBar's stored choice wins")
        XCTAssertFalse(app.isPluginEnabled(RelayPlugins.promptSearch))
        XCTAssertFalse(app.isPluginEnabled(RelayPlugins.paperAppearance))
        XCTAssertFalse(app.isPluginEnabled(PreviewPlugins.moreImages))
        XCTAssertFalse(app.readerSettings.plugins.isEnabled(RelayPlugins.promptSearch))
        await app.stop()
        let relay = try String(contentsOf: fixture.relayPreferences, encoding: .utf8)
        XCTAssertFalse(relay.contains(#""frame""#), relay)
        XCTAssertTrue(relay.contains(#""retryLimit" : 4"#), "RelayBar's own choices are kept: \(relay)")

        // Defaults: only the keys the reader reads, only where RelayBar had none; the retired grant is gone.
        XCTAssertEqual(fixture.defaults.stringArray(forKey: "hiddenRecentRoots"), [fixture.goneID.uuidString])
        XCTAssertEqual(fixture.defaults.object(forKey: "showsMediaInfo") as? Bool, true, "RelayBar's value wins")
        XCTAssertEqual(fixture.defaults.string(forKey: "layout.\(fixture.studioID.uuidString)"), "contactSheet")
        XCTAssertTrue(fixture.defaults.bool(forKey: "documentLayoutMigrated"))
        XCTAssertNil(fixture.defaults.object(forKey: "NSWindow Frame main"))
        XCTAssertNil(fixture.defaults.object(forKey: "frameViewer.readAccess.v1"))

        // Catalog: every record with its identifier and the bookmark it had.
        try assertCatalog(fixture)
        let support = try FileManager.default.contentsOfDirectory(atPath: fixture.support.path)
        XCTAssertFalse(support.contains { $0.hasSuffix(".carry") || $0.contains(".carry-") }, "\(support)")

        XCTAssertEqual(fixture.lines, [
            "preferences source=app-container result=copied",
            "plugins source=app-container filled=3 result=done",
            "defaults source=app-container keys=4 result=done",
            "catalog source=group-container roots=3 favourites=3 opened=2 baselines=2 result=copied"
        ])
        assertQuiet(fixture)

        // A second launch does nothing.
        XCTAssertNil(run(&fixture))
        XCTAssertEqual(fixture.lines.count, 4)
        // Nor does a launch that has lost its record of what was done: every destination exists and is kept.
        let catalogBefore = try Data(contentsOf: try XCTUnwrap(fixture.storage.catalogURL))
        fixture.defaults.removeObject(forKey: ReaderCarryOver.doneKey)
        XCTAssertNil(run(&fixture))
        XCTAssertEqual(Array(fixture.lines.dropFirst(4)), [
            "preferences source=app-container result=exists",
            "plugins source=app-container filled=0 result=done",
            "defaults source=app-container keys=0 result=done",
            "catalog source=none result=exists"
        ])
        XCTAssertEqual(try Data(contentsOf: try XCTUnwrap(fixture.storage.catalogURL)), catalogBefore)
        XCTAssertEqual(try String(contentsOf: fixture.relayPreferences, encoding: .utf8), relay)
        try assertCatalog(fixture)
        XCTAssertEqual(try snapshot(fixture.root.appendingPathComponent("Earlier")), before)
        assertQuiet(fixture)
    }

    func testDestinationsThatExistAreNeverReplaced() throws {
        var fixture = try makeFixture()
        try FileManager.default.createDirectory(at: fixture.support, withIntermediateDirectories: true)
        let preferences = try XCTUnwrap(fixture.storage.preferencesURL), catalog = try XCTUnwrap(fixture.storage.catalogURL)
        try Data("reader's own".utf8).write(to: preferences)
        try Data("catalog of its own".utf8).write(to: catalog)
        XCTAssertNil(run(&fixture))
        XCTAssertEqual(try String(contentsOf: preferences, encoding: .utf8), "reader's own")
        XCTAssertEqual(try String(contentsOf: catalog, encoding: .utf8), "catalog of its own")
        XCTAssertEqual(fixture.lines.first, "preferences source=app-container result=exists")
        XCTAssertEqual(fixture.lines.last, "catalog source=none result=exists")
    }

    /// The catalog lives in the app group's container; without one it is looked for in the app's own, and with
    /// neither, nothing is copied and nothing is tried again.
    func testTheCatalogIsFoundInTheAppContainerSecondAndNothingIsCopiedWithoutEither() throws {
        var fixture = try makeFixture()
        let appStore = fixture.appData.appendingPathComponent("Library/Application Support/default.store")
        for suffix in ["", "-wal", "-shm"] where FileManager.default.fileExists(atPath: fixture.groupStore.path + suffix) {
            try FileManager.default.moveItem(atPath: fixture.groupStore.path + suffix, toPath: appStore.path + suffix)
        }
        XCTAssertNil(run(&fixture))
        XCTAssertEqual(fixture.lines.last?.hasPrefix("catalog source=app-container roots=3 "), true, "\(fixture.lines)")
        try assertCatalog(fixture)

        var empty = try makeFixture(earlierApp: false)
        XCTAssertNil(run(&empty))
        XCTAssertEqual(empty.lines, [
            "preferences source=none result=none",
            "plugins source=none filled=0 result=done",
            "defaults source=none keys=0 result=done",
            "catalog source=none result=none"
        ])
        XCTAssertFalse(FileManager.default.fileExists(atPath: try XCTUnwrap(empty.storage.catalogURL).path))
        XCTAssertNil(run(&empty))
        XCTAssertEqual(empty.lines.count, 4, "parts with nothing to copy are done")
        let relay = try String(contentsOf: empty.relayPreferences, encoding: .utf8)
        XCTAssertFalse(relay.contains(#""frame""#), "the retired choice goes even without the earlier app: \(relay)")
    }

    // MARK: Failures

    /// Each part fails on its own, leaves nothing half-written, says so once, and is carried at a later launch.
    func testAFailedPartLeavesNoDestinationIsReportedOnceAndIsRetried() async throws {
        var fixture = try makeFixture()
        let preferences = try Data(contentsOf: fixture.framePreferences), defaultsFile = try Data(contentsOf: fixture.frameDefaults)
        let relay = try Data(contentsOf: fixture.relayPreferences)
        let storeFiles = try ["", "-wal", "-shm"].map { suffix in
            (suffix, FileManager.default.fileExists(atPath: fixture.groupStore.path + suffix)
                ? try Data(contentsOf: URL(fileURLWithPath: fixture.groupStore.path + suffix)) : nil)
        }
        try Data(#"{"version":1,"preferences":{"display":"#.utf8).write(to: fixture.framePreferences)
        try Data("not a property list".utf8).write(to: fixture.frameDefaults)
        try Data(#"{"version":2,"preferences":{}}"#.utf8).write(to: fixture.relayPreferences)
        for suffix in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: fixture.groupStore.path + suffix) }
        try Data(repeating: 7, count: 8_192).write(to: fixture.groupStore)

        XCTAssertEqual(run(&fixture), ReaderCarryOver.failureMessage)
        XCTAssertEqual(fixture.lines.count, 4)
        XCTAssertTrue(fixture.lines.allSatisfy { $0.contains(" result=failed domain=") }, "\(fixture.lines)")
        XCTAssertFalse(FileManager.default.fileExists(atPath: try XCTUnwrap(fixture.storage.preferencesURL).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: try XCTUnwrap(fixture.storage.catalogURL).path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: fixture.support.path), ["preferences.json"],
                       "a failed copy leaves nothing beside its destination")
        XCTAssertNil(fixture.defaults.stringArray(forKey: "hiddenRecentRoots"))

        // Still failing at the next launch: tried again, not said again.
        XCTAssertNil(run(&fixture))
        XCTAssertEqual(fixture.lines.count, 8)

        // Mended: everything is carried, and nothing that already succeeded runs twice.
        try preferences.write(to: fixture.framePreferences)
        try defaultsFile.write(to: fixture.frameDefaults)
        try relay.write(to: fixture.relayPreferences)
        for (suffix, data) in storeFiles { try data?.write(to: URL(fileURLWithPath: fixture.groupStore.path + suffix)) }
        XCTAssertNil(run(&fixture))
        XCTAssertEqual(fixture.lines.dropFirst(8).map { $0.components(separatedBy: " ").last }, Array(repeating: "result=copied", count: 1)
            + ["result=done", "result=done", "result=copied"])
        try assertCatalog(fixture)
        XCTAssertNil(run(&fixture))
        XCTAssertEqual(fixture.lines.count, 12)
        assertQuiet(fixture)
    }

    /// A place that cannot be read is not taken for one with nothing in it: the parts that read it fail, the person is
    /// told, and they are carried once it can be read.
    func testAnUnreadableSourceFailsItsPartsAndIsCarriedOnceReadable() throws {
        var fixture = try makeFixture()
        let library = fixture.appData.appendingPathComponent("Library", isDirectory: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: library.path)
        addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: library.path) }

        XCTAssertEqual(run(&fixture), ReaderCarryOver.failureMessage)
        XCTAssertEqual(fixture.lines, [
            "preferences source=app-container result=failed domain=NSPOSIXErrorDomain code=13",
            "plugins source=app-container result=failed domain=NSPOSIXErrorDomain code=13",
            "defaults source=app-container result=failed domain=NSPOSIXErrorDomain code=13",
            "catalog source=group-container roots=3 favourites=3 opened=2 baselines=2 result=copied"
        ])
        XCTAssertFalse(FileManager.default.fileExists(atPath: try XCTUnwrap(fixture.storage.preferencesURL).path))
        XCTAssertNil(fixture.defaults.stringArray(forKey: "hiddenRecentRoots"))
        XCTAssertTrue(fixture.defaults.bool(forKey: "frameViewer.readAccess.v1"), "a failed part changes nothing")

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: library.path)
        XCTAssertNil(run(&fixture), "told once")
        XCTAssertEqual(Array(fixture.lines.dropFirst(4)), [
            "preferences source=app-container result=copied",
            "plugins source=app-container filled=3 result=done",
            "defaults source=app-container keys=4 result=done"
        ])
        try assertCatalog(fixture)
        assertQuiet(fixture)
    }

    /// A catalog written before the change-marker models existed is carried with its rows and gains the new models.
    func testACatalogFromAnEarlierSchemaIsCarried() throws {
        var fixture = try makeFixture(earlierApp: false)
        try FileManager.default.createDirectory(at: fixture.groupStore.deletingLastPathComponent(), withIntermediateDirectories: true)
        let rootID = UUID()
        try autoreleasepool {
            let previous = Schema([LibraryRootRecord.self, FavoriteRecord.self])
            let container = try ModelContainer(for: previous, configurations: ModelConfiguration(schema: previous, url: fixture.groupStore))
            container.mainContext.insert(LibraryRootRecord(id: rootID, displayName: "Archive Box", bookmarkData: Data([9, 9])))
            container.mainContext.insert(FavoriteRecord(rootID: rootID, relativePath: "a.png", isFavorite: true))
            try container.mainContext.save()
        }
        XCTAssertNil(run(&fixture))
        XCTAssertEqual(fixture.lines.last,
                       "catalog source=group-container roots=1 favourites=1 opened=0 baselines=0 result=copied")
        let container = try FrameCatalogStore.open(at: try XCTUnwrap(fixture.storage.catalogURL)), context = container.mainContext
        XCTAssertEqual(try context.fetch(FetchDescriptor<LibraryRootRecord>()).map(\.id), [rootID])
        XCTAssertEqual(try context.fetch(FetchDescriptor<FavoriteRecord>()).map(\.relativePath), ["a.png"])
        context.insert(OpenedFileRecord(rootID: rootID, relativePath: "a.png", openedAt: .now))
        try context.save()
    }

    // MARK: Fixtures

    private func run(_ fixture: inout Fixture) -> String? {
        var lines: [String] = []
        let message = ReaderCarryOver(
            locations: .init(appData: fixture.appData, groupContainer: { [group = fixture.group] in group }),
            storage: fixture.storage, preferencesURL: fixture.relayPreferences, defaults: fixture.defaults,
            log: { lines.append($0) }).run()
        fixture.lines += lines
        return message
    }

    private func makeApp(_ fixture: Fixture) -> RelayBarComposition {
        let defaults = fixture.defaults
        return RelayBarComposition(defaults: defaults, preferencesURL: fixture.relayPreferences, showsWindows: false,
            makeCatalog: { RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent")) },
            makeTunnels: { TunnelStore(defaults: defaults, persistsRetryLimit: false) },
            makeUpdates: { _ in UnavailableUpdateService() }, loginService: LoginItemServiceSpy(status: .notRegistered),
            readerStorage: fixture.storage)
    }

    /// The earlier app's containers as it left them, and RelayBar's preferences and defaults as the person has them.
    private func makeFixture(earlierApp: Bool = true) throws -> Fixture {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderCarryOver-\(UUID())", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let suite = "ReaderCarryOver.\(UUID())"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let studio = root.appendingPathComponent("Library Folders/Studio Shots", isDirectory: true)
        let gone = root.appendingPathComponent("Library Folders/Moved Away", isDirectory: true)
        var fixture = Fixture(root: root, appData: root.appendingPathComponent("Earlier/Containers/Data", isDirectory: true),
                              group: root.appendingPathComponent("Earlier/Group", isDirectory: true),
                              support: root.appendingPathComponent("Support", isDirectory: true), defaults: defaults, studio: studio,
                              secrets: [])
        fixture.secrets = [root.path, studio.path, gone.path, "Studio Shots", "Moved Away", "Broken Drive", "Notes/plan.md",
                           "cover.png", "/srv/media", "brief.md", "ReaderCarryOver", "Library Folders", "Earlier", "/"]

        // RelayBar as the person has it: its own choices, one stored for a reader plugin, and the retired ones.
        try FileManager.default.createDirectory(at: fixture.support, withIntermediateDirectories: true)
        let relay = #"{"version":1,"preferences":{"automaticallyChecksForUpdates":false,"previews":{},"retryLimit":4,"plugins":{"comments":true,"frame":true}}}"#
        try Data(relay.utf8).write(to: fixture.relayPreferences)
        defaults.set(true, forKey: "showsMediaInfo")
        defaults.set(true, forKey: "frameViewer.readAccess.v1")
        guard earlierApp else { return fixture }

        // The earlier app's preference document, with the plugin choices it used to keep.
        var document = FramePreferenceDocument()
        document.recentFiles = [fixture.studioID.uuidString: ["Notes/plan.md", "cover.png"], fixture.remoteID.uuidString: ["/srv/media/brief.md"]]
        document.lastLibrary = fixture.studioID.uuidString
        document.display.showsMediaInfo = false
        document.display.layouts = [fixture.studioID.uuidString: .contactSheet]
        document.previews = ["video": .init(enabled: false, maximumBytes: 1_000_000)]
        document.importedDocumentLayouts = true
        var preferences = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(document)) as? [String: Any])
        preferences["plugins"] = ["comments": false, "prompt-search": false, "paper": false, "more-images": false]
        let saved = try JSONSerialization.data(withJSONObject: ["version": 1, "preferences": preferences], options: [.prettyPrinted, .sortedKeys])
        try FileManager.default.createDirectory(at: fixture.framePreferences.deletingLastPathComponent(), withIntermediateDirectories: true)
        try saved.write(to: fixture.framePreferences)
        try saved.write(to: fixture.framePreferences.appendingPathExtension("previous"))

        // Its defaults: the keys the reader reads, and others it does not.
        let frameDefaults: [String: Any] = [
            "hiddenRecentRoots": [fixture.goneID.uuidString], "showsMediaInfo": false, "documentLayoutMigrated": true,
            "layout.\(fixture.studioID.uuidString)": "contactSheet", "contactSheetThumbnailWidth": 200.0,
            "NSWindow Frame main": "0 0 1280 800", "NSNavLastRootDirectory": studio.path
        ]
        try FileManager.default.createDirectory(at: fixture.frameDefaults.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: frameDefaults, format: .binary, options: 0).write(to: fixture.frameDefaults)

        // Its catalog, in the app group's container: a root that can be read, one that has moved away and one whose
        // bookmark cannot be read; favourites on a local root and a remote one; opened files and baselines.
        try FileManager.default.createDirectory(at: studio, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: gone, withIntermediateDirectories: true)
        // Bookmarks in a form the catalog's own does not resolve, as the earlier app's are not in RelayBar.
        fixture.bookmarks = [fixture.studioID: try studio.bookmarkData(), fixture.goneID: try gone.bookmarkData(),
                             fixture.brokenID: Data("not a bookmark".utf8)]
        try FileManager.default.removeItem(at: gone)
        try FileManager.default.createDirectory(at: fixture.groupStore.deletingLastPathComponent(), withIntermediateDirectories: true)
        try autoreleasepool {
            let container = try FrameCatalogStore.open(at: fixture.groupStore), context = container.mainContext
            context.insert(LibraryRootRecord(id: fixture.studioID, displayName: "Studio Shots",
                                             bookmarkData: try XCTUnwrap(fixture.bookmarks[fixture.studioID]),
                                             lastOpenedAt: Date(timeIntervalSince1970: 1_800_000_000)))
            context.insert(LibraryRootRecord(id: fixture.goneID, displayName: "Moved Away",
                                             bookmarkData: try XCTUnwrap(fixture.bookmarks[fixture.goneID])))
            context.insert(LibraryRootRecord(id: fixture.brokenID, displayName: "Broken Drive",
                                             bookmarkData: try XCTUnwrap(fixture.bookmarks[fixture.brokenID])))
            context.insert(FavoriteRecord(rootID: fixture.studioID, relativePath: "cover.png", isFavorite: true))
            context.insert(FavoriteRecord(rootID: fixture.studioID, relativePath: "Notes/plan.md", isFavorite: false))
            context.insert(FavoriteRecord(rootID: fixture.remoteID, relativePath: "/srv/media/brief.md", isFavorite: true))
            context.insert(OpenedFileRecord(rootID: fixture.studioID, relativePath: "Notes/plan.md", openedAt: Date(timeIntervalSince1970: 1_800_000_100)))
            context.insert(OpenedFileRecord(rootID: fixture.remoteID, relativePath: "/srv/media/brief.md", openedAt: Date(timeIntervalSince1970: 1_800_000_200)))
            context.insert(FolderBaselineRecord(rootID: fixture.studioID, folderPath: "", baseline: Date(timeIntervalSince1970: 1_700_000_000)))
            context.insert(FolderBaselineRecord(rootID: fixture.remoteID, folderPath: "/srv/media", baseline: Date(timeIntervalSince1970: 1_700_000_500)))
            try context.save()
        }
        return fixture
    }

    private func assertCatalog(_ fixture: Fixture, file: StaticString = #filePath, line: UInt = #line) throws {
        let container = try FrameCatalogStore.open(at: try XCTUnwrap(fixture.storage.catalogURL)), context = container.mainContext
        let roots = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<LibraryRootRecord>()).map { ($0.id, $0) })
        XCTAssertEqual(Set(roots.keys), [fixture.studioID, fixture.goneID, fixture.brokenID], file: file, line: line)
        XCTAssertEqual(roots[fixture.studioID]?.displayName, "Studio Shots", file: file, line: line)
        XCTAssertEqual(roots[fixture.studioID]?.lastOpenedAt, Date(timeIntervalSince1970: 1_800_000_000), file: file, line: line)
        // Every bookmark is the one the earlier app kept, byte for byte; the reader finds each folder when it is used.
        XCTAssertEqual(roots.mapValues(\.bookmarkData), fixture.bookmarks, file: file, line: line)
        let favorites = try context.fetch(FetchDescriptor<FavoriteRecord>())
        XCTAssertEqual(Set(favorites.map(\.key)), [FavoriteRecord.makeKey(rootID: fixture.studioID, relativePath: "cover.png"),
                                                   FavoriteRecord.makeKey(rootID: fixture.studioID, relativePath: "Notes/plan.md"),
                                                   FavoriteRecord.makeKey(rootID: fixture.remoteID, relativePath: "/srv/media/brief.md")],
                       file: file, line: line)
        XCTAssertEqual(Set(favorites.filter(\.isFavorite).map(\.relativePath)), ["cover.png", "/srv/media/brief.md"], file: file, line: line)
        let opened = try context.fetch(FetchDescriptor<OpenedFileRecord>())
        XCTAssertEqual(Set(opened.map(\.key)), [FavoriteRecord.makeKey(rootID: fixture.studioID, relativePath: "Notes/plan.md"),
                                                FavoriteRecord.makeKey(rootID: fixture.remoteID, relativePath: "/srv/media/brief.md")],
                       file: file, line: line)
        let baselines = try context.fetch(FetchDescriptor<FolderBaselineRecord>())
        XCTAssertEqual(Set(baselines.map(\.baseline)), [Date(timeIntervalSince1970: 1_700_000_000), Date(timeIntervalSince1970: 1_700_000_500)],
                       file: file, line: line)
    }

    /// Fixed words and numbers only: no fixture name, no path, nothing a person wrote.
    private func assertQuiet(_ fixture: Fixture, file: StaticString = #filePath, line: UInt = #line) {
        let shape = try! NSRegularExpression(pattern: #"^[a-z]+( [a-z]+=[A-Za-z0-9.-]+)+$"#)
        for text in fixture.lines {
            XCTAssertNotNil(shape.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), text, file: file, line: line)
            for secret in fixture.secrets { XCTAssertFalse(text.contains(secret), "\(text) holds \(secret)", file: file, line: line) }
        }
    }

    /// Every file under `folder`, with its size, modification date and digest. SQLite's shared-memory index is left
    /// out: every reader of a database in write-ahead mode records its read in it, the earlier app included, and it
    /// holds no records. The store and its log are compared byte for byte.
    private func snapshot(_ folder: URL) throws -> [String: String] {
        var files: [String: String] = [:]
        let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]
        guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { return [:] }
        for case let url as URL in walk where !url.lastPathComponent.hasSuffix("-shm") {
            let values = try url.resourceValues(forKeys: Set(keys))
            let relative = String(url.path.dropFirst(folder.path.count))
            guard values.isRegularFile == true else { files[relative] = "folder"; continue }
            let digest = SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
            files[relative] = "\(values.fileSize ?? -1) \(values.contentModificationDate?.timeIntervalSince1970 ?? 0) \(digest)"
        }
        return files
    }
}
