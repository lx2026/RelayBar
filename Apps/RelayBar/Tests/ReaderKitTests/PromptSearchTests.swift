import RemoteHostContracts
import Composition
import PreviewSupport
import ReaderCore
import XCTest
@testable import ReaderKit

/// Prompt Search after Task 091: it no longer owns a field, a query or a menu item. It is a source of text for the
/// core library search, reading an image's or a video's companions and a PNG's text as before; with it off, an image
/// matches by name only.
@MainActor
final class PromptSearchTests: XCTestCase {
    private let source = HostSource(id: String(repeating: "c", count: 64), name: "Search fixture")

    /// A remote asset in `/photos` with one JSON companion of the given size and listing modification time.
    private func remotePhoto(_ name: String, companionSize: Int64 = 20, companionModified: String = "1") -> PhotoItem {
        let path = "/photos/" + name
        let companionName = (name as NSString).deletingPathExtension + ".json"
        let companionPath = "/photos/" + companionName
        let companion = AssetFile(url: URL(fileURLWithPath: "/fixture" + companionPath), relativePath: companionPath,
                                  size: companionSize, modifiedAt: nil, identifier: nil)
        var photo = PhotoItem(id: path, rootID: UUID(), url: URL(fileURLWithPath: "/fixture" + path), relativePath: path,
                              folderRelativePath: "/photos", name: name, format: .jpeg, fileSize: 10, createdAt: nil,
                              modifiedAt: nil, fileIdentifier: nil, companions: [companion])
        photo.remote = RemoteAssetReference(source: source, listingID: UUID(),
                                            entry: HostEntry(name: name, path: path, directory: false, size: 10, modified: "1"),
                                            companions: [HostEntry(name: companionName, path: companionPath, directory: false,
                                                                     size: companionSize, modified: companionModified)])
        return photo
    }

    /// Prompt Search's nodes: on this Mac and in the remote realm.
    static let promptSearchIDs: Set<String> = ["prompt-search", "remote/prompt-search"]

    /// Every feature's generation except the plugin's own.
    private func generations(_ composition: ReaderComposition, excluding plugin: PluginDescriptor) -> [String: UInt64] {
        let own = Set(composition.runtime.graph.nodes.filter { $0.plugin == plugin.id }.map(\.id))
        let others = composition.runtime.statuses.filter { !own.contains($0.id) && !Self.promptSearchIDs.contains($0.id) }
        return Dictionary(uniqueKeysWithValues: others.map { ($0.id, $0.generation) })
    }

    private func names(_ store: LibraryStore) -> Set<String> { Set(store.searchState.searchResults.map(\.photo.name)) }

    private func promptLibrary() throws -> URL {
        let root = try makeSearchLibrary(self, [
            "harbor.jpg": "jpeg", "harbor.json": #"{"prompt": "golden harbor at dusk"}"#,
            "terrace.jpg": "jpeg", "terrace.txt": "Café terrace on a rainy evening",
            "plain.jpg": "jpeg",
        ])
        try pngData(text: "golden retriever on a beach").write(to: root.appendingPathComponent("retriever.png"))
        return root
    }

    func testImagesMatchByTheirCompanionsAndPNGTextWhileThePluginIsOnAndByNameWhenItIsOff() async throws {
        let (store, catalog) = try await openSearchStore(self, try promptLibrary())
        defer { withExtendedLifetime(catalog) {} }
        let composition = store.previews, plugin = PreviewPlugins.promptSearch
        try await searchAndSettle(store, "golden")
        XCTAssertEqual(names(store), ["harbor.jpg", "retriever.png"])
        XCTAssertTrue(store.searchState.searchResults.allSatisfy(\.isTextMatch))
        try await searchAndSettle(store, "golden HARBOR")
        XCTAssertEqual(names(store), ["harbor.jpg"])
        try await searchAndSettle(store, "cafe evening")
        XCTAssertEqual(names(store), ["terrace.jpg"])
        try await searchAndSettle(store, "plain")
        XCTAssertEqual(names(store), ["plain.jpg"], "The file name is searched by the core search")
        try await searchAndSettle(store, "zebra")
        XCTAssertEqual(names(store), [])
        let others = generations(composition, excluding: plugin)
        try await composition.setPlugin(plugin, enabled: false)
        XCTAssertTrue(store.searchState.isSearchAvailable, "Search is core: the field stays without the plugin")
        XCTAssertEqual(store.searchState.searchQuery, "zebra", "Switching the plugin keeps the query")
        try await searchAndSettle(store, "golden")
        XCTAssertEqual(names(store), [], "With Prompt Search off an image's text is not searched")
        try await searchAndSettle(store, "harbor")
        XCTAssertEqual(names(store), ["harbor.jpg"], "and it still matches by name")
        XCTAssertEqual(store.searchState.searchText.count(from: "prompt-search"), 0, "Its text left memory with it")
        for id in Self.promptSearchIDs { XCTAssertNil(composition.runtime.status(id)) }
        XCTAssertEqual(generations(composition, excluding: plugin), others, "Nothing else reloaded")
        try await composition.setPlugin(plugin, enabled: true)
        try await settleSearch(store)
        try await searchAndSettle(store, "retriever beach")
        XCTAssertEqual(names(store), ["retriever.png"])
        XCTAssertEqual(generations(composition, excluding: plugin), others)
    }

