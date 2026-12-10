import PreviewSupport
import Darwin
import os
import XCTest
@testable import RelayBar

final class RemotePathTests: XCTestCase {
    func testRequiresAbsoluteSingleLinePath() {
        XCTAssertFalse(RemotePath.isValid(""))
        XCTAssertFalse(RemotePath.isValid("relative/path"))
        XCTAssertFalse(RemotePath.isValid("/safe\nsecond-command"))
        XCTAssertFalse(RemotePath.isValid("/" + String(repeating: "a", count: RemotePath.maximumUTF8ByteCount)))
        XCTAssertTrue(RemotePath.isValid("/" + String(repeating: "a", count: RemotePath.maximumUTF8ByteCount - 1)))
        XCTAssertTrue(RemotePath.isValid("/srv/app/output"))
    }

    func testNormalizesAndNavigatesPaths() {
        XCTAssertEqual(RemotePath.normalized("/srv/app///"), "/srv/app")
        XCTAssertEqual(RemotePath.normalized("/"), "/")
        XCTAssertEqual(
            RemotePath.normalized(
                String(repeating: "/", count: RemotePath.maximumUTF8ByteCount)
            ),
            "/"
        )
        XCTAssertEqual(RemotePath.normalized("/srv/folder with space "), "/srv/folder with space ")
        XCTAssertEqual(RemotePath.joining("/", "tmp"), "/tmp")
        XCTAssertEqual(RemotePath.joining("/srv/app", "output"), "/srv/app/output")
        XCTAssertEqual(RemotePath.parent(of: "/srv/app/output"), "/srv/app")
        XCTAssertEqual(RemotePath.parent(of: "/"), "/")
    }

    func testQuotesBatchPathsWithoutCreatingAnotherCommand() throws {
        XCTAssertEqual(
            try RemotePath.batchQuoted(#"/srv/a "quoted" \ folder"#),
            #""/srv/a \"quoted\" \\ folder""#
        )
        XCTAssertThrowsError(try RemotePath.batchQuoted("/srv/app\nrm -rf"))
        XCTAssertThrowsError(
            try RemotePath.batchQuoted(
                "/" + String(repeating: "a", count: RemotePath.maximumUTF8ByteCount)
            )
        )
    }

    // sftp's own quoting suppresses glob(3) expansion, so paths holding
    // metacharacters are accepted and quoted without extra escaping. Verified
    // against OpenSSH 10.2; see the note on `batchQuoted`. A previous change
    // rejected these paths and had to be reverted, so the behavior is pinned.
    func testAcceptsAndQuotesPathsCarryingGlobMetacharacters() throws {
        for path in ["/srv/star*dir", "/srv/report[2026]", "/srv/draft?.md"] {
            XCTAssertTrue(
                RemotePath.isValid(path),
                "\(path) must remain openable"
            )
            XCTAssertEqual(try RemotePath.batchQuoted(path), "\"\(path)\"")
        }
        XCTAssertEqual(
            try RemotePath.batchQuoted("/Users/me/Downloads/set[1]/payload"),
            #""/Users/me/Downloads/set[1]/payload""#
        )
    }
}

final class RemoteServerTests: XCTestCase {
    func testUsesSSHHostWhenTunnelNameIsTheImportedDestinationEndpoint() {
        let tunnel = Tunnel(
            name: "127.0.0.1:4321",
            localPort: 4_321,
            destinationHost: "127.0.0.1",
            destinationPort: 4_321,
            sshHost: "example-host.local"
        )

        let server = RemoteServer(tunnel: tunnel)

        XCTAssertEqual(server.displayName, "example-host.local")
    }

    func testUsesSSHHostWhenTunnelHasNoName() {
        let tunnel = Tunnel(
            name: "  ",
            localPort: 4_321,
            destinationHost: "127.0.0.1",
            destinationPort: 4_321,
            sshHost: "example-host.local"
        )

        let server = RemoteServer(tunnel: tunnel)

        XCTAssertEqual(server.displayName, "example-host.local")
    }

    func testPreservesAnIntentionalTunnelNameAsServerContext() {
        let tunnel = Tunnel(
            name: "Research Mac",
            localPort: 4_321,
            destinationHost: "127.0.0.1",
            destinationPort: 4_321,
            sshHost: "example-host.local"
        )

        let server = RemoteServer(tunnel: tunnel)

        XCTAssertEqual(server.displayName, "Research Mac — example-host.local")
    }

    @MainActor
    func testCollapsesForwardingPresetsThatUseTheSameSSHConnection() {
        let virtualDesktop = Tunnel(
            name: "Virtual Desktop",
            localPort: 5_902,
            destinationHost: "127.0.0.1",
            destinationPort: 5_902,
            sshHost: "example-host.local",
            additionalArguments: ["-p", "22"]
        )
        let dashboard = Tunnel(
            name: "Hermes Dashboard",
            localPort: 9_119,
            destinationHost: "127.0.0.1",
            destinationPort: 9_119,
            sshHost: "example-host.local",
            additionalArguments: ["-p", "22"]
        )
        let servers = RemoteServerCatalog().servers(from: [virtualDesktop, dashboard])

        XCTAssertEqual(servers.count, 1)
        XCTAssertEqual(servers.first?.displayName, "example-host.local")
    }

    @MainActor
    func testMultiRuleProfilesRemainAvailableAsDeduplicatedSavedServers() {
        let profile = Tunnel(
            name: "example-host.local · 2 rules",
            sshHost: "example-host.local",
            additionalArguments: ["-p", "22"],
            rules: [
                .localTCP(
                    bindAddress: "localhost",
                    port: 4_321,
                    destinationHost: "localhost",
                    destinationPort: 4_321
                ),
                ForwardingRule(
                    kind: .localDynamic,
                    listen: .tcp(bindAddress: "localhost", port: 1_080)
                )
            ]
        )
        let duplicateConnection = Tunnel(
            name: "SOCKS",
            sshHost: "example-host.local",
            additionalArguments: ["-p", "22"],
            rules: [
                ForwardingRule(
                    kind: .localDynamic,
                    listen: .tcp(bindAddress: "localhost", port: 1_081)
                )
            ]
        )

        let servers = RemoteServerCatalog().servers(from: [profile, duplicateConnection])

        XCTAssertEqual(servers.count, 1)
        XCTAssertEqual(servers.first?.displayName, "example-host.local")
    }

    @MainActor
    func testGroupTagsDoNotSplitOrMergeRemoteServerConnections() {
        let work = Tunnel(
            name: "Dashboard",
            localPort: 9_119,
            destinationHost: "127.0.0.1",
            destinationPort: 9_119,
            sshHost: "example-host.local",
            additionalArguments: ["-p", "22"],
            groupTag: "Work"
        )
        let personal = Tunnel(
            name: "Photos",
            localPort: 9_120,
            destinationHost: "127.0.0.1",
            destinationPort: 9_120,
            sshHost: "example-host.local",
            additionalArguments: ["-p", "22"],
            groupTag: "Personal"
        )
        let distinct = Tunnel(
            name: "Alternate",
            localPort: 9_121,
            destinationHost: "127.0.0.1",
            destinationPort: 9_121,
            sshHost: "example-host.local",
            additionalArguments: ["-p", "2222"],
            groupTag: "Work"
        )

        let servers = RemoteServerCatalog().servers(from: [work, personal, distinct])

        XCTAssertEqual(servers.count, 2)
        XCTAssertEqual(
            Set(servers.map(\.connectionIdentity)),
            Set([
                RemoteServer(tunnel: work).connectionIdentity,
                RemoteServer(tunnel: distinct).connectionIdentity
            ])
        )
    }

    @MainActor
    func testKeepsSSHConnectionsWithDifferentAliasesOrArgumentsSeparate() {
        let defaultConnection = Tunnel(
            name: "Dashboard",
            localPort: 9_119,
            destinationHost: "127.0.0.1",
            destinationPort: 9_119,
            sshHost: "example-host.local"
        )
        let explicitUser = Tunnel(
            name: "Dashboard",
            localPort: 9_120,
            destinationHost: "127.0.0.1",
            destinationPort: 9_119,
            sshHost: "reader@example-host"
        )
        let alternatePort = Tunnel(
            name: "Dashboard",
            localPort: 9_121,
            destinationHost: "127.0.0.1",
            destinationPort: 9_119,
            sshHost: "example-host.local",
            additionalArguments: ["-p", "2222"]
        )
        let servers = RemoteServerCatalog().servers(from: [defaultConnection, explicitUser, alternatePort])

        XCTAssertEqual(servers.count, 3)
    }
}

final class SSHConfigHostReaderTests: XCTestCase {
    func testParsesConcreteAliasesAndIgnoresPatternsNegationAndComments() {
        let aliases = SSHConfigHostReader.parse(
            """
            Host *
              ServerAliveInterval 30
            Host devbox staging
              HostName devbox.example.com
            host DEVBOX
            Host !blocked *.internal bracket[0-9] question?
            Host "quoted-host" # trailing comment
            Match host other
              User ignored
            """
        )

        XCTAssertEqual(aliases, ["devbox", "staging", "quoted-host"])
    }

    func testBoundsTheNumberOfConfigAliases() {
        let contents = (0..<300)
            .map { "Host server-\($0)" }
            .joined(separator: "\n")

        let aliases = SSHConfigHostReader.parse(contents)

        XCTAssertEqual(aliases.count, SSHConfigHostReader.maximumHostCount)
        XCTAssertEqual(aliases.first, "server-0")
        XCTAssertEqual(aliases.last, "server-255")
    }

    func testRejectsAConfigLargerThanTheReadBound() throws {
        let temporaryDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }
        let configURL = temporaryDirectory.appendingPathComponent("config")
        let oversizedConfig =
            Data("Host should-not-load\n".utf8)
            + Data(repeating: 0x20, count: SSHConfigHostReader.maximumFileSize)
        try oversizedConfig.write(to: configURL)

        XCTAssertTrue(SSHConfigHostReader.load(from: configURL).isEmpty)
    }
}

@MainActor
final class RemoteServerCatalogTests: XCTestCase {
    func testCombinesSourcesInPriorityOrderAndDeduplicatesConnections() throws {
        let temporaryDirectory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }
        let configURL = temporaryDirectory.appendingPathComponent("config")
        try """
        Host config-only
        Host duplicate.example.com
        Host *
        """.write(to: configURL, atomically: true, encoding: .utf8)

        let catalog = RemoteServerCatalog(sshConfigURL: configURL)
        let saved = try catalog.add(name: "Saved", sshHost: "saved.example.com")
        let profile = Tunnel(
            name: "Dashboard",
            localPort: 8_080,
            destinationHost: "localhost",
            destinationPort: 3_000,
            sshHost: "duplicate.example.com"
        )
        catalog.recordSuccessfulOpen(
            RemoteServer(
                id: UUID(),
                name: "Recent",
                sshHost: "recent.example.com",
                additionalArguments: []
            ),
            path: "/"
        )

        let servers = catalog.servers(from: [profile])

