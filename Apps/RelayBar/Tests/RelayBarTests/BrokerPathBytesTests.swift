import Foundation
import RemoteHostContracts
import XCTest
@testable import ReaderKit
@testable import RelayBar

/// The broker's containment and equality checks compare remote paths by byte. A name that starts with a combining mark
/// directly in the opened folder is inside it (as characters "/" and the mark are one, so it was refused); a root or a
/// path in the other Unicode spelling of a listed name is another folder or file (as characters they were equal, so it
/// was taken). Everything else refused before is refused still. No window, app or real host is involved.
@MainActor final class BrokerPathBytesTests: XCTestCase {
    private let mark = "\u{0301}"
    /// The same folder name, decomposed (as listed) and precomposed (another name on the host).
    private let nfd = "/srv/cafe\u{0301}", nfc = "/srv/caf\u{00E9}"

    private struct Fixture {
        let broker: RemoteFileBroker
        let session: RemoteFileBroker.Session
        let source: HostSource
        let host: ByteHost
    }

    private func fixture() throws -> Fixture {
        let suite = "BrokerPathBytes-\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let catalog = RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent"))
        _ = try catalog.add(name: "Fixture", sshHost: "fixture.invalid")
        let host = ByteHost()
        host.folders = [
            ("/a/b", ["\(mark)x.jpg", "\(mark)x.md", "plain.jpg", "sub/"]),
            ("/a/b/sub", ["\(mark)y.jpg"]),
            ("/a/bc", ["s.jpg", "s.md"]),
            ("/a", ["top.jpg", "b/", "bc/"]),
            (nfd, ["n.jpg", "n.md"]),
            ("/", ["\(mark)root.jpg"])
        ]
        let broker = RemoteFileBroker(catalog: catalog, tunnels: { [] }, makeService: { host })
        let session = broker.openSession { _ in }
        addTeardownBlock { session.close(); broker.stop() }
        return Fixture(broker: broker, session: session, source: try XCTUnwrap(session.catalog().sources.first), host: host)
    }

    private func library(_ f: Fixture, _ path: String) async throws -> UUID {
        let listing = try await f.session.list(sourceID: f.source.id, path: path, openLibrary: true, recheck: false)
        return try XCTUnwrap(listing.libraryID)
    }

    private func refusal(_ call: () async throws -> some Any) async -> String? {
        do { _ = try await call(); return nil } catch { return error.localizedDescription }
    }
    /// The typed reason a refusal carries, which is what the reader decides a retry by.
    private func reason(_ call: () async throws -> some Any) async -> HostError.Reason? {
        do { _ = try await call(); return nil } catch { return (error as? HostError)?.reason }
    }

    // MARK: Document statistics

    func testDocumentStatisticsTakeAMarkNameInTheFolderAndRefuseTheOtherSpellingAndEveryEscape() async throws {
        let f = try fixture()
        func stats(_ root: String, _ paths: [String]) async -> String? {
            await refusal { try await f.session.documentStats(sourceID: f.source.id, root: root, paths: paths) }
        }
        for (root, path) in [("/a/b", "/a/b/\(mark)x.md"), ("/a/b", "/a/b/sub/\(mark)y.md"), ("/", "/\(mark)root.md"),
                             (nfd, nfd + "/n.md"), ("/a/b", "/a/b/plain.md"),
                             // Neither was refused by the character check; an empty part or a trailing slash is the
                             // host's to answer, as before.
                             ("/a/b", "/a/b//plain.md"), ("/a/b", "/a/b/plain.md/")] {
            let refused = await stats(root, [path])
            XCTAssertNil(refused, "\(path.debugDescription) in \(root.debugDescription)")
        }
        for (root, path) in [(nfc, nfd + "/n.md"), (nfd, nfc + "/n.md"), ("/a/b", "/a/bc/s.md"), ("/a/b", "/a/b"),
                             ("/a/b", "/a/b/"), ("/a/b", "/a/b/../\(mark)x.md"), ("/a/b", "/a/b/./x.md"),
                             ("/a/b", "/a/b/sub/../../x.md"), ("/a/b", "/a/x.md"), ("/a/b/../b", "/a/b/x.md"), ("/", "/")] {
            let refused = await stats(root, [path])
            XCTAssertEqual(refused, "Invalid document resources.", "\(path.debugDescription) in \(root.debugDescription)")
        }
        XCTAssertEqual(f.host.inputs.filter { $0.action == "documentStat" }.count, 7)
    }

    // MARK: Archive

    func testArchiveTakesAMarkNameInTheFolderAndRefusesTheOtherSpellingAndASibling() async throws {
        let f = try fixture()
        func archive(_ root: String, _ listingPath: String, _ name: String) async throws -> String? {
            let listing = try await f.session.list(sourceID: f.source.id, path: listingPath, openLibrary: false, recheck: false)
            let path = (listingPath == "/" ? "" : listingPath) + "/" + name
            return await refusal {
                try await f.session.change(.archive, sourceID: f.source.id, root: root, listingID: listing.id, name: name,
                                           path: path, recordID: nil)
            }
        }
        var refused = try await archive("/a/b", "/a/b", "\(mark)x.jpg")
        XCTAssertNil(refused)
        refused = try await archive("/a/b", "/a/b/sub", "\(mark)y.jpg")
        XCTAssertNil(refused)
        refused = try await archive("/", "/", "\(mark)root.jpg")
        XCTAssertNil(refused)
        refused = try await archive(nfc, nfd, "n.jpg")
        XCTAssertEqual(refused, "Asset is outside this folder.")
        refused = try await archive("/a/b", "/a/bc", "s.jpg")
        XCTAssertEqual(refused, "Asset is outside this folder.")
        refused = try await archive("/a/b", "/a", "top.jpg")
        XCTAssertEqual(refused, "Asset is outside this folder.")
        XCTAssertEqual(f.host.inputs.filter { $0.action == "archive" }.map { $0.members.map(\.path) },
                       [["/a/b/\(mark)x.jpg"], ["/a/b/sub/\(mark)y.jpg"], ["/\(mark)root.jpg"]])
        // The listed name in the other spelling is another file.
        let listing = try await f.session.list(sourceID: f.source.id, path: nfd, openLibrary: false, recheck: false)
        let other = await refusal {
            try await f.session.change(.archive, sourceID: f.source.id, root: nfd, listingID: listing.id, name: "n.jpg",
                                       path: self.nfc + "/n.jpg", recordID: nil)
        }
        XCTAssertEqual(other, "Refresh this remote folder before downloading.")
    }

    // MARK: Delete on a host with the helper

    func testHelperDeleteTakesAMarkNameAndRefusesTheOtherSpellingOfTheRootOrOfTheFile() async throws {
        let f = try fixture()
        func delete(_ root: String, _ listingPath: String, _ path: String) async throws -> String? {
            let listing = try await f.session.list(sourceID: f.source.id, path: listingPath, openLibrary: false, recheck: false)
            return await refusal {
                try await f.session.delete(sourceID: f.source.id, root: root, targets: [HostDeleteTarget(listingID: listing.id, path: path)])
            }
        }
        var refused = try await delete("/a/b", "/a/b", "/a/b/\(mark)x.jpg")
        XCTAssertNil(refused)
        refused = try await delete("/a/b", "/a/b/sub", "/a/b/sub/\(mark)y.jpg")
        XCTAssertNil(refused)
        refused = try await delete("/", "/", "/\(mark)root.jpg")
        XCTAssertNil(refused)
        for (root, listing, path) in [(nfc, nfd, nfd + "/n.jpg"), (nfd, nfd, nfc + "/n.jpg"), ("/a/b", "/a/bc", "/a/bc/s.jpg"),
                                      ("/a/b", "/a", "/a/top.jpg"), ("/a/b", "/a", "/a/b")] {
            refused = try await delete(root, listing, path)
            XCTAssertEqual(refused, "Refresh this remote folder before deleting.", "\(path.debugDescription) in \(root.debugDescription)")
        }
        XCTAssertEqual(f.host.inputs.filter { $0.action == "deleteBatch" }.compactMap { $0.batch?.first?.members.first?.path },
                       ["/a/b/\(mark)x.jpg", "/a/b/sub/\(mark)y.jpg", "/\(mark)root.jpg"])
    }

    /// What is deleted with a picture is its companions by the picture's own bytes: a sidecar spelled as the other
    /// Unicode form of its name is another file and stays out of the delete.
    func testHelperDeleteTakesOnlyTheCompanionsSpelledAsThePicture() async throws {
        let f = try fixture()
        f.host.folders.append(("/g", ["\u{e9}.jpg", "\u{e9}.jpg.json", "e\u{301}.jpg.json", "\(mark)z.jpg", "\(mark)z.jpg.json"]))
        for name in ["\u{e9}.jpg", "\(mark)z.jpg"] {
            let listing = try await f.session.list(sourceID: f.source.id, path: "/g", openLibrary: false, recheck: false)
            let refused = await refusal {
                try await f.session.delete(sourceID: f.source.id, root: "/g", targets: [HostDeleteTarget(listingID: listing.id, path: "/g/" + name)])
            }
            XCTAssertNil(refused)
        }
        let members = f.host.inputs.filter { $0.action == "deleteBatch" }.compactMap { $0.batch?.first?.members.map { Array($0.path.utf8) } }
        XCTAssertEqual(members, [["/g/\u{e9}.jpg", "/g/\u{e9}.jpg.json"].map { Array($0.utf8) },
                                 ["/g/\(mark)z.jpg", "/g/\(mark)z.jpg.json"].map { Array($0.utf8) }])
    }

    // MARK: Comments

    func testCommentsTakeAMarkNameInTheLibraryAndRefuseEveryPathOutsideIt() async throws {
        let f = try fixture()
        let opened = try await library(f, "/a/b")
        func comments(_ library: UUID, _ document: String) async -> String? {
            await refusal { try await f.session.comments(libraryID: library, document: document, text: nil, expected: nil) }
        }
        for document in ["/a/b/\(mark)x.md", "/a/b/sub/\(mark)y.md", "/a/b/plain.md"] {
            let refused = await comments(opened, document)
            XCTAssertNil(refused, document.debugDescription)
        }
        for document in ["/a/b", "/a/b/", "/a/bc/s.md", "/a/x.md", "/a/b/../\(mark)x.md", "/a/b/./x.md", "/a/b/.relaybar/comments/x.json",
                         "/a/b/\(mark)x.jpg"] {
            let refused = await comments(opened, document)
            XCTAssertEqual(refused, "Choose a document inside the opened library.", document.debugDescription)
        }
        let decomposed = try await library(f, nfd)
        var refused = await comments(decomposed, nfd + "/n.md")
        XCTAssertNil(refused)
        refused = await comments(decomposed, nfc + "/n.md")
        XCTAssertEqual(refused, "Choose a document inside the opened library.")
        let root = try await library(f, "/")
        refused = await comments(root, "/\(mark)root.md")
        XCTAssertNil(refused)
        // A library opened under the other spelling of a root is its own library, kept under its own root.
        f.host.folders.append((nfc, ["m.md"]))
        let precomposed = try await library(f, nfc)
        XCTAssertNotEqual(precomposed, decomposed)
        refused = await comments(precomposed, nfc + "/m.md")
        XCTAssertNil(refused)
        XCTAssertEqual(f.host.inputs.filter { $0.action == "readComments" }.map(\.root), ["/a/b", "/a/b", "/a/b", nfd, "/", nfc])
    }

    // MARK: Listed entries are found by byte

    func testAFetchOrDownloadOfTheOtherSpellingOfAListedNameIsRefused() async throws {
        let f = try fixture()
        let listing = try await f.session.list(sourceID: f.source.id, path: nfd, openLibrary: false, recheck: false)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("BrokerPathBytes-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let fetched = await refusal {
            try await f.session.fetch(listingID: listing.id, name: "n.jpg", path: self.nfc + "/n.jpg", into: folder) { _ in }
        }
        XCTAssertEqual(fetched, "Refresh this remote folder before downloading.")
        let fetchReason = await reason {
            try await f.session.fetch(listingID: listing.id, name: "n.jpg", path: self.nfc + "/n.jpg", into: folder) { _ in }
        }
        XCTAssertEqual(fetchReason, .staleDownload, "The reader lists again and refetches by this reason")
        let downloaded = await refusal {
            try await f.session.download(sourceID: f.source.id, path: self.nfc + "/n.jpg", directory: false,
                                         to: folder.appendingPathComponent("n.jpg")) { _, _ in }
        }
        XCTAssertEqual(downloaded, "Refresh this remote folder before downloading.")
        let folderDownload = await refusal {
            try await f.session.download(sourceID: f.source.id, path: self.nfc, directory: true,
                                         to: folder.appendingPathComponent("folder")) { _, _ in }
        }
        XCTAssertEqual(folderDownload, "Refresh this remote folder before downloading.")
        let downloadReason = await reason {
            try await f.session.download(sourceID: f.source.id, path: self.nfc, directory: true,
                                         to: folder.appendingPathComponent("folder")) { _, _ in }
        }
        XCTAssertEqual(downloadReason, .staleDownload, "The reader lists again and downloads by this reason")
        let uploadReason = await reason {
            try await f.session.upload(URL(fileURLWithPath: "/dev/null"), sourceID: f.source.id, folder: self.nfc,
                                       replacing: false) { _, _ in }
        }
        XCTAssertEqual(uploadReason, .staleUpload, "The reader lists again and uploads by this reason")
        XCTAssertTrue(f.host.transfers.isEmpty)
        // The listed spelling itself, and a mark name in the folder, are served.
        let marked = try await f.session.list(sourceID: f.source.id, path: "/a/b", openLibrary: false, recheck: false)
        _ = try await f.session.fetch(listingID: marked.id, name: "\(mark)x.md", path: "/a/b/\(mark)x.md", into: folder) { _ in }
        try await f.session.download(sourceID: f.source.id, path: nfd + "/n.jpg", directory: false,
                                     to: folder.appendingPathComponent("n.jpg")) { _, _ in }
        XCTAssertEqual(f.host.transfers, ["/a/b/\(mark)x.md", nfd + "/n.jpg"])
    }

    // MARK: The reader's own checks before the broker

    func testTheReaderAsksForStatisticsAndTakesSearchHitsForAMarkNameInTheFolder() async throws {
        let f = try fixture()
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent("BrokerPathBytes-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: cache) }
        let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost(f.session), cacheRoot: cache)
        addTeardownBlock { await client.shutdown() }
        _ = try await client.documentStats(source: f.source, root: "/a/b", paths: ["/a/b/\(mark)x.md"])
        for (root, path) in [(nfc, nfd + "/n.md"), ("/a/b", "/a/bc/s.md"), ("/a/b", "/a/b/../\(mark)x.md")] {
            do {
                _ = try await client.documentStats(source: f.source, root: root, paths: [path])
                XCTFail("Asked for \(path.debugDescription) in \(root.debugDescription)")
            } catch { XCTAssertEqual(error.localizedDescription, "Document resource limit exceeded.") }
        }
        XCTAssertEqual(f.host.inputs.filter { $0.action == "documentStat" }.compactMap(\.paths), [["/a/b/\(mark)x.md"]])

        let listed = try await client.openReviewLibrary(source: f.source, path: "/a/b")
        let library = try XCTUnwrap(listed.reviewLibrary)
        f.host.hits = [("\(mark)x.md", "/a/b/\(mark)x.md"), ("\(mark)z.md", "/a/b/\(mark)sub/\(mark)z.md")]
        let progress = try await client.searchLibrary(library, query: "x")
        XCTAssertEqual(progress.nameHits.map(\.photo.relativePath), ["/a/b/\(mark)x.md", "/a/b/\(mark)sub/\(mark)z.md"])
        XCTAssertEqual(Set(progress.nameHits.map(\.folder)), ["", "\(mark)sub"])
        for hit in [("s.md", "/a/bc/s.md"), ("x.md", "/a/b"), ("n.md", nfd + "/n.md"), ("x.md", "/a/b/\(mark)x.md")] {
            f.host.hits = [hit]
            do {
                _ = try await client.searchLibrary(library, query: "x")
                XCTFail("Took \(hit.1.debugDescription)")
            } catch { XCTAssertEqual(error.localizedDescription, "Invalid remote search entry.") }
        }
        // A comments call for a mark name at the library's top reaches the broker and is served.
        _ = try await client.comments(library, path: "\(mark)x.md", text: nil, expected: nil)
        XCTAssertEqual(f.host.inputs.last?.document, "/a/b/\(mark)x.md")
    }
}

