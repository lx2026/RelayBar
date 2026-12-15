import RemoteHostContracts
import Foundation
import os
import XCTest
@testable import ReaderKit
@testable import RelayBar

/// Upload, download, Export Exact Copy… and the saved hosts, as the reader asks for them through its session with
/// the broker in the same process.
@MainActor
final class ReaderTransferTests: XCTestCase {
    private struct Fixture {
        let broker: RemoteFileBroker
        let catalog: RemoteServerCatalog
        let service: ScriptedReaderService
        let client: RelayRemoteClient
        let session: RemoteFileBroker.Session
        let root: URL
        let defaults: UserDefaults
        @MainActor func source(_ host: String) throws -> HostSource {
            let server = try XCTUnwrap(catalog.servers(from: []).first { $0.sshHost == host })
            return broker.source(server)
        }
    }

    /// `sftp` puts the real SFTP service, run against a scripted `sftp`, behind the copies.
    private func fixture(sftp: Bool = false) throws -> Fixture {
        let suite = "ReaderTransfer.\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let catalog = RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent"))
        for host in ["fixture.invalid", "success", "folder", "slow"] { _ = try catalog.add(name: "", sshHost: host) }
        let real = sftp ? SFTPRemoteFileService(executableURL: Self.scriptedSFTP, forceStopDelay: 0.1, connectionSharing: false) : nil
        let service = ScriptedReaderService(folder: root.appendingPathComponent("host"), transfers: real)
        let broker = RemoteFileBroker(catalog: catalog, makeService: { service })
        let session = broker.openSession()
        let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: session)
        addTeardownBlock { await client.shutdown(); await session.close(); real?.shutdown(); await broker.shutdown() }
        return Fixture(broker: broker, catalog: catalog, service: service, client: client, session: session, root: root,
                       defaults: defaults)
    }

    private static var scriptedSFTP: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/fake-sftp.sh")
    }

    private func localFile(_ name: String, in fixture: Fixture, bytes: Int = 64) throws -> URL {
        let folder = fixture.root.appendingPathComponent("local-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try Data(repeating: 7, count: bytes).write(to: url)
        return url
    }

    func testUploadAddsAFileReportsItsBytesAndRefusesANameThatIsTakenUntilReplacing() async throws {
        let fixture = try fixture(), source = try fixture.source("fixture.invalid")
        _ = try await fixture.client.list(source: source, path: "/docs")
        let file = try localFile("report.pdf", in: fixture, bytes: 2_048)
        let reports = OSAllocatedUnfairLock(initialState: [RemoteTransferProgress]())
        try await fixture.client.upload(file, source: source, folder: "/docs", replacing: false) { report in reports.withLock { $0.append(report) } }
        XCTAssertEqual(reports.withLock { $0 }.last, RemoteTransferProgress(completed: 2_048, total: 2_048))

        let taken = try localFile("notes.md", in: fixture)
        do {
            try await fixture.client.upload(taken, source: source, folder: "/docs", replacing: false) { _ in }
            XCTFail("An upload over a remote file of the same name was not refused")
        } catch {
            XCTAssertEqual(error.localizedDescription, RemoteFileRules.uploadConflict)
            XCTAssertEqual((error as? HostError)?.reason, .uploadConflict, "Retry asks before replacing by this reason")
        }
        try await fixture.client.upload(taken, source: source, folder: "/docs", replacing: true) { _ in }
        let uploads = await fixture.service.uploads
        XCTAssertEqual(uploads, ["/docs/report.pdf", "/docs/notes.md", "/docs/notes.md replacing"])
    }

    func testUploadIntoAFolderRelayBarHasNotListedListsItOnceFirst() async throws {
        let fixture = try fixture(), source = try fixture.source("fixture.invalid")
        let file = try localFile("new.txt", in: fixture)
        try await fixture.client.upload(file, source: source, folder: "/fresh", replacing: false) { _ in }
        let actions = await fixture.service.actions
        XCTAssertEqual(actions, ["list", "upload"])
    }

    func testCancellingAnUploadStopsItAndAFailedOneCanBeSentAgain() async throws {
        let fixture = try fixture(), source = try fixture.source("fixture.invalid")
        _ = try await fixture.client.list(source: source, path: "/docs")
        let file = try localFile("large.bin", in: fixture)
        await fixture.service.holdUploads()
        let client = fixture.client
        let upload = Task { try await client.upload(file, source: source, folder: "/docs", replacing: false) { _ in } }
        for _ in 0..<400 where !(await fixture.service.holding) { try await Task.sleep(for: .milliseconds(5)) }
        upload.cancel()
        do { try await upload.value; XCTFail("A cancelled upload finished") } catch {}
        for _ in 0..<400 where await fixture.service.cancelled == 0 { try await Task.sleep(for: .milliseconds(5)) }
        let cancelled = await fixture.service.cancelled
        XCTAssertEqual(cancelled, 1, "Cancel reaches the copy on the host")

        let fresh = try self.fixture(), freshSource = try fresh.source("fixture.invalid")
        _ = try await fresh.client.list(source: freshSource, path: "/docs")
        await fresh.service.failNextUploads(1)
        do {
            try await fresh.client.upload(file, source: freshSource, folder: "/docs", replacing: false) { _ in }
            XCTFail("The failing upload finished")
        } catch { XCTAssertTrue(error.localizedDescription.contains("Permission denied"), error.localizedDescription) }
        try await fresh.client.upload(file, source: freshSource, folder: "/docs", replacing: false) { _ in }
        let names = await fresh.service.remoteNames
        XCTAssertTrue(names.contains("large.bin"))
    }

    func testDownloadCopiesAFileAndAFolderWithTheRealServiceAndNoTotalForAFolder() async throws {
        let fixture = try fixture(sftp: true)
        let destination = fixture.root.appendingPathComponent("Downloads")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

        let file = try fixture.source("success")
        _ = try await fixture.client.list(source: file, path: "/docs")
        let fileReports = OSAllocatedUnfairLock(initialState: [RemoteTransferProgress]())
        try await fixture.client.download(source: file, path: "/docs/notes.md", directory: false,
                                          to: destination.appendingPathComponent("notes.md")) { report in fileReports.withLock { $0.append(report) } }
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("notes.md"), encoding: .utf8), "downloaded")
        XCTAssertEqual(fileReports.withLock { $0 }.last?.total, 7)

        let folder = try fixture.source("folder")
        _ = try await fixture.client.list(source: folder, path: "/docs")
        let folderReports = OSAllocatedUnfairLock(initialState: [RemoteTransferProgress]())
        try await fixture.client.download(source: folder, path: "/docs", directory: true,
                                          to: destination.appendingPathComponent("docs")) { report in folderReports.withLock { $0.append(report) } }
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("docs/visible.txt"), encoding: .utf8), "visible")
        XCTAssertTrue(folderReports.withLock { $0 }.allSatisfy { $0.total == nil }, "a folder has no total")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: destination.path).sorted(), ["docs", "notes.md"])
    }

    func testCancellingADownloadLeavesNoPartialFile() async throws {
        let fixture = try fixture(sftp: true), source = try fixture.source("slow")
        let destination = fixture.root.appendingPathComponent("Downloads")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        _ = try await fixture.client.list(source: source, path: "/docs")
        let client = fixture.client, target = destination.appendingPathComponent("notes.md")
        let download = Task { try await client.download(source: source, path: "/docs/notes.md", directory: false, to: target) { _ in } }
        // The scripted host writes part of the file into the service's staging folder, then stalls.
        func staged() -> Bool {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: destination.path)) ?? []
            return names.contains { $0.hasSuffix(".partial") }
        }
        for _ in 0..<2_000 where !staged() { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(staged())
        download.cancel()
        do { try await download.value; XCTFail("A cancelled download finished") } catch {}
        // The service stops its child and clears the staging file on a utility-priority queue, which a parallel test
        // run on a loaded Mac can hold back for seconds; the wait ends as soon as the file is gone.
        for _ in 0..<2_000 where staged() { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: destination.path), [])
    }

    func testExportExactCopyTakesAFileOverTheViewingLimitBySize() async throws {
        let fixture = try fixture(), source = try fixture.source("fixture.invalid")
        let listed = try await fixture.client.list(source: source, path: "/big")
        let take = try XCTUnwrap(listed.photos.first { $0.name == "take.mov" })
        XCTAssertEqual(take.fileSize, 600 * 1_024 * 1_024)
        // A video is played from a host up to 512 MiB again, as the Remote Files window did; anything else to 100 MiB
        // (Task 109).
        XCTAssertEqual(RemoteFileBroker.originalLimit("take.mov"), 512 * 1_024 * 1_024)
        XCTAssertEqual(RemoteFileBroker.originalLimit("clip.MP4"), 512 * 1_024 * 1_024)
        XCTAssertEqual(RemoteFileBroker.originalLimit("scan.pdf"), 100 * 1_024 * 1_024)
        do {
            _ = try await fixture.client.resolve(take, allowVideo: true)
            XCTFail("The viewer opened a file over its limit")
        } catch { XCTAssertTrue(error.localizedDescription.contains("Export Exact Copy…"), error.localizedDescription) }
        let target = fixture.root.appendingPathComponent("take.mov"), reports = OSAllocatedUnfairLock(initialState: [RemoteTransferProgress]())
        try await fixture.client.download(source: source, path: "/big/take.mov", directory: false, to: target) { report in reports.withLock { $0.append(report) } }
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.path))
        XCTAssertEqual(reports.withLock { $0 }.last?.total, 600 * 1_024 * 1_024)
    }

    func testAddSSHHostChecksAsTheWindowDoesAndASavedHostCanBeRemoved() async throws {
        let fixture = try fixture()
        do {
            _ = try await fixture.client.addHost(name: "", sshHost: "-oProxyCommand=evil")
            XCTFail("An invalid SSH host was saved")
        } catch { XCTAssertEqual(error.localizedDescription, RemoteServerCatalogError.invalidHost.localizedDescription) }
        do {
            _ = try await fixture.client.addHost(name: "two\nlines", sshHost: "build.invalid")
            XCTFail("An invalid name was saved")
        } catch { XCTAssertEqual(error.localizedDescription, RemoteServerCatalogError.invalidName.localizedDescription) }
        let added = try await fixture.client.addHost(name: "Build", sshHost: "build.invalid")
        XCTAssertEqual(added.name, "Build")
        do {
            _ = try await fixture.client.addHost(name: "Again", sshHost: "build.invalid")
            XCTFail("A host was saved twice")
        } catch {}

        let catalog = try await fixture.client.catalog()
        XCTAssertTrue(catalog.sources.contains(added))
        XCTAssertTrue(catalog.removableSources.contains(added.id))
        try await fixture.client.removeHost(added)
        let after = try await fixture.client.catalog()
        XCTAssertFalse(after.sources.contains { $0.id == added.id })
        XCTAssertFalse(fixture.catalog.servers(from: []).contains { $0.sshHost == "build.invalid" })
    }

    func testConnectOpensHomeOnceAndReusesTheSavedAddress() async throws {
        let f = try fixture()
        let (home, scan) = try await f.client.connectHost(.address(" alex@studio.invalid ", name: "Studio"), folder: nil)
        XCTAssertEqual(home.path, "/home/fixture")
        XCTAssertEqual(home.source.name, "Studio")
        XCTAssertEqual(scan.reviewLibrary?.source, home.source)
        XCTAssertTrue(scan.files.contains { $0.name == "notes.md" })
        let actions = await f.service.actions
        XCTAssertEqual(actions, ["pwd", "list"])
        let reopened = RemoteServerCatalog(defaults: f.defaults)
        XCTAssertEqual(reopened.servers(from: []).filter { $0.sshHost == "alex@studio.invalid" }.map(\.name), ["Studio"])
        let (again, _) = try await f.client.connectHost(.address("alex@studio.invalid", name: ""), folder: "/work/")
        XCTAssertEqual(again.source, home.source)
        XCTAssertEqual(again.path, "/work")
        let (inline, _) = try await f.client.connectHost(.address("alex@studio.invalid:/work notes", name: ""), folder: "/other")
        XCTAssertEqual(inline.path, "/work notes")
        XCTAssertEqual(inline.source, home.source)
        let after = await f.service.actions
        XCTAssertEqual(after, ["pwd", "list", "list", "list"])
    }

    func testConnectReusesConfigAliasesWithoutSavingOrProbingThem() async throws {
        let f = try fixture()
        let config = f.root.appendingPathComponent("config")
        try Data("Host studio lab\nHost *\n".utf8).write(to: config)
        let catalog = RemoteServerCatalog(defaults: nil, sshConfigURL: config)
        let broker = RemoteFileBroker(catalog: catalog, makeService: { f.service })
        defer { broker.stop() }
        let session = broker.openSession()
        let offered = try session.catalog()
        XCTAssertEqual(offered.sources.map(\.name), ["lab", "studio"])
        let initial = await f.service.actions
        XCTAssertTrue(initial.isEmpty)
        let alias = try XCTUnwrap(offered.sources.last)
        let (known, _) = try await session.connectHost(.known(alias), folder: nil)
        let (typed, _) = try await session.connectHost(.address("studio", name: ""), folder: nil)
        XCTAssertEqual(known.source, alias)
        XCTAssertEqual(typed.source, alias)
        XCTAssertTrue(try session.catalog().removableSources.isEmpty)
        try Data().write(to: config)
        do { _ = try await session.connectHost(.known(alias), folder: nil); XCTFail("Used a stale alias") } catch {}
        XCTAssertTrue(try session.catalog().sources.isEmpty)
    }

    func testInvalidOrCancelledConnectionLeavesNoHostOrHistory() async throws {
        let f = try fixture()
        let target = HostTarget.address("draft.invalid", name: "")
        let before = try f.session.catalog().sources
        for address in ["-invalid", "ssh user@host", "user@", "host/path", "host:/../bad", "ssh://host"] {
            do { _ = try await f.client.connectHost(.address(address, name: ""), folder: nil); XCTFail("Invalid host") } catch {}
        }
        for folder in ["relative", "/../outside", "/.relaybar"] {
            do { _ = try await f.client.connectHost(target, folder: folder); XCTFail("Invalid path") } catch {}
        }
        let attempts = await f.service.actions
        XCTAssertTrue(attempts.isEmpty)
        let operation = Task { try await f.client.connectHost(target, folder: "/held") }
        for _ in 0..<400 where !(await f.service.holding) { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(try f.session.catalog().sources, before)
        operation.cancel()
        do { _ = try await operation.value; XCTFail("Cancelled connect succeeded") } catch {}
        let cancelled = await f.service.cancelled
        XCTAssertEqual(cancelled, 1)
        XCTAssertEqual(try f.session.catalog().sources, before)
        XCTAssertTrue(try f.session.catalog().locations.isEmpty)
    }

    func testOpeningAFolderIsRecordedInRelayBarsHistory() async throws {
        let fixture = try fixture(), source = try fixture.source("fixture.invalid")
        await fixture.client.recordOpen(source: source, path: "/docs")
        XCTAssertTrue(fixture.catalog.recentLocations(from: []).isEmpty, "only a folder RelayBar has listed is recorded")
        _ = try await fixture.client.list(source: source, path: "/docs")
        await fixture.client.recordOpen(source: source, path: "/docs")
        XCTAssertEqual(fixture.catalog.recentLocations(from: []).map(\.path), ["/docs"])
    }

    /// Remove from Recents and Clear Recent Locations change RelayBar's stored history, which a catalog read
    /// afterwards, or made again from the same defaults as when RelayBar starts, no longer has.
    func testRemoveFromRecentsAndClearRecentLocationsChangeRelayBarsHistoryForGood() async throws {
        let fixture = try fixture(), source = try fixture.source("fixture.invalid"), other = try fixture.source("folder")
        for (host, path) in [(source, "/docs"), (source, "/photos"), (other, "/srv")] {
            _ = try await fixture.client.list(source: host, path: path)
            await fixture.client.recordOpen(source: host, path: path)
        }
        func stored() -> [String] {
            RemoteServerCatalog(defaults: fixture.defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent"))
                .recentLocations(from: []).map(\.path)
        }
        let before = try await fixture.client.catalog()
        XCTAssertEqual(before.locations.map(\.path), ["/srv", "/photos", "/docs"])
        let docs = try XCTUnwrap(before.locations.first { $0.path == "/docs" })
        try await fixture.client.removeRecent(docs)
        let reloaded = try await fixture.client.catalog()
        XCTAssertEqual(reloaded.locations.map(\.path), ["/srv", "/photos"])
        XCTAssertEqual(stored(), ["/srv", "/photos"], "a removed folder stays gone when RelayBar starts again")

        try await fixture.client.clearRecents()
        let cleared = try await fixture.client.catalog()
        XCTAssertEqual(cleared.locations, [])
        XCTAssertEqual(stored(), [])
        XCTAssertEqual(Set(cleared.removableSources), Set(before.removableSources), "saved hosts stay")
        XCTAssertEqual(cleared.removableSources.count, 4)
    }
}