        XCTAssertEqual(
            servers.map(\.sshHost),
            [
                "recent.example.com",
                saved.sshHost,
                "duplicate.example.com",
                "config-only"
            ]
        )
    }

    /// The catalog stores `RemoteServer` itself; what earlier builds saved, under the same keys, still loads, and what
    /// this build saves has the same keys.
    func testHostsAndFoldersSavedByEarlierBuildsStillLoad() throws {
        let suiteName = "RelayBar.RemoteServerCatalog.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let serverID = "6C1F2B7E-3D2A-4E0B-9B55-2B2E6E0B6A11", locationID = "0E4C7A52-1F7B-4D25-8C2B-5E0B9A6D3C21"
        let server = #"{"id":"\#(serverID)","name":"Build box","sshHost":"build.example.com","additionalArguments":["-p","2222"]}"#
        defaults.set(Data("[\(server)]".utf8), forKey: "remoteFiles.savedServers.v1")
        defaults.set(Data("[\(server)]".utf8), forKey: "remoteFiles.recentServers.v1")
        // A folder saved before its opening time was kept has none.
        let olderID = "7A0B6C3D-2E4F-4A1B-8C9D-0E1F2A3B4C5D"
        defaults.set(Data(#"[{"id":"\#(locationID)","server":\#(server),"path":"/srv/logs","openedAt":800000000},{"id":"\#(olderID)","server":\#(server),"path":"/srv/old"}]"#.utf8),
                     forKey: "remoteFiles.recentLocations.v1")
        let catalog = RemoteServerCatalog(defaults: defaults)
        let servers = catalog.servers(from: [])
        XCTAssertEqual(servers.map(\.id), [UUID(uuidString: serverID)])
        XCTAssertEqual(servers.first?.name, "Build box")
        XCTAssertEqual(servers.first?.additionalArguments, ["-p", "2222"])
        let locations = catalog.recentLocations(from: [])
        XCTAssertEqual(locations.map(\.id), [UUID(uuidString: locationID), UUID(uuidString: olderID)])
        XCTAssertEqual(locations.map(\.path), ["/srv/logs", "/srv/old"])
        XCTAssertEqual(locations.first?.server.sshHost, "build.example.com")
        XCTAssertNotNil(catalog.recentLocationOpenedDates()[try XCTUnwrap(UUID(uuidString: locationID))])
        XCTAssertEqual(catalog.recentLocationOpenedDates().count, 1, "the older folder has no opening time")
        catalog.recordSuccessfulOpen(servers[0], path: "/srv/new")
        let folders = try XCTUnwrap(defaults.data(forKey: "remoteFiles.recentLocations.v1"))
        let written = try XCTUnwrap(try JSONSerialization.jsonObject(with: folders) as? [[String: Any]])
        XCTAssertEqual(written.map { Set($0.keys) }, [["id", "server", "path", "openedAt"], ["id", "server", "path", "openedAt"],
                                                      ["id", "server", "path"]], "saved folders keep their keys")

        _ = try catalog.add(name: "Second", sshHost: "second.example.com")
        let saved = try XCTUnwrap(defaults.data(forKey: "remoteFiles.savedServers.v1"))
        let records = try XCTUnwrap(try JSONSerialization.jsonObject(with: saved) as? [[String: Any]])
        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(records.map { Set($0.keys) }, Array(repeating: ["id", "name", "sshHost", "additionalArguments"], count: 2))
    }

    func testPersistsStandaloneHostsAndRemovalAlsoDropsTheirRecentEntry() throws {
        let suiteName = "RelayBar.RemoteServerCatalog.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let catalog = RemoteServerCatalog(defaults: defaults)
        let saved = try catalog.add(name: "Build Server", sshHost: "builder.example.com")
        catalog.recordSuccessfulOpen(saved, path: "/")

        let reloaded = RemoteServerCatalog(defaults: defaults)
        XCTAssertEqual(reloaded.servers(from: []).map(\.sshHost), ["builder.example.com"])
        XCTAssertEqual(reloaded.servers(from: []).first?.displayName, "Build Server — builder.example.com")

        reloaded.removeSavedServer(id: saved.id)

        XCTAssertTrue(reloaded.servers(from: []).isEmpty)
        XCTAssertTrue(RemoteServerCatalog(defaults: defaults).servers(from: []).isEmpty)
    }

    func testRejectsDuplicateAndInvalidStandaloneHosts() throws {
        let catalog = RemoteServerCatalog()
        _ = try catalog.add(name: "", sshHost: "devbox")

        XCTAssertThrowsError(try catalog.add(name: "Duplicate", sshHost: "devbox")) {
            XCTAssertEqual($0 as? RemoteServerCatalogError, .duplicateSavedHost)
        }
        XCTAssertThrowsError(try catalog.add(name: "", sshHost: "-oProxyCommand=bad")) {
            XCTAssertEqual($0 as? RemoteServerCatalogError, .invalidHost)
        }
        XCTAssertThrowsError(try catalog.add(name: "Build\nServer", sshHost: "builder")) {
            XCTAssertEqual($0 as? RemoteServerCatalogError, .invalidName)
        }
    }

    func testRecentConnectionsStayBoundedAndNewestFirst() {
        let catalog = RemoteServerCatalog()
        for index in 0..<12 {
            catalog.recordSuccessfulOpen(
                RemoteServer(
                    id: UUID(),
                    name: "Server \(index)",
                    sshHost: "server-\(index)",
                    additionalArguments: []
                ),
                path: "/"
            )
        }

        let servers = catalog.servers(from: [])

        XCTAssertEqual(servers.count, 8)
        XCTAssertEqual(servers.first?.sshHost, "server-11")
        XCTAssertEqual(servers.last?.sshHost, "server-4")
    }

    func testRecentLocationsPersistDeduplicateAndStayBounded() throws {
        let suiteName = "RelayBar.RemoteLocations.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let catalog = RemoteServerCatalog(defaults: defaults)
        let server = RemoteServer(
            id: UUID(),
            name: "Development",
            sshHost: "devbox",
            additionalArguments: []
        )

        for index in 0..<18 {
            catalog.recordSuccessfulOpen(server, path: "/srv/project-\(index)/")
        }
        let earlier = try XCTUnwrap(catalog.recentLocations(from: []).first { $0.path == "/srv/project-10" })
        catalog.recordSuccessfulOpen(server, path: "/srv/project-10")

        let reloaded = RemoteServerCatalog(defaults: defaults)
        let locations = reloaded.recentLocations(from: [])
        XCTAssertEqual(locations.count, 16)
        XCTAssertEqual(locations.first?.id, earlier.id)
        XCTAssertEqual(locations.first?.path, "/srv/project-10")
        XCTAssertEqual(Set(locations.map(\.key)).count, locations.count)
        XCTAssertFalse(locations.contains { $0.path == "/srv/project-0" })
        // Each keeps when it was last opened, newest first, for the start page to order with this Mac's folders.
        let opened = reloaded.recentLocationOpenedDates()
        XCTAssertEqual(opened.count, 16)
        let dates = locations.compactMap { opened[$0.id] }
        XCTAssertEqual(dates, dates.sorted(by: >))
    }

    /// A saved folder loads by the reader's rule, the one it was recorded by: a path changed outside RelayBar to one
    /// the reader would refuse is left out, and the rest still load.
    func testASavedFolderLoadsOnlyByTheReadersPathRule() throws {
        let suiteName = "RelayBar.RemoteLocations.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let server = RemoteServer(id: UUID(), name: "Development", sshHost: "devbox", additionalArguments: [])
        RemoteServerCatalog(defaults: defaults).recordSuccessfulOpen(server, path: "/srv/project")
        let key = "remoteFiles.recentLocations.v1"
        var records = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(defaults.data(forKey: key))) as? [[String: Any]])
        XCTAssertEqual(records.count, 1)
        let refused = ["/srv/../etc", "/srv/./project", "/" + String(repeating: "a", count: 16_384)]
        XCTAssertTrue(refused.allSatisfy(RemotePath.isValid), "Each is a path the older rule let load")
        for path in refused {
            var record = records[0]
            record["id"] = UUID().uuidString
            record["path"] = path
            records.append(record)
        }
        defaults.set(try JSONSerialization.data(withJSONObject: records), forKey: key)

        let catalog = RemoteServerCatalog(defaults: defaults)
        XCTAssertEqual(catalog.recentLocations(from: []).map(\.path), ["/srv/project"])
        catalog.recordSuccessfulOpen(server, path: "/srv/../etc")
        XCTAssertEqual(catalog.recentLocations(from: []).map(\.path), ["/srv/project"])
    }

    func testRemovingSavedHostAlsoDropsMatchingLocations() throws {
        let catalog = RemoteServerCatalog()
        let server = try catalog.add(name: "Development", sshHost: "devbox")
        catalog.recordSuccessfulOpen(server, path: "/srv/project")

        catalog.removeSavedServer(id: server.id)

        XCTAssertTrue(catalog.recentLocations(from: []).isEmpty)
    }
}

final class SFTPCommandBuilderTests: XCTestCase {
    // Metacharacters reach sftp quoted, not escaped and not rejected; its own
    // quoting matches them literally.
    func testQuotesGlobMetacharactersInBothArguments() throws {
        XCTAssertEqual(
            try SFTPCommandBuilder.listCommand(path: "/srv/report[2026]"),
            "ls -la \"/srv/report[2026]\"\n"
        )
        XCTAssertEqual(
            try SFTPCommandBuilder.downloadCommand(
                remotePath: "/srv/report[2026]/data.csv",
                localPath: "/Users/me/Downloads/set[1]/payload",
                recursively: false
            ),
            "get \"/srv/report[2026]/data.csv\" \"/Users/me/Downloads/set[1]/payload\"\n"
        )
    }

    func testTranslatesSSHPortAndLoginOptionsForSFTP() throws {
        let server = RemoteServer(
            id: UUID(),
            name: "Production",
            sshHost: "host.example.com",
            additionalArguments: [
                "-p", "2222",
                "-l", "alice",
                "-J", "jump.example.com",
                "-i", "~/.ssh/work",
                "-o", "IdentitiesOnly=yes",
                "-k"
            ]
        )

        let arguments = try SFTPCommandBuilder.processArguments(for: server)

        XCTAssertTrue(arguments.containsSubsequence(["-P", "2222"]))
        XCTAssertTrue(arguments.containsSubsequence(["-o", "User=alice"]))
        XCTAssertTrue(arguments.containsSubsequence(["-J", "jump.example.com"]))
        XCTAssertTrue(arguments.containsSubsequence(["-i", "~/.ssh/work"]))
        XCTAssertTrue(arguments.containsSubsequence(["-o", "IdentitiesOnly=yes"]))
        XCTAssertTrue(arguments.containsSubsequence(["-o", "GSSAPIDelegateCredentials=no"]))
        XCTAssertFalse(arguments.contains("-q"))
        XCTAssertEqual(arguments.last, "host.example.com")
    }

    func testTranslatesAttachedPortAndLoginOptions() throws {
        let server = RemoteServer(
            id: UUID(),
            name: "Attached",
            sshHost: "host",
            additionalArguments: ["-p2222", "-lalice"]
        )

        let arguments = try SFTPCommandBuilder.processArguments(for: server)

        XCTAssertTrue(arguments.containsSubsequence(["-P", "2222"]))
        XCTAssertTrue(arguments.containsSubsequence(["-o", "User=alice"]))
    }

    func testRoutesSFTPChildrenThroughTheExactOwnedControlSocket() throws {
        let server = RemoteServer(
            id: UUID(),
            name: "Production",
            sshHost: "host.example.com",
            additionalArguments: ["-p", "2222", "-l", "alice"]
        )
        let socket = URL(fileURLWithPath: "/tmp/relaybar-private/control")

        let arguments = try SFTPCommandBuilder.processArguments(
            for: server,
            controlSocket: socket
        )

        XCTAssertTrue(
            arguments.containsSubsequence([
                "-o", "ControlPath=/tmp/relaybar-private/control"
            ])
        )
        XCTAssertTrue(arguments.containsSubsequence(["-o", "ControlMaster=no"]))
        XCTAssertTrue(arguments.containsSubsequence(["-P", "2222"]))
        XCTAssertTrue(arguments.containsSubsequence(["-o", "User=alice"]))
        XCTAssertEqual(arguments.last, "host.example.com")
    }

    func testRejectsTamperedServerArguments() {
        let commandServer = RemoteServer(
            id: UUID(),
            name: "Unsafe",
            sshHost: "host",
            additionalArguments: ["-o", "LocalCommand=whoami"]
        )
        let controlServer = RemoteServer(
            id: UUID(),
            name: "Control character",
            sshHost: "host",
            additionalArguments: ["-o", "User=alice\nProxyCommand=whoami"]
        )

        XCTAssertThrowsError(try SFTPCommandBuilder.processArguments(for: commandServer)) { error in
            XCTAssertEqual(error as? RemoteFileError, .invalidConnection)
        }
        XCTAssertThrowsError(try SFTPCommandBuilder.processArguments(for: controlServer)) { error in
            XCTAssertEqual(error as? RemoteFileError, .invalidConnection)
        }
    }

    func testBuildsShellFreeBatchCommands() throws {
        XCTAssertEqual(
            try SFTPCommandBuilder.listCommand(path: "/srv/my output"),
            "ls -la \"/srv/my output\"\n"
        )
        XCTAssertEqual(
            try SFTPCommandBuilder.downloadCommand(
                remotePath: "/srv/my output/image.png",
                localPath: "/tmp/image.png",
                recursively: false
            ),
            "get \"/srv/my output/image.png\" \"/tmp/image.png\"\n"
        )
        XCTAssertEqual(
            try SFTPCommandBuilder.downloadCommand(
                remotePath: "/srv/folder",
                localPath: "/tmp/folder",
                recursively: true
            ),
            "get -R \"/srv/folder\" \"/tmp/folder\"\n"
        )
        XCTAssertEqual(
            try SFTPCommandBuilder.uploadCommand(
                localPath: "/tmp/release 1.zip",
                remotePath: "/srv/releases/.relaybar-upload.partial"
            ),
            "put \"/tmp/release 1.zip\" \"/srv/releases/.relaybar-upload.partial\"\n"
        )
        XCTAssertEqual(
            try SFTPCommandBuilder.hardLinkCommand(
                existingPath: "/srv/releases/.relaybar-upload.partial",
                newPath: "/srv/releases/release 1.zip"
            ),
            "ln \"/srv/releases/.relaybar-upload.partial\" \"/srv/releases/release 1.zip\"\n"
        )
        XCTAssertEqual(
            try SFTPCommandBuilder.renameCommand(
                existingPath: "/srv/releases/.relaybar-upload.partial",
                newPath: "/srv/releases/release 1.zip"
            ),
            "rename \"/srv/releases/.relaybar-upload.partial\" \"/srv/releases/release 1.zip\"\n"
        )
        XCTAssertEqual(
            try SFTPCommandBuilder.removeCommand(
                path: "/srv/releases/.relaybar-upload.partial"
            ),
            "rm \"/srv/releases/.relaybar-upload.partial\"\n"
        )
    }

    func testAddsAppOwnedDebugLevelAfterUserArguments() throws {
        let server = RemoteServer(
            id: UUID(),
            name: "Quiet",
            sshHost: "host",
            additionalArguments: ["-q"]
        )

        let arguments = try SFTPCommandBuilder.processArguments(
            for: server,
            diagnosticLevel: 2
        )

        XCTAssertEqual(arguments.suffix(3), ["-q", "-vv", "host"])
    }

    func testParsesOnlyExactAdvertisedUploadExtensions() {
        let capabilities = RemoteUploadCapabilities.parse(
            """
            debug2: Server supports extension "posix-rename@openssh.com" revision 1
            debug2: Server supports extension "hardlink@openssh.com" revision 1
            """
        )
        let unrelated = RemoteUploadCapabilities.parse(
            "server text mentions hardlink@openssh.com without an advertisement"
        )

        XCTAssertEqual(
            capabilities,
            RemoteUploadCapabilities(supportsHardLink: true, supportsPOSIXRename: true)
        )
        XCTAssertEqual(
            unrelated,
            RemoteUploadCapabilities(supportsHardLink: false, supportsPOSIXRename: false)
        )
    }
}