    func testBorrowedDocumentBatchValidatesEachFileAndWaitsForAnOpen() async throws {
        let root = try makeSearchLibrary(self, ["first.md": "first", "kept.md": "kept"])
        let (store, catalog) = try await openSearchStore(self, root)
        defer { withExtendedLifetime(catalog) {} }
        let feature = try SearchSourceProbe(store.previews.runtime, "documents")
        let first = try XCTUnwrap(store.files(in: "").first { $0.name == "first.md" })
        let kept = try XCTUnwrap(store.files(in: "").first { $0.name == "kept.md" })
        let outside = try makeSearchLibrary(self, ["other.md": "outside"])
        let other = try AssetFile.snapshot(outside.appendingPathComponent("other.md"), relativePath: "other.md")
        let foreign = FileScanner.item(other, rootID: first.rootID, format: .markdown)
        try Data("other".utf8).write(to: first.url, options: .atomic)
        let priority = store.previews.searchReadPriority
        priority.setOpening(true)
        defer { priority.setOpening(false) }
        var finished = false
        let task = Task {
            defer { finished = true }
            return try await SearchReadPriority.$current.withValue(priority) {
                try await feature.readBatch([first, kept, foreign])
            }
        }
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertFalse(finished)
        priority.setOpening(false)
        let values = try await task.value
        XCTAssertEqual(values.map { $0?.text }, [nil, "kept", nil])
    }

