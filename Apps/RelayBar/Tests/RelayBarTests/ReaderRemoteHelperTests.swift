import PreviewSupport
import RemoteFileProtocol
import AssetGrouping
import CompositionFixtures
import AppKit
import Foundation
import XCTest
@testable import RelayBar

final class ReaderRemoteHelperTests: XCTestCase {
    func testSharedCompanionFixturesRoundTripThroughFixedPythonHelper() throws {
        for sample in CompanionGroupingFixture.all {
            let root = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appendingPathComponent("HelperGrouping-\(UUID())")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            addTeardownBlock { try? FileManager.default.removeItem(at: root) }
            for name in sample.files {
                let file = root.appendingPathComponent(name)
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(name.utf8).write(to: file)
            }
            let directories = Set(sample.files.map { ($0 as NSString).deletingLastPathComponent })
            for primary in sample.files.filter(AssetCompanionNames.isPrimary) {
                // Read fresh fingerprints after each restore, using the actual Python listing.
                let listing = try directories.sorted().flatMap { try entries(root.appendingPathComponent($0)) }
                let entry = try XCTUnwrap(listing.first { $0.path == root.appendingPathComponent(primary).path })
                let companions = RemoteFileBroker.companions(for: entry, entries: listing)
                let expected = sample.groups[primary] ?? []
                XCTAssertEqual(companions.map { String($0.path.dropFirst(root.path.count + 1)) }, expected, sample.name)
                let moved = Set([primary] + expected)
                let archived = try move(root, action: "archive", members: [entry] + companions)
                XCTAssertNil(archived.error, sample.name)
                for name in sample.files {
                    XCTAssertEqual(FileManager.default.fileExists(atPath: root.appendingPathComponent(name).path), !moved.contains(name), "\(sample.name): \(name)")
                }
                var restore = HostAssetInput(action: "restore", root: root.path)
                restore.recordID = try XCTUnwrap(archived.recordID)
                XCTAssertNil(try call(restore).error)
                for name in moved { XCTAssertEqual(try String(contentsOf: root.appendingPathComponent(name), encoding: .utf8), name) }
            }
        }
    }

    func testSymlinkedLoginHomePreservesSavedPathsAndRejectsNestedLinks() throws {
        let fixtureRoot = try fixture()
        let home = fixtureRoot.appendingPathComponent("home")
        let physical = fixtureRoot.appendingPathComponent("physical")
        let documents = physical.appendingPathComponent("documents")
        try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: home, withDestinationURL: physical)
        try Data("notes".utf8).write(to: documents.appendingPathComponent("notes.md"))
        try FileManager.default.createSymbolicLink(at: documents.appendingPathComponent("nested"),
                                                  withDestinationURL: fixtureRoot)

        let saved = home.appendingPathComponent("documents").path
        func request(_ input: HostAssetInput) throws -> HostAssetResult {
            try call(input, home: home)
        }
        let list = try request(HostAssetInput(action: "list", root: saved))
        let entries = try XCTUnwrap(list.entries, list.error ?? "")
        XCTAssertEqual(entries.map(\.path), [saved + "/notes.md"])
        let requested = saved + "/nested/physical/documents"
        let blocked = try request(HostAssetInput(action: "list", root: requested))
        let linkError = try XCTUnwrap(blocked.error)
        XCTAssertTrue(linkError.contains(requested))
        XCTAssertTrue(linkError.contains(documents.path + "/nested is a symbolic link"))
        let target = try XCTUnwrap(blocked.resolvedFolder)
        XCTAssertEqual(target, documents.path)
        let resolved = try request(HostAssetInput(action: "list", root: target))
        XCTAssertEqual(resolved.entries?.map(\.path), [documents.path + "/notes.md"])
        var fileStat = HostAssetInput(action: "stat", root: target)
        fileStat.members = try XCTUnwrap(resolved.entries)
        XCTAssertNil(try request(fileStat).error)
        let invalid = try request(HostAssetInput(action: "list", root: saved + "/notes.md/child"))
        XCTAssertNil(invalid.resolvedFolder)
        let fileError = try XCTUnwrap(invalid.error)
        XCTAssertTrue(fileError.contains(saved + "/notes.md/child"))
        XCTAssertTrue(fileError.contains(documents.path + "/notes.md: Not a directory"))
        var stat = HostAssetInput(action: "documentStat", root: saved)
        stat.paths = [saved + "/nested/a.jpg"]
        XCTAssertNotNil(try request(stat).error)