final class RemoteFileSSHSessionTests: XCTestCase {
    func testAwaitedShutdownReapsRetiringMastersAndCleansDirectories() async throws {
        let root = try shortTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let session = RemoteFileSSHSession(executableURL: fakeSSHExecutableURL, temporaryDirectory: root,
            processEnvironment: ["RELAYBAR_FAKE_SSH_IGNORE_MASTER_TERM": "1"],
            startupPollCount: 100, startupPollInterval: 0.01, forceStopDelay: 0.05)
        _ = try await session.controlSocket(for: server())
        session.shutdown()
        // The previous master is already detached from the active slot but still owned.
        await session.shutdownAndWait()
        XCTAssertTrue(try privateSessionDirectories(in: root).isEmpty)
        await session.shutdownAndWait()
    }

    func testBuildsForegroundMasterArgumentsWithoutSFTPTranslation() throws {
        let server = RemoteServer(
            id: UUID(),
            name: "Production",
            sshHost: "host.example.com",
            additionalArguments: [
                "-p", "2222",
                "-l", "alice",
                "-J", "jump.example.com",
                "-i", "~/.ssh/work"
            ]
        )
        let socket = URL(fileURLWithPath: "/tmp/relaybar-private/control")

        let arguments = try RemoteFileSSHSession.masterArguments(
            for: server,
            controlSocket: socket
        )

        XCTAssertTrue(arguments.containsSubsequence(["-N", "-T", "-M", "-S", socket.path]))
        XCTAssertTrue(arguments.containsSubsequence(["-o", "ControlPersist=no"]))
        XCTAssertTrue(arguments.containsSubsequence(["-o", "ClearAllForwardings=yes"]))
        XCTAssertTrue(arguments.containsSubsequence(["-o", "BatchMode=yes"]))
        XCTAssertTrue(arguments.containsSubsequence(["-o", "ExitOnForwardFailure=yes"]))
        XCTAssertTrue(arguments.containsSubsequence(["-p", "2222"]))
        XCTAssertTrue(arguments.containsSubsequence(["-l", "alice"]))
        XCTAssertFalse(arguments.contains("-P"))
        XCTAssertFalse(arguments.contains("User=alice"))
        XCTAssertEqual(arguments.last, "host.example.com")
    }

    func testRejectsUnsafeMasterArgumentsBeforeLaunching() {
        let server = RemoteServer(
            id: UUID(),
            name: "Unsafe",
            sshHost: "host.example.com",
            additionalArguments: ["-o", "ControlMaster=yes"]
        )

        XCTAssertThrowsError(
            try RemoteFileSSHSession.masterArguments(
                for: server,
                controlSocket: URL(fileURLWithPath: "/tmp/control")
            )
        ) { error in
            XCTAssertEqual(error as? RemoteFileError, .invalidConnection)
        }
    }

    func testEarlyMasterExitFailsWaitersAndCleansItsDirectory() async throws {
        let root = try shortTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let session = RemoteFileSSHSession(
            executableURL: URL(fileURLWithPath: "/usr/bin/false"),
            temporaryDirectory: root,
            startupPollCount: 20,
            startupPollInterval: 0.01,
            forceStopDelay: 0.05
        )
        defer { session.shutdown() }

        do {
            _ = try await session.controlSocket(for: server())
            XCTFail("Expected the master to exit before readiness.")
        } catch let error as RemoteFileError {
            XCTAssertEqual(error, .commandFailed("The remote operation failed."))
        }
        try await assertEventually(seconds: 1) {
            (try? self.privateSessionDirectories(in: root).isEmpty) == true
        }
    }

    func testAcceptsTheExactOpenSSHBindPathBudget() async throws {
        let root = try boundaryTemporaryDirectory(
            finalSocketPathByteCount:
                SSHMaster.maximumControlSocketPathByteCount
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let session = RemoteFileSSHSession(
            executableURL: fakeSSHExecutableURL,
            temporaryDirectory: root,
            startupPollCount: 100,
            startupPollInterval: 0.01,
            forceStopDelay: 0.05
        )
        defer { session.shutdown() }

        let socket = try await session.controlSocket(for: server())
        XCTAssertEqual(
            socket.path.utf8.count,
            SSHMaster.maximumControlSocketPathByteCount
        )
        let attributes = try FileManager.default.attributesOfItem(
            atPath: socket.deletingLastPathComponent().path
        )
        XCTAssertEqual(
            (attributes[.posixPermissions] as? NSNumber)?.intValue,
            0o700
        )
        XCTAssertEqual(
            (attributes[.ownerAccountID] as? NSNumber)?.uint32Value,
            getuid()
        )
    }

    func testRejectsTheFirstPathThatCannotFitOpenSSHBindSuffix() async throws {
        let root = try boundaryTemporaryDirectory(
            finalSocketPathByteCount:
                SSHMaster.maximumControlSocketPathByteCount + 1
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let session = RemoteFileSSHSession(
            executableURL: fakeSSHExecutableURL,
            temporaryDirectory: root
        )
        defer { session.shutdown() }

        do {
            _ = try await session.controlSocket(for: server())
            XCTFail("Expected OpenSSH bind-suffix headroom to be enforced.")
        } catch let error as RemoteFileError {
            XCTAssertEqual(error, .connectionSessionUnavailable)
        }
        XCTAssertTrue(try privateSessionDirectories(in: root).isEmpty)
    }

    func testDefaultLocationFitsTheRealMacOSTemporaryDirectory() async throws {
        let session = RemoteFileSSHSession(
            executableURL: fakeSSHExecutableURL,
            startupPollCount: 100,
            startupPollInterval: 0.01,
            forceStopDelay: 0.05
        )
        defer { session.shutdown() }

        let socket = try await session.controlSocket(for: server())

        XCTAssertTrue(
            socket.path.hasPrefix(
                FileManager.default.temporaryDirectory.path
                    + "/"
                    + SSHMaster.controlFolderPrefix
            )
        )
        XCTAssertLessThan(
            socket.path.utf8.count
                + SSHMaster.openSSHBindTemporarySuffixByteCount,
            SSHMaster.unixSocketPathByteCapacity
        )
    }

    func testRejectsAnOverlongControlSocketPathAndRemovesTheDirectory() async throws {
        let root = URL(
            fileURLWithPath: "/tmp/\(String(repeating: "x", count: 80))",
            isDirectory: true
        )
        try? FileManager.default.removeItem(at: root)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: false
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let session = RemoteFileSSHSession(temporaryDirectory: root)
        defer { session.shutdown() }

        do {
            _ = try await session.controlSocket(for: server())
            XCTFail("Expected the control socket path limit to fail.")
        } catch let error as RemoteFileError {
            XCTAssertEqual(error, .connectionSessionUnavailable)
        }
        XCTAssertTrue(try privateSessionDirectories(in: root).isEmpty)
    }

    func testReadinessTimeoutStopsTheHungMasterAndCleansItsDirectory() async throws {
        let root = try shortTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let readyURL = root.appendingPathComponent("never-ready")
        let session = RemoteFileSSHSession(
            executableURL: fakeSSHExecutableURL,
            temporaryDirectory: root,
            processEnvironment: [
                "RELAYBAR_FAKE_SSH_READY_FILE": readyURL.path
            ],
            startupPollCount: 2,
            startupPollInterval: 0.01,
            forceStopDelay: 0.05
        )
        defer { session.shutdown() }

        do {
            _ = try await session.controlSocket(for: server())
            XCTFail("Expected the readiness deadline to fail.")
        } catch let error as RemoteFileError {
            XCTAssertEqual(error, .connectionSessionUnavailable)
        }
        try await assertEventually(seconds: 1) {
            (try? self.privateSessionDirectories(in: root).isEmpty) == true
        }
    }

    private func server() -> RemoteServer {
        RemoteServer(
            id: UUID(),
            name: "Test",
            sshHost: "example.com",
            additionalArguments: []
        )
    }

    private func shortTemporaryDirectory() throws -> URL {
        let root = URL(
            fileURLWithPath: "/tmp/RelayBarSession-\(UUID().uuidString.prefix(8))",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: false
        )
        return root
    }

    private func boundaryTemporaryDirectory(
        finalSocketPathByteCount: Int
    ) throws -> URL {
        let fixedByteCount =
            "/tmp/".utf8.count
            + 1 // slash between the injected root and private directory
            + SSHMaster.controlFolderPrefix.utf8.count
            + 8 // mkdtemp template characters
            + "/s".utf8.count
        let repeatedByteCount = finalSocketPathByteCount - fixedByteCount
        XCTAssertGreaterThan(repeatedByteCount, 0)
        let root = URL(
            fileURLWithPath:
                "/tmp/" + String(repeating: "x", count: repeatedByteCount),
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: false
        )
        return root
    }

    private func privateSessionDirectories(in directory: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ).filter {
            $0.lastPathComponent.hasPrefix(
                SSHMaster.controlFolderPrefix
            )
        }
    }

    private var fakeSSHExecutableURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/fake-ssh.sh")
    }
}

final class ProgressPollingIntervalTests: XCTestCase {
    // Task 011. Each directory poll re-walks the tree, so the gap widens with it.
    func testDirectoryPollingWidensWithTreeSize() {
        XCTAssertEqual(
            SFTPRemoteFileService.progressPollingInterval(
                forEntryCount: 12_000,
                isDirectory: false
            ),
            .milliseconds(250)
        )
        XCTAssertEqual(
            SFTPRemoteFileService.progressPollingInterval(
                forEntryCount: 0,
                isDirectory: true
            ),
            .seconds(1)
        )
        XCTAssertEqual(
            SFTPRemoteFileService.progressPollingInterval(
                forEntryCount: 3_500,
                isDirectory: true
            ),
            .seconds(3)
        )
        XCTAssertEqual(
            SFTPRemoteFileService.progressPollingInterval(
                forEntryCount: 500_000,
                isDirectory: true
            ),
            .seconds(8),
            "the interval must stay bounded"
        )
    }
}

final class SFTPListingParserTests: XCTestCase {
    func testResolvesAnExactAbsoluteFilePath() throws {
        let path = "/home/reader/workspace/2026/notes/PROJECT_LEARNINGS.md"
        let output = "-rw-r--r-- 1 reader staff 4096 Aug 3 20:30 \(path)"

        XCTAssertEqual(
            try SFTPListingParser.parseFile(output, path: path),
            RemoteFileEntry(
                name: "PROJECT_LEARNINGS.md",
                path: path,
                kind: .file,
                size: 4_096,
                modificationText: "Aug 3 20:30"
            )
        )
    }

    func testDoesNotMistakeDirectoryContentsForTheRequestedPath() throws {
        let directoryOutput = """
        drwxr-xr-x 2 alice staff 64 Aug 3 20:30 .
        drwxr-xr-x 3 alice staff 96 Aug 3 20:30 ..
        -rw-r--r-- 1 alice staff 128 Aug 3 20:30 app
        """
        XCTAssertNil(try SFTPListingParser.parseFile(directoryOutput, path: "/srv/app"),
                     "A folder's file of the same name is not the path asked for")
        XCTAssertThrowsError(try SFTPListingParser.parseFile(String(repeating: "x", count: 70_000), path: "/srv/app"),
                             "A folder's listing RelayBar cannot read is refused")
    }

    // A host's home folder is the one sftp starts in, read from its `pwd` and nothing else.
    func testTheHomeFolderIsReadFromPwd() {
        XCTAssertEqual(SFTPCommandBuilder.homeCommand, "pwd\n")
        XCTAssertEqual(SFTPListingParser.home("sftp> pwd\nRemote working directory: /home/a b\n"), "/home/a b")
        XCTAssertNil(SFTPListingParser.home("sftp> pwd\n"))
        XCTAssertNil(SFTPListingParser.home("Remote working directory: relative\n"))
        XCTAssertNil(SFTPListingParser.home("Remote working directory: /a/../b\n"))
        XCTAssertNil(SFTPListingParser.home("Remote working directory: /a\nRemote working directory: /b\n"))
    }

    // Entries whose names hold glob metacharacters parse, render, and remain
    // openable; sftp resolves their quoted paths literally.
    func testKeepsEntriesWhoseNamesCarryGlobMetacharacters() throws {
        let output = """
        drwxr-xr-x    3 alice staff        96 Jul 23 21:04 report[2026]
        -rw-r--r--    1 alice staff      4096 Jul 23 20:55 draft?.md
        -rw-r--r--    1 alice staff      2048 Jul 23 20:56 notes*.md
        """

        let entries = try SFTPListingParser.parse(output, parentPath: "/srv/app")

        XCTAssertEqual(
            entries.map(\.name),
            ["report[2026]", "notes*.md", "draft?.md"]
        )
        XCTAssertEqual(entries[0].path, "/srv/app/report[2026]")
    }

