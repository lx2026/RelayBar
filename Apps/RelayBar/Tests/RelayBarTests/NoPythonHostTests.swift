import AppKit
import RemoteHostContracts
import Foundation
import ImageIO
import PreviewSupport
import UniformTypeIdentifiers
import XCTest
@testable import ReaderKit
@testable import RelayBar

/// A host with no Python 3: the reader lists, opens, copies and deletes its files through RelayBar over SFTP alone,
/// and everything that needs the helper is refused without an SSH call.
@MainActor
final class NoPythonHostTests: XCTestCase {
    private struct Fixture {
        let broker: RemoteFileBroker
        let host: NoPythonHost
        let source: HostSource
        let root: URL
        let session: RemoteFileBroker.Session
        let client: RelayRemoteClient
        var folder: URL { root.appendingPathComponent("host") }
    }

    private func fixture() throws -> Fixture {
        let suite = "NoPython.\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        addTeardownBlock { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let catalog = RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent"))
        let server = try catalog.add(name: "Fixture", sshHost: "fixture.invalid")
        let host = try NoPythonHost(folder: root.appendingPathComponent("host"))
        let broker = RemoteFileBroker(catalog: catalog, makeService: { host })
        let session = broker.openSession()
        let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost(session), cacheRoot: root.appendingPathComponent("cache"))
        addTeardownBlock { await client.shutdown(); await session.close(); await broker.shutdown() }
        return Fixture(broker: broker, host: host, source: broker.source(server), root: root, session: session, client: client)
    }

    func testTheHostIsListedOverSFTPAndRememberedUntilANewSessionOrARecheck() async throws {
        let fixture = try fixture()
        let opened = try await fixture.client.openReviewLibrary(source: fixture.source, path: "/docs")
        XCTAssertTrue(opened.limitedHost)
        XCTAssertNil(opened.reviewLibrary, "search and comments need the helper, so no library is opened")
        XCTAssertEqual(opened.photos.map(\.name).sorted(), ["a.png", "notes.md"])
        XCTAssertEqual(opened.rootFolder.children.map(\.name), ["sub"], "the symbolic link is left out, as the helper leaves it")
        let image = try XCTUnwrap(opened.photos.first { $0.name == "a.png" })
        XCTAssertEqual(image.remote?.limitedHost, true)
        XCTAssertEqual(image.remote?.companions.map(\.name), ["a.json"])
        XCTAssertNil(image.remote?.entry.fingerprint)
        XCTAssertNotNil(image.modifiedAt, "the time `ls -la` printed is read")
        var actions = await fixture.host.takeActions()
        XCTAssertEqual(actions, ["helper list", "ls /docs"])

        _ = try await fixture.client.list(source: fixture.source, path: "/docs/sub")
        actions = await fixture.host.takeActions()
        XCTAssertEqual(actions, ["ls /docs/sub"], "the session remembers the host has no Python 3")

        let other = fixture.broker.openSession()
        let second = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost(other), cacheRoot: fixture.root.appendingPathComponent("cache2"))
        _ = try await second.list(source: fixture.source, path: "/docs")
        actions = await fixture.host.takeActions()
        XCTAssertEqual(actions, ["helper list", "ls /docs"], "a new session asks the helper again")
        await second.shutdown(); other.close()

        await fixture.client.recheckHelper(fixture.source)
        _ = try await fixture.client.list(source: fixture.source, path: "/docs")
        _ = try await fixture.client.list(source: fixture.source, path: "/docs")
        actions = await fixture.host.takeActions()
        XCTAssertEqual(actions, ["helper list", "ls /docs", "ls /docs"], "Refresh and Retry ask the helper again, once")
    }

    /// Add Path…'s home folder comes over SFTP, as on a host with Python 3: one `pwd`, no helper call and no listing.
    func testTheHomeFolderComesOverSFTP() async throws {
        let fixture = try fixture()
        let home = try await fixture.client.home(fixture.source)
        XCTAssertEqual(home, "/docs")
        let actions = await fixture.host.takeActions()
        XCTAssertEqual(actions, ["pwd"])
    }

    func testTheSFTPListingKeepsTheTenThousandEntryLimit() async throws {
        let fixture = try fixture()
        let full = try await fixture.client.list(source: fixture.source, path: "/many-10000")
        XCTAssertEqual(full.files.count, 10_000)
        XCTAssertTrue(full.limitedHost)
        do {
            _ = try await fixture.client.list(source: fixture.source, path: "/many-10001")
            XCTFail("A folder over the limit was listed")
        } catch {
            XCTAssertEqual(error.localizedDescription, "This folder exceeds 10,000 entries. Open a smaller folder.")
        }
    }

    func testADocumentAndAnImageOpenFromTheirOriginals() async throws {
        let fixture = try fixture()
        let listed = try await fixture.client.list(source: fixture.source, path: "/docs")
        _ = await fixture.host.takeActions()

        let notes = try XCTUnwrap(listed.photos.first { $0.name == "notes.md" })
        let local = try await fixture.client.resolve(notes)
        XCTAssertEqual(try String(contentsOf: local.url, encoding: .utf8), "# Notes")
        var actions = await fixture.host.takeActions()
        XCTAssertEqual(actions, ["stat /docs/notes.md", "get /docs/notes.md", "stat /docs/notes.md"],
                       "an SFTP stat before and after the copy stands in for the helper's")

        // There are no host-made previews: a tile gets nothing and shows its file icon; the image on show is decoded
        // from its original.
        let image = try XCTUnwrap(listed.photos.first { $0.name == "a.png" })
        let images = ImageRepository(remoteClient: fixture.client)
        let tile = await images.image(for: image, maxPixelSize: 512, priority: 1)
        XCTAssertNil(tile)
        let shown = await images.image(for: image, maxPixelSize: 512)
        XCTAssertEqual(shown?.width, 64)
        let details = await ImageMetadataReader.read(photo: image, remoteClient: fixture.client, remotePreview: fixture.client)
        XCTAssertTrue(details.identity.contains(MetadataRow(label: "Dimensions", value: "64 × 48")))
        XCTAssertEqual(details.sidecarText?.contains("harbour at dusk"), true, "the details show the sidecar, a.json")
        XCTAssertFalse(details.identity.contains { $0.label == "Preview" })
        do {
            _ = try await fixture.client.preview(image, pixels: 512)
            XCTFail("A host-made preview was offered")
        } catch { XCTAssertEqual(error.localizedDescription, ReaderRemoteHelper.missingPython) }
        actions = await fixture.host.takeActions()
        XCTAssertFalse(actions.contains { $0.hasPrefix("helper") }, "nothing that needs the helper reaches the host")
        XCTAssertTrue(actions.contains("get /docs/a.png"))

        let stats = try await fixture.client.documentStats(source: fixture.source, root: "/docs",
                                                           paths: ["/docs/notes.md", "/docs/missing.png"])
        XCTAssertEqual(stats.map(\.path), ["/docs/notes.md"], "a missing resource is left out")
        XCTAssertEqual(stats.first?.size, 7)

        // A file that changed after it was listed is refused, not copied.
        try Data("# Notes, longer now".utf8).write(to: fixture.folder.appendingPathComponent("docs/changed.md"))
        let again = try await fixture.client.list(source: fixture.source, path: "/docs")
        try Data("# Changed again, and longer".utf8).write(to: fixture.folder.appendingPathComponent("docs/changed.md"))
        let changed = try XCTUnwrap(again.photos.first { $0.name == "changed.md" })
        do {
            _ = try await fixture.client.resolve(changed)
            XCTFail("A changed file was copied")
        } catch { XCTAssertEqual(error.localizedDescription, "File changed. Refresh the folder and retry.") }
    }

    /// A missing resource is left out because SFTP said it is not there, whatever sentence that reads as; a failure
    /// whose words merely match that sentence is an error.
    func testAMissingResourceIsKnownByItsKindNotItsWords() async throws {
        let fixture = try fixture()
        _ = try await fixture.client.list(source: fixture.source, path: "/docs")
        let paths = ["/docs/notes.md", "/docs/missing.png"]
        let stats = try await fixture.client.documentStats(source: fixture.source, root: "/docs", paths: paths)
        XCTAssertEqual(stats.map(\.path), ["/docs/notes.md"])
        await fixture.host.setMissingStat(.commandFailed(RemoteFileError.notFound.localizedDescription))
        do {
            _ = try await fixture.client.documentStats(source: fixture.source, root: "/docs", paths: paths)
            XCTFail("A failure was taken for a missing file by its words")
        } catch { XCTAssertEqual(error.localizedDescription, "The remote path wasn’t found.") }
        XCTAssertEqual(RemoteFileError.notFound.localizedDescription, "The remote path wasn’t found.", "What a person reads is unchanged")
    }

    /// A fetch is three steps on the host (stat, copy, stat). The broker runs them as one call, so the host's
    /// connection is held throughout and is never the one evicted, while another host's call runs as its own.
    func testAFetchHoldsItsConnectionAcrossItsStepsWhileAnotherHostIsCalled() async throws {
        let fixture = try fixture()
        let other = fixture.broker.source(RemoteServer(id: UUID(), name: "Other", sshHost: "other.invalid", additionalArguments: []))
        let listed = try await fixture.client.list(source: fixture.source, path: "/docs")
        let notes = try XCTUnwrap(listed.photos.first { $0.name == "notes.md" })
        let gate = HeldCall()
        await fixture.host.holdGets(gate)
        let fetch = Task { try await fixture.client.resolve(notes) }
        let deadline = ContinuousClock.now + .seconds(5)
        while !(await fixture.host.calls.contains { $0.action == "get /docs/notes.md" }) {
            guard ContinuousClock.now < deadline else { return XCTFail("The copy never began") }
            try await Task.sleep(for: .milliseconds(10))
        }
        _ = try await fixture.client.list(source: other, path: "/docs/sub")
        await gate.open()
        _ = try await fetch.value
        let calls = await fixture.host.calls
        let steps = calls.filter { ["stat /docs/notes.md", "get /docs/notes.md"].contains($0.action) }
        XCTAssertEqual(steps.map(\.action), ["stat /docs/notes.md", "get /docs/notes.md", "stat /docs/notes.md"])
        let fetchCall = try XCTUnwrap(steps.first?.call)
        XCTAssertTrue(steps.allSatisfy { $0.call == fetchCall }, "One held call for every step of the fetch")
        let otherCall = try XCTUnwrap(calls.first { $0.action == "ls /docs/sub" }?.call)
        XCTAssertNotEqual(otherCall, fetchCall, "Another host's listing, made during the copy, is a call of its own")
    }

    func testUploadAndDownloadWorkAgainstTheSFTPListing() async throws {
        let fixture = try fixture()
        _ = try await fixture.client.list(source: fixture.source, path: "/docs")
        let local = fixture.root.appendingPathComponent("local")
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        let file = local.appendingPathComponent("report.pdf")
        try Data(repeating: 7, count: 2_048).write(to: file)
        try await fixture.client.upload(file, source: fixture.source, folder: "/docs", replacing: false) { _ in }
        XCTAssertEqual(try Data(contentsOf: fixture.folder.appendingPathComponent("docs/report.pdf")).count, 2_048)

        let copy = local.appendingPathComponent("notes copy.md")
        try await fixture.client.download(source: fixture.source, path: "/docs/notes.md", directory: false, to: copy) { _ in }
        XCTAssertEqual(try String(contentsOf: copy, encoding: .utf8), "# Notes")
        let folder = local.appendingPathComponent("sub copy")
        try await fixture.client.download(source: fixture.source, path: "/docs/sub", directory: true, to: folder) { _ in }
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("inside.txt"), encoding: .utf8), "inside")
        let actions = await fixture.host.takeActions()
        XCTAssertFalse(actions.dropFirst().contains { $0.hasPrefix("helper") })
    }

    func testDeleteRemovesEachGroupAndReportsAFolderOnItsOwn() async throws {
        let fixture = try fixture()
        let listed = try await fixture.client.list(source: fixture.source, path: "/docs")
        _ = await fixture.host.takeActions()
        let image = try XCTUnwrap(listed.photos.first { $0.name == "a.png" })
        let failures = await fixture.client.delete([image], root: "/docs")
        XCTAssertTrue(failures.isEmpty, failures.map(\.reason).joined(separator: "\n"))
        for name in ["a.png", "a.json"] {
            XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.folder.appendingPathComponent("docs/\(name)").path))
        }
        let actions = await fixture.host.takeActions()
        XCTAssertEqual(actions.filter { $0.hasPrefix("rm") }, ["rm /docs/a.png", "rm /docs/a.json"])
        // A group is checked whole before any of it goes, and each delete checks its file again.
        XCTAssertEqual(actions.filter { $0.hasPrefix("stat") }, ["stat /docs/a.png", "stat /docs/a.json", "stat /docs/a.png", "stat /docs/a.json"])
        XCTAssertFalse(actions.contains { $0.hasPrefix("helper") })

        // A folder is refused on its own; the file beside it in the same batch is deleted.
        let listingID = try XCTUnwrap(listed.photos.first { $0.name == "notes.md" }?.remote?.listingID)
        let outcomes = try await fixture.session.delete(sourceID: fixture.source.id, root: "/docs", targets: [
            HostDeleteTarget(listingID: listingID, path: "/docs/sub"), HostDeleteTarget(listingID: listingID, path: "/docs/notes.md")])
        XCTAssertEqual(outcomes.map(\.path), ["/docs/sub", "/docs/notes.md"])
        XCTAssertEqual(outcomes[0].error, "The folder was not deleted. Only listed regular files can be deleted.")
        XCTAssertNil(outcomes[1].error)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.folder.appendingPathComponent("docs/sub/inside.txt").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.folder.appendingPathComponent("docs/notes.md").path))
        // A file with no companions is checked once, by its delete.
        let single = await fixture.host.takeActions()
        XCTAssertEqual(single.filter { $0.hasPrefix("stat") }, ["stat /docs/notes.md"])
    }

    /// With every SSH connection held, a delete on a host with no Python 3 is refused before anything is sent, in the
    /// words a person read at `8e6d4d5`, where the ninth host was refused before the delete ran: not as a file that
    /// was not deleted.
    func testADeleteWithNoConnectionToSpareIsRefusedAsBusyBeforeAnythingIsSent() async throws {
        let fixture = try fixture()
        let listed = try await fixture.client.list(source: fixture.source, path: "/docs")
        let listingID = try XCTUnwrap(listed.photos.first { $0.name == "notes.md" }?.remote?.listingID)
        await fixture.host.setDeleteBusy(true)
        _ = await fixture.host.takeActions()
        do {
            let outcomes = try await fixture.session.delete(sourceID: fixture.source.id, root: "/docs", targets: [
                HostDeleteTarget(listingID: listingID, path: "/docs/notes.md")])
            XCTFail("A delete with no connection to spare reported \(outcomes.map { $0.error ?? "deleted" })")
        } catch {
            XCTAssertEqual(error.message, "Remote viewer is busy. Retry shortly.")
            XCTAssertEqual(error.reason, .busy)
        }
        let failures = await fixture.client.delete(listed.photos.filter { $0.name == "notes.md" }, root: "/docs")
        XCTAssertEqual(failures.map(\.reason), ["Remote viewer is busy. Retry shortly."])
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.folder.appendingPathComponent("docs/notes.md").path))
        let actions = await fixture.host.takeActions()
        XCTAssertFalse(actions.contains { $0.hasPrefix("rm") }, "\(actions)")
    }

    func testAHelperFailureThatIsNotMissingPythonStaysAnError() async throws {
        let fixture = try fixture()
        await fixture.host.setHelper(.failing)
        do {
            _ = try await fixture.client.openReviewLibrary(source: fixture.source, path: "/docs")
            XCTFail("A failing helper was taken for a missing one")
        } catch { XCTAssertTrue(error.localizedDescription.hasPrefix("Remote helper failed."), error.localizedDescription) }
        let actions = await fixture.host.takeActions()
        XCTAssertEqual(actions, ["helper list"], "no SFTP listing stands in for it")
    }

    func testWhenSFTPFailsTooTheListingFailsWithItsError() async throws {
        let fixture = try fixture()
        await fixture.host.setSFTPWorks(false)
        do {
            _ = try await fixture.client.list(source: fixture.source, path: "/docs")
            XCTFail("A listing came from nowhere")
        } catch { XCTAssertEqual(error.localizedDescription, ConnectionFailure.connectionLost.message) }
    }

    /// The remote shell's own words for a missing `python3`, in the common shells, are the only failures read as
    /// "no Python".
    func testAMissingPythonIsReadFromTheShellsOwnWords() async throws {
        let missing: [(Int32, String)] = [
            (127, "bash: line 1: python3: command not found"),
            (127, "sh: 1: python3: not found"),
            (127, "zsh:1: command not found: python3"),
            (127, "fish: Unknown command: python3"),
            (1, "python3: Command not found."),
            (127, "env: python3: No such file or directory"),
            (1, "xcode-select: note: No developer tools were found, requesting install.")
        ]
        for (status, words) in missing {
            XCTAssertTrue(ReaderRemoteHelper.lacksPython(status: status, diagnostics: words), words)
        }
        let other: [(Int32, String)] = [
            (0, "bash: python3: command not found"),
            (1, "  File \"<string>\", line 1\nSyntaxError: invalid syntax"),
            (255, "ssh: Could not resolve hostname fixture.invalid: nodename nor servname provided"),
            (1, "PermissionError: [Errno 13] Permission denied: '/docs'")
        ]
        for (status, words) in other {
            XCTAssertFalse(ReaderRemoteHelper.lacksPython(status: status, diagnostics: words), words)
        }

        // Through the real service, with an `ssh` that answers as bash does.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("NoPythonSSH-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let ssh = folder.appendingPathComponent("ssh")
        try Data("#!/bin/sh\nprintf 'bash: line 1: python3: command not found\\n' >&2\nexit 127\n".utf8).write(to: ssh)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: ssh.path)
        let service = SFTPRemoteFileService(executableURL: URL(fileURLWithPath: "/usr/bin/false"), connectionSharing: false,
                                            sshExecutableURL: ssh)
        defer { service.shutdown() }
        let server = RemoteServer(id: UUID(), name: "Fixture", sshHost: "fixture.invalid", additionalArguments: [])
        do {
            _ = try await service.readerAsset(server: server, input: HostAssetInput(action: "list", root: "/docs"))
            XCTFail("The helper ran on a host with no Python 3")
        } catch { XCTAssertTrue(error is ReaderHelperMissing, "\(error)") }
    }
}