    /// Every source reads a file's bytes through the search's one access, which opens the file and then checks that
    /// the open file is the entry that was listed and checked. A file swapped for another of the same size and date
    /// right after it is opened is refused; only its device and inode tell the two apart.
    func testAFileSwappedForAnotherAfterItIsOpenedIsNotRead() async throws {
        let root = try makeSearchLibrary(self, ["swap.md": "original"])
        let (store, catalog) = try await openSearchStore(self, root)
        defer { withExtendedLifetime(catalog) {} }
        let feature = try SearchSourceProbe(store.previews.runtime, "documents")
        let listed = try XCTUnwrap(store.files(in: "").first { $0.name == "swap.md" })
        let snapshot = try AssetFile.snapshot(listed.url, relativePath: "swap.md")
        let asset = AssetFile(url: snapshot.url, relativePath: snapshot.relativePath, size: snapshot.size,
                              modifiedAt: snapshot.modifiedAt, identifier: nil)
        let item = FileScanner.item(asset, rootID: listed.rootID, format: .markdown)
        let read = try await feature.read(item)
        XCTAssertEqual(read?.text, "original", "the listed file is read")

        let url = asset.url, date = try XCTUnwrap(asset.modifiedAt)
        let swap: @Sendable () throws -> Void = {
            try FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appendingPathComponent(".old"))
            try Data("replaced".utf8).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        }
        let swapped = try? await feature.read(item, afterOpening: swap)
        XCTAssertNil(swapped?.text, "a file swapped after it was opened is not read")
        XCTAssertNoThrow(try asset.validate(), "the new file matches the listing in all but its identity")
    }

    func testTheSharedDescriptionSaysThePluginAddsTheTextOfImages() {
        XCTAssertEqual(PreviewPlugins.promptSearch.summary, PreviewPlugins.promptSearch.summary)
        XCTAssertEqual(PreviewPlugins.promptSearch.summary, "Lets search find images by the words in their prompts and notes.")
    }

    func testThePluginsNodesAreOnThisMacAndInTheRemoteRealm() async throws {
        let composition = ReaderComposition(remoteSession: SessionDoubles())
        try await composition.start()
        await composition.runtime.settled()
        let stamped = Set(composition.runtime.graph.nodes.filter { $0.plugin == PreviewPlugins.promptSearch.id }.map(\.id))
        XCTAssertEqual(stamped, Self.promptSearchIDs)
        await composition.stop()
    }

    func testTheWholeCompanionIsReadAndNeverTheSentenceShownForABinaryOne() async throws {
        let padding = String(repeating: "node ", count: 12_000)
        let root = try makeSearchLibrary(self, ["workflow.jpg": "jpeg", "workflow.txt": padding + "lighthouse", "binary.jpg": "jpeg"])
        try Data([0x00, 0x01, 0x02, 0x03]).write(to: root.appendingPathComponent("binary.txt"))
        let (store, catalog) = try await openSearchStore(self, root)
        defer { withExtendedLifetime(catalog) {} }
        try await searchAndSettle(store, "lighthouse")
        XCTAssertEqual(names(store), ["workflow.jpg"])
        try await searchAndSettle(store, "preview")
        XCTAssertEqual(names(store), [], "The sentence for a binary companion is not searched")
    }

    func testAnEditThatKeepsTheSizeChangesTheStampSoTheTextIsReadAgain() throws {
        let root = try makeSearchLibrary(self, ["note.jpg": "jpeg", "note.txt": "alpha"])
        let rootID = UUID()
        let before = try FileScanner.scan(rootURL: root, rootID: rootID).photos
        let notes = root.appendingPathComponent("note.txt")
        try Data("bravo".utf8).write(to: notes)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 120)], ofItemAtPath: notes.path)
        let after = try FileScanner.scan(rootURL: root, rootID: rootID).photos
        XCTAssertEqual(after.first?.companions.first?.size, before.first?.companions.first?.size)
        let kinds = KindCatalog(extensions: ReaderTestHost.plugins.readerExtensions)
        XCTAssertTrue(ReaderPromptSearch.reads(try XCTUnwrap(after.first).searchFile, kinds: kinds))
        // Prompt Search's stamp is the group's: the asset's and its companions' content identifiers.
        XCTAssertNotEqual(try XCTUnwrap(before.first).searchFile.groupStamp, try XCTUnwrap(after.first).searchFile.groupStamp)
        // A companion added or renamed changes it too.
        var renamed = try XCTUnwrap(after.first)
        renamed.companions = []
        XCTAssertNotEqual(renamed.searchFile.groupStamp, try XCTUnwrap(after.first).searchFile.groupStamp)
    }

    func testTheRemoteRealmReadsCompanionTextAndAWithdrawnSessionStopsARead() async throws {
        let gate = searchGate()
        addTeardownBlock { await gate.releaseAll() }
        let photos = [remotePhoto("harbor.jpg"), remotePhoto("late.jpg")]
        let files = SearchFiles(texts: [photos[0].id: "golden harbor", photos[1].id: "golden hour"], calls: SearchCalls(),
                                hold: { photo, _ in if photo.name == "late.jpg" { await gate.wait() } })
        let session = SessionDoubles(files: files)
        let composition = ReaderComposition(remoteSession: session)
        try await composition.start()
        let feature = try SearchSourceProbe(composition.runtime, realm: "remote", "prompt-search")
        let local = try SearchSourceProbe(composition.runtime, "prompt-search")
        XCTAssertNotEqual(feature.contributor, local.contributor, "Each world has its own instance")
        let read = try await feature.read(photos[0])
        XCTAssertEqual(read?.text, "golden harbor")
        XCTAssertEqual(read?.isComplete, true)
        let pending = Task { try await feature.read(photos[1]) }
        try await gate.waitFor()
        session.withdraw()
        XCTAssertFalse(feature.isActive)
        XCTAssertTrue(local.isActive, "This Mac's instance goes on")
        await gate.releaseAll()
        do {
            _ = try await pending.value
            XCTFail("A read answered after its session was withdrawn")
        } catch {}
        await composition.stop()
    }

    func testTextShownInPlaceOfAnUnreadableOrOversizedCompanionIsNeverSearchedNorCached() async throws {
        let photos = [remotePhoto("flaky.jpg"), remotePhoto("large.jpg")]
        let texts = [photos[0].id: "golden harbor", photos[1].id: RelayRemoteClient.oversizedCompanionText]
        let files = SearchFiles(texts: texts, calls: SearchCalls(), failsFirstRead: [photos[0].id])
        let composition = ReaderComposition.fixture(files: files)
        try await composition.start()
        let feature = try SearchSourceProbe(composition.runtime, realm: "remote", "prompt-search")
        var read = try await feature.read(photos[0])
        XCTAssertEqual(read?.text, "", "The sentence for an unreadable companion is not text to search")
        XCTAssertEqual(read?.isComplete, false, "so the asset is read again next time")
        read = try await feature.read(photos[0])
        XCTAssertEqual(read?.text, "golden harbor")
        XCTAssertEqual(read?.isComplete, true)
        read = try await feature.read(photos[1])
        XCTAssertEqual(read?.text, "", "The sentence for an oversized companion is not searched")
        XCTAssertEqual(read?.isComplete, true)
        await composition.stop()
    }

    func testACancelledRemoteReadIsIncomplete() async throws {
        let gate = searchGate()
        addTeardownBlock { await gate.releaseAll() }
        let photo = remotePhoto("late.jpg")
        let files = SearchFiles(texts: [photo.id: "golden hour"], calls: SearchCalls(), hold: { _, call in
            if call == 1 { await gate.wait() }
        })
        let composition = ReaderComposition.fixture(files: files)
        try await composition.start()
        let feature = try SearchSourceProbe(composition.runtime, realm: "remote", "prompt-search")
        let cancelled = Task { try await feature.read(photo) }
        try await gate.waitFor()
        cancelled.cancel()
        await gate.release()
        if let read = try? await cancelled.value {
            XCTAssertFalse(read.isComplete, "A read cancelled part way would leave a name-only entry in the cache")
        }
        let read = try await feature.read(photo)
        XCTAssertEqual(read?.text, "golden hour")
        await composition.stop()
    }

    func testUnloadWaitsForAReadInProgressAndDropsItsResult() async throws {
        let gate = searchGate()
        addTeardownBlock { await gate.releaseAll() }
        let photo = remotePhoto("late.jpg")
        let files = SearchFiles(texts: [photo.id: "golden hour"], calls: SearchCalls(), hold: { _, _ in
            await gate.wait()
        })
        let composition = ReaderComposition.fixture(files: files)
        try await composition.start()
        let feature = try SearchSourceProbe(composition.runtime, realm: "remote", "prompt-search")
        let search = Task { try await feature.read(photo) }
        try await gate.waitFor()
        var unloaded = false
        let disable = Task {
            try await composition.exclude("remote/prompt-search", true)
            unloaded = true
        }
        for _ in 0..<500 where feature.isActive { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(feature.isActive)
        XCTAssertFalse(unloaded, "The feature finished unloading while a read was still running")
        await gate.release()
        do {
            _ = try await search.value
            XCTFail("A withdrawn feature returned text")
        } catch {}
        try await disable.value
        XCTAssertTrue(unloaded)
        XCTAssertNil(composition.runtime.status("remote/prompt-search"))
        await composition.stop()
    }

    private func pngData(text: String) -> Data {
        var data = Data([137, 80, 78, 71, 13, 10, 26, 10])
        var payload = Data("parameters".utf8)
        payload.append(0)
        payload.append(Data(text.utf8))
        appendChunk("tEXt", payload, to: &data)
        appendChunk("IEND", Data(), to: &data)
        return data
    }

    private func appendChunk(_ type: String, _ payload: Data, to data: inout Data) {
        var length = UInt32(payload.count).bigEndian
        withUnsafeBytes(of: &length) { data.append(contentsOf: $0) }
        data.append(Data(type.utf8))
        data.append(payload)
        data.append(contentsOf: [0, 0, 0, 0])
    }
}