    func testAFileJustChangedOnAServerAheadInTimeStaysNewest() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 1, minute: 30)))
        // The server's clock reads eight hours ahead of this Mac; the second file is from last December.
        let output = """
        -rw-r--r--    1 alice staff      4096 Nov 19 22:10 yesterday.md
        -rw-r--r--    1 alice staff      4096 Nov 20 09:29 just-now.md
        -rw-r--r--    1 alice staff      4096 Dec  3 10:00 last-december.md
        """

        let entries = try SFTPListingParser.parse(output, parentPath: "/srv/app", now: now)

        XCTAssertEqual(entries.map(\.name), ["just-now.md", "yesterday.md", "last-december.md"])
    }

    func testParsesSortsAndPreservesNamesWithSpaces() throws {
        let output = """
        drwxr-xr-x    3 alice staff        96 Jul 23 21:04 reports
        -rw-r--r--    1 alice staff      4096 Jul 23 20:55 README.md
        -rw-r--r--    1 alice staff   1258291 Jul 23 20:56 dashboard final.png
        drwxr-xr-x    4 alice staff       128 Jul 23 21:03 screenshots
        lrwxr-xr-x    1 alice staff        12 Jul 23 21:06 latest -> reports
        """

        let entries = try SFTPListingParser.parse(output, parentPath: "/srv/app/output")

        XCTAssertEqual(
            entries.map(\.name),
            ["reports", "screenshots", "latest", "dashboard final.png", "README.md"]
        )
        XCTAssertEqual(entries[0].kind, .directory)
        XCTAssertEqual(entries[3].size, 1_258_291)
        XCTAssertEqual(entries[2].kind, .symbolicLink)
        XCTAssertEqual(entries[3].path, "/srv/app/output/dashboard final.png")
    }

    func testParsesAbsoluteDirectChildNamesProducedByOpenSSHServers() throws {
        let output = """
        drwxrwxr-x    ? alice staff      4096 Jul 22 21:02 /srv/app/output/2026
        drwxrwxr-x    ? alice staff      4096 Feb 26 21:08 /srv/app/output/openclaw
        -rw-r--r--    ? alice staff      4096 Jul 23 20:55 /srv/app/output/README.md
        lrwxr-xr-x    ? alice staff        12 Jul 23 21:06 /srv/app/output/latest -> 2026
        drwxr-xr-x    ? alice staff      4096 Jul 23 21:04 /srv/app/output/.
        drwxr-xr-x    ? alice staff      4096 Jul 23 21:04 /srv/app/output/..
        """

        let entries = try SFTPListingParser.parse(
            output,
            parentPath: "/srv/app/output"
        )

        XCTAssertEqual(
            entries.map(\.name),
            ["2026", "openclaw", "latest", "README.md"]
        )
        XCTAssertEqual(entries.map(\.path), [
            "/srv/app/output/2026",
            "/srv/app/output/openclaw",
            "/srv/app/output/latest",
            "/srv/app/output/README.md"
        ])
    }

    func testRejectsAbsoluteListingNamesOutsideRequestedFolder() {
        XCTAssertThrowsError(
            try SFTPListingParser.parse(
                "-rw-r--r-- 1 alice staff 1 Jul 24 00:20 /srv/other/secret.txt",
                parentPath: "/srv/app"
            )
        ) { error in
            XCTAssertEqual(error as? RemoteFileError, .malformedListing)
        }
    }

    func testIgnoresPromptsHeadersAndUnsafeNames() throws {
        let output = """
        Connected to host.
        sftp> ls -la "/srv/app"
        /srv/app:
        drwxr-xr-x    2 alice staff        64 Jul 23 21:04 .
        drwxr-xr-x    3 alice staff        96 Jul 23 21:04 ..
        prw-r--r--    1 alice staff         0 Jul 23 21:04 pipe
        """

        XCTAssertTrue(try SFTPListingParser.parse(output, parentPath: "/srv/app").isEmpty)
    }

    func testRejectsAnUnrecognizedListingInsteadOfShowingAFalseEmptyFolder() {
        XCTAssertThrowsError(
            try SFTPListingParser.parse(
                "unexpected server response",
                parentPath: "/srv/app"
            )
        ) { error in
            XCTAssertEqual(error as? RemoteFileError, .malformedListing)
        }
    }

    func testCapsTheNumberOfDirectoryEntries() {
        let line = "-rw-r--r-- 1 alice staff 1 Jul 24 00:20 file"
        let output = (0...SFTPListingParser.maximumEntryCount)
            .map { "\(line)-\($0)" }
            .joined(separator: "\n")

        XCTAssertThrowsError(
            try SFTPListingParser.parse(output, parentPath: "/srv/app")
        ) { error in
            XCTAssertEqual(error as? RemoteFileError, .tooManyEntries)
        }
    }

    func testRejectsOversizedOrNegativeStructuredListingFields() {
        let oversizedName = String(
            repeating: "a",
            count: SFTPListingParser.maximumEntryNameUTF8ByteCount + 1
        )
        XCTAssertThrowsError(
            try SFTPListingParser.parse(
                "-rw-r--r-- 1 alice staff 1 Jul 24 00:20 \(oversizedName)",
                parentPath: "/srv/app"
            )
        ) { error in
            XCTAssertEqual(error as? RemoteFileError, .malformedListing)
        }

        XCTAssertThrowsError(
            try SFTPListingParser.parse(
                "-rw-r--r-- 1 alice staff -1 Jul 24 00:20 impossible.txt",
                parentPath: "/srv/app"
            )
        ) { error in
            XCTAssertEqual(error as? RemoteFileError, .malformedListing)
        }
    }
}

final class SFTPRemoteFileServiceTests: XCTestCase {
    func testLoadsAnExactRemoteFileWithoutTreatingItAsADirectory() async throws {
        let service = makeFixtureService()
        let path = "/home/reader/workspace/2026/notes/PROJECT_LEARNINGS.md"

        let result = try await service.statFile(
            server: makeFixtureServer(host: "directfile"),
            path: path
        )

        XCTAssertEqual(
            result,
            RemoteFileEntry(
                name: "PROJECT_LEARNINGS.md",
                path: path,
                kind: .file,
                size: 4_096,
                modificationText: "Aug 3 20:30"
            )
        )
    }

    func testDeleteRevalidatesFingerprintThenSubmitsOneExactQuotedRemove() async throws {
        let host = "RelayBarDeleteSuccess-\(UUID().uuidString)"
        let logURL = URL(fileURLWithPath: "/tmp/\(host).log")
        defer { try? FileManager.default.removeItem(at: logURL) }
        let service = makeFixtureService()
        let entry = makeDeleteEntry()

        try await service.delete(server: makeFixtureServer(host: host), entry: entry)

        let commands = try String(contentsOf: logURL, encoding: .utf8)
            .split(whereSeparator: \.isNewline)
            .map(String.init)
        XCTAssertEqual(commands.count, 2)
        XCTAssertEqual(
            commands[0],
            try SFTPCommandBuilder.listCommand(path: entry.path)
                .trimmingCharacters(in: .newlines)
        )
        XCTAssertEqual(
            commands[1],
            try SFTPCommandBuilder.removeCommand(path: entry.path)
                .trimmingCharacters(in: .newlines)
        )
    }

    func testDeleteDoesNotSubmitRemoveWhenFingerprintChanged() async throws {
        let host = "RelayBarDeleteChanged-\(UUID().uuidString)"
        let logURL = URL(fileURLWithPath: "/tmp/\(host).log")
        defer { try? FileManager.default.removeItem(at: logURL) }
        let service = makeFixtureService()

        do {
            try await service.delete(
                server: makeFixtureServer(host: host),
                entry: makeDeleteEntry()
            )
            XCTFail("Expected the changed fingerprint to fail closed")
        } catch {
            XCTAssertEqual(error as? RemoteFileError, .deleteTargetChanged)
        }

        let commands = try String(contentsOf: logURL, encoding: .utf8)
            .split(whereSeparator: \.isNewline)
        XCTAssertEqual(commands.count, 1)
        XCTAssertTrue(commands[0].hasPrefix("ls "))
    }

    func testDeleteDistinguishesServerRejectionFromUnknownOutcome() async throws {
        let rejectedHost = "RelayBarDeleteRejected-\(UUID().uuidString)"
        let rejectedLog = URL(fileURLWithPath: "/tmp/\(rejectedHost).log")
        defer { try? FileManager.default.removeItem(at: rejectedLog) }
        let service = makeFixtureService()
        do {
            try await service.delete(
                server: makeFixtureServer(host: rejectedHost),
                entry: makeDeleteEntry()
            )
            XCTFail("Expected server rejection")
        } catch let error as RemoteFileError {
            guard case .deleteRejected = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }

        let unknownHost = "RelayBarDeleteUnknown-\(UUID().uuidString)"
        let unknownLog = URL(fileURLWithPath: "/tmp/\(unknownHost).log")
        defer { try? FileManager.default.removeItem(at: unknownLog) }
        let unknownServer = makeFixtureServer(host: unknownHost)
        let unknownEntry = makeDeleteEntry()
        let task = Task {
            try await service.delete(
                server: unknownServer,
                entry: unknownEntry
            )
        }
        try await assertEventually(seconds: 1, every: .milliseconds(20)) {
            ((try? String(contentsOf: unknownLog, encoding: .utf8)) ?? "")
                .split(whereSeparator: \.isNewline).count == 2
        }
        task.cancel()
        do {
            try await task.value
            XCTFail("Expected unknown deletion outcome")
        } catch {
            XCTAssertEqual(error as? RemoteFileError, .deleteOutcomeUnknown)
        }
    }

    func testDeleteRejectsDirectoriesAndSymlinksBeforeLaunchingSFTP() async throws {
        let service = makeFixtureService()
        for kind in [RemoteFileEntry.Kind.directory, .symbolicLink] {
            var entry = makeDeleteEntry(kind: kind)
            if kind == .directory {
                entry = RemoteFileEntry(
                    name: entry.name,
                    path: entry.path,
                    kind: kind,
                    size: nil,
                    modificationText: entry.modificationText
                )
            }
            do {
                try await service.delete(
                    server: makeFixtureServer(host: "unused"),
                    entry: entry
                )
                XCTFail("Expected \(kind) to be rejected")
            } catch let error as RemoteFileError {
                guard case .deleteNotSubmitted = error else {
                    return XCTFail("Unexpected error: \(error)")
                }
            }
        }
    }