/// A host with the helper whose folders are fixed lists of names, looked up by byte, so the decomposed and precomposed
/// spellings of a folder are two folders. Every helper call is recorded.
private final class ByteHost: RemoteFileServing, @unchecked Sendable {
    /// Each folder's path and names; a name ending in "/" is a folder. Not a dictionary: a `String` key joins the
    /// two spellings.
    var folders: [(path: String, names: [String])] = []
    var hits: [(name: String, path: String)] = []
    private(set) var inputs: [HostAssetInput] = []
    private(set) var transfers: [String] = []

    private func entries(_ path: String) throws -> [RemoteFileEntry] {
        guard let names = folders.first(where: { Array($0.path.utf8) == Array(path.utf8) })?.names else { throw HostError("No such folder.") }
        return names.map { name in
            let folder = name.hasSuffix("/"), bare = folder ? String(name.dropLast()) : name
            return RemoteFileEntry(name: bare, path: (path == "/" ? "" : path) + "/" + bare, kind: folder ? .directory : .file,
                                   size: folder ? nil : 4, modificationText: "fixture")
        }
    }

    func readerAsset(server: RemoteServer, input: HostAssetInput) async throws -> HostAssetResult {
        inputs.append(input)
        var result = HostAssetResult()
        switch input.action {
        case "list":
            result.entries = try entries(input.root).map {
                HostEntry(name: $0.name, path: $0.path, directory: $0.isDirectory, size: $0.size ?? 0, modified: "2026-01-01T00:00:00Z")
            }
        case "documentStat", "archive", "stat": result.entries = []
        case "deleteBatch": result.outcomes = input.batch?.map { HostDeleteOutcome(path: $0.members[0].path) }
        case "readComments", "saveComments":
            return try JSONDecoder().decode(HostAssetResult.self, from: Data(#"{"comments":{"fingerprint":"none"}}"#.utf8))
        case "search":
            let reply: [String: Any] = ["search": [
                "hits": hits.map { ["entry": ["name": $0.name, "path": $0.path, "directory": false, "size": 4,
                                              "modified": "2026-01-01T00:00:00Z"], "rank": 1] },
                "files": hits.count, "folders": 1, "matched": hits.count]]
            return try JSONDecoder().decode(HostAssetResult.self, from: JSONSerialization.data(withJSONObject: reply))
        default: throw HostError("No \(input.action) expected")
        }
        return result
    }
    func list(server: RemoteServer, path: String) async throws -> [RemoteFileEntry] { try entries(path) }
    func download(server: RemoteServer, entry: RemoteFileEntry, to destination: URL,
                  progress: @escaping @Sendable (Int64) -> Void) async throws {
        transfers.append(entry.path)
        try Data("byte".utf8).write(to: destination)
    }
    func prepareOriginal(server: RemoteServer, entry: RemoteFileEntry, maximumBytes: Int64,
                         progress: @escaping @Sendable (Int64) -> Void) async throws -> URL {
        transfers.append(entry.path)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ByteHost-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent(entry.name)
        try Data("byte".utf8).write(to: file)
        return file
    }
}

/// Delete on a host with no Python 3, where no check on the host follows the broker's: against a folder on this Mac,
/// read as OpenSSH's `ls -la` prints it. A file whose name starts with a combining mark is really removed; a file
/// outside the opened folder, or under the other Unicode spelling of its root, is really left on disk.
@MainActor final class NoPythonPathBytesTests: XCTestCase {
    private let mark = "\u{0301}"

    func testDeleteRemovesAMarkNameAndLeavesEveryFileOutsideTheFolderOnDisk() async throws {
        let suite = "NoPythonPathBytes.\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        addTeardownBlock { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let catalog = RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent"))
        _ = try catalog.add(name: "Fixture", sshHost: "fixture.invalid")
        let host = try NoPythonHost(folder: root.appendingPathComponent("host"))
        let broker = RemoteFileBroker(catalog: catalog, makeService: { host })
        let session = broker.openSession { XCTFail("RelayBar ended the session: \($0.localizedDescription)") }
        addTeardownBlock { await session.close(); await broker.shutdown() }
        let source = try XCTUnwrap(session.catalog().sources.first)
        let files = host.folder
        // A folder whose name the host holds decomposed; the precomposed spelling names no folder on most hosts.
        let decomposed = "cafe\u{0301}"
        for (folder, name) in [("docs", "\(mark)marked.txt"), ("docs/sub", "\(mark)inner.txt"), ("docsx", "keep.txt"),
                               (decomposed, "keep.txt")] {
            try FileManager.default.createDirectory(at: files.appendingPathComponent(folder), withIntermediateDirectories: true)
            try Data("bytes".utf8).write(to: files.appendingPathComponent(folder).appendingPathComponent(name))
        }
        func delete(_ root: String, _ listed: String, _ path: String) async throws -> [HostDeleteOutcome] {
            let listing = try await session.list(sourceID: source.id, path: listed, openLibrary: false, recheck: false)
            XCTAssertTrue(listing.limited)
            return try await session.delete(sourceID: source.id, root: root, targets: [HostDeleteTarget(listingID: listing.id, path: path)])
        }
        func exists(_ relative: String) -> Bool { FileManager.default.fileExists(atPath: files.appendingPathComponent(relative).path) }

        var outcomes = try await delete("/docs", "/docs", "/docs/\(mark)marked.txt")
        XCTAssertEqual(outcomes.map(\.path), ["/docs/\(mark)marked.txt"])
        XCTAssertNil(outcomes.first?.error)
        XCTAssertFalse(exists("docs/\(mark)marked.txt"), "the file named with a leading combining mark is deleted")
        outcomes = try await delete("/docs", "/docs/sub", "/docs/sub/\(mark)inner.txt")
        XCTAssertNil(outcomes.first?.error)
        XCTAssertFalse(exists("docs/sub/\(mark)inner.txt"))

        for (root, listed, path) in [("/docs", "/docsx", "/docsx/keep.txt"),
                                     ("/caf\u{00E9}", "/\(decomposed)", "/\(decomposed)/keep.txt"),
                                     ("/\(decomposed)", "/\(decomposed)", "/caf\u{00E9}/keep.txt")] {
            do {
                _ = try await delete(root, listed, path)
                XCTFail("Deleted \(path.debugDescription) under \(root.debugDescription)")
            } catch {
                XCTAssertEqual(error.localizedDescription, "Refresh this remote folder before deleting.")
                XCTAssertEqual((error as? HostError)?.reason, .staleDelete, "The reader resends by this reason, not by the words")
            }
        }
        XCTAssertTrue(exists("docsx/keep.txt"), "a file in a sibling folder that shares the prefix is left")
        XCTAssertTrue(exists("\(decomposed)/keep.txt"), "a file under the other spelling of the root is left")
        let actions = await host.takeActions()
        XCTAssertEqual(actions.filter { $0.hasPrefix("rm") },
                       ["rm /docs/\(mark)marked.txt", "rm /docs/sub/\(mark)inner.txt"])
    }
}

