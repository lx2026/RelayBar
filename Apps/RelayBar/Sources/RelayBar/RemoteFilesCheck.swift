import DocumentReview
import Foundation
import RemoteHostContracts

/// `RelayBar --check-remote-files <ssh-host> <remote-folder>`: the reader's remote file work against one host, from a
/// terminal, without starting the app. It goes through a broker session made the way the reader's is, over a host
/// list kept in memory, so nothing RelayBar saves changes. It touches only the one file it makes.
@MainActor
enum RemoteFilesCheck {
    static let flag = "--check-remote-files"
    /// The longest a whole run may take, so a host that never answers still ends it.
    static let deadline: TimeInterval = 300

    /// Runs the check and ends the process with its result: 0 when every step passed, 1 when one failed, 64 for
    /// arguments it cannot use.
    static func runAndExit(_ arguments: [String]) -> Never {
        guard arguments.count == 2 else {
            FileHandle.standardError.write(Data("usage: RelayBar \(flag) <ssh-host> <remote-folder>\n".utf8))
            exit(64)
        }
        Task { @MainActor in
            let passed = await run(sshHost: arguments[0], folder: arguments[1]) { print($0); fflush(stdout) }
            exit(passed ? 0 : 1)
        }
        // The main queue runs the check; the timer keeps the run loop going and ends a run that never finishes.
        let limit = deadline
        Timer.scheduledTimer(withTimeInterval: limit, repeats: false) { _ in
            print("check failed: no result within \(Int(limit)) s"); fflush(stdout)
            exit(1)
        }
        while true { RunLoop.main.run(mode: .default, before: .distantFuture) }
    }