    func testUploadPublishesANewNameWithHardLinkThenRemovesStaging() async throws {
        let fixture = makeUploadFixture(kind: "New")
        defer { removeUploadFixture(fixture) }
        let localFile = try makeUploadFile(named: "release.zip")
        defer { try? FileManager.default.removeItem(at: localFile.deletingLastPathComponent()) }
        let service = makeFixtureService()
        let updates = OSAllocatedUnfairLock(initialState: [RemoteUploadUpdate]())

        try await service.uploadWithProgress(
            server: fixture.server,
            localFile: localFile,
            remoteDirectory: "/srv/releases",
            replaceExisting: false,
            update: { update in updates.withLock { $0.append(update) } }
        )

        let commands = try uploadCommands(for: fixture)
        XCTAssertEqual(commands.map(commandName), ["ls", "quit", "put", "ls", "ln", "rm"])
        XCTAssertTrue(commands[2].contains(".relaybar-upload-"))
        XCTAssertTrue(commands[4].hasSuffix(" \"/srv/releases/release.zip\""))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.stateURL.path))
        // Bytes only grow, and the last update says the whole file reached the host before it was published.
        let bytes = updates.withLock { $0 }.map(\.completedBytes)
        XCTAssertEqual(bytes, bytes.sorted())
        XCTAssertEqual(updates.withLock { $0 }.last, RemoteUploadUpdate(completedBytes: 7, totalBytes: 7))
    }

    func testUploadMeasuresExactStagingPathAndCompletesAtOneHundredAfterPut()
        async throws
    {
        let fixture = makeUploadFixture(kind: "Progress")
        defer { removeUploadFixture(fixture) }
        let localFile = try makeUploadFile(named: "release.zip")
        defer { try? FileManager.default.removeItem(at: localFile.deletingLastPathComponent()) }
        let service = makeFixtureService()
        let updates = OSAllocatedUnfairLock(initialState: [RemoteUploadUpdate]())

        try await service.uploadWithProgress(
            server: fixture.server,
            localFile: localFile,
            remoteDirectory: "/srv/releases",
            replaceExisting: false,
            update: { update in updates.withLock { $0.append(update) } }
        )

        let staging = updates.withLock { $0 }
        XCTAssertEqual(staging.first?.completedBytes, 0)
        XCTAssertTrue(staging.contains { $0.completedBytes == 3 })
        XCTAssertEqual(staging.last?.completedBytes, 7)
        XCTAssertEqual(staging.filter { $0.completedBytes == 7 }.count, 1, "The whole file is reported once, when the put ends")

        let commands = try uploadCommands(for: fixture)
        let stagingMeasurements = commands.filter {
            $0.hasPrefix("ls ") && $0.contains(".relaybar-upload-")
        }
        XCTAssertFalse(stagingMeasurements.isEmpty)
        XCTAssertLessThanOrEqual(stagingMeasurements.count, 3)
    }

    func testUploadMeasurementFailureKeepsLastBytesAndDoesNotFailUpload() async throws {
        let fixture = makeUploadFixture(kind: "MeasureFail")
        defer { removeUploadFixture(fixture) }
        let localFile = try makeUploadFile(named: "release.zip")
        defer { try? FileManager.default.removeItem(at: localFile.deletingLastPathComponent()) }
        let service = makeFixtureService()
        let updates = OSAllocatedUnfairLock(initialState: [RemoteUploadUpdate]())

        try await service.uploadWithProgress(
            server: fixture.server,
            localFile: localFile,
            remoteDirectory: "/srv/releases",
            replaceExisting: false,
            update: { update in updates.withLock { $0.append(update) } }
        )

        let staging = updates.withLock { $0 }
        XCTAssertEqual(staging.map(\.completedBytes), [0, 7])
        XCTAssertTrue(
            try uploadCommands(for: fixture).contains {
                $0.hasPrefix("ls ") && $0.contains(".relaybar-upload-")
            }
        )
    }

    func testUploadCancellationCarriesOnlyLastMeasuredBytesIntoCleanup() async throws {
        let fixture = makeUploadFixture(kind: "Progress")
        defer { removeUploadFixture(fixture) }
        let localFile = try makeUploadFile(named: "release.zip")
        defer { try? FileManager.default.removeItem(at: localFile.deletingLastPathComponent()) }
        let service = makeFixtureService()
        let updates = OSAllocatedUnfairLock(initialState: [RemoteUploadUpdate]())

        let task = Task {
            try await service.uploadWithProgress(
                server: fixture.server,
                localFile: localFile,
                remoteDirectory: "/srv/releases",
                replaceExisting: false,
                update: { update in updates.withLock { $0.append(update) } }
            )
        }
        try await assertEventually(seconds: 2, every: .milliseconds(20)) {
            updates.withLock { $0 }.contains {
                $0.completedBytes == 3
            }
        }
        task.cancel()
        do {
            try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
            // Expected after exact staging cleanup finishes.
        }

        let last = try XCTUnwrap(updates.withLock { $0 }.last)
        XCTAssertEqual(last.completedBytes, 3, "Cancelling never reports the whole file")
        XCTAssertEqual(last.totalBytes, 7)
    }

    func testUploadReplacesAnApprovedRegularFileWithPOSIXRename() async throws {
        let fixture = makeUploadFixture(kind: "Replace")
        defer { removeUploadFixture(fixture) }
        let localFile = try makeUploadFile(named: "release.zip")
        defer { try? FileManager.default.removeItem(at: localFile.deletingLastPathComponent()) }
        let service = makeFixtureService()

        try await service.uploadWithProgress(
            server: fixture.server,
            localFile: localFile,
            remoteDirectory: "/srv/releases",
            replaceExisting: true,
            update: { _ in }
        )

        let commands = try uploadCommands(for: fixture)
        XCTAssertEqual(commands.map(commandName), ["ls", "quit", "put", "ls", "rename"])
        XCTAssertTrue(commands[4].hasSuffix(" \"/srv/releases/release.zip\""))
    }

    func testUploadFailsClosedWhenRequiredPublicationExtensionIsMissing() async throws {
        let cases = [
            (kind: "NoHardLink", replaceExisting: false),
            (kind: "NoRename", replaceExisting: true)
        ]

        for testCase in cases {
            let fixture = makeUploadFixture(kind: testCase.kind)
            defer { removeUploadFixture(fixture) }
            let localFile = try makeUploadFile(named: "release.zip")
            defer { try? FileManager.default.removeItem(at: localFile.deletingLastPathComponent()) }
            let service = makeFixtureService()

            do {
                try await service.uploadWithProgress(
                    server: fixture.server,
                    localFile: localFile,
                    remoteDirectory: "/srv/releases",
                    replaceExisting: testCase.replaceExisting,
                    update: { _ in }
                )
                XCTFail("Expected \(testCase.kind) to fail closed.")
            } catch let error as RemoteFileError {
                guard case .uploadCapabilityUnavailable = error else {
                    XCTFail("Unexpected error: \(error)")
                    continue
                }
            }

            XCTAssertEqual(
                try uploadCommands(for: fixture).map(commandName),
                ["ls", "quit"]
            )
        }
    }

    func testUploadNeverReplacesObservedDirectoryOrSymbolicLink() async throws {
        for kind in ["Directory", "Symlink"] {
            let fixture = makeUploadFixture(kind: kind)
            defer { removeUploadFixture(fixture) }
            let localFile = try makeUploadFile(named: "release.zip")
            defer { try? FileManager.default.removeItem(at: localFile.deletingLastPathComponent()) }
            let service = makeFixtureService()

            do {
                try await service.uploadWithProgress(
                    server: fixture.server,
                    localFile: localFile,
                    remoteDirectory: "/srv/releases",
                    replaceExisting: true,
                    update: { _ in }
                )
                XCTFail("Expected \(kind) to be refused.")
            } catch let error as RemoteFileError {
                XCTAssertEqual(error, .unsupportedUploadTarget)
            }

            XCTAssertEqual(try uploadCommands(for: fixture).map(commandName), ["ls"])
        }
    }

    func testUploadRaceRemovesStagingWithoutPublishingOverNewTarget() async throws {
        let fixture = makeUploadFixture(kind: "Race")
        defer { removeUploadFixture(fixture) }
        let localFile = try makeUploadFile(named: "release.zip")
        defer { try? FileManager.default.removeItem(at: localFile.deletingLastPathComponent()) }
        let service = makeFixtureService()

        do {
            try await service.uploadWithProgress(
                server: fixture.server,
                localFile: localFile,
                remoteDirectory: "/srv/releases",
                replaceExisting: false,
                update: { _ in }
            )
            XCTFail("Expected the raced-in target to fail.")
        } catch let error as RemoteFileError {
            XCTAssertEqual(error, .uploadConflict)
        }

        XCTAssertEqual(
            try uploadCommands(for: fixture).map(commandName),
            ["ls", "quit", "put", "ls", "rm"]
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.stateURL.path))
    }

    func testHardLinkCollisionAfterFinalListingFailsClosedAndCleansStaging() async throws {
        let fixture = makeUploadFixture(kind: "LinkCollision")
        defer { removeUploadFixture(fixture) }
        let localFile = try makeUploadFile(named: "release.zip")
        defer { try? FileManager.default.removeItem(at: localFile.deletingLastPathComponent()) }
        let service = makeFixtureService()

        do {
            try await service.uploadWithProgress(
                server: fixture.server,
                localFile: localFile,
                remoteDirectory: "/srv/releases",
                replaceExisting: false,
                update: { _ in }
            )
            XCTFail("Expected hard-link collision to fail closed.")
        } catch let error as RemoteFileError {
            XCTAssertEqual(error, .uploadConflict)
        }

        XCTAssertEqual(
            try uploadCommands(for: fixture).map(commandName),
            ["ls", "quit", "put", "ls", "ln", "ls", "rm"]
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.stateURL.path))
    }

    func testUploadCancellationRemovesItsExactRemoteStagingName() async throws {
        let fixture = makeUploadFixture(kind: "Cancel")
        defer { removeUploadFixture(fixture) }
        let localFile = try makeUploadFile(named: "release.zip")
        defer { try? FileManager.default.removeItem(at: localFile.deletingLastPathComponent()) }
        let service = SFTPRemoteFileService(
            executableURL: fixtureExecutableURL,
            forceStopDelay: 0.1,
            connectionSharing: false
        )
        let task = Task {
            try await service.uploadWithProgress(
                server: fixture.server,
                localFile: localFile,
                remoteDirectory: "/srv/releases",
                replaceExisting: false,
                update: { _ in }
            )
        }
        try await assertEventually(seconds: 2, every: .milliseconds(20)) {
            FileManager.default.fileExists(atPath: fixture.stateURL.path)
        }

        task.cancel()
        do {
            try await task.value
            XCTFail("Expected cancellation.")
        } catch is CancellationError {
            // Expected after the detached cleanup has completed.
        }

        XCTAssertEqual(
            try uploadCommands(for: fixture).map(commandName),
            ["ls", "quit", "put", "rm"]
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.stateURL.path))
    }

    func testCancellationAfterPublicationStillReportsUploadSuccess() async throws {
        let fixture = makeUploadFixture(kind: "PublishCancel")
        defer { removeUploadFixture(fixture) }
        let localFile = try makeUploadFile(named: "release.zip")
        defer { try? FileManager.default.removeItem(at: localFile.deletingLastPathComponent()) }
        let service = SFTPRemoteFileService(
            executableURL: fixtureExecutableURL,
            forceStopDelay: 0.1,
            connectionSharing: false
        )
        let task = Task {
            try await service.uploadWithProgress(
                server: fixture.server,
                localFile: localFile,
                remoteDirectory: "/srv/releases",
                replaceExisting: false,
                update: { _ in }
            )
        }
        try await assertEventually(seconds: 2, every: .milliseconds(20)) {
            FileManager.default.fileExists(atPath: fixture.stateURL.path + ".cleanup")
        }

        task.cancel()
        try await task.value

        XCTAssertEqual(
            try uploadCommands(for: fixture).map(commandName),
            ["ls", "quit", "put", "ls", "ln", "rm", "rm"]
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.stateURL.path))
    }

    func testUploadReportsWhenStagingCleanupCannotBeConfirmed() async throws {
        let fixture = makeUploadFixture(kind: "CleanupFail")
        defer { removeUploadFixture(fixture) }
        let localFile = try makeUploadFile(named: "release.zip")
        defer { try? FileManager.default.removeItem(at: localFile.deletingLastPathComponent()) }
        let service = makeFixtureService()

        do {
            try await service.uploadWithProgress(
                server: fixture.server,
                localFile: localFile,
                remoteDirectory: "/srv/releases",
                replaceExisting: false,
                update: { _ in }
            )
            XCTFail("Expected upload and cleanup to fail.")
        } catch let error as RemoteFileError {
            guard case .uploadCleanupUnconfirmed = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }

        XCTAssertEqual(
            try uploadCommands(for: fixture).map(commandName),
            ["ls", "quit", "put", "rm"]
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.stateURL.path))
    }

    func testPublishedUploadSucceedsWhenBoundedCleanupRetryIsConfirmed() async throws {
        let fixture = makeUploadFixture(kind: "CleanupRetry")
        defer { removeUploadFixture(fixture) }
        let localFile = try makeUploadFile(named: "release.zip")
        defer { try? FileManager.default.removeItem(at: localFile.deletingLastPathComponent()) }
        let service = makeFixtureService()

        try await service.uploadWithProgress(
            server: fixture.server,
            localFile: localFile,
            remoteDirectory: "/srv/releases",
            replaceExisting: false,
            update: { _ in }
        )

        XCTAssertEqual(
            try uploadCommands(for: fixture).map(commandName),
            ["ls", "quit", "put", "ls", "ln", "rm", "rm"]
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.stateURL.path))
    }

    func testPublishedUploadReportsOnlyUnconfirmedStagingCleanup() async throws {
        let fixture = makeUploadFixture(kind: "PublishCleanupFail")
        defer { removeUploadFixture(fixture) }
        let localFile = try makeUploadFile(named: "release.zip")
        defer { try? FileManager.default.removeItem(at: localFile.deletingLastPathComponent()) }
        let service = makeFixtureService()

        do {
            try await service.uploadWithProgress(
                server: fixture.server,
                localFile: localFile,
                remoteDirectory: "/srv/releases",
                replaceExisting: false,
                update: { _ in }
            )
            XCTFail("Expected staging cleanup to remain unconfirmed.")
        } catch let error as RemoteFileError {
            XCTAssertEqual(
                error,
                .uploadCleanupUnconfirmed("The upload was published.")
            )
        }

        XCTAssertEqual(
            try uploadCommands(for: fixture).map(commandName),
            ["ls", "quit", "put", "ls", "ln", "rm", "rm"]
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.stateURL.path))
    }

    func testUploadCapabilityProbeIsCachedForTheActiveServiceSession() async throws {
        let fixture = makeUploadFixture(kind: "Cache")
        defer { removeUploadFixture(fixture) }
        let first = try makeUploadFile(named: "first.zip")
        let directory = first.deletingLastPathComponent()
        let second = directory.appendingPathComponent("second.zip")
        try Data("second".utf8).write(to: second)
        defer { try? FileManager.default.removeItem(at: directory) }
        let service = makeFixtureService()

        for file in [first, second] {
            try await service.uploadWithProgress(
                server: fixture.server,
                localFile: file,
                remoteDirectory: "/srv/releases",
                replaceExisting: false,
                update: { _ in }
            )
        }

        let commandNames = try uploadCommands(for: fixture).map(commandName)
        XCTAssertEqual(commandNames.filter { $0 == "quit" }.count, 1)
        XCTAssertEqual(commandNames.filter { $0 == "put" }.count, 2)
        XCTAssertEqual(commandNames.filter { $0 == "ln" }.count, 2)
    }

    func testUploadCapabilitiesAreProbedAgainAfterSSHMasterReplacement() async throws {
        let fixture = makeUploadFixture(kind: "Cache")
        defer { removeUploadFixture(fixture) }
        let sharedSSH = try makeSharedSSHFixture(recordsMasterPID: true)
        defer { sharedSSH.cleanup() }
        let first = try makeUploadFile(named: "first.zip")
        let localDirectory = first.deletingLastPathComponent()
        let second = localDirectory.appendingPathComponent("second.zip")
        try Data("second".utf8).write(to: second)
        defer { try? FileManager.default.removeItem(at: localDirectory) }

        try await sharedSSH.service.uploadWithProgress(
            server: fixture.server,
            localFile: first,
            remoteDirectory: "/srv/releases",
            replaceExisting: false,
            update: { _ in }
        )
        let pidText = try String(contentsOf: sharedSSH.pidURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let processIdentifier = try XCTUnwrap(pid_t(pidText))
        XCTAssertEqual(Darwin.kill(processIdentifier, SIGTERM), 0)
        try await assertEventually(seconds: 2, every: .milliseconds(20)) {
            !FileManager.default.fileExists(atPath: sharedSSH.pidURL.path)
                && (try? self.privateSessionDirectories(in: sharedSSH.directory).isEmpty) == true
        }

        try await sharedSSH.service.uploadWithProgress(
            server: fixture.server,
            localFile: second,
            remoteDirectory: "/srv/releases",
            replaceExisting: false,
            update: { _ in }
        )

        let commandNames = try uploadCommands(for: fixture).map(commandName)
        XCTAssertEqual(commandNames.filter { $0 == "quit" }.count, 2)
        let sshLog = try String(contentsOf: sharedSSH.logURL, encoding: .utf8)
        XCTAssertEqual(
            sshLog.split(whereSeparator: \.isNewline).filter { $0 == "BEGIN" }.count,
            2
        )
    }

    func testUploadMasterLossBeforePublishFailsClosedAndCleansStaging() async throws {
        let fixture = makeUploadFixture(kind: "SessionChange")
        defer { removeUploadFixture(fixture) }
        let sharedSSH = try makeSharedSSHFixture()
        defer { sharedSSH.cleanup() }
        let localFile = try makeUploadFile(named: "release.zip")
        defer { try? FileManager.default.removeItem(at: localFile.deletingLastPathComponent()) }

        do {
            try await sharedSSH.service.uploadWithProgress(
                server: fixture.server,
                localFile: localFile,
                remoteDirectory: "/srv/releases",
                replaceExisting: false,
                update: { _ in }
            )
            XCTFail("Expected the replaced SSH session to stop publication.")
        } catch let error as RemoteFileError {
            XCTAssertEqual(error, .connectionSessionUnavailable)
        }

        let commands = try uploadCommands(for: fixture).map(commandName)
        XCTAssertEqual(commands, ["ls", "quit", "put", "rm"])
        XCTAssertFalse(commands.contains("ln"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.stateURL.path))
        let sshLog = try String(contentsOf: sharedSSH.logURL, encoding: .utf8)
        XCTAssertEqual(
            sshLog.split(whereSeparator: \.isNewline).filter { $0 == "BEGIN" }.count,
            2
        )
    }

    func testConfiguredRemotePathWhenLiveTestingIsEnabled() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard
            environment["RELAYBAR_REMOTE_FILES_LIVE_TEST"] == "1",
            let sshHost = environment["RELAYBAR_LIVE_SSH_HOST"],
            !sshHost.isEmpty,
            let remotePath = environment["RELAYBAR_LIVE_REMOTE_PATH"],
            RemotePath.isValid(remotePath)
        else {
            throw XCTSkip(
                "Set RELAYBAR_REMOTE_FILES_LIVE_TEST=1, RELAYBAR_LIVE_SSH_HOST, and RELAYBAR_LIVE_REMOTE_PATH to run the live SFTP test."
            )
        }

        let service = SFTPRemoteFileService()
        defer { service.shutdown() }
        let server = RemoteServer(
            id: UUID(),
            name: "Live",
            sshHost: sshHost,
            additionalArguments: environment["RELAYBAR_LIVE_SSH_IDENTITY_FILE"].map {
                ["-i", $0]
            } ?? []
        )

        if environment["RELAYBAR_LIVE_REMOTE_EXPECT_FILE"] == "1" {
            guard let entry = try await service.statFile(server: server, path: remotePath) else {
                return XCTFail("Expected the configured live path to resolve as a file.")
            }
            XCTAssertEqual(entry.path, RemotePath.normalized(remotePath))
            let original = try await RemoteFileBroker.original(service, server: server, entry: entry,
                                                             maximumBytes: Int64(PreviewLimits.original)) { _ in }
            defer { try? FileManager.default.removeItem(at: original.deletingLastPathComponent()) }
            XCTAssertFalse(try Data(contentsOf: original).isEmpty)
        } else if environment["RELAYBAR_LIVE_REMOTE_EXPECT_NONEMPTY"] == "1" {
            let file = try await service.statFile(server: server, path: remotePath)
            XCTAssertNil(file, "Expected the configured live path to resolve as a folder.")
            let entries = try await service.list(server: server, path: remotePath)
            XCTAssertFalse(entries.isEmpty)
        }
    }

    func testReportsACommandFailureWithoutInvokingAShell() async {
        let service = SFTPRemoteFileService(
            executableURL: URL(fileURLWithPath: "/usr/bin/false"),
            connectionSharing: false
        )
        let server = RemoteServer(
            id: UUID(),
            name: "Unavailable",
            sshHost: "example.com",
            additionalArguments: []
        )

        do {
            _ = try await service.list(server: server, path: "/srv/app")
            XCTFail("Expected the command to fail.")
        } catch let error as RemoteFileError {
            XCTAssertEqual(error, .commandFailed("The remote operation failed."))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testSerializesConcurrentStartupAndReusesOnePrivateMaster() async throws {
        let sharedSSH = try makeSharedSSHFixture(forceStopDelay: 0.2)
        defer { sharedSSH.cleanup() }
        let server = makeFixtureServer(host: "shared")

        async let first = sharedSSH.service.list(server: server, path: "/srv/app")
        async let second = sharedSSH.service.list(server: server, path: "/srv/app/output")
        let (firstEntries, secondEntries) = try await (first, second)

        XCTAssertEqual(firstEntries.map(\.name), ["output", "report.txt"])
        XCTAssertEqual(secondEntries.map(\.name), ["output", "report.txt"])
        for depth in 2...5 {
            _ = try await sharedSSH.service.list(
                server: server,
                path: "/srv/app/output/\(depth)"
            )
        }
        let image = RemoteFileEntry(
            name: "dashboard.png",
            path: "/srv/app/dashboard.png",
            kind: .file,
            size: 10,
            modificationText: "Jul 29 12:02"
        )
        let imagePreviewURL = try await RemoteFileBroker.original(
            sharedSSH.service,
            server: server,
            entry: image,
            maximumBytes: .max
        ) { _ in }
        XCTAssertEqual(
            try String(contentsOf: imagePreviewURL, encoding: .utf8),
            "downloaded"
        )
        try? FileManager.default.removeItem(
            at: imagePreviewURL.deletingLastPathComponent()
        )
        let markdown = RemoteFileEntry(
            name: "README.md",
            path: "/srv/app/README.md",
            kind: .file,
            size: 10,
            modificationText: "Jul 29 12:02"
        )
        let previewURL = try await RemoteFileBroker.original(
            sharedSSH.service,
            server: server,
            entry: markdown,
            maximumBytes: .max
        ) { _ in }
        XCTAssertEqual(
            try String(contentsOf: previewURL, encoding: .utf8),
            "downloaded"
        )
        try? FileManager.default.removeItem(
            at: previewURL.deletingLastPathComponent()
        )
        let destination = sharedSSH.directory.appendingPathComponent("download.txt")
        try await sharedSSH.service.download(
            server: server,
            entry: markdown,
            to: destination
        ) { _ in }
        XCTAssertEqual(
            try String(contentsOf: destination, encoding: .utf8),
            "downloaded"
        )
        var log = try String(contentsOf: sharedSSH.logURL, encoding: .utf8)
        XCTAssertEqual(
            log.split(whereSeparator: \.isNewline).filter { $0 == "BEGIN" }.count,
            1
        )
        XCTAssertTrue(log.contains("ARG:-M"))
        XCTAssertTrue(log.contains("ARG:-S"))
        XCTAssertTrue(log.contains("ARG:ControlPersist=no"))
        XCTAssertTrue(log.contains("ARG:ClearAllForwardings=yes"))

        let sessionDirectories = try privateSessionDirectories(in: sharedSSH.directory)
        XCTAssertEqual(sessionDirectories.count, 1)
        let attributes = try FileManager.default.attributesOfItem(
            atPath: try XCTUnwrap(sessionDirectories.first).path
        )
        XCTAssertEqual(
            (attributes[.posixPermissions] as? NSNumber)?.intValue,
            0o700
        )

        sharedSSH.service.shutdown()
        try await assertEventually(seconds: 2, every: .milliseconds(20)) {
            (try? self.privateSessionDirectories(in: sharedSSH.directory).isEmpty) == true
        }

        _ = try await sharedSSH.service.list(server: server, path: "/srv/app")
        log = try String(contentsOf: sharedSSH.logURL, encoding: .utf8)
        XCTAssertEqual(
            log.split(whereSeparator: \.isNewline).filter { $0 == "BEGIN" }.count,
            2,
            "Only a later explicit operation may recreate a stopped master."
        )
        sharedSSH.service.shutdown()
        try await assertEventually(seconds: 2, every: .milliseconds(20)) {
            (try? self.privateSessionDirectories(in: sharedSSH.directory).isEmpty) == true
        }
    }

    func testCancellingOneSFTPChildLeavesTheMasterReusable() async throws {
        let sharedSSH = try makeSharedSSHFixture()
        defer { sharedSSH.cleanup() }
        let server = makeFixtureServer(host: "sharedslow")
        let entry = makeFileEntry()
        let destination = sharedSSH.directory.appendingPathComponent("result.txt")
        let task = Task {
            try await sharedSSH.service.download(
                server: server,
                entry: entry,
                to: destination
            ) { _ in }
        }
        try await assertEventually(seconds: 2, every: .milliseconds(20)) {
            !self.partialItems(in: sharedSSH.directory).isEmpty
        }

        task.cancel()
        do {
            try await task.value
            XCTFail("Expected cancellation.")
        } catch is CancellationError {
            // Expected.
        }

        let entries = try await sharedSSH.service.list(server: server, path: "/srv/app")
        XCTAssertEqual(entries.map(\.name), ["output", "report.txt"])
        let log = try String(contentsOf: sharedSSH.logURL, encoding: .utf8)
        XCTAssertEqual(
            log.split(whereSeparator: \.isNewline).filter { $0 == "BEGIN" }.count,
            1
        )
        XCTAssertTrue(partialItems(in: sharedSSH.directory).isEmpty)
    }

    /// One master per host, at most eight: a ninth host's master replaces the least recently used one, and only that.
    func testANinthHostEvictsOnlyTheLeastRecentlyUsedMaster() async throws {
        let sharedSSH = try makeSharedSSHFixture()
        defer { sharedSSH.cleanup() }
        let servers = (1...9).map { makeFixtureServer(host: "shared\($0)") }
        func begins() throws -> Int {
            try String(contentsOf: sharedSSH.logURL, encoding: .utf8)
                .split(whereSeparator: \.isNewline).filter { $0 == "BEGIN" }.count
        }
        for server in servers.prefix(8) {
            let entries = try await sharedSSH.service.list(server: server, path: "/srv/app")
            XCTAssertEqual(entries.map(\.name), ["output", "report.txt"])
        }
        XCTAssertEqual(try begins(), 8)
        XCTAssertEqual(try privateSessionDirectories(in: sharedSSH.directory).count, 8)
        // Using the first host again leaves the second as the least recently used.
        _ = try await sharedSSH.service.list(server: servers[0], path: "/srv/app")
        XCTAssertEqual(try begins(), 8, "A host with a master reuses it")

        _ = try await sharedSSH.service.list(server: servers[8], path: "/srv/app")
        XCTAssertEqual(try begins(), 9)
        try await assertEventually(seconds: 2, every: .milliseconds(20)) {
            (try? self.privateSessionDirectories(in: sharedSSH.directory).count) == 8
        }
        _ = try await sharedSSH.service.list(server: servers[0], path: "/srv/app")
        _ = try await sharedSSH.service.list(server: servers[8], path: "/srv/app")
        XCTAssertEqual(try begins(), 9, "The first and the ninth host kept their masters")
        _ = try await sharedSSH.service.list(server: servers[1], path: "/srv/app")
        XCTAssertEqual(try begins(), 10, "The second host's master was the one that went")

        sharedSSH.service.shutdown()
        try await assertEventually(seconds: 2, every: .milliseconds(20)) {
            (try? self.privateSessionDirectories(in: sharedSSH.directory).isEmpty) == true
        }
    }

    /// A master an operation holds is never evicted, even when it is the least recently used: the ninth host takes the
    /// next one, and the held operation keeps its connection.
    func testAMasterAnOperationHoldsIsNotEvicted() async throws {
        let sharedSSH = try makeSharedSSHFixture()
        defer { sharedSSH.cleanup() }
        let slow = makeFixtureServer(host: "sharedslow")
        let others = (1...8).map { makeFixtureServer(host: "shared\($0)") }
        func begins() throws -> Int {
            try String(contentsOf: sharedSSH.logURL, encoding: .utf8)
                .split(whereSeparator: \.isNewline).filter { $0 == "BEGIN" }.count
        }
        let destination = sharedSSH.directory.appendingPathComponent("held.txt")
        let service = sharedSSH.service, entry = makeFileEntry()
        let held = Task {
            try await service.holding {
                try await service.download(server: slow, entry: entry, to: destination) { _ in }
            }
        }
        try await assertEventually(seconds: 2, every: .milliseconds(20)) {
            !self.partialItems(in: sharedSSH.directory).isEmpty
        }
        for server in others { _ = try await service.list(server: server, path: "/srv/app") }
        XCTAssertEqual(try begins(), 9)
        try await assertEventually(seconds: 2, every: .milliseconds(20)) {
            (try? self.privateSessionDirectories(in: sharedSSH.directory).count) == 8
        }
        let entries = try await service.list(server: slow, path: "/srv/app")
        XCTAssertEqual(entries.map(\.name), ["output", "report.txt"])
        XCTAssertEqual(try begins(), 9, "The held master is still there")
        _ = try await service.list(server: others[0], path: "/srv/app")
        XCTAssertEqual(try begins(), 10, "The least recently used idle master went instead")

        held.cancel()
        do { try await held.value; XCTFail("Expected cancellation.") } catch is CancellationError {}
        service.shutdown()
        try await assertEventually(seconds: 2, every: .milliseconds(20)) {
            (try? self.privateSessionDirectories(in: sharedSSH.directory).isEmpty) == true
        }
    }

    /// When every master is held, a new host is refused in the words a person read at the broker's limit, and nothing
    /// is started for it; once a call lets go, the new host is served in place of the released, least recently used one.
    func testWithEveryMasterHeldANewHostIsRefusedAsBusyAndServedOnceOneIsReleased() async throws {
        let sharedSSH = try makeSharedSSHFixture(masterCapacity: 2)
        defer { sharedSSH.cleanup() }
        let service = sharedSSH.service
        let servers = (1...3).map { makeFixtureServer(host: "shared\($0)") }
        let gates = [HeldCall(), HeldCall()]
        let held = zip(servers.prefix(2), gates).map { server, gate in
            Task { @MainActor in
                try await service.holding {
                    _ = try await service.list(server: server, path: "/srv/app")
                    await gate.wait()
                }
            }
        }
        try await assertEventually(seconds: 5, every: .milliseconds(20)) { (try? self.begins(in: sharedSSH)) == 2 }
        do {
            _ = try await service.list(server: servers[2], path: "/srv/app")
            XCTFail("A third host was served with both masters held")
        } catch let error as RemoteFileError {
            XCTAssertEqual(error, .connectionsInUse)
            XCTAssertEqual(error.localizedDescription, "Remote viewer is busy. Retry shortly.")
        }
        XCTAssertEqual(try begins(in: sharedSSH), 2, "Nothing was started for the refused host")
        // A delete on that host is refused the same way, before it is sent: not as a file that was not deleted.
        do {
            try await service.delete(server: servers[2], entry: makeDeleteEntry())
            XCTFail("A third host's delete ran with both masters held")
        } catch let error as RemoteFileError {
            XCTAssertEqual(error, .connectionsInUse)
            XCTAssertEqual(error.localizedDescription, "Remote viewer is busy. Retry shortly.")
        }
        XCTAssertEqual(try begins(in: sharedSSH), 2, "Nothing was started for the refused delete")
        XCTAssertEqual(try privateSessionDirectories(in: sharedSSH.directory).count, 2)
        await gates[0].open()
        try await held[0].value
        _ = try await service.list(server: servers[2], path: "/srv/app")
        XCTAssertEqual(try begins(in: sharedSSH), 3)
        try await assertEventually(seconds: 2, every: .milliseconds(20)) {
            (try? self.privateSessionDirectories(in: sharedSSH.directory).count) == 2
        }
        _ = try await service.list(server: servers[0], path: "/srv/app")
        XCTAssertEqual(try begins(in: sharedSSH, host: servers[0].sshHost), 2, "The released master was the one that went")
        await gates[1].open()
        try await held[1].value
        service.shutdown()
        try await assertEventually(seconds: 2, every: .milliseconds(20)) {
            (try? self.privateSessionDirectories(in: sharedSSH.directory).isEmpty) == true
        }
    }

    /// A fetch's steps (look, copy, look again) run as one held operation: other hosts called during its copy evict an
    /// idle master, never the fetch's. The same steps run one by one, with those calls made between the first and the
    /// second, lose their master there, and the next step connects again and still succeeds.
    func testAFetchKeepsItsMasterAcrossItsStepsAndUnheldStepsReconnectAfterAnEviction() async throws {
        for holds in [true, false] {
            let sharedSSH = try makeSharedSSHFixture(masterCapacity: 2)
            defer { sharedSSH.cleanup() }
            let service = sharedSSH.service
            let fetched = makeFixtureServer(host: "sharedheld-\(UUID().uuidString.prefix(8))")
            let release = URL(fileURLWithPath: "/tmp/\(fetched.sshHost).release")
            defer { try? FileManager.default.removeItem(at: release) }
            let others = (1...2).map { makeFixtureServer(host: "shared\($0)") }
            let destination = sharedSSH.directory.appendingPathComponent("fetched.txt")
            let entry = makeFileEntry()
            func callOthers() async throws { for server in others { _ = try await service.list(server: server, path: "/srv/app") } }
            if holds {
                let fetch = Task { @MainActor in
                    try await service.holding {
                        _ = try await service.list(server: fetched, path: "/srv/app")
                        try await service.download(server: fetched, entry: entry, to: destination) { _ in }
                        _ = try await service.list(server: fetched, path: "/srv/app")
                    }
                }
                try await assertEventually(seconds: 5, every: .milliseconds(20)) {
                    !self.partialItems(in: sharedSSH.directory).isEmpty
                }
                try await callOthers()
                try FileManager.default.createDirectory(at: release, withIntermediateDirectories: false)
                try await fetch.value
                XCTAssertEqual(try begins(in: sharedSSH, host: fetched.sshHost), 1, "The fetch kept one master across its steps")
                XCTAssertEqual(try begins(in: sharedSSH), 3)
                _ = try await service.list(server: others[0], path: "/srv/app")
                XCTAssertEqual(try begins(in: sharedSSH, host: others[0].sshHost), 2, "An idle master went in its place")
            } else {
                try FileManager.default.createDirectory(at: release, withIntermediateDirectories: false)
                _ = try await service.list(server: fetched, path: "/srv/app")
                try await callOthers()
                XCTAssertEqual(try privateSessionDirectories(in: sharedSSH.directory).count, 2)
                try await service.download(server: fetched, entry: entry, to: destination) { _ in }
                _ = try await service.list(server: fetched, path: "/srv/app")
                XCTAssertEqual(try begins(in: sharedSSH, host: fetched.sshHost), 2, "Evicted between steps, then connected again")
            }
            XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), "downloaded")
            service.shutdown()
            try await assertEventually(seconds: 2, every: .milliseconds(20)) {
                (try? self.privateSessionDirectories(in: sharedSSH.directory).isEmpty) == true
            }
        }
    }

    /// How many masters the fake ssh started, for every host or for `host`.
    private func begins(in fixture: SharedSSHFixture, host: String? = nil) throws -> Int {
        try String(contentsOf: fixture.logURL, encoding: .utf8)
            .components(separatedBy: "BEGIN\n").dropFirst()
            .filter { record in host.map { record.contains("ARG:\($0)\n") } ?? true }.count
    }

    func testMasterLossWaitsForTheNextExplicitOperationToReconnect() async throws {
        let sharedSSH = try makeSharedSSHFixture(recordsMasterPID: true)
        defer { sharedSSH.cleanup() }
        let server = makeFixtureServer(host: "shared")
        _ = try await sharedSSH.service.list(server: server, path: "/srv/app")
        let pidText = try String(contentsOf: sharedSSH.pidURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let processIdentifier = try XCTUnwrap(pid_t(pidText))

        XCTAssertEqual(Darwin.kill(processIdentifier, SIGTERM), 0)
        try await assertEventually(seconds: 2, every: .milliseconds(20)) {
            !FileManager.default.fileExists(atPath: sharedSSH.pidURL.path)
                && (try? self.privateSessionDirectories(in: sharedSSH.directory).isEmpty) == true
        }
        var log = try String(contentsOf: sharedSSH.logURL, encoding: .utf8)
        XCTAssertEqual(
            log.split(whereSeparator: \.isNewline).filter { $0 == "BEGIN" }.count,
            1,
            "Master exit must not start a background reconnect."
        )

        _ = try await sharedSSH.service.list(server: server, path: "/srv/app")
        log = try String(contentsOf: sharedSSH.logURL, encoding: .utf8)
        XCTAssertEqual(
            log.split(whereSeparator: \.isNewline).filter { $0 == "BEGIN" }.count,
            2
        )
    }

    func testCancellationDuringMasterStartupReturnsPromptlyAndStartsNoSFTPChild() async throws {
        let suffix = UUID().uuidString.prefix(8)
        let host = "RelayBarCancelledSFTP-\(suffix)"
        let childMarkerURL = URL(fileURLWithPath: "/tmp/\(host)")
        try? FileManager.default.removeItem(at: childMarkerURL)
        defer { try? FileManager.default.removeItem(at: childMarkerURL) }
        let sharedSSH = try makeSharedSSHFixture(suffix: suffix, waitsForReadyFile: true)
        defer { sharedSSH.cleanup() }
        let server = makeFixtureServer(host: host)
        let task = Task {
            try await sharedSSH.service.list(server: server, path: "/srv/app")
        }
        try await assertEventually(seconds: 1, every: .milliseconds(20)) {
            (try? self.privateSessionDirectories(in: sharedSSH.directory).count) == 1
        }
        let delayedRelease = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            try? Data().write(to: sharedSSH.readyURL)
        }
        let cancellationStarted = Date()
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation.")
        } catch is CancellationError {
            // Expected.
        }
        delayedRelease.cancel()
        XCTAssertLessThan(
            Date().timeIntervalSince(cancellationStarted),
            0.3,
            "A cancelled startup waiter must not remain parked until readiness."
        )

        try Data().write(to: sharedSSH.readyURL)
        try await assertEventually(seconds: 1, every: .milliseconds(20)) {
            (try? self.privateSessionDirectories(in: sharedSSH.directory).first)
                .map {
                    FileManager.default.fileExists(
                        atPath: $0.appendingPathComponent(
                            SSHMaster.controlSocketName
                        ).path
                    )
                } == true
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: childMarkerURL.path))

        _ = try await sharedSSH.service.list(server: server, path: "/srv/app")
        XCTAssertTrue(FileManager.default.fileExists(atPath: childMarkerURL.path))
        let log = try String(contentsOf: sharedSSH.logURL, encoding: .utf8)
        XCTAssertEqual(
            log.split(whereSeparator: \.isNewline).filter { $0 == "BEGIN" }.count,
            1
        )
    }

    func testNormalizesSFTPNotFoundErrors() async {
        let service = makeFixtureService()

        do {
            _ = try await service.list(
                server: makeFixtureServer(host: "notfound"),
                path: "/workspace"
            )
            XCTFail("Expected the missing path to fail.")
        } catch let error as RemoteFileError {
            XCTAssertEqual(error, .notFound)
            XCTAssertEqual(error.localizedDescription, "The remote path wasn’t found.")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testNormalizesActionableConnectionErrors() async {
        let service = makeFixtureService()
        let cases: [(host: String, message: String)] = [
            ("hostkey", ConnectionFailure.hostKeyNotTrusted.message),
            ("refused", ConnectionFailure.connectionRefused.message)
        ]

        for testCase in cases {
            do {
                _ = try await service.list(
                    server: makeFixtureServer(host: testCase.host),
                    path: "/srv/app"
                )
                XCTFail("Expected \(testCase.host) to fail.")
            } catch let error as RemoteFileError {
                XCTAssertEqual(error, .commandFailed(testCase.message))
            } catch {
                XCTFail("Unexpected error for \(testCase.host): \(error)")
            }
        }
    }

    func testFriendlyMessageNeverSurfacesDebugDiagnostics() {
        XCTAssertEqual(
            SFTPRemoteFileService.friendlyMessage(
                from: "debug1: identity file /Users/alice/.ssh/id_ed25519\n"
                    + "debug2: local client account alice\n"
            ),
            "The remote operation failed."
        )
        XCTAssertEqual(
            SFTPRemoteFileService.friendlyMessage(
                from: "debug2: noisy probe line\nPermission denied\n"
            ),
            "Permission was denied for this server or path."
        )
    }

    /// Callers decide by the kind of failure, never by the sentence a person reads.
    func testFailuresAreClassifiedByKind() {
        XCTAssertEqual(SFTPRemoteFileService.failure(from: "Host key verification failed.\n"), .connection(.hostKeyNotTrusted))
        XCTAssertEqual(SFTPRemoteFileService.failure(from: "user@host: Permission denied (publickey).\n"), .connection(.signInRefused))
        XCTAssertEqual(SFTPRemoteFileService.failure(from: "Permission denied\n"), .permissionDenied)
        XCTAssertEqual(SFTPRemoteFileService.failure(from: "stat /x: No such file or directory\n"), .notFound)
        XCTAssertEqual(SFTPRemoteFileService.failure(from: "debug1: probe\n"), .unexplained)
        XCTAssertEqual(SFTPRemoteFileService.failure(from: "Something odd\n"), .detail("Something odd"))
        XCTAssertEqual(SFTPRemoteFileService.failure(from: "Something odd\n").message, "Something odd")
        XCTAssertEqual(SFTPRemoteFileService.failure(from: "").message, "The remote operation failed.")
        // A tool that happens to print the generic sentence is still its own detail, not an unexplained failure.
        XCTAssertEqual(SFTPRemoteFileService.failure(from: "The remote operation failed.\n"), .detail("The remote operation failed."))
    }

    func testRejectsProcessOutputBeyondTheConfiguredLimit() async {
        let service = SFTPRemoteFileService(
            executableURL: URL(fileURLWithPath: "/bin/echo"),
            standardOutputLimit: 1,
            connectionSharing: false
        )
        let server = RemoteServer(
            id: UUID(),
            name: "Verbose",
            sshHost: "example.com",
            additionalArguments: []
        )

        do {
            _ = try await service.list(server: server, path: "/srv/app")
            XCTFail("Expected the output limit to fail.")
        } catch let error as RemoteFileError {
            XCTAssertEqual(error, .responseTooLarge)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testBatchInputDescriptorSuppressesSIGPIPE() throws {
        let inputPipe = Pipe()
        defer {
            inputPipe.fileHandleForReading.closeFile()
            inputPipe.fileHandleForWriting.closeFile()
        }

        try SFTPRemoteFileService.suppressSIGPIPE(
            on: inputPipe.fileHandleForWriting.fileDescriptor
        )

        XCTAssertEqual(
            fcntl(inputPipe.fileHandleForWriting.fileDescriptor, F_GETNOSIGPIPE),
            1
        )
    }

    func testSpawnInheritsBatchInputWhenPipeReaderIsStandardInput() throws {
        let savedStandardInput = dup(STDIN_FILENO)
        XCTAssertNotEqual(savedStandardInput, -1)
        guard savedStandardInput != -1 else { return }
        XCTAssertEqual(close(STDIN_FILENO), 0)
        defer {
            XCTAssertEqual(dup2(savedStandardInput, STDIN_FILENO), STDIN_FILENO)
            XCTAssertEqual(close(savedStandardInput), 0)
        }

        let inputPipe = Pipe()
        XCTAssertEqual(
            inputPipe.fileHandleForReading.fileDescriptor,
            STDIN_FILENO
        )
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let outputURL = directory.appendingPathComponent("stdout")
        let errorURL = directory.appendingPathComponent("stderr")
        XCTAssertTrue(FileManager.default.createFile(atPath: outputURL.path, contents: nil))
        XCTAssertTrue(FileManager.default.createFile(atPath: errorURL.path, contents: nil))

        let processIdentifier = try SFTPRemoteFileService.spawnProcess(
            executableURL: URL(fileURLWithPath: "/bin/cat"),
            arguments: [],
            inputPipe: inputPipe,
            outputURL: outputURL,
            errorURL: errorURL
        )
        inputPipe.fileHandleForReading.closeFile()
        try inputPipe.fileHandleForWriting.write(
            contentsOf: Data("batch input\n".utf8)
        )
        try inputPipe.fileHandleForWriting.close()

        var waitStatus: Int32 = 0
        var waitResult: pid_t
        repeat {
            waitResult = waitpid(processIdentifier, &waitStatus, 0)
        } while waitResult == -1 && errno == EINTR

        XCTAssertEqual(waitResult, processIdentifier)
        XCTAssertEqual(waitStatus, 0)
        XCTAssertEqual(
            try String(contentsOf: outputURL, encoding: .utf8),
            "batch input\n"
        )
    }

    func testRejectsAnOversizedOriginalBeforeStartingSFTP() async {
        let service = SFTPRemoteFileService(
            executableURL: URL(fileURLWithPath: "/path/that/does/not/exist"),
            connectionSharing: false
        )
        let entry = RemoteFileEntry(
            name: "large.png",
            path: "/srv/app/large.png",
            kind: .file,
            size: 2,
            modificationText: "Jul 23 21:04"
        )
        let server = RemoteServer(
            id: UUID(),
            name: "Preview",
            sshHost: "example.com",
            additionalArguments: []
        )

        do {
            _ = try await RemoteFileBroker.original(service, server: server, entry: entry, maximumBytes: 1) { _ in }
            XCTFail("Expected the size limit to fail.")
        } catch let error as RemoteFileError {
            XCTAssertEqual(error, .previewTooLarge)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testFileDownloadMovesACompletePartialIntoPlace() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let destination = directory.appendingPathComponent("result.txt")
        try Data("old".utf8).write(to: destination)
        let progress = OSAllocatedUnfairLock(initialState: [Int64]())
        let service = makeFixtureService()

        try await service.download(
            server: makeFixtureServer(host: "success"),
            entry: makeFileEntry(),
            to: destination
        ) { value in progress.withLock { $0.append(value) } }

        XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), "downloaded")
        XCTAssertGreaterThanOrEqual(progress.withLock { $0.max() ?? 0 }, 10)
        XCTAssertTrue(partialItems(in: directory).isEmpty)
    }

    func testDownloadSupportsDestinationNamesNearFilesystemLimit() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let destination = directory.appendingPathComponent(
            String(repeating: "a", count: 220)
        )
        let service = makeFixtureService()

        try await service.download(
            server: makeFixtureServer(host: "success"),
            entry: makeFileEntry(),
            to: destination
        ) { _ in }

        XCTAssertEqual(
            try String(contentsOf: destination, encoding: .utf8),
            "downloaded"
        )
        XCTAssertTrue(partialItems(in: directory).isEmpty)
    }

    func testFailedDownloadPreservesExistingDestinationAndRemovesPartial() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let destination = directory.appendingPathComponent("result.txt")
        try Data("original".utf8).write(to: destination)
        let service = makeFixtureService()

        do {
            try await service.download(
                server: makeFixtureServer(host: "failure"),
                entry: makeFileEntry(),
                to: destination
            ) { _ in }
            XCTFail("Expected the fixture transfer to fail.")
        } catch let error as RemoteFileError {
            XCTAssertEqual(
                error,
                .commandFailed("Permission was denied for this server or path.")
            )
        }

        XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), "original")
        XCTAssertTrue(partialItems(in: directory).isEmpty)
    }

    func testCancellationStopsTheProcessAndRemovesPartial() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let destination = directory.appendingPathComponent("result.txt")
        let signals = OSAllocatedUnfairLock(initialState: [Int32]())
        let service = SFTPRemoteFileService(
            executableURL: fixtureExecutableURL,
            forceStopDelay: 0.2,
            connectionSharing: false,
            signalProcess: { processIdentifier, signal in
                signals.withLock { $0.append(signal) }
                return Darwin.kill(processIdentifier, signal)
            }
        )
        let server = makeFixtureServer(host: "slow")
        let entry = makeFileEntry()
        let task = Task {
            try await service.download(
                server: server,
                entry: entry,
                to: destination
            ) { _ in }
        }

        try await assertEventually(seconds: 2, every: .milliseconds(20)) {
            self.partialItems(in: directory).contains {
                FileManager.default.fileExists(
                    atPath: $0.appendingPathComponent("payload").path
                )
            }
        }
        let stagingDirectory = try XCTUnwrap(partialItems(in: directory).first)
        let stagingAttributes = try FileManager.default.attributesOfItem(
            atPath: stagingDirectory.path
        )
        XCTAssertEqual(
            (stagingAttributes[.posixPermissions] as? NSNumber)?.intValue,
            0o700
        )
        task.cancel()

        do {
            try await task.value
            XCTFail("Expected cancellation.")
        } catch is CancellationError {
            // Expected.
        }

        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
        XCTAssertTrue(partialItems(in: directory).isEmpty)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(signals.withLock { $0 }, [SIGTERM])
    }

    func testCancellationForceStopsAProcessThatIgnoresTermination() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let destination = directory.appendingPathComponent("result.txt")
        let signals = OSAllocatedUnfairLock(initialState: [Int32]())
        let service = SFTPRemoteFileService(
            executableURL: fixtureExecutableURL,
            forceStopDelay: 0.05,
            connectionSharing: false,
            signalProcess: { processIdentifier, signal in
                signals.withLock { $0.append(signal) }
                return Darwin.kill(processIdentifier, signal)
            }
        )
        let server = makeFixtureServer(host: "stubborn")
        let entry = makeFileEntry()
        let task = Task {
            try await service.download(
                server: server,
                entry: entry,
                to: destination
            ) { _ in }
        }

        try await assertEventually(seconds: 2, every: .milliseconds(20)) {
            self.partialItems(in: directory).contains {
                FileManager.default.fileExists(
                    atPath: $0.appendingPathComponent("payload").path
                )
            }
        }
        task.cancel()

        do {
            try await task.value
            XCTFail("Expected cancellation.")
        } catch is CancellationError {
            // Expected.
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
        XCTAssertTrue(partialItems(in: directory).isEmpty)
        XCTAssertEqual(signals.withLock { $0 }, [SIGTERM, SIGKILL])
    }

    func testFolderProgressIncludesHiddenFiles() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let destination = directory.appendingPathComponent("folder", isDirectory: true)
        try FileManager.default.createDirectory(
            at: destination,
            withIntermediateDirectories: true
        )
        try Data("old".utf8).write(
            to: destination.appendingPathComponent("old.txt")
        )
        let progress = OSAllocatedUnfairLock(initialState: [Int64]())
        let service = makeFixtureService()
        let entry = RemoteFileEntry(
            name: "folder",
            path: "/srv/app/folder",
            kind: .directory,
            size: nil,
            modificationText: "Jul 23 21:04"
        )

        try await service.download(
            server: makeFixtureServer(host: "folder"),
            entry: entry,
            to: destination
        ) { value in progress.withLock { $0.append(value) } }

        XCTAssertEqual(progress.withLock { $0.max() ?? 0 }, 13)
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: destination.appendingPathComponent(".hidden").path
            )
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: destination.appendingPathComponent("old.txt").path
            )
        )
    }

    private func makeFixtureService() -> SFTPRemoteFileService {
        SFTPRemoteFileService(
            executableURL: fixtureExecutableURL,
            connectionSharing: false
        )
    }

    /// A temporary directory under /tmp, the fake SSH environment inside it, and a
    /// connection-sharing service whose master runs there.
    private struct SharedSSHFixture {
        let directory: URL
        let logURL: URL
        let pidURL: URL
        let readyURL: URL
        let service: SFTPRemoteFileService

        /// Shuts the service down before the directory is removed.
        func cleanup() {
            service.shutdown()
            try? FileManager.default.removeItem(at: directory)
        }
    }

    /// The master writes its process identifier, or waits for the ready file, only when asked.
    private func makeSharedSSHFixture(
        suffix: Substring = UUID().uuidString.prefix(8),
        forceStopDelay: TimeInterval = 0.1,
        recordsMasterPID: Bool = false,
        waitsForReadyFile: Bool = false,
        masterCapacity: Int = 8
    ) throws -> SharedSSHFixture {
        let directory = URL(
            fileURLWithPath: "/tmp/RelayBarSSHTests-\(suffix)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: false
        )
        let logURL = directory.appendingPathComponent("ssh.log")
        let pidURL = directory.appendingPathComponent("ssh.pid")
        let readyURL = directory.appendingPathComponent("ready")
        var environment = ["RELAYBAR_FAKE_SSH_LOG": logURL.path]
        if recordsMasterPID {
            environment["RELAYBAR_FAKE_SSH_PID"] = pidURL.path
        }
        if waitsForReadyFile {
            environment["RELAYBAR_FAKE_SSH_READY_FILE"] = readyURL.path
        }
        let service = SFTPRemoteFileService(
            executableURL: fixtureExecutableURL,
            forceStopDelay: forceStopDelay,
            sshExecutableURL: fakeSSHExecutableURL,
            sessionTemporaryDirectory: directory,
            processEnvironment: environment,
            masterCapacity: masterCapacity
        )
        return SharedSSHFixture(
            directory: directory,
            logURL: logURL,
            pidURL: pidURL,
            readyURL: readyURL,
            service: service
        )
    }

    private typealias UploadFixture = (
        server: RemoteServer,
        logURL: URL,
        stateURL: URL
    )

    private func makeUploadFixture(kind: String) -> UploadFixture {
        let host = "RelayBarUpload\(kind)-\(UUID().uuidString)"
        return (
            makeFixtureServer(host: host),
            URL(fileURLWithPath: "/tmp/\(host).log"),
            URL(fileURLWithPath: "/tmp/\(host).state")
        )
    }

    private func removeUploadFixture(_ fixture: UploadFixture) {
        try? FileManager.default.removeItem(at: fixture.logURL)
        try? FileManager.default.removeItem(at: fixture.stateURL)
        try? FileManager.default.removeItem(
            atPath: fixture.stateURL.path + ".cleanup"
        )
        try? FileManager.default.removeItem(
            atPath: fixture.stateURL.path + ".collision"
        )
    }

    private func makeUploadFile(named name: String) throws -> URL {
        let directory = try makeTemporaryDirectory()
        let file = directory.appendingPathComponent(name)
        try Data("payload".utf8).write(to: file)
        return file
    }

    private func uploadCommands(for fixture: UploadFixture) throws -> [String] {
        try String(contentsOf: fixture.logURL, encoding: .utf8)
            .split(whereSeparator: \.isNewline)
            .map(String.init)
    }

    private func commandName(_ command: String) -> String {
        String(command.prefix(while: { !$0.isWhitespace }))
    }

    private func makeFixtureServer(host: String) -> RemoteServer {
        RemoteServer(
            id: UUID(),
            name: host,
            sshHost: host,
            additionalArguments: []
        )
    }

    private func makeFileEntry() -> RemoteFileEntry {
        RemoteFileEntry(
            name: "result.txt",
            path: "/srv/app/result.txt",
            kind: .file,
            size: 10,
            modificationText: "Jul 23 21:04"
        )
    }

    private func makeDeleteEntry(
        kind: RemoteFileEntry.Kind = .file
    ) -> RemoteFileEntry {
        RemoteFileEntry(
            name: "report[1].json",
            path: "/srv/app/report[1].json",
            kind: kind,
            size: 7,
            modificationText: "Aug 30 12:00"
        )
    }

    private func partialItems(in directory: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )) ?? []
        return items.filter { $0.lastPathComponent.hasPrefix(".relaybar-") }
    }

    private func privateSessionDirectories(in directory: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ).filter {
            $0.lastPathComponent.hasPrefix(
                SSHMaster.controlFolderPrefix
            )
        }
    }

    private var fixtureExecutableURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/fake-sftp.sh")
    }

    private var fakeSSHExecutableURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/fake-ssh.sh")
    }
}

private func makeTemporaryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("RelayBarTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true
    )
    return directory
}

private extension Array where Element == String {
    func containsSubsequence(_ subsequence: [String]) -> Bool {
        guard !subsequence.isEmpty, count >= subsequence.count else { return false }
        for start in 0...(count - subsequence.count) {
            if Array(self[start..<(start + subsequence.count)]) == subsequence {
                return true
            }
        }
        return false
    }
}

/// Holds a call open until the test lets it finish.
actor HeldCall {
    private var waiting: CheckedContinuation<Void, Never>?
    private var isOpen = false
    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiting = $0 }
    }
    func open() { isOpen = true; waiting?.resume(); waiting = nil }
}