/// RelayBar's reading of `ls -la` over SFTP finds the "/" between a folder and its names by byte.
final class SFTPListingPathBytesTests: XCTestCase {
    private let mark = "\u{0301}"

    func testAnAbsoluteListingKeepsANameThatStartsWithACombiningMark() throws {
        let line = "-rw-r--r-- 1 alice staff 4 Aug 24 12:00 /srv/docs/\(mark)notes.md"
        let entries = try SFTPListingParser.parse(line, parentPath: "/srv/docs")
        XCTAssertEqual(entries.map(\.name), ["\(mark)notes.md"])
        XCTAssertEqual(entries.map(\.path), ["/srv/docs/\(mark)notes.md"])
        let root = try SFTPListingParser.parse("-rw-r--r-- 1 alice staff 4 Aug 24 12:00 /\(mark)notes.md", parentPath: "/")
        XCTAssertEqual(root.map(\.path), ["/\(mark)notes.md"])
    }

    func testANameHoldingASlashBeforeACombiningMarkIsNotListed() throws {
        // As characters "/" and the mark are one, so this name passed the "no slash" rule and its path left the folder.
        let lines = ["-rw-r--r-- 1 alice staff 4 Aug 24 12:00 ../\(mark)outside.md",
                     "-rw-r--r-- 1 alice staff 4 Aug 24 12:00 sub/\(mark)inner.md",
                     "-rw-r--r-- 1 alice staff 4 Aug 24 12:00 kept.md"]
        let entries = try SFTPListingParser.parse(lines.joined(separator: "\n"), parentPath: "/srv/docs")
        XCTAssertEqual(entries.map(\.path), ["/srv/docs/kept.md"])
    }

