import BridgeProtocol
import Foundation
import XCTest
@testable import RelayBar

/// A remote reply never chooses a local path, and a bridge fetch is bounded by the bridge's own limit.
/// Each test owns a short folder below /private/tmp and gives the services a temporary directory two
/// levels further down, so even a write or removal that escapes it stays inside the test's folder.
/// The SFTP and SSH executables are disposable stand-ins: no host, window or app is involved.
@MainActor final class RemoteReplyContainmentTests: XCTestCase {
    private struct Sandbox {
        let root: URL
        let temporary: URL
        let sentinel: URL
    }

    private func sandbox() throws -> Sandbox {
        // Short, so the bridge socket path inside it fits.
        let root = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .appendingPathComponent("RB-" + UUID().uuidString.prefix(8), isDirectory: true)
        let temporary = root.appendingPathComponent("a/b/tmp", isDirectory: true)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let sentinel = root.appendingPathComponent("a/b/sentinel")
        try Data("keep".utf8).write(to: sentinel)
        return Sandbox(root: root, temporary: temporary, sentinel: sentinel)
    }

    /// Nothing beside the temporary directory changed, and nothing is left inside it.
    private func assertContained(_ box: Sandbox, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(try String(contentsOf: box.sentinel, encoding: .utf8), "keep", file: file, line: line)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: box.temporary.deletingLastPathComponent().path).sorted(),
                       ["sentinel", "tmp"], file: file, line: line)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: box.temporary.path), [], file: file, line: line)
    }

    private var fakeSFTP: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/fake-sftp.sh")
    }

    private var server: RemoteServer {
        RemoteServer(id: UUID(), name: "Fixture", sshHost: "success", additionalArguments: [])
    }

    func testAnOriginalNamesItsLocalFileOnlyAfterTheRequestedFile() async throws {
        let box = try sandbox()
        let service = SFTPRemoteFileService(executableURL: fakeSFTP, fileManager: SandboxTemporaryFileManager(box.temporary),
                                            connectionSharing: false)
        defer { service.shutdown() }
        for name in ["../../escape.md", "nested/escape.md", "", "other.md"] {
            let entry = RemoteFileEntry(name: name, path: "/srv/app/escape.md", kind: .file, size: 10, modificationText: "0")
            do {
                let url = try await service.prepareOriginal(server: server, entry: entry, maximumBytes: .max) { _ in }
                XCTFail("Prepared \(name.debugDescription) at \(url.path)")
            } catch { XCTAssertEqual(error as? RemoteFileError, .invalidPath, name) }
        }
        assertContained(box)
        let entry = RemoteFileEntry(name: "escape.md", path: "/srv/app/escape.md", kind: .file, size: 10, modificationText: "0")
        let url = try await service.prepareOriginal(server: server, entry: entry, maximumBytes: .max) { _ in }
        XCTAssertEqual(url.lastPathComponent, "escape.md")
        XCTAssertEqual(url.deletingLastPathComponent().deletingLastPathComponent().path, box.temporary.path)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "downloaded")
        try FileManager.default.removeItem(at: url.deletingLastPathComponent())
        assertContained(box)
    }

    func testReaderFetchRefusesANameThatIsNotOneFileName() async throws {
        let box = try sandbox()
        let hostile = BridgeEntry(name: "../../escape.md", path: "/docs/escape.md", directory: false, size: 10,
                                  modified: "0", fingerprint: "1")
        let service = SFTPRemoteFileService(executableURL: fakeSFTP, fileManager: SandboxTemporaryFileManager(box.temporary),
                                            connectionSharing: false, sshExecutableURL: try fakeHelper(in: box, listing: [hostile]))
        let (broker, session, source) = try broker(box, service: service)
        let listing = try await session.list(sourceID: source.id, path: "/docs", openLibrary: false, recheck: false)
        XCTAssertEqual(listing.entries.map(\.name), [hostile.name])
        let cache = box.root.appendingPathComponent("cache", isDirectory: true)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        do {
            let url = try await session.fetch(listingID: listing.id, name: hostile.name, path: hostile.path, into: cache) { _ in }
            XCTFail("Fetched to \(url.path)")
        } catch { XCTAssertEqual(error.localizedDescription, "Refresh this remote folder before downloading.") }
        await broker.shutdown()
        assertContained(box)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: cache.path), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: box.root.appendingPathComponent("escape.md").path))
    }

    func testReaderFetchMovesOnlyTheListedOriginalIntoTheReadersFolder() async throws {
        let box = try sandbox()
        let notes = BridgeEntry(name: "notes.md", path: "/docs/notes.md", directory: false, size: 10, modified: "0", fingerprint: "1")
        let service = SFTPRemoteFileService(executableURL: fakeSFTP, fileManager: SandboxTemporaryFileManager(box.temporary),
                                            connectionSharing: false,
                                            sshExecutableURL: try fakeHelper(in: box, listing: [notes]))
        let (broker, session, source) = try broker(box, service: service)
        let listing = try await session.list(sourceID: source.id, path: "/docs", openLibrary: false, recheck: false)
        let cache = box.root.appendingPathComponent("cache", isDirectory: true)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        for (name, path) in [("notes.md", "/docs/other/notes.md"), ("other.md", "/docs/notes.md")] {
            do {
                _ = try await session.fetch(listingID: listing.id, name: name, path: path, into: cache) { _ in }
                XCTFail("Fetched an unlisted \(path)")
            } catch { XCTAssertEqual(error.localizedDescription, "Refresh this remote folder before downloading.") }
        }
        let progress = ProgressBytes()
        let fetched = try await session.fetch(listingID: listing.id, name: notes.name, path: notes.path, into: cache) { progress.add($0) }
        XCTAssertEqual(fetched, cache.appendingPathComponent("notes.md"))
        XCTAssertEqual(try String(contentsOf: fetched, encoding: .utf8), "downloaded")
        XCTAssertEqual(progress.last, 10, "byte progress reaches the reader")
        assertContained(box)
        await broker.shutdown()
    }

    /// A disposable SSH stand-in that answers the fixed helper's JSON from a file. It never runs the
    /// helper or opens a host: a listing gets `listing`, and a stat check gets an empty, successful reply.
    private func fakeHelper(in box: Sandbox, listing: [BridgeEntry]) throws -> URL {
        var reply = BridgeAssetResult(); reply.entries = listing
        let listingURL = box.root.appendingPathComponent("listing.json")
        try JSONEncoder().encode(reply).write(to: listingURL)
        let script = box.root.appendingPathComponent("ssh-fixture")
        let body = "#!/bin/sh\ninput=$(cat)\ncase \"$input\" in\n*'\"action\":\"list\"'*) cat '\(listingURL.path)' ;;\n*) printf '{}\\n' ;;\nesac\n"
        try Data(body.utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        return script
    }

    private func broker(_ box: Sandbox, service: SFTPRemoteFileService) throws -> (FrameBridgeBroker, FrameBridgeBroker.Session, BridgeSource) {
        let suite = "RemoteReplyContainment.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let catalog = RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent"))
        _ = try catalog.add(name: "Fixture", sshHost: "success")
        let broker = FrameBridgeBroker(catalog: catalog, makeService: { service })
        let session = broker.openSession { _ in }
        return (broker, session, try XCTUnwrap(session.catalog().sources.first))
    }
}

private final class ProgressBytes: @unchecked Sendable {
    private let lock = NSLock(); private var value: Int64?
    func add(_ bytes: Int64) { lock.lock(); value = bytes; lock.unlock() }
    var last: Int64? { lock.lock(); defer { lock.unlock() }; return value }
}

/// Gives a service a disposable temporary directory.
private final class SandboxTemporaryFileManager: FileManager, @unchecked Sendable {
    private let base: URL
    init(_ base: URL) { self.base = base; super.init() }
    override var temporaryDirectory: URL { base }
}