/// A host with no Python 3. Every helper call fails as the remote shell reports a missing `python3` (or, when set,
/// fails another way), while SFTP works against a folder on this Mac: listings are written as OpenSSH's `ls -la`
/// prints them and read by RelayBar's own parser. `/many-N` lists N files that are never written.
actor NoPythonHost: RemoteFileServing {
    enum Helper { case missing, failing }
    let folder: URL
    private var helper = Helper.missing
    private var sftpWorks = true
    private var deleteBusy = false
    /// What a stat of a missing path throws.
    private var missingStat = RemoteFileError.notFound
    private var actions: [String] = []

    init(folder: URL) throws {
        self.folder = folder
        let docs = folder.appendingPathComponent("docs")
        try FileManager.default.createDirectory(at: docs.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try Data("# Notes".utf8).write(to: docs.appendingPathComponent("notes.md"))
        try NoPythonHost.png(width: 64, height: 48).write(to: docs.appendingPathComponent("a.png"))
        try Data(#"{"title": "harbour at dusk"}"#.utf8).write(to: docs.appendingPathComponent("a.json"))
        try Data("inside".utf8).write(to: docs.appendingPathComponent("sub/inside.txt"))
        try FileManager.default.createSymbolicLink(atPath: docs.appendingPathComponent("link").path, withDestinationPath: "notes.md")
    }

    func setHelper(_ value: Helper) { helper = value }
    func setSFTPWorks(_ value: Bool) { sftpWorks = value }
    /// Every SSH connection is held: a delete is refused as the SSH session refuses one.
    func setDeleteBusy(_ value: Bool) { deleteBusy = value }
    func setMissingStat(_ error: RemoteFileError) { missingStat = error }
    func takeActions() -> [String] { defer { actions = [] }; return actions }

    func readerAsset(server: RemoteServer, input: HostAssetInput) async throws -> HostAssetResult {
        note("helper " + input.action)
        switch helper {
        case .missing: throw ReaderHelperMissing()
        case .failing: throw HostError(ReaderRemoteHelper.missingPython + " Permission was denied for this server or path.")
        }
    }

    /// The fixture's SFTP starts in `/docs`.
    func home(server: RemoteServer) async throws -> String {
        try checkSFTP()
        note("pwd")
        return "/docs"
    }

    func list(server: RemoteServer, path: String) async throws -> [RemoteFileEntry] {
        try checkSFTP()
        note("ls " + path)
        if path.hasPrefix("/many-"), let count = Int(path.dropFirst(6)) {
            let lines = (0..<count).map { "-rw-r--r-- 1 alice staff 4 Aug 24 12:00 file-\($0).txt" }
            return try SFTPListingParser.parse(lines.joined(separator: "\n"), parentPath: path)
        }
        let directory = local(path)
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        let lines = try names.map { try line(directory.appendingPathComponent($0), listedAs: $0) }
        return try SFTPListingParser.parse(lines.joined(separator: "\n"), parentPath: path)
    }

    func statFile(server: RemoteServer, path: String) async throws -> RemoteFileEntry? {
        try checkSFTP()
        note("stat " + path)
        let url = local(path)
        guard let type = try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType else {
            throw missingStat
        }
        if type == .typeDirectory { _ = try await list(server: server, path: path); return nil }
        return try SFTPListingParser.parseFile(try line(url, listedAs: path), path: path)
    }

    /// An original the reader asked for (`maximumBytes` given) is a `get`; any other copy a `download`.
    func download(server: RemoteServer, entry: RemoteFileEntry, to destination: URL, maximumBytes: Int64?,
                  progress: @escaping @Sendable (Int64) -> Void) async throws {
        try checkSFTP()
        note((maximumBytes == nil ? "download " : "get ") + entry.path)
        if maximumBytes != nil, let heldGet { await heldGet.wait() }
        try FileManager.default.copyItem(at: local(entry.path), to: destination)
        progress(entry.size ?? 0)
    }

    func uploadWithProgress(server: RemoteServer, localFile: URL, remoteDirectory: String, replaceExisting: Bool,
                            update: @escaping @Sendable (RemoteUploadUpdate) -> Void) async throws {
        try checkSFTP()
        note("put " + remoteDirectory + "/" + localFile.lastPathComponent)
        let target = local(remoteDirectory).appendingPathComponent(localFile.lastPathComponent)
        if FileManager.default.fileExists(atPath: target.path) {
            guard replaceExisting else { throw RemoteFileError.uploadConflict }
            try FileManager.default.removeItem(at: target)
        }
        try FileManager.default.copyItem(at: localFile, to: target)
        let size = Int64((try? localFile.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        update(RemoteUploadUpdate(completedBytes: size, totalBytes: size))
    }

    /// As the window's delete: one listed regular file, checked again just before `rm`.
    func delete(server: RemoteServer, entry: RemoteFileEntry) async throws {
        guard entry.kind == .file else { throw RemoteFileError.deleteNotSubmitted("Only one listed regular file can be deleted.") }
        if deleteBusy { throw RemoteFileError.connectionsInUse }
        guard let current = try await statFile(server: server, path: entry.path),
              current.size == entry.size, current.modificationText == entry.modificationText else {
            throw RemoteFileError.deleteTargetChanged
        }
        note("rm " + entry.path)
        try FileManager.default.removeItem(at: local(entry.path))
    }

    /// The call of the broker's that each step ran in, as `holding` named it, by step.
    @TaskLocal static var call: UUID?
    private(set) var calls: [(action: String, call: UUID?)] = []
    /// A `get` waits here while set.
    private var heldGet: HeldCall?
    func holdGets(_ gate: HeldCall?) { heldGet = gate }
    private func note(_ action: String) { actions.append(action); calls.append((action, Self.call)) }

    /// As the SFTP service's: each call the broker makes runs as one, and every step in it is noted with it.
    @MainActor func holding<Value>(_ body: @MainActor () async throws -> Value) async throws -> Value {
        try await Self.$call.withValue(UUID()) { try await body() }
    }

    private func checkSFTP() throws {
        guard sftpWorks else { throw RemoteFileError.commandFailed(ConnectionFailure.connectionLost.message) }
    }
    private func local(_ path: String) -> URL { folder.appendingPathComponent(String(path.dropFirst())) }
    /// One line of `ls -la`, with the time in the recent form OpenSSH uses.
    private func line(_ url: URL, listedAs name: String) throws -> String {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let type = attributes[.type] as? FileAttributeType
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "MMM d HH:mm"
        let time = formatter.string(from: attributes[.modificationDate] as? Date ?? Date())
        let mode = type == .typeDirectory ? "drwxr-xr-x" : type == .typeSymbolicLink ? "lrwxr-xr-x" : "-rw-r--r--"
        let target = type == .typeSymbolicLink ? " -> " + (try FileManager.default.destinationOfSymbolicLink(atPath: url.path)) : ""
        return "\(mode) 1 alice staff \(size) \(time) \(name)\(target)"
    }

    static func png(width: Int, height: Int) -> Data {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.2, green: 0.45, blue: 0.7, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return data as Data
    }
}

/// The reader on a host with no Python 3, in RelayBar: one notice for the host, the controls that need the helper
/// disabled, and Delete with Undo as on any host.
@MainActor
final class NoPythonReaderTests: XCTestCase {
    private func open(showsWindows: Bool) async throws -> (HostFixture, NoPythonHost, LibraryStore, HostSource) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("NoPythonReader-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let host = try NoPythonHost(folder: folder)
        let fixture = try HostFixture(showsWindows: showsWindows, fileService: host)
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        let server = try fixture.app.environment.catalog.add(name: "build-box", sshHost: "build-box.invalid")
        if showsWindows {
            fixture.app.remoteFiles()
            let opened = await waitUntil(seconds: 5) { fixture.app.reader != nil && fixture.app.readerWindow.window != nil }
            XCTAssertTrue(opened)
        } else {
            await fixture.app.openReaderNow()
        }
        let session = try XCTUnwrap(fixture.app.reader)
        await session.store.start(modelContext: session.container.mainContext)
        await fixture.app.runtime.settled()
        let source = try XCTUnwrap(fixture.app.readerHost).source(server)
        await session.store.openRemote(source, path: "/docs")
        return (fixture, host, session.store, source)
    }

    func testTheNoticeShowsOnceAndWhatNeedsTheHelperIsDisabled() async throws {
        let (_, host, store, source) = try await open(showsWindows: false)
        XCTAssertTrue(store.isLimitedHost)
        XCTAssertEqual(store.notice?.message, LibraryStore.limitedHostNotice)
        XCTAssertEqual(store.notice?.message,
                       "This host has no Python 3. Search covers names in loaded folders only. Comments, archive and thumbnails are unavailable.")
        // Comments: no library is opened on the host, so no document gets a comment target and Add Comment stays off.
        XCTAssertNil(store.remoteFolders?.reviewLibrary)
        // Archive: the footer's Archive button, Archive Selected Assets and the toolbar's Archive are all off.
        XCTAssertFalse(store.canShowArchive)
        store.setFilter(.archive)
        XCTAssertEqual(store.filter, .all)
        let image = try XCTUnwrap(store.photos.first { $0.name == "a.png" })
        store.select(image)
        XCTAssertFalse(store.mutations.canArchive)
        XCTAssertTrue(store.mutations.canDelete, "Delete works over SFTP")
        XCTAssertTrue(store.canRefresh)

        // Once per host in this reader session: not again for another folder, nor after Refresh.
        store.dismissNotice()
        await store.openRemote(source, path: "/docs/sub", browseFolder: true)
        XCTAssertNil(store.notice)
        await store.openRemote(source, path: "/docs", browseFolder: true)
        _ = await host.takeActions()
        store.refresh()
        var actions: [String] = []
        for _ in 0..<500 where !actions.contains("helper list") {
            actions += await host.takeActions()
            if !actions.contains("helper list") { try await Task.sleep(for: .milliseconds(10)) }
        }
        // The image on show is fetched from its original meanwhile; the listing asks the helper first.
        XCTAssertEqual(actions.filter { $0.hasPrefix("helper") || $0.hasPrefix("ls") }.prefix(2), ["helper list", "ls /docs"],
                       "Refresh asks the host's helper again")
        let settled = await waitUntil(seconds: 5) { !store.scans.isScanning }
        XCTAssertTrue(settled)
        XCTAssertTrue(store.isLimitedHost)
        XCTAssertNil(store.notice, "the notice is not shown twice for one host")
    }

    func testDeleteWaitsWithUndoAndThenRemovesTheFileOverSFTP() async throws {
        let (_, host, store, _) = try await open(showsWindows: false)
        store.dismissNotice()
        _ = await host.takeActions()
        let notes = try XCTUnwrap(store.photos.first { $0.name == "notes.md" })
        store.select(notes)
        store.mutations.remoteDeletionDelay = .seconds(60)
        store.mutations.deleteSelected()
        XCTAssertEqual(store.mutations.pendingDeletionItems.map(\.name), ["notes.md"])
        XCTAssertEqual(store.notice?.message, "Deleting notes.md…")
        XCTAssertEqual(store.notice?.actionTitle, "Undo")
        store.mutations.undoPendingDeletion()
        XCTAssertTrue(store.mutations.pendingDeletionItems.isEmpty)
        XCTAssertTrue(store.photos.contains { $0.name == "notes.md" })
        let none = await host.takeActions()
        XCTAssertFalse(none.contains { $0.hasPrefix("rm") }, "Undo sends nothing")

        store.mutations.deletionClock = { _ in }
        store.select(notes)
        store.mutations.deleteSelected()
        var actions: [String] = []
        for _ in 0..<500 where !actions.contains("rm /docs/notes.md") {
            actions += await host.takeActions()
            if !actions.contains("rm /docs/notes.md") { try await Task.sleep(for: .milliseconds(10)) }
        }
        XCTAssertTrue(actions.contains("rm /docs/notes.md"))
        XCTAssertFalse(actions.contains { $0.hasPrefix("helper") })
        let gone = await waitUntil(seconds: 5) { !store.photos.contains { $0.name == "notes.md" } && store.errorMessage == nil }
        XCTAssertTrue(gone, store.errorMessage ?? "notes.md is still listed")
        XCTAssertFalse(FileManager.default.fileExists(atPath: host.folder.appendingPathComponent("docs/notes.md").path))
    }

    /// Off-screen PNGs, light and dark, of a folder on a host with no Python 3 in Icons and in Files with the notice,
    /// when `RELAYBAR_SNAPSHOT_DIR` is set.
    func testWritesTheNoPythonHostSnapshots() async throws {
        guard let path = ProcessInfo.processInfo.environment["RELAYBAR_SNAPSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set RELAYBAR_SNAPSHOT_DIR to write the snapshots of a host with no Python 3.")
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let (fixture, host, store, _) = try await open(showsWindows: true)
        try NoPythonHost.png(width: 48, height: 64).write(to: host.folder.appendingPathComponent("docs/b.png"))
        try Data("Taken at the harbour.".utf8).write(to: host.folder.appendingPathComponent("docs/b.txt"))
        try Data([0, 0, 0, 24]).write(to: host.folder.appendingPathComponent("docs/take.mov"))
        store.refresh()
        let listed = await waitUntil(seconds: 5) { store.photos.contains { $0.name == "take.mov" } && !store.scans.isScanning }
        XCTAssertTrue(listed)
        let window = try XCTUnwrap(fixture.app.readerWindow.window)
        let content = try XCTUnwrap(window.contentView)
        for (mode, name) in [(ReaderViewMode.contactSheet, "sheet"), (.inspect, "tree")] {
            store.setViewMode(mode)
            if mode == .inspect, let image = store.photos.first(where: { $0.name == "a.png" }) { store.select(image) }
            for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                window.appearance = NSAppearance(named: appearance)
                if store.notice == nil { store.showNotice(LibraryStore.limitedHostNotice) }
                try await Task.sleep(for: .milliseconds(600))
                content.layoutSubtreeIfNeeded()
                let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
                content.cacheDisplay(in: content.bounds, to: bitmap)
                try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                    .write(to: directory.appendingPathComponent("reader-no-python-\(name)-\(label).png"))
                XCTAssertFalse(window.isKeyWindow)
                XCTAssertLessThan(window.frame.maxX, -50_000)
            }
        }
    }
}