    func testAListingOfAnotherFolderOrSpellingIsMalformed() {
        for line in ["-rw-r--r-- 1 alice staff 4 Aug 24 12:00 /srv/docsx/a.md",
                     "-rw-r--r-- 1 alice staff 4 Aug 24 12:00 /srv/caf\u{00E9}/a.md"] {
            let parent = line.contains("docsx") ? "/srv/docs" : "/srv/cafe\u{0301}"
            XCTAssertThrowsError(try SFTPListingParser.parse(line, parentPath: parent), line)
        }
    }

    func testAPathIsFoundOnlyUnderItsOwnSpellingAndARootNameIsAPath() throws {
        XCTAssertNil(RemotePath.validationMessage(for: "/\(mark)notes.md"))
        XCTAssertNotNil(RemotePath.validationMessage(for: "\(mark)/notes.md"))
        let decomposed = "/srv/cafe\u{0301}/a.md", precomposed = "/srv/caf\u{00E9}/a.md"
        guard case .file(let entry) = try SFTPListingParser.parsePath("-rw-r--r-- 1 alice staff 4 Aug 24 12:00 \(decomposed)",
                                                                       path: decomposed) else { return XCTFail("not a file") }
        XCTAssertEqual(entry.path, decomposed)
        XCTAssertThrowsError(try SFTPListingParser.parsePath("-rw-r--r-- 1 alice staff 4 Aug 24 12:00 \(precomposed)", path: decomposed))
        guard case .file(let atRoot) = try SFTPListingParser.parsePath("-rw-r--r-- 1 alice staff 4 Aug 24 12:00 /\(mark)n.md",
                                                                        path: "/\(mark)n.md") else { return XCTFail("not a file") }
        XCTAssertEqual(atRoot.name, "\(mark)n.md")
    }
}