private func searchGate() -> KeyedGate { KeyedGate(failure: "Search read did not start", timeout: HostError("Fixture timeout")) }

/// Every companion-text read, in order.
private actor SearchCalls {
    private(set) var ids: [String] = []

    /// Records a read and returns how many times this asset has now been read.
    func record(_ id: String) -> Int {
        ids.append(id)
        return ids.filter { $0 == id }.count
    }
}

/// Answers companion text by asset id. `hold` runs before each answer with that asset's read count, and the
/// first read of an asset in `failsFirstRead` answers as a companion that could not be read.
private struct SearchFiles: RemoteFileReading {
    let texts: [String: String]
    let calls: SearchCalls
    var hold: @Sendable (PhotoItem, Int) async -> Void = { _, _ in }
    var failsFirstRead: Set<String> = []

    func resolve(_ photo: PhotoItem, includeCompanions: Bool, allowVideo: Bool, priority: Int) async throws -> PhotoItem {
        throw HostError("Fixture downloads are unavailable.")
    }
    func documentStats(source: HostSource, root: String, paths: [String]) async throws -> [HostEntry] { [] }
    func cachedMedia(_ photo: PhotoItem) async -> PhotoItem? { nil }
    func companionText(_ photo: PhotoItem) async -> [HostCompanionText] {
        let call = await calls.record(photo.id)
        await hold(photo, call)
        let name = photo.companions.first?.url.lastPathComponent ?? ""
        if call == 1, failsFirstRead.contains(photo.id) {
            return [HostCompanionText(name: name, text: RelayRemoteClient.unreadableCompanionPrefix + "The connection timed out.")]
        }
        return [HostCompanionText(name: name, text: texts[photo.id] ?? "")]
    }
    func pin(_ photo: PhotoItem?) async {}
}