        var archive = HostAssetInput(action: "archive", root: saved)
        archive.members = entries
        let archived = try request(archive)
        let id = try XCTUnwrap(archived.recordID, archived.error ?? "")
        let collection = try request(HostAssetInput(action: "collection", root: saved))
        XCTAssertEqual(collection.records?.first?.originals, [saved + "/notes.md"])
        var restore = HostAssetInput(action: "restore", root: saved)
        restore.recordID = id
        XCTAssertNil(try request(restore).error)
        XCTAssertEqual(try String(contentsOf: documents.appendingPathComponent("notes.md"), encoding: .utf8), "notes")
    }

    func testDocumentStatBatchesChangesAndRejectsEscapes() throws {
        let root = try fixture()
        try Data("# Notes".utf8).write(to: root.appendingPathComponent("notes.md"))
        var input = HostAssetInput(action: "documentStat", root: root.path)
        input.paths = [root.appendingPathComponent("notes.md").path, root.appendingPathComponent("a.jpg").path]
        let first = try call(input)
        XCTAssertNil(first.error)
        XCTAssertEqual(first.entries?.count, 2)
        try Data("# Updated".utf8).write(to: root.appendingPathComponent("notes.md"), options: .atomic)
        let second = try call(input)
        XCTAssertNotEqual(first.entries?.first?.fingerprint, second.entries?.first?.fingerprint)
        input.paths = [root.path + "/../secret"]
        XCTAssertNotNil(try call(input).error)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link.md"), withDestinationURL: root.appendingPathComponent("notes.md"))
        input.paths = [root.appendingPathComponent("link.md").path]
        XCTAssertNotNil(try call(input).error)
        input.paths = Array(repeating: root.appendingPathComponent("notes.md").path, count: 129)
        XCTAssertNotNil(try call(input).error)
    }
    func testDocumentArchiveRestoreAndDeleteKeepSiblingDependencies() throws {
        let root = try fixture()
        for name in ["a.html", "a.md", "a.css", "a.js"] { try Data("fixture".utf8).write(to: root.appendingPathComponent(name)) }
        let listing = try entries(root)
        let page = try XCTUnwrap(listing.first { $0.name == "a.html" })
        XCTAssertTrue(RemoteFileBroker.companions(for: page, entries: listing).isEmpty)
        let image = try XCTUnwrap(listing.first { $0.name == "a.jpg" })
        XCTAssertFalse(RemoteFileBroker.companions(for: image, entries: listing).contains { ["a.html", "a.md"].contains($0.name) })
        let result = try move(root, action: "archive", members: [page])
        XCTAssertNil(result.error)
        var restore = HostAssetInput(action: "restore", root: root.path); restore.recordID = result.recordID
        XCTAssertNil(try call(restore).error)
        let current = try XCTUnwrap(try entries(root).first { $0.name == "a.html" })
        XCTAssertNil(try move(root, action: "delete", members: [current]).error)
        for name in ["a.md", "a.css", "a.js", "a.jpg"] { XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(name).path)) }
    }
    func testRemoteSearchUsesSharedRankingFixtures() throws {
        for sample in SearchRuleFixture.allCases {
            let root = try fixture()
            for path in sample.candidates {
                let url = root.appendingPathComponent(path)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data().write(to: url)
            }
            var search = HostAssetInput(action: "search", root: root.path)
            search.query = sample.query
            let reply = try call(search)
            XCTAssertNil(reply.error)
            XCTAssertEqual(reply.search?.hits.map { String($0.entry.path.dropFirst(root.path.count + 1)) }, sample.expected)
        }
    }

    func testNamesStopsAtTwentyThousandFilesWithAUsableReply() throws {
        let root = try fixture()
        for i in 0..<20_001 {
            let folder = root.appendingPathComponent("group-\(i / 1000)")
            if i.isMultiple(of: 1000) { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
            try Data().write(to: folder.appendingPathComponent("report-\(i).md"))
        }
        let reply = try call(.init(action: "names", root: root.path))
        let names = try XCTUnwrap(reply.names, reply.error ?? "")
        XCTAssertEqual(names.files.count, 19_999, "One of the 20,000 visited files was a companion.")
        XCTAssertEqual(names.modified.count, names.files.count)
        XCTAssertTrue(names.notice?.contains("File limit") == true)
        XCTAssertLessThan(try JSONEncoder().encode(reply).count, 7 * 1024 * 1024)
    }

    func testNamesScopeBoundsAndCompressedCommand() throws {
        let root = try fixture()
        for name in ["one/two/report.md", ".private/file", "build/generated", "one/photo.jpg", "one/photo.txt"] {
            let url = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: url)
        }
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: root)
        let request = HostAssetInput(action: "names", root: root.path)
        let index = try XCTUnwrap(try call(request).names)
        XCTAssertEqual(Set(index.files), ["a.jpg", "one/two/report.md", "one/photo.jpg"])
        XCTAssertEqual(index.modified.count, index.files.count)
        XCTAssertEqual(Set(index.folders), ["one", "one/two"])
        XCTAssertNil(index.notice)
        for (source, replacement) in [("3000, 20000,", "1, 20000,"), ("3000, 20000,", "3000, 1,"),
                                      ("cost > 7*1024**2", "cost > 525")] {
            let limited = try XCTUnwrap(try call(request, script: ReaderRemoteHelper.script.replacingOccurrences(of: source, with: replacement)).names)
            XCTAssertNotNil(limited.notice)
        }
        XCTAssertNotNil(try call(.init(action: "names", root: root.path + "/../")).error)
        let server = RemoteServer(id: UUID(), name: "Fixture", sshHost: "127.0.0.1", additionalArguments: [])
        let command = try XCTUnwrap(ReaderRemoteHelper.arguments(server: server, socket: nil).last)
        print("Names helper command bytes", command.utf8.count)
        XCTAssertLessThan(command.utf8.count, 16_384)
    }

    func testHostSearchScopeTextAndLimits() throws {
        let root = try fixture()
        for path in ["a/b/c/deep.md", "a/b/c/layout.html", "a/b/c/item.json", ".relaybar/private.txt",
                     "build/skip.txt", "a.jpg.txt", "notes.text"] {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("# Report\nAn éclair arrived".utf8).write(to: url)
        }
        var search = HostAssetInput(action: "search", root: root.path)
        search.query = "ECLAIR"
        let result = try XCTUnwrap(try call(search).search)
        XCTAssertEqual(Set(result.hits.map(\.entry.name)), ["deep.md", "notes.text"])
        XCTAssertTrue(result.hits.allSatisfy { $0.line == 2 && $0.snippet == "An éclair arrived" })
        for limit in ["1, 20000, 64 * 1024**2", "3000, 1, 64 * 1024**2", "3000, 20000, 0"] {
            let limited = ReaderRemoteHelper.script.replacingOccurrences(of: "3000, 20000, 64 * 1024**2", with: limit)
            XCTAssertNotNil(try call(search, script: limited).search?.notice)
        }
    }

    func testCommentSavePreservesModeAndSyncsPublishedDirectoryEntry() throws {
        let root = try fixture(), doc = root.appendingPathComponent("review.md")
        try Data().write(to: doc)
        let path = root.appendingPathComponent(".relaybar/comments/review.md.json").path
        var save = HostAssetInput(action: "saveComments", root: root.path)
        save.document = doc.path
        save.commentText = #"{"format":"relaybar-comments","version":1,"comments":[]}"#
        save.fingerprint = "none"
        // Observe successful directory fsyncs in the helper and read the already published contents there.
        let script = ReaderRemoteHelper.script.replacingOccurrences(of: "def review_document(", with: """
        real_sync = os.fsync
        def observed_sync(fd):
            real_sync(fd)
            if stat.S_ISDIR(os.fstat(fd).st_mode):
                with os.fdopen(os.open('review.md.json',os.O_RDONLY,dir_fd=fd),'rb') as saved:
                    with open(\(String(reflecting: root.appendingPathComponent("synced").path)),'wb') as trace:
                        trace.write(saved.read())
        os.fsync = observed_sync
        def review_document(
        """)
        for mode in [0o600, 0o640] {
            if mode == 0o640 {
                try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: path)
                var read = HostAssetInput(action: "readComments", root: root.path)
                read.document = doc.path
                save.fingerprint = try XCTUnwrap(try call(read).comments?.fingerprint)
                save.commentText! += " "
            }
            XCTAssertNotNil(try call(save, script: script).comments?.fingerprint)
            XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int, mode)
            XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("synced"), encoding: .utf8), save.commentText)
        }
    }

    func testRemoteCommentWritesAreBoundToExistingDocumentsAndFingerprint() throws {
        let root = try fixture(), doc = root.appendingPathComponent("report.md")
        try Data("A passage".utf8).write(to: doc)
        var save = HostAssetInput(action: "saveComments", root: root.path)
        save.document = doc.path
        save.commentText = #"{"format":"relaybar-comments","version":1,"comments":[]}"#
        save.fingerprint = "none"
        let saved = try XCTUnwrap(try call(save).comments?.fingerprint)
        let url = root.appendingPathComponent(".relaybar/comments/report.md.json")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), save.commentText)
        var read = HostAssetInput(action: "readComments", root: root.path)
        read.document = doc.path
        XCTAssertEqual(try call(read).comments?.fingerprint, saved)
        XCTAssertEqual(try call(save).comments?.conflict, true)
        let original = try Data(contentsOf: url)
        save.fingerprint = saved
        for invalid in ["{}", String(repeating: "a", count: 1024 * 1024 + 1)] {
            save.commentText = invalid
            XCTAssertNotNil(try call(save).error)
        }
        save.commentText = String(decoding: original, as: UTF8.self)
        for invalid in [root.path + "/missing.md", root.path + "/../document.md", root.path + "/a.jpg.json", root.path + "/.relaybar/comments/report.md.json"] {
            save.document = invalid
            XCTAssertNotNil(try call(save).error)
        }
        XCTAssertEqual(try Data(contentsOf: url), original)
        let nested = root.appendingPathComponent("nested")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: false)
        try Data().write(to: nested.appendingPathComponent("other.md"))
        try FileManager.default.createSymbolicLink(at: nested.appendingPathComponent(".relaybar"), withDestinationURL: root.appendingPathComponent(".relaybar"))
        save.document = nested.appendingPathComponent("other.md").path
        save.fingerprint = "none"
        XCTAssertNotNil(try call(save).error)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(".relaybar/comments/other.md.json").path))
    }

    private func fixture() throws -> URL {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(".build/ReaderHelperTests-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        try Data("original media".utf8).write(to: root.appendingPathComponent("a.jpg"))
        try Data("{\"prompt\":\"fixture\"}".utf8).write(to: root.appendingPathComponent("a.jpg.json"))
        return root
    }
    private func call(_ input: HostAssetInput, script: String = ReaderRemoteHelper.script, home: URL? = nil) throws -> HostAssetResult {
        let process = Process(), stdin = Pipe(), stdout = Pipe()
        process.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["READER_HELPER_PYTHON"] ?? "/usr/bin/python3")
        if let home {
            var environment = ProcessInfo.processInfo.environment
            environment["HOME"] = home.path
            process.environment = environment
        }
        process.arguments = ["-c", script]
        process.standardInput = stdin; process.standardOutput = stdout; process.standardError = FileHandle.nullDevice
        try process.run()
        try stdin.fileHandleForWriting.write(contentsOf: JSONEncoder().encode(input))
        try stdin.fileHandleForWriting.close()
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        return try JSONDecoder().decode(HostAssetResult.self, from: data)
    }
    private func entries(_ root: URL) throws -> [HostEntry] {
        let result = try call(HostAssetInput(action: "list", root: root.path))
        XCTAssertNil(result.error)
        return try XCTUnwrap(result.entries)
    }
    private func move(_ root: URL, action: String, members: [HostEntry]) throws -> HostAssetResult {
        var input = HostAssetInput(action: action, root: root.path)
        input.members = members
        return try call(input)
    }
    func testPairedArchiveRestoreAndNoClobber() throws {
        let root = try fixture(), members = try entries(root)
        let result = try move(root, action: "archive", members: members)
        XCTAssertNil(result.error)
        let id = try XCTUnwrap(result.recordID)
        XCTAssertTrue(try entries(root).isEmpty, "Managed Archive is excluded from browsing")
        let query = HostAssetInput(action: "collection", root: root.path)
        let archived = try call(query)
        XCTAssertEqual(archived.records?.first?.members.count, 2)
        var restore = HostAssetInput(action: "restore", root: root.path); restore.recordID = id
        let conflict = root.appendingPathComponent("a.jpg.json")
        try Data("existing".utf8).write(to: conflict)
        XCTAssertNotNil(try call(restore).error)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("a.jpg").path))
        XCTAssertEqual(try String(contentsOf: conflict), "existing")
        try FileManager.default.removeItem(at: conflict)
        XCTAssertNil(try call(restore).error)
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("a.jpg")), "original media")
        XCTAssertEqual(try entries(root).count, 2)
    }
    func testDeletePermanentlyRemovesMediaAndJSONWithoutCreatingAnything() throws {
        let root = try fixture()
        let result = try move(root, action: "delete", members: entries(root))
        XCTAssertNil(result.error)
        XCTAssertNil(result.recordID)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }
    func testArbitraryCompanionGroupArchiveRestoreAndPermanentDelete() throws {
        let root = try fixture()
        for name in ["a.xyz.json", "a.qqq.txt", "a.bin"] {
            try Data("companion".utf8).write(to: root.appendingPathComponent(name))
        }
        let listing = try entries(root)
        let media = try XCTUnwrap(listing.first { $0.name == "a.jpg" })
        let members = [media] + RemoteFileBroker.companions(for: media, entries: listing)
        XCTAssertEqual(members.count, 5)
        let archived = try move(root, action: "archive", members: members)
        XCTAssertNil(archived.error)
        let collection = try call(HostAssetInput(action: "collection", root: root.path))
        XCTAssertNil(collection.error)
        XCTAssertEqual(collection.records?.first?.members.count, 5)
        var restore = HostAssetInput(action: "restore", root: root.path); restore.recordID = try XCTUnwrap(archived.recordID)
        XCTAssertNil(try call(restore).error)
        let restored = try entries(root)
        let current = try XCTUnwrap(restored.first { $0.name == "a.jpg" })
        XCTAssertNil(try move(root, action: "delete", members: [current] + RemoteFileBroker.companions(for: current, entries: restored)).error)
        XCTAssertTrue(try entries(root).isEmpty)
    }
    func testBatchDeleteHundredPairsWithOneChangedAsset() throws {
        let root = try fixture()
        for index in 0..<100 {
            for suffix in [".jpg", ".jpg.json"] {
                try Data("fixture".utf8).write(to: root.appendingPathComponent("\(index)" + suffix))
            }
        }
        let listing = try entries(root)
        var input = HostAssetInput(action: "deleteBatch", root: root.path)
        input.batch = (0..<100).map { index in
            var asset = HostAssetInput(action: "delete", root: root.path)
            asset.members = listing.filter { $0.name == "\(index).jpg" || $0.name == "\(index).jpg.json" }
                .sorted { $0.name < $1.name }
            return asset
        }
        try Data("changed content".utf8).write(to: root.appendingPathComponent("40.jpg"))
        let result = try call(input)
        XCTAssertNil(result.error)
        XCTAssertEqual(result.outcomes?.count, 100)
        XCTAssertEqual(result.outcomes?.filter { $0.error != nil }.map { ($0.path as NSString).lastPathComponent }, ["40.jpg"])
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: root.path)), ["a.jpg", "a.jpg.json", "40.jpg", "40.jpg.json"])
    }
    func testStaleSameSizeFileAndSymlinksRejected() throws {
        let root = try fixture(), members = try entries(root)
        try Data("changed! media".utf8).write(to: root.appendingPathComponent("a.jpg"))
        XCTAssertNotNil(try move(root, action: "delete", members: members).error)
        XCTAssertEqual(try entries(root).count, 2, "A stale member must not delete its paired JSON")
        try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("link").path, withDestinationPath: root.path)
        XCTAssertFalse(try entries(root).contains { $0.name == "link" })
        let unsafe = try call(HostAssetInput(action: "list", root: root.appendingPathComponent("link").path))
        XCTAssertNotNil(unsafe.error)
        XCTAssertNotNil(try call(HostAssetInput(action: "list", root: root.path + "/../")).error)
    }
    func testUnmanagedArchiveAndEscapingManifestRejected() throws {
        let root = try fixture(), members = try entries(root)
        let archive = root.appendingPathComponent("Archive")
        try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: false)
        XCTAssertNotNil(try move(root, action: "archive", members: members).error)
        XCTAssertEqual(try entries(root).filter { !$0.directory }.count, 2)
        try FileManager.default.removeItem(at: archive)
        let result = try move(root, action: "archive", members: members)
        let id = try XCTUnwrap(result.recordID)
        let manifest = root.appendingPathComponent("Archive/\(id.uuidString.lowercased())/.relaybar-asset.json")
        try JSONSerialization.data(withJSONObject: ["version": 1, "originals": ["/tmp/not-this-folder.jpg"]]).write(to: manifest)
        var restore = HostAssetInput(action: "restore", root: root.path); restore.recordID = id
        XCTAssertNotNil(try call(restore).error)
    }
    func testSecondMemberFailureRollsBackFirstAndKeepsOriginals() throws {
        let root = try fixture(), members = try entries(root)
        let script = ReaderRemoteHelper.script.replacingOccurrences(of: "newfp=move_one(src,dst,fp); moved.append((dst,src,newfp))",
            with: "if len(moved)==1: raise OSError('injected failure')\n            newfp=move_one(src,dst,fp); moved.append((dst,src,newfp))")
        var input = HostAssetInput(action: "archive", root: root.path); input.members = members
        XCTAssertNotNil(try call(input, script: script).error)
        XCTAssertEqual(try entries(root).count, 2)
    }
    func testBrowsingFixtures() throws {
        for sample in BrowsingFixture.allCases { XCTAssertEqual(sample.observed, sample.expected, sample.rawValue) }
        for sample in connectionFixtures {
            let message = SFTPRemoteFileService.friendlyMessage(from: sample.diagnostic)
            XCTAssertEqual(message, sample.cause.message)
            XCTAssertEqual(message.components(separatedBy: "\n").first, sample.title)
        }
    }

    func testSharedPNGFixtures() throws {
        let root = try fixture()
        for sample in PNGFixture.allCases {
            let data = try sample.data()
            XCTAssertEqual(PNGTextReader.read(data: data)["prompt"], sample.prompt)
            guard ProcessInfo.processInfo.environment["READER_HELPER_PYTHON"] != nil else {
                throw XCTSkip("Set READER_HELPER_PYTHON to Python 3 with Pillow.")
            }
            try data.write(to: root.appendingPathComponent("fixture.png"))
            var input = HostAssetInput(action: "preview", root: root.path)
            input.members = [try XCTUnwrap(entries(root).first { $0.name == "fixture.png" })]
            let result = try call(input)
            if sample != .oversized { XCTAssertNil(result.error) }
            XCTAssertEqual(result.text?["prompt"], sample.prompt)
        }
    }

    func testPreviewDimensionsMetadataAndConditionalCache() throws {
        guard ProcessInfo.processInfo.environment["READER_HELPER_PYTHON"] != nil else { throw XCTSkip("Set READER_HELPER_PYTHON to Python 3 with Pillow.") }
        let root = try fixture()
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4000, pixelsHigh: 2250, bitsPerSample: 8,
            samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let pixels = try XCTUnwrap(bitmap.bitmapData)
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                let offset = y * bitmap.bytesPerRow + x * 3
                pixels[offset] = UInt8(truncatingIfNeeded: x * 37 + y * 13)
                pixels[offset+1] = UInt8(truncatingIfNeeded: x / 8 + y / 8)
                pixels[offset+2] = UInt8(truncatingIfNeeded: y * 71 + x * 11)
            }
        }
        let original = try XCTUnwrap(bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.97]))
        try original.write(to: root.appendingPathComponent("a.jpg"))
        try Data("{\"seed\":42}".utf8).write(to: root.appendingPathComponent("a.xyz.json"))
        try Data("Useful text companion.".utf8).write(to: root.appendingPathComponent("a.qqq.txt"))
        let listing = try entries(root), media = try XCTUnwrap(listing.first { $0.name == "a.jpg" })
        var input = HostAssetInput(action: "preview", root: root.path)
        input.members = [media] + RemoteFileBroker.companions(for: media, entries: listing); input.pixels = 512
        let start = Date()
        let result = try call(input)
        XCTAssertNil(result.error)
        let image = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(result.image)))
        XCTAssertEqual(image.pixelsWide, 512)
        XCTAssertEqual(result.metadata?["Dimensions"], "4000 × 2250")
        XCTAssertLessThan(try XCTUnwrap(result.image).count, original.count / 10)
        print("PERFORMANCE remote-helper original=\(original.count) preview=\(result.image?.count ?? 0) cold-seconds=\(Date().timeIntervalSince(start))")
        XCTAssertTrue(result.sidecar?.contains("fixture") == true)
        XCTAssertEqual(result.companions?.count, 3)
        XCTAssertEqual(result.companions?.first { $0.name == "a.qqq.txt" }?.text, "Useful text companion.")
        input.fingerprint = result.fingerprint
        let unchanged = try call(input)
        XCTAssertEqual(unchanged.unchanged, true)
        XCTAssertNil(unchanged.image)
    }
    func testCommandNeverInterpolatesPathsOrWeakensHostKeyVerification() throws {
        let server = RemoteServer(id: UUID(), name: "Fixture", sshHost: "fixture.invalid", additionalArguments: ["-J", "jump"])
        let args = try ReaderRemoteHelper.arguments(server: server, socket: URL(fileURLWithPath: "/tmp/socket"))
        XCTAssertTrue(args.contains("-S"))
        XCTAssertTrue(args.contains("-J"))
        XCTAssertFalse(args.joined(separator: " ").contains("StrictHostKeyChecking=no"))
        XCTAssertTrue(args.last?.hasPrefix("python3 -c '") == true)
    }
    func testDeleteFromArchiveRemovesPairAndRecord() throws {
        let root = try fixture()
        let archived = try move(root, action: "archive", members: entries(root))
        let query = HostAssetInput(action: "collection", root: root.path)
        let record = try XCTUnwrap(call(query).records?.first)
        var deletion = HostAssetInput(action: "delete", root: root.path)
        deletion.recordID = archived.recordID; deletion.members = record.members
        XCTAssertNil(try call(deletion).error)
        XCTAssertTrue(try call(query).records?.isEmpty == true)
        XCTAssertTrue(try entries(root).isEmpty)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Archive").path), [".relaybar-remote"])
    }
    func testDeleteLeavesUnselectedFilesAndDoesNotFollowSymlinks() throws {
        let root = try fixture(), members = try entries(root)
        let kept = root.appendingPathComponent("keep.jpg")
        try Data("keep".utf8).write(to: kept)
        try FileManager.default.removeItem(at: root.appendingPathComponent("a.jpg.json"))
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("a.jpg.json"), withDestinationURL: kept)
        XCTAssertNotNil(try move(root, action: "delete", members: members).error)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("a.jpg").path))
        XCTAssertEqual(try String(contentsOf: kept), "keep")
        try FileManager.default.removeItem(at: root.appendingPathComponent("a.jpg.json"))
        let current = try entries(root).filter { $0.name == "a.jpg" }
        XCTAssertNil(try move(root, action: "delete", members: current).error)
        XCTAssertEqual(try entries(root).map(\.name), ["keep.jpg"])
    }
    func testDeleteReportsPartialFailureWithoutCreatingRecoveryFiles() throws {
        let root = try fixture()
        let script = ReaderRemoteHelper.script.replacingOccurrences(of: "os.unlink(name,dir_fd=d)",
            with: "if deleted: raise PermissionError('fixture permission denied')\n            os.unlink(name,dir_fd=d)")
        var input = HostAssetInput(action: "delete", root: root.path); input.members = try entries(root)
        let result = try call(input, script: script)
        XCTAssertTrue(result.error?.contains("already deleted:") == true)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["a.jpg.json"])
    }
    func testTransportExecutesOnlyFixedProgramWithJSONOnStdin() async throws {
        let root = try fixture(), wrapper = root.appendingPathComponent("ssh-fixture")
        // A disposable SSH executable stand-in; never opens a host.
        try Data("#!/bin/sh\nfor last do :; done\nexec /bin/sh -c \"$last\"\n".utf8).write(to: wrapper)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: wrapper.path)
        let service = SFTPRemoteFileService(connectionSharing: false, sshExecutableURL: wrapper)
        defer { service.shutdown() }
        let server = RemoteServer(id: UUID(), name: "Fixture", sshHost: "fixture.invalid", additionalArguments: [])
        let result = try await service.readerAsset(server: server, input: HostAssetInput(action: "list", root: root.path))
        XCTAssertEqual(Set(result.entries?.map(\.name) ?? []), ["a.jpg", "a.jpg.json", "ssh-fixture"])
    }
    /// Runs the embedded helper on a real host, so a value filled into the script that the host's Python rejects is caught.
    func testListsTheConfiguredRemoteFolderWhenLiveTestingIsEnabled() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["RELAYBAR_REMOTE_FILES_LIVE_TEST"] == "1",
              let sshHost = environment["RELAYBAR_LIVE_SSH_HOST"], !sshHost.isEmpty,
              let remotePath = environment["RELAYBAR_LIVE_REMOTE_PATH"] else {
            throw XCTSkip("Set RELAYBAR_REMOTE_FILES_LIVE_TEST=1, RELAYBAR_LIVE_SSH_HOST, and RELAYBAR_LIVE_REMOTE_PATH to run the helper on a live host.")
        }
        let service = SFTPRemoteFileService()
        defer { service.shutdown() }
        let server = RemoteServer(id: UUID(), name: "Live", sshHost: sshHost, additionalArguments: [])
        let result = try await service.readerAsset(server: server, input: HostAssetInput(action: "list", root: remotePath))
        XCTAssertNil(result.error)
        XCTAssertNotNil(result.entries)
    }
    /// On a real host, in a folder this test makes under /tmp and removes: an earlier comments folder is renamed when
    /// read and keeps its bytes, and an earlier archive's marker and record are renamed when the archive is listed.
    func testEarlierNamesAreRenamedOnALiveHost() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["RELAYBAR_REMOTE_FILES_LIVE_TEST"] == "1",
              let sshHost = environment["RELAYBAR_LIVE_SSH_HOST"], !sshHost.isEmpty else {
            throw XCTSkip("Set RELAYBAR_REMOTE_FILES_LIVE_TEST=1 and RELAYBAR_LIVE_SSH_HOST to run the helper on a live host.")
        }
        func shell(_ command: String) throws -> String {
            let process = Process(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
            process.arguments = ["-T", "-o", "BatchMode=yes", sshHost, command]
            process.standardOutput = output; process.standardError = FileHandle.nullDevice
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0, command)
            // A login shell may print terminal control sequences as it exits; they are not the command's output.
            return String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\u{1B}\\[[?0-9;]*[A-Za-z]", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let root = try shell("mktemp -d /tmp/relaybar-names.XXXXXX")
        XCTAssertTrue(root.hasPrefix("/tmp/relaybar-names."))
        defer { _ = try? shell("rm -rf '\(root)'") }
        let earlier = #"{"format":"frame-comments","version":1,"comments":[{"id":"one","status":"open","body":"Kept","quote":{"exact":"passage"}}]}"#
        let encoded = Data(earlier.utf8).base64EncodedString()
        _ = try shell("cd '\(root)' && printf 'A passage' > report.md && printf 'media' > a.jpg && mkdir -p .frame/comments && "
                      + "printf '%s' '\(encoded)' | base64 -d > .frame/comments/report.md.json")
        let service = SFTPRemoteFileService()
        defer { service.shutdown() }
        let server = RemoteServer(id: UUID(), name: "Live", sshHost: sshHost, additionalArguments: [])
        var read = HostAssetInput(action: "readComments", root: root); read.document = root + "/report.md"
        let reply = try await service.readerAsset(server: server, input: read)
        XCTAssertEqual(reply.comments?.text, earlier)
        XCTAssertEqual(try shell("cd '\(root)' && LC_ALL=C ls -A && cat .relaybar/comments/report.md.json"),
                       ".relaybar\na.jpg\nreport.md\n" + earlier)
        // An archive made now, given the earlier names by hand, is listed and takes the current names.
        let listing = try await service.readerAsset(server: server, input: HostAssetInput(action: "list", root: root))
        var archive = HostAssetInput(action: "archive", root: root)
        archive.members = try XCTUnwrap(listing.entries).filter { $0.name == "a.jpg" }
        let archived = try await service.readerAsset(server: server, input: archive)
        let id = try XCTUnwrap(archived.recordID, archived.error ?? "").uuidString.lowercased()
        _ = try shell("cd '\(root)/Archive' && rm .relaybar-remote && printf 'Frame Remote Assets 1\\n' > .frame-remote && "
                      + "mv \(id)/.relaybar-asset.json \(id)/.frame-asset.json")
        let collection = try await service.readerAsset(server: server, input: HostAssetInput(action: "collection", root: root))
        XCTAssertEqual(collection.records?.map { $0.id.uuidString.lowercased() }, [id])
        XCTAssertEqual(try shell("cd '\(root)/Archive' && LC_ALL=C ls -A && cat .relaybar-remote && LC_ALL=C ls -A \(id)"),
                       ".relaybar-remote\n\(id)\nRelayBar Remote Assets 1\n.relaybar-asset.json\na.jpg")
    }
    func testVideoPosterAndMetadataWithoutOriginalTransfer() throws {
        guard ProcessInfo.processInfo.environment["READER_HELPER_PYTHON"] != nil,
              FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/ffmpeg") else {
            throw XCTSkip("Requires local ffmpeg and configured helper Python.")
        }
        let root = try fixture(), movie = root.appendingPathComponent("video.mp4")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        process.arguments = ["-v", "error", "-f", "lavfi", "-i", "color=c=blue:s=640x360:d=1", "-c:v", "mpeg4", movie.path]
        process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
        try process.run(); process.waitUntilExit(); XCTAssertEqual(process.terminationStatus, 0)
        var input = HostAssetInput(action: "preview", root: root.path)
        input.members = try entries(root).filter { $0.name == "video.mp4" }; input.pixels = 512
        let result = try call(input)
        XCTAssertNil(result.error)
        XCTAssertEqual(result.metadata?["Dimensions"], "640 × 360")
        XCTAssertNotNil(result.metadata?["Duration"])
        XCTAssertEqual(try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(result.image))).pixelsWide, 512)
    }
    private func recordFolder(_ root: URL, _ id: UUID) -> URL {
        root.appendingPathComponent("Archive/\(id.uuidString.lowercased())")
    }
    func testRestoreRefusesAReplacedArchivedFileAndKeepsItsRecord() throws {
        let root = try fixture()
        let id = try XCTUnwrap(try move(root, action: "archive", members: entries(root)).recordID)
        let folder = recordFolder(root, id)
        // A different file of the same size takes the archived file's place.
        try Data("replaced media".utf8).write(to: folder.appendingPathComponent("a.jpg"), options: .atomic)
        var restore = HostAssetInput(action: "restore", root: root.path); restore.recordID = id
        XCTAssertNotNil(try call(restore).error)
        XCTAssertTrue(try entries(root).isEmpty, "No member moves when one of them is not the archived file")
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(".relaybar-asset.json").path))
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("a.jpg"), encoding: .utf8), "replaced media")
        XCTAssertEqual(try call(HostAssetInput(action: "collection", root: root.path)).records?.map(\.id), [id])
    }
    func testRecordWithoutIdentitiesStillRestores() throws {
        let root = try fixture(), members = try entries(root)
        let id = try XCTUnwrap(try move(root, action: "archive", members: members).recordID)
        let manifest = recordFolder(root, id).appendingPathComponent(".relaybar-asset.json")
        try JSONSerialization.data(withJSONObject: ["version": 1, "originals": members.map(\.path)]).write(to: manifest)
        var restore = HostAssetInput(action: "restore", root: root.path); restore.recordID = id
        XCTAssertNil(try call(restore).error)
        XCTAssertEqual(try entries(root).count, 2)
    }
    func testDamagedArchiveRecordsDoNotHideHealthyOnes() throws {
        let root = try fixture()
        for name in ["b.jpg", "c.jpg", "d.jpg"] { try Data(name.utf8).write(to: root.appendingPathComponent(name)) }
        let listing = try entries(root)
        var ids: [String: UUID] = [:]
        for name in ["a.jpg", "b.jpg", "c.jpg", "d.jpg"] {
            let entry = try XCTUnwrap(listing.first { $0.name == name })
            let members = [entry] + RemoteFileBroker.companions(for: entry, entries: listing)
            ids[name] = try XCTUnwrap(try move(root, action: "archive", members: members).recordID)
        }
        let manifest = ".relaybar-asset.json"
        try FileManager.default.removeItem(at: recordFolder(root, ids["b.jpg"]!).appendingPathComponent(manifest))
        try Data("{not json".utf8).write(to: recordFolder(root, ids["c.jpg"]!).appendingPathComponent(manifest))
        try FileManager.default.removeItem(at: recordFolder(root, ids["d.jpg"]!).appendingPathComponent("d.jpg"))
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Archive/not-a-record"), withIntermediateDirectories: false)
        // Other spellings of a healthy record's id name the same record; they are skipped, never listed again.
        let canonical = ids["a.jpg"]!.uuidString.lowercased()
        for spelling in [canonical.replacingOccurrences(of: "-", with: ""), "{" + canonical + "}"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent("Archive/" + spelling), withIntermediateDirectories: false)
        }
        // Only a case-sensitive volume can hold the uppercase spelling beside the canonical one.
        try? FileManager.default.createDirectory(at: root.appendingPathComponent("Archive/" + canonical.uppercased()),
                                                 withIntermediateDirectories: false)
        let collection = try call(HostAssetInput(action: "collection", root: root.path))
        XCTAssertNil(collection.error)
        XCTAssertEqual(collection.records?.map(\.id), [ids["a.jpg"]!])
        XCTAssertEqual(collection.records?.first?.members.map(\.name), ["a.jpg", "a.jpg.json"])
    }
    func testRestoreWithAnUnexpectedFileMovesNothingAndKeepsTheRecordListed() throws {
        let root = try fixture()
        let id = try XCTUnwrap(try move(root, action: "archive", members: entries(root)).recordID)
        let folder = recordFolder(root, id)
        try Data("note".utf8).write(to: folder.appendingPathComponent("notes.txt"))
        var restore = HostAssetInput(action: "restore", root: root.path); restore.recordID = id
        let result = try call(restore)
        XCTAssertTrue(result.error?.contains("notes.txt") == true, result.error ?? "no error")
        XCTAssertTrue(try entries(root).isEmpty, "Nothing is restored into the library")
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(".relaybar-asset.json").path))
        let collection = try call(HostAssetInput(action: "collection", root: root.path))
        XCTAssertNil(collection.error)
        XCTAssertEqual(collection.records?.map(\.id), [id])
        XCTAssertEqual(collection.records?.first?.members.count, 2)
    }
    func testRestoreSucceedsWhenOnlyRecordCleanupFails() throws {
        // Either the record folder or its manifest cannot be removed; both times the files are back.
        for step in ["os.rmdir(folder)", "os.unlink(os.path.join(folder,names[0]))"] {
            let root = try fixture()
            let id = try XCTUnwrap(try move(root, action: "archive", members: entries(root)).recordID)
            let script = ReaderRemoteHelper.script.replacingOccurrences(of: step,
                with: "raise PermissionError('fixture cleanup denied')")
            XCTAssertNotEqual(script, ReaderRemoteHelper.script, step)
            var restore = HostAssetInput(action: "restore", root: root.path); restore.recordID = id
            XCTAssertNil(try call(restore, script: script).error, "The files were restored; only metadata stayed: \(step)")
            XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("a.jpg"), encoding: .utf8), "original media")
            XCTAssertEqual(try entries(root).count, 2)
            let collection = try call(HostAssetInput(action: "collection", root: root.path))
            XCTAssertNil(collection.error, step)
            XCTAssertEqual(collection.records?.count, 0, "A restored asset is not listed in Archive again: \(step)")
        }
    }
    func testPartlyRestoredRecordStaysListedAndRecoverable() throws {
        let root = try fixture()
        let id = try XCTUnwrap(try move(root, action: "archive", members: entries(root)).recordID)
        let folder = recordFolder(root, id)
        // An interrupted move put one member back at its original path.
        try FileManager.default.moveItem(at: folder.appendingPathComponent("a.jpg.json"), to: root.appendingPathComponent("a.jpg.json"))
        let collection = HostAssetInput(action: "collection", root: root.path)
        let listed = try call(collection)
        XCTAssertNil(listed.error)
        XCTAssertEqual(listed.records?.map(\.id), [id])
        XCTAssertEqual(listed.records?.first?.members.map(\.path),
                       [folder.appendingPathComponent("a.jpg").path, root.appendingPathComponent("a.jpg.json").path])
        var restore = HostAssetInput(action: "restore", root: root.path); restore.recordID = id
        XCTAssertNil(try call(restore).error)
        XCTAssertEqual(try entries(root).count, 2)
        XCTAssertEqual(try call(collection).records?.count, 0)
    }
    func testRestoreRefusesAReplacedFileWhenIdentitiesAreNullOrMalformed() throws {
        let values: [Any] = [NSNull(), [NSNull(), NSNull()], [[1, 2, 3], [4]], [[true, 1, 2, 3], [1, 2, 3, 4]], "none"]
        for value in values {
            let root = try fixture(), members = try entries(root)
            let id = try XCTUnwrap(try move(root, action: "archive", members: members).recordID)
            let folder = recordFolder(root, id)
            try Data("replaced media".utf8).write(to: folder.appendingPathComponent("a.jpg"), options: .atomic)
            let manifest: [String: Any] = ["version": 1, "originals": members.map(\.path), "identities": value]
            try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent(".relaybar-asset.json"))
            var restore = HostAssetInput(action: "restore", root: root.path); restore.recordID = id
            XCTAssertNotNil(try call(restore).error, "\(value)")
            XCTAssertTrue(try entries(root).isEmpty, "Nothing moves: \(value)")
            XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(".relaybar-asset.json").path), "\(value)")
        }
    }

    // MARK: What an earlier build left on a host

    private func contents(_ folder: URL) -> [String: Data] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return Dictionary(uniqueKeysWithValues: names.map { ($0, (try? Data(contentsOf: folder.appendingPathComponent($0))) ?? Data()) })
    }
    private func earlierComments(_ body: String) -> Data {
        Data(#"{"format":"frame-comments","version":1,"comments":[{"id":"one","status":"open","body":"\#(body)","quote":{"exact":"passage"}}]}"#.utf8)
    }
    private func readComments(_ root: URL, _ document: String) throws -> HostComments {
        var read = HostAssetInput(action: "readComments", root: root.path)
        read.document = root.appendingPathComponent(document).path
        let reply = try call(read)
        return try XCTUnwrap(reply.comments, reply.error ?? "no reply")
    }
    private func writable(_ urls: URL...) {
        addTeardownBlock { for url in urls { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) } }
    }

    func testAReadOnlyHostFolderWithTheEarlierNameIsReadWhereItIs() throws {
        let root = try fixture(), folder = root.appendingPathComponent(".frame/comments")
        try Data("A passage".utf8).write(to: root.appendingPathComponent("report.md"))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let earlier = earlierComments("Kept")
        try earlier.write(to: folder.appendingPathComponent("report.md.json"))
        writable(root, root.appendingPathComponent(".frame"), folder)
        for url in [folder, root.appendingPathComponent(".frame"), root] {
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: url.path)
        }
        XCTAssertEqual(try readComments(root, "report.md").text, String(decoding: earlier, as: UTF8.self))
        XCTAssertEqual(contents(folder), ["report.md.json": earlier], "nothing changed")
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(".relaybar").path))
    }

    func testWithBothHostFoldersTheCurrentFileIsUsedAndAnEarlierOneAloneIsMovedAcross() throws {
        let root = try fixture(), earlier = root.appendingPathComponent(".frame/comments")
        let current = root.appendingPathComponent(".relaybar/comments")
        for name in ["report.md", "plan.md"] { try Data("A passage".utf8).write(to: root.appendingPathComponent(name)) }
        for folder in [earlier, current] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        let report = earlierComments("Earlier report"), plan = earlierComments("Plan")
        let now = Data(#"{"format":"relaybar-comments","version":1,"comments":[]}"#.utf8)
        try report.write(to: earlier.appendingPathComponent("report.md.json"))
        try plan.write(to: earlier.appendingPathComponent("plan.md.json"))
        try now.write(to: current.appendingPathComponent("report.md.json"))
        XCTAssertEqual(try readComments(root, "report.md").text, String(decoding: now, as: UTF8.self))
        XCTAssertEqual(contents(earlier), ["report.md.json": report, "plan.md.json": plan], "the earlier files are untouched")
        XCTAssertEqual(try readComments(root, "plan.md").text, String(decoding: plan, as: UTF8.self))
        XCTAssertEqual(contents(current), ["report.md.json": now, "plan.md.json": plan], "moved across, byte for byte")
        XCTAssertEqual(contents(earlier), ["report.md.json": report])
    }

    func testAnEarlierHostFolderIsRenamedWhenReadAndKeepsItsFilesByteForByte() throws {
        let root = try fixture(), folder = root.appendingPathComponent(".frame/comments")
        try Data("A passage".utf8).write(to: root.appendingPathComponent("report.md"))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let report = earlierComments("Report"), other = earlierComments("Other")
        try report.write(to: folder.appendingPathComponent("report.md.json"))
        try other.write(to: folder.appendingPathComponent("other.md.json"))
        // Listing the folder and searching it change nothing.
        XCTAssertNil(try call(HostAssetInput(action: "list", root: root.path)).error)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(".frame").path))
        let read = try readComments(root, "report.md")
        XCTAssertEqual(read.text, String(decoding: report, as: UTF8.self))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(".frame").path))
        XCTAssertEqual(contents(root.appendingPathComponent(".relaybar/comments")), ["report.md.json": report, "other.md.json": other])
        var save = HostAssetInput(action: "saveComments", root: root.path)
        save.document = root.appendingPathComponent("report.md").path
        save.fingerprint = read.fingerprint
        save.commentText = #"{"format":"frame-comments","version":1,"comments":[]}"#
        XCTAssertNotNil(try call(save).error, "a save writes the current format only")
        save.commentText = #"{"format":"relaybar-comments","version":1,"comments":[]}"#
        XCTAssertNotNil(try call(save).comments?.fingerprint)
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent(".relaybar/comments/report.md.json"), encoding: .utf8), save.commentText)
        var stat = HostAssetInput(action: "documentStat", root: root.path)
        stat.paths = [root.appendingPathComponent(".frame/comments/report.md.json").path, root.appendingPathComponent("report.md").path]
        XCTAssertEqual(try call(stat).entries?.map(\.name), ["report.md"], "a comments path is reserved under either name")
        var search = HostAssetInput(action: "search", root: root.appendingPathComponent(".frame").path); search.query = "x"
        XCTAssertNotNil(try call(search).error)
    }

    func testALinkWithTheEarlierNameOnAHostIsNeitherRenamedNorFollowed() throws {
        let root = try fixture(), elsewhere = root.appendingPathComponent("elsewhere/comments")
        try Data("A passage".utf8).write(to: root.appendingPathComponent("report.md"))
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try earlierComments("Elsewhere").write(to: elsewhere.appendingPathComponent("report.md.json"))
        let link = root.appendingPathComponent(".frame")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: elsewhere.deletingLastPathComponent())
        var read = HostAssetInput(action: "readComments", root: root.path)
        read.document = root.appendingPathComponent("report.md").path
        XCTAssertNotNil(try call(read).error)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), elsewhere.deletingLastPathComponent().path)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(".relaybar").path))
    }

    /// A host archive as an earlier build left it: one archived pair under the earlier marker and record names.
    private func earlierHostArchive() throws -> (root: URL, id: UUID, record: URL) {
        let root = try fixture()
        let id = try XCTUnwrap(try move(root, action: "archive", members: entries(root)).recordID)
        let archive = root.appendingPathComponent("Archive"), record = recordFolder(root, id)
        try FileManager.default.removeItem(at: archive.appendingPathComponent(".relaybar-remote"))
        try Data("Frame Remote Assets 1\n".utf8).write(to: archive.appendingPathComponent(".frame-remote"))
        try FileManager.default.moveItem(at: record.appendingPathComponent(".relaybar-asset.json"), to: record.appendingPathComponent(".frame-asset.json"))
        try Data("second".utf8).write(to: root.appendingPathComponent("b.jpg"))
        return (root, id, record)
    }

    func testAReadOnlyEarlierHostArchiveIsListedWhereItIs() throws {
        let (root, id, record) = try earlierHostArchive()
        let archive = root.appendingPathComponent("Archive")
        let before = contents(archive), recordBefore = contents(record)
        writable(archive, record)
        for url in [archive, record] { try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: url.path) }
        XCTAssertEqual(try call(HostAssetInput(action: "collection", root: root.path)).records?.map(\.id), [id])
        XCTAssertEqual(try entries(root).map(\.name), ["b.jpg"], "the archive stays out of the listing")
        XCTAssertEqual(contents(archive), before, "nothing changed")
        XCTAssertEqual(contents(record), recordBefore)
    }

    func testWithBothHostMarkersAndRecordsTheCurrentOnesAreUsedAndTheEarlierOnesLeftAlone() throws {
        let (root, id, record) = try earlierHostArchive()
        let archive = root.appendingPathComponent("Archive")
        try Data("RelayBar Remote Assets 1\n".utf8).write(to: archive.appendingPathComponent(".relaybar-remote"))
        let earlierRecord = try Data(contentsOf: record.appendingPathComponent(".frame-asset.json"))
        try earlierRecord.write(to: record.appendingPathComponent(".relaybar-asset.json"))
        XCTAssertEqual(try call(HostAssetInput(action: "collection", root: root.path)).records?.map(\.id), [id])
        XCTAssertEqual(try Data(contentsOf: archive.appendingPathComponent(".frame-remote")), Data("Frame Remote Assets 1\n".utf8))
        XCTAssertEqual(try Data(contentsOf: record.appendingPathComponent(".frame-asset.json")), earlierRecord)
    }

    func testAnEarlierHostArchiveListsRestoresAndTakesNewItemsUnderTheCurrentNames() throws {
        let (root, id, record) = try earlierHostArchive()
        let archive = root.appendingPathComponent("Archive")
        XCTAssertEqual(try entries(root).map(\.name), ["b.jpg"], "an earlier archive is still recognised and hidden")
        XCTAssertTrue(FileManager.default.fileExists(atPath: archive.appendingPathComponent(".frame-remote").path), "listing changes nothing")
        XCTAssertEqual(try call(HostAssetInput(action: "collection", root: root.path)).records?.map(\.id), [id])
        XCTAssertEqual(contents(archive).filter { $0.key.hasPrefix(".") }, [".relaybar-remote": Data("RelayBar Remote Assets 1\n".utf8)])
        XCTAssertEqual(Set(contents(record).keys), [".relaybar-asset.json", "a.jpg", "a.jpg.json"])
        var restore = HostAssetInput(action: "restore", root: root.path); restore.recordID = id
        XCTAssertNil(try call(restore).error)
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("a.jpg"), encoding: .utf8), "original media")
        XCTAssertFalse(FileManager.default.fileExists(atPath: record.path))
        let second = try XCTUnwrap(entries(root).first { $0.name == "b.jpg" })
        XCTAssertNil(try move(root, action: "archive", members: [second]).error)
        XCTAssertEqual(try call(HostAssetInput(action: "collection", root: root.path)).records?.count, 1)
    }
}
