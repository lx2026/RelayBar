// Exercises the real /usr/bin/ssh and /usr/bin/sftp paths against a throwaway
// loopback sshd. Skipped unless RELAYBAR_LOOPBACK_SSH_DIR points at that setup.
import Foundation
import RemoteHostContracts
import XCTest
@testable import ReaderKit
@testable import RelayBar

@MainActor
final class LiveLoopbackTests: XCTestCase {
    private var fixtureDirectory: String {
        get throws {
            let value = ProcessInfo.processInfo.environment["RELAYBAR_LOOPBACK_SSH_DIR"]
            try XCTSkipIf(value == nil, "Set RELAYBAR_LOOPBACK_SSH_DIR to run.")
            return value!
        }
    }

    private func makeArguments() throws -> [String] {
        [
            "-p", "2222",
            "-i", "\(try fixtureDirectory)/home/.ssh/id_ed25519",
            "-o", "IdentitiesOnly=yes",
            "-o", "StrictHostKeyChecking=yes"
        ]
    }

    private func executable(_ name: String) throws -> URL {
        let url = URL(fileURLWithPath: try fixtureDirectory).appendingPathComponent(name)
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: url.path), "Use fixture wrappers with isolated SSH config and known hosts")
        return url
    }

    private func server() throws -> RemoteServer {
        RemoteServer(id: UUID(), name: "Loopback", sshHost: "127.0.0.1", additionalArguments: try makeArguments())
    }

    private func workFolder() throws -> URL {
        let root = URL(fileURLWithPath: try fixtureDirectory).appendingPathComponent("work-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    func testCancellingASupersededSearchStopsTheHostProcess() async throws {
        let root = try workFolder()
        let service = SFTPRemoteFileService(executableURL: try executable("sftp-fixture"),
            sshExecutableURL: try executable("ssh-search-fixture"), sessionTemporaryDirectory: URL(fileURLWithPath: try fixtureDirectory))
        let suite = "ReaderSearchCancel-\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let catalog = RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent"))
        _ = try catalog.add(name: "Loopback", sshHost: "127.0.0.1")
        let broker = RemoteFileBroker(catalog: catalog, tunnels: { [] }, makeService: { service })
        defer { broker.stop() }
        let session = broker.openSession { _ in }
        let sourceID = try XCTUnwrap(session.catalog().sources.first?.id)
        let listing = try await session.list(sourceID: sourceID, path: root.path, openLibrary: true, recheck: false)
        let library = try XCTUnwrap(listing.libraryID, "Missing library")
        let search = Task { try await session.search(libraryID: library, query: "needle") }
        let marker = root.appendingPathComponent("walking.pid")
        var pid: Int32?
        for _ in 0..<250 {
            pid = (try? String(contentsOf: marker, encoding: .utf8)).flatMap(Int32.init)
            if pid != nil { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let running = try XCTUnwrap(pid)
        XCTAssertEqual(kill(running, 0), 0)
        search.cancel()
        _ = await search.result
        for _ in 0..<250 where kill(running, 0) == 0 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(kill(running, 0), -1)
        XCTAssertEqual(errno, ESRCH)
    }

    /// A real host whose remote shell cannot find python3: the reader's listing, fetch and delete go over SFTP alone.
    func testLiveHostWithoutPythonListsFetchesAndDeletesOverSFTP() async throws {
        let root = try workFolder()
        try Data("# Notes".utf8).write(to: root.appendingPathComponent("notes.md"))
        try Data("remove me".utf8).write(to: root.appendingPathComponent("old.txt"))
        let service = SFTPRemoteFileService(executableURL: try executable("sftp-fixture"),
            sshExecutableURL: try executable("ssh-no-python-fixture"), sessionTemporaryDirectory: URL(fileURLWithPath: try fixtureDirectory))
        let suite = "ReaderNoPython-\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let catalog = RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent"))
        let server = try catalog.add(name: "Loopback", sshHost: "127.0.0.1")
        let broker = RemoteFileBroker(catalog: catalog, tunnels: { [] }, makeService: { service })
        let source = broker.source(server)
        let session = broker.openSession { _ in }
        let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost(session), cacheRoot: root.appendingPathComponent("cache"))
        defer { session.close(); broker.stop(); service.shutdown() }
        let home = try await client.home(source)
        XCTAssertTrue(home.hasPrefix("/"))
        _ = try await client.list(source: source, path: home)
        let listed = try await client.openReviewLibrary(source: source, path: root.path)
        XCTAssertTrue(listed.limitedHost)
        XCTAssertNil(listed.reviewLibrary)
        let notes = try XCTUnwrap(listed.files.first { $0.name == "notes.md" })
        let local = try await client.resolve(notes)
        XCTAssertEqual(try String(contentsOf: local.url, encoding: .utf8), "# Notes")
        let old = try XCTUnwrap(listed.files.first { $0.name == "old.txt" })
        let failures = await client.delete([old], root: root.path)
        XCTAssertTrue(failures.isEmpty, failures.map(\.reason).joined(separator: "\n"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("old.txt").path))
        await client.shutdown()
    }

    /// RelayBar opened from the Dock has no LANG or LC_*. Without Python the folder is listed by sftp, which then
    /// escaped every byte outside ASCII; with the helper the names come from the host as JSON. Either way the names
    /// listed are the names on disk.
    func testLiveListingWithoutALocaleKeepsNamesInEveryScript() async throws {
        let root = try workFolder()
        let names = ["caf\u{e9}.md", "\u{6587}\u{66f8}.md", "\u{1F600}.md", "\u{301}x.md", "with space.md", "back\\slash.md"]
        // open(2) with the bytes as given: Foundation's file URLs would decompose a precomposed name.
        for name in names {
            let descriptor = open(root.path + "/" + name, O_CREAT | O_WRONLY | O_EXCL, 0o644)
            XCTAssertGreaterThanOrEqual(descriptor, 0, name)
            close(descriptor)
        }
        var onDisk = Set<[UInt8]>()
        let directory = try XCTUnwrap(opendir(root.path))
        while let entry = readdir(directory) {
            let name = withUnsafeBytes(of: entry.pointee.d_name) { Array($0.prefix(Int(entry.pointee.d_namlen))) }
            if name != Array(".".utf8), name != Array("..".utf8) { onDisk.insert(name) }
        }
        closedir(directory)
        XCTAssertEqual(onDisk, Set(names.map { Array($0.utf8) }), "the folder holds the names as given")
        let saved = ProcessInfo.processInfo.environment.filter { $0.key == "LANG" || $0.key.hasPrefix("LC_") }
        for name in saved.keys { unsetenv(name) }
        defer { for (name, value) in saved { setenv(name, value, 1) } }
        XCTAssertNotNil(SFTPRemoteFileService.sftpEnvironment(ProcessInfo.processInfo.environment), "the test runs with no locale")
        for helper in ["ssh-no-python-fixture", "ssh-fixture"] {
            let service = SFTPRemoteFileService(executableURL: try executable("sftp-fixture"),
                sshExecutableURL: try executable(helper), sessionTemporaryDirectory: URL(fileURLWithPath: try fixtureDirectory))
            let suite = "ReaderLocale-\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let catalog = RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent"))
            let server = try catalog.add(name: "Loopback", sshHost: "127.0.0.1")
            let broker = RemoteFileBroker(catalog: catalog, tunnels: { [] }, makeService: { service })
            let source = broker.source(server)
            let session = broker.openSession { _ in }
            let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost(session), cacheRoot: root.appendingPathComponent("cache-\(helper)"))
            let listed = try await client.openReviewLibrary(source: source, path: root.path)
            XCTAssertEqual(listed.limitedHost, helper == "ssh-no-python-fixture")
            XCTAssertEqual(Set(listed.files.map { Array($0.name.utf8) }), onDisk, helper)
            await client.shutdown()
            session.close(); broker.stop(); service.shutdown()
        }
    }

    /// Review of item 10: the sftp child's `LC_CTYPE=C.UTF-8` reaches the host (`SendEnv LC_*`, as in macOS's
    /// ssh_config), through the control master, and a host whose bash has no such locale warns on standard error. Port
    /// 2223 of the fixture is that host, with its sftp-server run as a command so the warning comes back (OpenSSH's
    /// sshd discards a subsystem's standard error; see the next test). The names are still listed in every script, and
    /// a missing path and a delete of a missing file are reported as on the plain host, which receives no locale.
    func testLiveHostShellLocaleWarningLeavesListingAndFailuresAsBefore() async throws {
        let root = try workFolder()
        let names = ["caf\u{e9}.md", "cafe\u{301}x.md", "\u{304C}\u{304F}.md", "\u{304B}\u{3099}x.md", "\u{6587}\u{66f8}.md",
                     "\u{1F600}.md", "\u{301}x.md", "with space.md"]
        for name in names {
            let descriptor = open(root.path + "/" + name, O_CREAT | O_WRONLY | O_EXCL, 0o644)
            XCTAssertGreaterThanOrEqual(descriptor, 0, name)
            close(descriptor)
        }
        let saved = ProcessInfo.processInfo.environment.filter { $0.key == "LANG" || $0.key.hasPrefix("LC_") }
        for name in saved.keys { unsetenv(name) }
        defer { for (name, value) in saved { setenv(name, value, 1) } }
        let hostEnvironment = URL(fileURLWithPath: try fixtureDirectory).appendingPathComponent("locale-host-env")
        try? FileManager.default.removeItem(at: hostEnvironment)

        var outcomes: [String: [String]] = [:]
        for (sftp, ssh) in [("sftp-fixture", "ssh-no-python-fixture"), ("sftp-locale-fixture", "ssh-locale-no-python-fixture")] {
            let service = SFTPRemoteFileService(executableURL: try executable(sftp),
                sshExecutableURL: try executable(ssh), sessionTemporaryDirectory: URL(fileURLWithPath: try fixtureDirectory))
            let suite = "ReaderLocaleWarning-\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let catalog = RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent"))
            let server = try catalog.add(name: "Loopback", sshHost: "127.0.0.1")
            let broker = RemoteFileBroker(catalog: catalog, tunnels: { [] }, makeService: { service })
            let source = broker.source(server)
            let session = broker.openSession { _ in }
            let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost(session), cacheRoot: root.appendingPathComponent("cache-\(sftp)"))
            let listed = try await client.openReviewLibrary(source: source, path: root.path)
            XCTAssertTrue(listed.limitedHost, sftp)
            XCTAssertEqual(Set(listed.files.map { Array($0.name.utf8) }), Set(names.map { Array($0.utf8) }), sftp)
            var outcome: [String] = []
            do { _ = try await service.loadPath(server: server, path: root.path + "/gone.md"); outcome.append("listed") }
            catch { outcome.append(String(describing: error)) }
            let doomed = root.appendingPathComponent("doomed-\(sftp).md")
            try Data("x".utf8).write(to: doomed)
            guard case .file(let entry) = try await service.loadPath(server: server, path: doomed.path) else {
                return XCTFail("Not a file")
            }
            try FileManager.default.removeItem(at: doomed)
            do { try await service.delete(server: server, entry: entry); outcome.append("deleted") }
            catch { outcome.append(String(describing: error)) }
            outcomes[sftp] = outcome
            await client.shutdown()
            session.close(); broker.stop(); service.shutdown()
        }
        XCTAssertEqual(outcomes["sftp-locale-fixture"], outcomes["sftp-fixture"])
        XCTAssertEqual(outcomes["sftp-fixture"]?.first, String(describing: RemoteFileError.commandFailed("The remote path wasn’t found.")))
        // The host side saw the character type the sftp child was given: the command line cannot stop SendEnv.
        let seen = try String(contentsOf: hostEnvironment, encoding: .utf8)
        XCTAssertTrue(seen.contains("LC_CTYPE=C.UTF-8"), seen)

        // And its warning comes back on sftp's standard error, where the service removes it and nothing else.
        let printed = try sftpErrors("sftp-locale-fixture", listing: root.path + "/gone.md")
        XCTAssertTrue(printed.contains("bash: warning: setlocale: LC_CTYPE: cannot change locale (C.UTF-8): No such file or directory"), printed)
        let read = SFTPRemoteFileService.withoutLocaleWarnings(printed)
        XCTAssertFalse(read.contains("setlocale"), read)
        XCTAssertEqual(read.split(whereSeparator: \.isNewline).count, printed.split(whereSeparator: \.isNewline).count - 1, read)
    }

    /// What a real OpenSSH host does with that warning: the host side is given `LC_CTYPE=C.UTF-8` and its shell
    /// prints the warning, but sshd discards a subsystem's standard error, so `sftp` never shows it.
    func testLiveOpenSSHDiscardsTheHostShellsWarningForTheSFTPSubsystem() throws {
        let hostEnvironment = URL(fileURLWithPath: try fixtureDirectory).appendingPathComponent("locale-host-env")
        try? FileManager.default.removeItem(at: hostEnvironment)
        let printed = try sftpErrors("sftp-locale-subsystem-fixture", listing: try workFolder().path + "/gone.md")
        XCTAssertTrue(try String(contentsOf: hostEnvironment, encoding: .utf8).contains("LC_CTYPE=C.UTF-8"))
        XCTAssertTrue(printed.contains("not found"), printed)
        XCTAssertFalse(printed.contains("setlocale"), printed)
    }

    /// Runs a fixture's sftp with the environment the service gives it and returns its standard error.
    private func sftpErrors(_ fixture: String, listing path: String) throws -> String {
        let sftp = Process()
        sftp.executableURL = try executable(fixture)
        sftp.arguments = ["-b", "-", "127.0.0.1"]
        var environment = ProcessInfo.processInfo.environment.filter { $0.key != "LANG" && !$0.key.hasPrefix("LC_") }
        environment["LC_CTYPE"] = "C.UTF-8"
        sftp.environment = environment
        let input = Pipe(), errors = Pipe()
        sftp.standardInput = input; sftp.standardOutput = FileHandle.nullDevice; sftp.standardError = errors
        try sftp.run()
        try input.fileHandleForWriting.write(contentsOf: Data("ls \"\(path)\"\n".utf8))
        try input.fileHandleForWriting.close()
        let printed = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        sftp.waitUntilExit()
        return printed
    }

    func testLiveReaderSearchAndCommentConflictInDisposableLibrary() async throws {
        let root = try workFolder(), server = try server()
        let nested = root.appendingPathComponent("one/two/three")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let doc = nested.appendingPathComponent("report.md")
        try Data("# Report\nA distant lighthouse.".utf8).write(to: doc)
        let service = SFTPRemoteFileService(executableURL: try executable("sftp-fixture"),
            sshExecutableURL: try executable("ssh-fixture"), sessionTemporaryDirectory: URL(fileURLWithPath: try fixtureDirectory))
        defer { service.shutdown() }
        var input = HostAssetInput(action: "search", root: root.path)
        input.query = "LIGHTHOUSE"
        let search = try await service.readerAsset(server: server, input: input)
        XCTAssertEqual(search.search?.hits.first?.entry.path, doc.path)
        XCTAssertEqual(search.search?.hits.first?.snippet, "A distant lighthouse.")
        let names = try await service.readerAsset(server: server, input: .init(action: "names", root: root.path))
        XCTAssertEqual(names.names?.files, ["one/two/three/report.md"])
        XCTAssertEqual(names.names?.folders, ["one", "one/two", "one/two/three"])
        input = HostAssetInput(action: "saveComments", root: root.path)
        input.document = doc.path; input.fingerprint = "none"
        input.commentText = #"{"format":"relaybar-comments","version":1,"comments":[{"id":"one","body":"Check this.","quote":{"exact":"lighthouse"}}]}"#
        let saved = try await service.readerAsset(server: server, input: input)
        let url = nested.appendingPathComponent(".relaybar/comments/report.md.json")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), input.commentText)
        input.fingerprint = try XCTUnwrap(saved.comments?.fingerprint)
        let external = try XCTUnwrap(input.commentText).replacingOccurrences(of: "Check this.", with: "Updated elsewhere.")
        try Data(external.utf8).write(to: url, options: .atomic)
        let stale = try await service.readerAsset(server: server, input: input)
        XCTAssertEqual(stale.comments?.conflict, true)
        var read = HostAssetInput(action: "readComments", root: root.path); read.document = doc.path
        let current = try await service.readerAsset(server: server, input: read)
        XCTAssertEqual(current.comments?.text, external)
        input.fingerprint = current.comments?.fingerprint
        input.commentText = external.replacingOccurrences(of: #""id":"one""#, with: #""id":"one","status":"resolved""#)
        _ = try await service.readerAsset(server: server, input: input)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), input.commentText)
    }

    /// Through the broker against the real server, with the helper and over SFTP alone: a file whose name starts with
    /// a combining mark directly in the opened folder is deleted, and a file in a sibling folder that shares the
    /// prefix, or under the other Unicode spelling of the folder, is left on disk.
    func testLiveDeleteTakesAMarkNameAndLeavesFilesOutsideTheFolder() async throws {
        for ssh in ["ssh-fixture", "ssh-no-python-fixture"] {
            let work = try workFolder(), mark = "\u{0301}", decomposed = "cafe\u{0301}"
            for (folder, name) in [("b", "\(mark)x.md"), ("b", "keep.md"), ("bc", "keep.md"), (decomposed, "keep.md")] {
                try FileManager.default.createDirectory(at: work.appendingPathComponent(folder), withIntermediateDirectories: true)
                try Data("bytes".utf8).write(to: work.appendingPathComponent(folder).appendingPathComponent(name))
            }
            let service = SFTPRemoteFileService(executableURL: try executable("sftp-fixture"),
                sshExecutableURL: try executable(ssh), sessionTemporaryDirectory: URL(fileURLWithPath: try fixtureDirectory))
            let suite = "ReaderPathBytes-\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let catalog = RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent"))
            let server = try catalog.add(name: "Loopback", sshHost: "127.0.0.1")
            let broker = RemoteFileBroker(catalog: catalog, tunnels: { [] }, makeService: { service })
            let source = broker.source(server)
            let session = broker.openSession { _ in }
            func delete(_ root: String, _ listed: String, _ path: String) async throws -> [HostDeleteOutcome] {
                let listing = try await session.list(sourceID: source.id, path: listed, openLibrary: false, recheck: false)
                XCTAssertEqual(listing.limited, ssh == "ssh-no-python-fixture")
                return try await session.delete(sourceID: source.id, root: root, targets: [HostDeleteTarget(listingID: listing.id, path: path)])
            }
            let folder = work.path + "/b", marked = folder + "/\(mark)x.md"
            let outcomes = try await delete(folder, folder, marked)
            XCTAssertEqual(outcomes.map(\.path), [marked], ssh)
            XCTAssertNil(outcomes.first?.error, ssh)
            XCTAssertFalse(FileManager.default.fileExists(atPath: marked), ssh)
            for (root, listed, path) in [(folder, work.path + "/bc", work.path + "/bc/keep.md"),
                                         (work.path + "/caf\u{00E9}", work.path + "/" + decomposed, work.path + "/\(decomposed)/keep.md")] {
                do {
                    _ = try await delete(root, listed, path)
                    XCTFail("Deleted \(path) under \(root) with \(ssh)")
                } catch { XCTAssertEqual(error.localizedDescription, "Refresh this remote folder before deleting.", ssh) }
            }
            for kept in ["b/keep.md", "bc/keep.md", "\(decomposed)/keep.md"] {
                XCTAssertTrue(FileManager.default.fileExists(atPath: work.appendingPathComponent(kept).path), "\(kept) with \(ssh)")
            }
            session.close(); broker.stop(); await service.shutdownAndWait()
        }
    }

    func testLiveHelperArchiveRestoreAndBatchDeletePreserveUnselectedFiles() async throws {
        let root = try workFolder(), server = try server()
        let originals = ["a.jpg": Data("image bytes".utf8), "a.prompt.json": Data("{\"prompt\":\"fixture\"}".utf8),
            "a.txt": Data("companion".utf8), "keep.md": Data("# Keep this document".utf8)]
        for (name, bytes) in originals { try bytes.write(to: root.appendingPathComponent(name)) }
        let service = SFTPRemoteFileService(executableURL: try executable("sftp-fixture"),
            sshExecutableURL: try executable("ssh-fixture"), sessionTemporaryDirectory: URL(fileURLWithPath: try fixtureDirectory))
        addTeardownBlock { await service.shutdownAndWait() }
        func call(_ input: HostAssetInput) async throws -> HostAssetResult {
            try await service.readerAsset(server: server, input: input)
        }
        let listing = try await call(.init(action: "list", root: root.path))
        let entries = try XCTUnwrap(listing.entries), primary = try XCTUnwrap(entries.first { $0.name == "a.jpg" })
        var archive = HostAssetInput(action: "archive", root: root.path)
        archive.members = [primary] + RemoteFileBroker.companions(for: primary, entries: entries)
        XCTAssertEqual(Set(archive.members.map(\.name)), ["a.jpg", "a.prompt.json", "a.txt"])
        let archived = try await call(archive)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("a.jpg").path))
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("keep.md")), originals["keep.md"])
        var restore = HostAssetInput(action: "restore", root: root.path)
        restore.recordID = try XCTUnwrap(archived.recordID)
        _ = try await call(restore)
        for (name, bytes) in originals { XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent(name)), bytes) }
        let restoredListing = try await call(.init(action: "list", root: root.path))
        let current = try XCTUnwrap(restoredListing.entries), restored = try XCTUnwrap(current.first { $0.name == "a.jpg" })
        var target = HostAssetInput(action: "delete", root: root.path)
        target.members = [restored] + RemoteFileBroker.companions(for: restored, entries: current)
        var batch = HostAssetInput(action: "deleteBatch", root: root.path); batch.batch = [target]
        let deleted = try await call(batch)
        XCTAssertEqual(deleted.outcomes?.count, 1)
        XCTAssertNil(deleted.outcomes?.first?.error)
        for member in target.members { XCTAssertFalse(FileManager.default.fileExists(atPath: member.path)) }
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("keep.md")), originals["keep.md"])
        let collection = try await call(.init(action: "collection", root: root.path))
        XCTAssertTrue(collection.records?.isEmpty == true)
    }

    /// Closing the reader cancels its jobs and shuts their service down; an upload caught midway leaves nothing behind.
    func testLiveUploadCancelledAtShutdownCleansStagingAndReapsMaster() async throws {
        let local = try workFolder(), remote = try workFolder(), server = try server()
        let file = local.appendingPathComponent("upload.bin")
        try Data(repeating: 0x58, count: 4 * 1_024 * 1_024).write(to: file)
        let service = SFTPRemoteFileService(executableURL: try executable("sftp-slow-fixture"),
            sshExecutableURL: try executable("ssh-fixture"), sessionTemporaryDirectory: URL(fileURLWithPath: try fixtureDirectory))
        let complete = local.appendingPathComponent("completed.txt")
        try Data("first upload".utf8).write(to: complete)
        try await service.uploadWithProgress(server: server, localFile: complete,
            remoteDirectory: remote.path, replaceExisting: false) { _ in }
        XCTAssertEqual(try Data(contentsOf: remote.appendingPathComponent(complete.lastPathComponent)), Data("first upload".utf8))
        let replacement = Data("approved replacement".utf8)
        try replacement.write(to: complete)
        try await service.uploadWithProgress(server: server, localFile: complete,
            remoteDirectory: remote.path, replaceExisting: true) { _ in }
        XCTAssertEqual(try Data(contentsOf: remote.appendingPathComponent(complete.lastPathComponent)), replacement)
        let operation = Task {
            try await service.uploadWithProgress(server: server, localFile: file,
                remoteDirectory: remote.path, replaceExisting: false) { _ in }
        }
        let staged = await waitUntil(seconds: 15, every: .milliseconds(50)) {
            (try? FileManager.default.contentsOfDirectory(at: remote, includingPropertiesForKeys: [.fileSizeKey]))?.contains {
                $0.lastPathComponent.hasPrefix(".relaybar-upload-") && ((try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 0
            } == true
        }
        XCTAssertTrue(staged, "The real server must receive upload bytes before shutdown")
        XCTAssertFalse(FileManager.default.fileExists(atPath: remote.appendingPathComponent(file.lastPathComponent).path))
        // In the broker's order: cancel, begin the shutdown, let the cancelled job finish, then wait for the shutdown.
        operation.cancel()
        service.shutdown()
        do { try await operation.value; XCTFail("Interrupted upload reported success") } catch {}
        await service.shutdownAndWait()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: remote.path), [complete.lastPathComponent], "Cancelled staging must be removed on the live server")
        XCTAssertEqual(try Data(contentsOf: remote.appendingPathComponent(complete.lastPathComponent)), replacement)
        let remaining = try FileManager.default.contentsOfDirectory(atPath: fixtureDirectory)
            .filter { $0.hasPrefix(SSHMaster.controlFolderPrefix) }
        XCTAssertTrue(remaining.isEmpty, "The retired SSH master must release its private control directory")
    }

    func testLiveCommittedArchiveLosesReceiptAtShutdownAndIsNotReplayed() async throws {
        let root = try workFolder(), server = try server(), fixture = URL(fileURLWithPath: try fixtureDirectory)
        let image = root.appendingPathComponent("a.jpg"), bytes = Data("remote committed bytes".utf8)
        try bytes.write(to: image)
        let control = fixture.appendingPathComponent("receipt-control.json")
        let marker = fixture.appendingPathComponent("receipt-ready"), calls = fixture.appendingPathComponent("receipt-calls")
        let data = try JSONSerialization.data(withJSONObject: ["root": root.path, "action": "archive"])
        try data.write(to: control)
        addTeardownBlock {
            for file in [control, marker, calls] { try? FileManager.default.removeItem(at: file) }
        }
        func service() throws -> SFTPRemoteFileService {
            SFTPRemoteFileService(executableURL: try executable("sftp-fixture"),
                sshExecutableURL: try executable("ssh-receipt-fixture"), sessionTemporaryDirectory: fixture)
        }
        let first = try service()
        let listing = try await first.readerAsset(server: server, input: .init(action: "list", root: root.path))
        var archive = HostAssetInput(action: "archive", root: root.path)
        archive.members = [try XCTUnwrap(listing.entries?.first { $0.name == "a.jpg" })]
        let input = archive
        let operation = Task { try await first.readerAsset(server: server, input: input) }
        let committed = await waitUntil(seconds: 15, every: .milliseconds(50)) { FileManager.default.fileExists(atPath: marker.path) }
        XCTAssertTrue(committed, "The wrapper holds only a receipt returned by the real SSH server")
        XCTAssertFalse(FileManager.default.fileExists(atPath: image.path))
        operation.cancel()
        first.shutdown()
        do { _ = try await operation.value; XCTFail("Cancelled mutation returned its held acknowledgement") } catch {}
        await first.shutdownAndWait()
        try FileManager.default.removeItem(at: control)
        let fresh = try service()
        addTeardownBlock { await fresh.shutdownAndWait() }
        let collection = try await fresh.readerAsset(server: server, input: .init(action: "collection", root: root.path))
        let record = try XCTUnwrap(collection.records?.first)
        XCTAssertEqual(collection.records?.count, 1)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: XCTUnwrap(record.members.first?.path))), bytes)
        XCTAssertEqual(try String(contentsOf: calls, encoding: .utf8), "archive\n", "Reconnect must not repeat a submitted mutation")
        XCTAssertFalse(FileManager.default.fileExists(atPath: image.path), "Transport retirement does not undo the server's archive")
    }

    /// Real control socket, real `-O forward`, real data through the forward,
    /// and a real allocated remote port. Then stop and immediately restart,
    /// which is the Task 007 path against genuine OpenSSH timing.
    func testInstallsRulesCarriesTrafficAndRestartsAgainstRealSSH() async throws {
        let arguments = try makeArguments()
        let suiteName = "RelayBarLoopback.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let store = TunnelStore(
            defaults: defaults,
            sshExecutableURL: try executable("ssh-fixture"),
            maxRetryAttempts: 2,
            retryDelayProvider: { _ in 0.2 }
        )
        let app = RelayBarComposition(defaults: defaults, showsWindows: false,
            makeCatalog: { RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent")) },
            makeTunnels: { store }, makeUpdates: { _ in UnavailableUpdateService() }, loginService: LoopbackLoginService())
        addTeardownBlock { await app.stop(); UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        await app.start()
        XCTAssertNil(app.errorMessage)
        let forward = ForwardingRule(
            kind: .local,
            listen: .tcp(bindAddress: "localhost", port: 9_876),
            destination: .tcp(host: "127.0.0.1", port: 8_765)
        )
        let allocated = ForwardingRule(
            kind: .remote,
            listen: .tcp(bindAddress: "localhost", port: 0),
            destination: .tcp(host: "127.0.0.1", port: 8_765)
        )
        let profile = Tunnel(
            name: "Loopback",
            sshHost: "127.0.0.1",
            additionalArguments: arguments,
            rules: [forward, allocated]
        )
        XCTAssertTrue(profile.isSafeToRun)
        let temporary = FileManager.default.temporaryDirectory.path
        func controlFolders() -> Set<String> {
            Set(((try? FileManager.default.contentsOfDirectory(atPath: temporary)) ?? [])
                .filter { $0.hasPrefix(SSHMaster.controlFolderPrefix) })
        }
        let before = controlFolders()

        store.start(profile)
        let started = await waitUntil(seconds: 15, every: .milliseconds(50)) { store.phase(for: profile) == .running }
        XCTAssertTrue(started, "did not reach running: \(store.phase(for: profile))")

        // The master's control socket is in a fresh folder only this user can open (Task 115).
        let made = controlFolders().subtracting(before)
        XCTAssertFalse(made.isEmpty, "The tunnel's control folder is made as the remote-file session makes its own")
        for name in made {
            let attributes = try FileManager.default.attributesOfItem(atPath: temporary + "/" + name)
            XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o700, name)
            XCTAssertEqual((attributes[.ownerAccountID] as? NSNumber)?.uint32Value, getuid(), name)
        }

        // OpenSSH reported a real allocated port for the port-0 remote rule.
        let runtimePort = store.runtimePorts(for: profile)[allocated.id]
        XCTAssertNotNil(runtimePort)
        XCTAssertTrue((1...65_535).contains(runtimePort ?? 0))

        // Real bytes through the real forward.
        var request = URLRequest(url: URL(string: "http://localhost:9876/")!)
        request.timeoutInterval = 5
        let (data, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("relaybar-live-ok"))

        // Task 007: stop, then start again immediately.
        store.stop(profile)
        XCTAssertEqual(store.phase(for: profile), .stopped)
        store.start(profile)
        let restarted = await waitUntil(seconds: 15, every: .milliseconds(50)) { store.phase(for: profile) == .running }
        XCTAssertTrue(restarted, "restart failed: \(store.phase(for: profile))")
        if case .failed(let message) = store.phase(for: profile) {
            XCTFail("restart reported: \(message)")
        }

        // The restarted launch allocated its own port and still carries traffic.
        XCTAssertNotNil(store.runtimePorts(for: profile)[allocated.id])
        let (secondData, secondResponse) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((secondResponse as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertTrue(
            String(decoding: secondData, as: UTF8.self).contains("relaybar-live-ok")
        )
        await app.stop()
        XCTAssertEqual(store.terminatingSSHProcessCount, 0)
        XCTAssertTrue(app.runtime.statuses.isEmpty)
    }

    /// Against a real server: entries whose names hold glob metacharacters list
    /// correctly and can be opened, because sftp's quoting matches them
    /// literally. This is the evidence that reverted the Task 005 refusal.
    func testListsAndOpensRealGlobNamedEntries() async throws {
        let directory = try fixtureDirectory
        let service = SFTPRemoteFileService(executableURL: try executable("sftp-fixture"), sshExecutableURL: try executable("ssh-fixture"))
        addTeardownBlock { await service.shutdownAndWait() }
        let server = RemoteServer(
            id: UUID(),
            name: "loopback",
            sshHost: "127.0.0.1",
            additionalArguments: try makeArguments()
        )

        let entries = try await service.list(server: server, path: "\(directory)/files")
        let names = Set(entries.map(\.name))
        XCTAssertTrue(names.contains("plain.md"), "got \(names)")
        XCTAssertTrue(names.contains("report[2026]"), "glob-named row must survive listing")
        XCTAssertTrue(names.contains("draft?.md"), "glob-named row must survive listing")

        // The bracketed directory opens: sftp matched it literally rather than
        // treating [2026] as a character class.
        let bracketed = try await service.list(
            server: server,
            path: "\(directory)/files/report[2026]"
        )
        XCTAssertTrue(bracketed.isEmpty, "expected the fixture directory to be empty")

        // A star in a directory name is likewise literal, not a wildcard.
        let starred = try await service.list(
            server: server,
            path: "\(directory)/files/star*dir"
        )
        XCTAssertTrue(starred.isEmpty, "expected the fixture directory to be empty")

        // A plain path still round-trips through real sftp.
        let parent = try await service.list(server: server, path: directory)
        XCTAssertTrue(parent.contains { $0.name == "files" && $0.isDirectory })
    }
}

private struct LoopbackLoginService: LoginItemServicing {
    var status: LoginItemStatus { .notRegistered }
    func register() throws {}
    func unregister() throws {}
    func openLoginItemsSettings() {}
}