    /// The steps in order, one printed line each. A host that does not answer the first step gives one line.
    static func run(sshHost: String, folder: String,
                    makeService: (() -> any RemoteFileServing)? = nil,
                    print: @escaping (String) -> Void) async -> Bool {
        let catalog = RemoteServerCatalog(defaults: nil)
        let broker = makeService.map { RemoteFileBroker(catalog: catalog, makeService: $0) } ?? RemoteFileBroker(catalog: catalog)
        let session = broker.openSession { _ in }
        let local = FileManager.default.temporaryDirectory.appendingPathComponent("relaybar-check-\(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: local) }
        var steps = Steps(print: print)
        let passed = await steps.perform(session: session, sshHost: sshHost, folder: folder, local: local)
        session.close()
        await broker.shutdown()
        if passed { print("passed: \(steps.count) steps") }
        return passed
    }

    @MainActor
    struct Steps {
        let print: (String) -> Void
        private(set) var count = 0

        init(print: @escaping (String) -> Void) { self.print = print }

        mutating func perform(session: RemoteFileBroker.Session, sshHost: String, folder: String, local: URL) async -> Bool {
            let source: HostSource
            do { source = try session.addHost(name: sshHost, sshHost: sshHost) } catch {
                print("host failed: \(Self.message(error))"); return false
            }
            var start = Date()
            let home: String
            do { home = try await session.home(sourceID: source.id) } catch {
                print("home failed in \(Self.seconds(since: start)): the host did not answer (\(Self.message(error)))")
                return false
            }
            // Add Path…'s first list. The output is copied into a public repository, so the path is never printed.
            do {
                let listing = try await session.list(sourceID: source.id, path: home, openLibrary: false, recheck: false)
                let folders = listing.entries.filter { $0.directory && !ReaderReservedNames.isReserved($0.name) }.count
                line("home", start, true, "\(folders) folder\(folders == 1 ? "" : "s") listed")
            } catch {
                line("home", start, false, Self.message(error).replacingOccurrences(of: home, with: "the home folder"))
                return false
            }

            start = Date()
            let first: HostListing
            do { first = try await session.list(sourceID: source.id, path: folder, openLibrary: false, recheck: false) } catch {
                line("list", start, false, Self.message(error)); return false
            }
            line("list", start, true, first.limited ? "answered over SFTP alone" : "answered through the helper")

            // A document, so the reader's own delete takes it on a host with the helper as on one without.
            var name = Self.fileName()
            while first.entries.contains(where: { $0.name == name }) { name = Self.fileName() }
            let random = Data((0..<3_072).map { _ in UInt8.random(in: .min ... .max) }).base64EncodedString()
            let bytes = Data("# RelayBar remote files check\n\n\(random)\n".utf8)
            let original = local.appendingPathComponent("upload", isDirectory: true).appendingPathComponent(name)
            var uploaded = false
            let passed = await steps(session: session, source: source, folder: folder, local: local, name: name,
                                     bytes: bytes, original: original, uploaded: &uploaded)
            if !passed && uploaded { await cleanUp(session: session, source: source, folder: folder, name: name) }
            return passed
        }

        /// Upload, find, fetch, download, delete, find gone. `uploaded` is set before the upload is tried, since a
        /// failed upload may still have left the file.
        private mutating func steps(session: RemoteFileBroker.Session, source: HostSource, folder: String, local: URL,
                                    name: String, bytes: Data, original: URL, uploaded: inout Bool) async -> Bool {
            var start = Date()
            do {
                try FileManager.default.createDirectory(at: original.deletingLastPathComponent(), withIntermediateDirectories: true)
                try bytes.write(to: original)
                uploaded = true
                try await session.upload(original, sourceID: source.id, folder: folder, replacing: false) { _, _ in }
                line("upload", start, true, "\(bytes.count) bytes")

                start = Date()
                let listing = try await session.list(sourceID: source.id, path: folder, openLibrary: false, recheck: false)
                guard let entry = listing.entries.first(where: { $0.name == name && !$0.directory }) else {
                    line("find", start, false, "the uploaded file is not listed"); return false
                }
                line("find", start, true, "listed")

                start = Date()
                let fetches = local.appendingPathComponent("fetch", isDirectory: true)
                try FileManager.default.createDirectory(at: fetches, withIntermediateDirectories: true)
                let fetched = try await session.fetch(listingID: listing.id, name: name, path: entry.path, into: fetches) { _ in }
                let fetchMatches = (try? Data(contentsOf: fetched)) == bytes
                line("fetch", start, fetchMatches, fetchMatches ? "bytes match" : "bytes differ")
                guard fetchMatches else { return false }

                start = Date()
                let downloads = local.appendingPathComponent("download", isDirectory: true)
                try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
                let downloaded = downloads.appendingPathComponent(name)
                try await session.download(sourceID: source.id, path: entry.path, directory: false, to: downloaded) { _, _ in }
                let downloadMatches = (try? Data(contentsOf: downloaded)) == bytes
                line("download", start, downloadMatches, downloadMatches ? "bytes match" : "bytes differ")
                guard downloadMatches else { return false }

                start = Date()
                let outcomes = try await session.delete(sourceID: source.id, root: folder,
                                                        targets: [HostDeleteTarget(listingID: listing.id, path: entry.path)])
                if let error = outcomes.compactMap(\.error).first { line("delete", start, false, error); return false }
                line("delete", start, true, "deleted")

                start = Date()
                let after = try await session.list(sourceID: source.id, path: folder, openLibrary: false, recheck: false)
                let gone = !after.entries.contains(where: { $0.name == name })
                if gone { uploaded = false }
                line("gone", start, gone, gone ? "no longer listed" : "still listed")
                return gone
            } catch {
                line(Self.stepName(after: count), start, false, Self.message(error))
                return false
            }
        }

        /// After a failure: deletes the file this run uploaded, if a fresh listing holds it, and nothing else.
        private mutating func cleanUp(session: RemoteFileBroker.Session, source: HostSource, folder: String, name: String) async {
            let start = Date()
            do {
                let listing = try await session.list(sourceID: source.id, path: folder, openLibrary: false, recheck: false)
                guard let entry = listing.entries.first(where: { $0.name == name && !$0.directory }) else {
                    line("clean up", start, true, "nothing was left"); return
                }
                let outcomes = try await session.delete(sourceID: source.id, root: folder,
                                                        targets: [HostDeleteTarget(listingID: listing.id, path: entry.path)])
                let error = outcomes.compactMap(\.error).first
                line("clean up", start, error == nil, error ?? "deleted the uploaded file")
            } catch {
                line("clean up", start, false, "the uploaded file may remain: \(Self.message(error))")
            }
        }

        private mutating func line(_ step: String, _ start: Date, _ passed: Bool, _ detail: String) {
            count += 1
            print("\(step.padding(toLength: 9, withPad: " ", startingAt: 0)) \(passed ? "passed" : "failed") "
                  + "\(Self.seconds(since: start).padding(toLength: 8, withPad: " ", startingAt: 0)) \(detail)")
        }

        /// The step a thrown error belongs to, from how many lines came before it.
        private static func stepName(after lines: Int) -> String {
            ["home", "list", "upload", "find", "fetch", "download", "delete", "gone"][min(lines, 7)]
        }

        static func fileName() -> String { "relaybar-check-\(UUID().uuidString.lowercased()).md" }

        private static func seconds(since start: Date) -> String {
            String(format: "%.2f s", Date().timeIntervalSince(start))
        }

        /// The error on one line: a service's message may span several.
        private static func message(_ error: Error) -> String {
            ((error as? HostError)?.message ?? error.localizedDescription)
                .split(whereSeparator: \.isNewline).joined(separator: " ")
        }
    }
}
