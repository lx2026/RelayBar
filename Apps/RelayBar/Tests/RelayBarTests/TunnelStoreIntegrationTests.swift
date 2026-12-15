import Foundation
import XCTest
@testable import RelayBar

@MainActor
final class TunnelStoreIntegrationTests: XCTestCase {
    func testConfiguredTunnelWhenLiveTestingIsEnabled() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard
            environment["RELAYBAR_LIVE_TEST"] == "1",
            let sshHost = environment["RELAYBAR_LIVE_SSH_HOST"],
            !sshHost.isEmpty
        else {
            throw XCTSkip(
                "Set RELAYBAR_LIVE_TEST=1 and RELAYBAR_LIVE_SSH_HOST to run the live test."
            )
        }

        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = TunnelStore(defaults: defaults)
        let tunnel = Tunnel(
            name: "Live local forward",
            localPort: 3000,
            destinationHost: "127.0.0.1",
            destinationPort: 3000,
            sshHost: sshHost
        )

        store.start(tunnel)
        defer { store.stop(tunnel) }

        var reachedRunningState = false
        var lastConnectionError: Error?

        for _ in 0..<60 {
            switch store.phase(for: tunnel) {
            case .running:
                reachedRunningState = true
                var request = URLRequest(
                    url: URL(string: "http://127.0.0.1:3000/")!
                )
                request.timeoutInterval = 1
                do {
                    let (data, response) = try await URLSession.shared.data(for: request)
                    XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
                    XCTAssertFalse(data.isEmpty)
                    return
                } catch {
                    lastConnectionError = error
                }
            case .failed(let message):
                XCTFail(message)
                return
            case .starting, .retrying, .stopped:
                break
            }
            try await Task.sleep(for: .milliseconds(250))
        }

        if reachedRunningState {
            XCTFail(
                "The forward ran but was unreachable: "
                    + (lastConnectionError?.localizedDescription ?? "unknown error")
            )
        } else {
            XCTFail("The forwarding profile did not reach the running state.")
        }
    }

    func testConfiguredLocalUnixSocketWhenFlexibleLiveTestingIsEnabled() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard
            environment["RELAYBAR_FLEXIBLE_LIVE_TEST"] == "1",
            let sshHost = environment["RELAYBAR_LIVE_SSH_HOST"],
            !sshHost.isEmpty
        else {
            throw XCTSkip(
                "Set RELAYBAR_FLEXIBLE_LIVE_TEST=1 and RELAYBAR_LIVE_SSH_HOST to run the flexible live test."
            )
        }

        let directory = URL(fileURLWithPath: "/tmp", isDirectory: true)
            .appendingPathComponent(
                "RelayBarLiveUnix-\(UUID().uuidString.prefix(8))",
                isDirectory: true
            )
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        let socketURL = directory.appendingPathComponent("listener.sock")
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = TunnelStore(defaults: defaults)
        let profile = Tunnel(
            name: "Live local Unix",
            sshHost: sshHost,
            rules: [
                ForwardingRule(
                    kind: .local,
                    listen: .unix(path: socketURL.path),
                    destination: .tcp(host: "127.0.0.1", port: 9)
                )
            ],
            streamLocalSettings: StreamLocalSettings(
                bindMask: 0o077,
                unlinkStaleSocket: true
            )
        )

        store.start(profile)
        let startupFinished = await waitUntil(seconds: 20) {
            switch store.phase(for: profile) {
            case .running, .failed:
                true
            case .stopped, .starting, .retrying:
                false
            }
        }
        guard startupFinished, store.phase(for: profile) == .running else {
            return XCTFail(
                "The local Unix profile did not run: \(store.phase(for: profile))"
            )
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: socketURL.path))
        let attributes = try FileManager.default.attributesOfItem(
            atPath: socketURL.path
        )
        XCTAssertEqual(
            (attributes[.posixPermissions] as? NSNumber)?.intValue,
            0o700
        )

        store.stop(profile)

        XCTAssertEqual(store.phase(for: profile), .stopped)
        XCTAssertFalse(FileManager.default.fileExists(atPath: socketURL.path))
    }

    func testMigratesLegacyCollectionTransactionallyToV2() throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let legacy = LegacyTunnel(
            id: UUID(),
            name: "Legacy",
            localPort: 8080,
            destinationHost: "localhost",
            destinationPort: 3000,
            sshHost: "server",
            bindAddress: nil,
            additionalArguments: ["-p", "2222"]
        )
        defaults.set(
            try JSONEncoder().encode([legacy]),
            forKey: "savedTunnels.v1"
        )

        let store = TunnelStore(defaults: defaults)

        XCTAssertEqual(store.tunnels.count, 1)
        XCTAssertEqual(store.tunnels[0].id, legacy.id)
        XCTAssertEqual(store.tunnels[0].rules[0].kind, .local)
        let v2Data = try XCTUnwrap(defaults.data(forKey: "savedTunnels.v2"))
        XCTAssertEqual(
            try JSONDecoder().decode([Tunnel].self, from: v2Data),
            store.tunnels
        )
        XCTAssertNotNil(defaults.data(forKey: "savedTunnels.v1"))
    }

    func testGroupMutationsNormalizeMergeAndPersistWithoutASeparateGroupStore() throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = TunnelStore(defaults: defaults)
        var dashboard = makeLocalProfile()
        dashboard.name = "Dashboard"
        dashboard.groupTag = "Work"
        var desktop = makeLocalProfile()
        desktop.name = "Desktop"
        desktop.groupTag = "  work  "
        var photos = makeLocalProfile()
        photos.name = "Photos"
        photos.groupTag = "Personal"
        var scratch = makeLocalProfile()
        scratch.name = "Scratch"

        store.add(dashboard)
        store.add(desktop)
        store.add(photos)
        store.add(scratch)

        XCTAssertEqual(
            store.tunnels.map(\.groupTag),
            ["Work", "Work", "Personal", nil]
        )
        XCTAssertEqual(store.groupNames, ["Personal", "Work"])

        store.move(scratch, toGroup: " work ")
        XCTAssertEqual(store.tunnels[3].groupTag, "Work")
        store.move(scratch, toGroup: nil)
        XCTAssertNil(store.tunnels[3].groupTag)

        store.renameGroup("Work", to: " personal ")

        XCTAssertEqual(store.groupNames, ["Personal"])
        XCTAssertEqual(
            store.tunnels.map(\.groupTag),
            ["Personal", "Personal", "Personal", nil]
        )

        store.ungroup("PERSONAL")

        XCTAssertTrue(store.tunnels.allSatisfy { $0.groupTag == nil })
        XCTAssertFalse(store.grouping.isGrouped)
        XCTAssertNil(defaults.object(forKey: "savedTunnelGroups"))
        let persisted = try JSONDecoder().decode(
            [Tunnel].self,
            from: try XCTUnwrap(defaults.data(forKey: "savedTunnels.v2"))
        )
        XCTAssertTrue(persisted.allSatisfy { $0.groupTag == nil })

        var invalid = makeLocalProfile()
        invalid.groupTag = String(repeating: "x", count: 33)
        store.add(invalid)
        XCTAssertEqual(store.tunnels.count, 4)
    }

    /// Task 009. `grouping` is cached so the list body does not rebuild sections
    /// on every phase publish. Every mutation path must invalidate it.
    func testGroupingCacheInvalidatesOnEveryMutationPath() throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = TunnelStore(defaults: defaults)

        XCTAssertFalse(store.grouping.isGrouped)

        var dashboard = makeLocalProfile()
        dashboard.name = "Dashboard"
        dashboard.groupTag = "Work"
        store.add(dashboard)
        XCTAssertEqual(store.grouping.groupNames, ["Work"])

        var renamedDashboard = store.tunnels[0]
        renamedDashboard.name = "Renamed"
        store.update(renamedDashboard)
        XCTAssertEqual(store.grouping.sections.first?.tunnels.first?.name, "Renamed")

        store.move(store.tunnels[0], toGroup: "Personal")
        XCTAssertEqual(store.grouping.groupNames, ["Personal"])

        store.renameGroup("Personal", to: "Home")
        XCTAssertEqual(store.grouping.groupNames, ["Home"])

        store.ungroup("Home")
        XCTAssertFalse(store.grouping.isGrouped)

        store.delete(store.tunnels[0])
        XCTAssertTrue(store.grouping.sections.allSatisfy { $0.tunnels.isEmpty })
    }

    func testMoveAndTagOnlyUpdatePreserveStartingRunningAndPendingBrowserWork() async throws {
        let fixture = try makeFakeSSHFixture()
        defer { fixture.cleanup() }
        var openedURLs: [URL] = []
        let store = makeFakeStore(
            fixture: fixture,
            browserOpener: { openedURLs.append($0) }
        )
        let profile = makeLocalProfile()
        store.add(profile)

        store.openInBrowser(profile)
        XCTAssertEqual(store.phase(for: profile), .starting)
        store.move(profile, toGroup: "Work")
        XCTAssertEqual(store.phase(for: profile), .starting)

        let opened = await waitUntil(seconds: 4) { !openedURLs.isEmpty }
        XCTAssertTrue(opened)
        XCTAssertEqual(store.phase(for: profile), .running)
        let invocationCount = parsedInvocations(
            try String(contentsOf: fixture.logURL)
        ).count

        store.renameGroup("Work", to: "Client")
        XCTAssertEqual(store.phase(for: profile), .running)
        XCTAssertEqual(store.tunnels[0].groupTag, "Client")

        var edited = store.tunnels[0]
        edited.groupTag = "Operations"
        store.update(edited)
        XCTAssertEqual(store.phase(for: profile), .running)
        XCTAssertEqual(store.tunnels[0].groupTag, "Operations")

        store.ungroup("Operations")
        XCTAssertEqual(store.phase(for: profile), .running)
        XCTAssertNil(store.tunnels[0].groupTag)
        XCTAssertEqual(
            parsedInvocations(try String(contentsOf: fixture.logURL)).count,
            invocationCount
        )
        XCTAssertEqual(openedURLs, [try XCTUnwrap(profile.unambiguousBrowserURL)])
        store.stop(profile)
    }

    func testGroupMovesPreserveStoppedFailedAndRetryingPhases() async throws {
        let (stoppedDefaults, stoppedSuite) = makeIsolatedDefaults()
        defer { stoppedDefaults.removePersistentDomain(forName: stoppedSuite) }
        let stoppedStore = TunnelStore(defaults: stoppedDefaults)
        let stopped = makeLocalProfile()
        stoppedStore.add(stopped)
        stoppedStore.move(stopped, toGroup: "Work")
        XCTAssertEqual(stoppedStore.phase(for: stopped), .stopped)

        let failed = Tunnel(
            name: "Invalid",
            localPort: 43_211,
            destinationHost: "localhost",
            destinationPort: 80,
            sshHost: "-blocked"
        )
        stoppedStore.add(failed)
        stoppedStore.start(failed)
        let failedPhase = stoppedStore.phase(for: failed)
        guard case .failed = failedPhase else {
            return XCTFail("Expected an invalid profile to fail.")
        }
        stoppedStore.move(failed, toGroup: "Work")
        XCTAssertEqual(stoppedStore.phase(for: failed), failedPhase)

        let (retryDefaults, retrySuite) = makeIsolatedDefaults()
        defer { retryDefaults.removePersistentDomain(forName: retrySuite) }
        let retryStore = TunnelStore(
            defaults: retryDefaults,
            sshExecutableURL: URL(fileURLWithPath: "/usr/bin/false"),
            retryDelayProvider: { _ in 1 }
        )
        let retrying = makeLocalProfile()
        retryStore.add(retrying)
        retryStore.start(retrying)
        let enteredRetry = await waitUntil(seconds: 4) {
            if case .retrying = retryStore.phase(for: retrying) { return true }
            return false
        }
        XCTAssertTrue(enteredRetry)
        let retryingPhase = retryStore.phase(for: retrying)
        retryStore.move(retrying, toGroup: "Operations")
        XCTAssertEqual(retryStore.phase(for: retrying), retryingPhase)
        retryStore.stop(retrying)
    }

    /// Task 024. Start All targets only inactive members of the canonical
    /// group, marks unsafe members failed without blocking safe peers, and
    /// never relaunches an active member.
    func testStartAllStartsInactiveMembersOnceAndSkipsPeersOutsideTheGroup() async throws {
        let fixture = try makeFakeSSHFixture()
        defer { fixture.cleanup() }
        let store = makeFakeStore(fixture: fixture)
        let running = makeGroupedProfile(name: "Running", port: 43_220, group: "Work")
        let stopped = makeGroupedProfile(name: "Stopped", port: 43_221, group: "Work")
        let unsafe = makeGroupedProfile(
            name: "Unsafe",
            port: 43_222,
            group: "Work",
            sshHost: "-blocked"
        )
        let otherGroup = makeGroupedProfile(name: "Other", port: 43_223, group: "Personal")
        let ungrouped = makeGroupedProfile(name: "Ungrouped", port: 43_224, group: nil)
        for profile in [running, stopped, unsafe, otherGroup, ungrouped] {
            store.add(profile)
        }
        store.start(running)
        let firstMemberRunning = await waitUntil(seconds: 4) {
            store.phase(for: running) == .running
        }
        XCTAssertTrue(firstMemberRunning)
        defer { store.stopAll() }

        store.startGroup("work")

        let stoppedMemberStarted = await waitUntil(seconds: 4) {
            store.phase(for: stopped) == .running
        }
        XCTAssertTrue(stoppedMemberStarted)
        XCTAssertEqual(store.phase(for: running), .running)
        guard case .failed = store.phase(for: unsafe) else {
            return XCTFail("Expected the unsafe member to fail visibly.")
        }
        XCTAssertEqual(store.phase(for: otherGroup), .stopped)
        XCTAssertEqual(store.phase(for: ungrouped), .stopped)
        let mastersAfterFirstBatch = masterInvocationCount(
            try String(contentsOf: fixture.logURL)
        )
        XCTAssertEqual(mastersAfterFirstBatch, 2)

        // A repeated batch start must not relaunch active members; the failed
        // unsafe member fails again before any process is spawned.
        store.startGroup("Work")
        try await Task.sleep(for: .milliseconds(100))

        XCTAssertEqual(
            masterInvocationCount(try String(contentsOf: fixture.logURL)),
            2
        )
    }

    /// Task 024. Stop All cancels only lifecycle-active members, so stopped
    /// peers stay stopped and a failed member keeps its visible message.
    func testStopAllStopsActiveMembersAndPreservesStoppedAndFailedPeers() async throws {
        let retryingSpec = "43231:127.0.0.1:80"
        let fixture = try makeFakeSSHFixture(
            overrides: ["RELAYBAR_FAKE_SSH_FAIL_SPEC": retryingSpec]
        )
        defer { fixture.cleanup() }
        let store = makeFakeStore(
            fixture: fixture,
            maxRetryAttempts: 5,
            retryDelay: 60
        )
        let running = makeGroupedProfile(name: "Running", port: 43_230, group: "Work")
        let retrying = makeGroupedProfile(name: "Retrying", port: 43_231, group: "Work")
        let failed = makeGroupedProfile(
            name: "Failed",
            port: 43_232,
            group: "Work",
            sshHost: "-blocked"
        )
        let stopped = makeGroupedProfile(name: "Stopped", port: 43_233, group: "Work")
        let outside = makeGroupedProfile(name: "Outside", port: 43_234, group: nil)
        for profile in [running, retrying, failed, stopped, outside] {
            store.add(profile)
        }
        store.start(running)
        store.start(retrying)
        store.start(outside)
        store.start(failed)
        let failedPhase = store.phase(for: failed)
        guard case .failed = failedPhase else {
            return XCTFail("Expected the invalid member to fail immediately.")
        }
        let activeMembersSettled = await waitUntil(seconds: 4) {
            var isRetrying = false
            if case .retrying = store.phase(for: retrying) { isRetrying = true }
            return isRetrying
                && store.phase(for: running) == .running
                && store.phase(for: outside) == .running
        }
        XCTAssertTrue(activeMembersSettled)
        defer { store.stopAll() }

        store.stopGroup("Work")

        XCTAssertEqual(store.phase(for: running), .stopped)
        XCTAssertEqual(store.phase(for: retrying), .stopped)
        XCTAssertEqual(store.phase(for: failed), failedPhase)
        XCTAssertEqual(store.phase(for: stopped), .stopped)
        XCTAssertEqual(store.phase(for: outside), .running)
        XCTAssertEqual(store.runningCount, 1)
    }

    /// Task 024. Restart All replaces each member active at invocation with
    /// one fresh launch and does not start members that were stopped.
    func testRestartAllRelaunchesActiveMembersAndSkipsStoppedOnes() async throws {
        let fixture = try makeFakeSSHFixture()
        defer { fixture.cleanup() }
        let store = makeFakeStore(fixture: fixture)
        let active = makeGroupedProfile(name: "Active", port: 43_240, group: "Work")
        let stopped = makeGroupedProfile(name: "Stopped", port: 43_241, group: "Work")
        let outside = makeGroupedProfile(name: "Outside", port: 43_242, group: "Personal")
        for profile in [active, stopped, outside] {
            store.add(profile)
        }
        // Started one at a time: concurrent launches interleave their blocks
        // in the shared fake-ssh log and the invocation count becomes lossy.
        store.start(active)
        let firstRunning = await waitUntil(seconds: 4) {
            store.phase(for: active) == .running
        }
        XCTAssertTrue(firstRunning)
        store.start(outside)
        let secondRunning = await waitUntil(seconds: 4) {
            store.phase(for: outside) == .running
        }
        XCTAssertTrue(secondRunning)
        defer { store.stopAll() }

        store.restartGroup("Work")

        let restarted = await waitUntil(seconds: 4) {
            store.phase(for: active) == .running
        }
        XCTAssertTrue(restarted)
        XCTAssertEqual(store.phase(for: stopped), .stopped)
        XCTAssertEqual(store.phase(for: outside), .running)
        // One extra master launch for the restarted member only.
        XCTAssertEqual(
            masterInvocationCount(try String(contentsOf: fixture.logURL)),
            3
        )
    }

    /// Task 024. Batch actions resolve members by canonical group identity,
    /// so stored tags and requests that differ only by case or harmless
    /// whitespace address one group.
    func testGroupLifecycleActionsMatchCanonicalGroupIdentity() async throws {
        let fixture = try makeFakeSSHFixture()
        defer { fixture.cleanup() }
        // Seeded through storage because interactive tagging normalizes new
        // tags to the existing spelling; decoded data may legitimately keep
        // members of one canonical group under differing case.
        let first = makeGroupedProfile(name: "First", port: 43_250, group: "Work")
        let second = makeGroupedProfile(name: "Second", port: 43_251, group: "wORK")
        let outside = makeGroupedProfile(name: "Outside", port: 43_252, group: "Personal")
        fixture.defaults.set(
            try JSONEncoder().encode([first, second, outside]),
            forKey: "savedTunnels.v2"
        )
        let store = makeFakeStore(fixture: fixture)
        XCTAssertEqual(store.tunnels.map(\.groupTag), ["Work", "wORK", "Personal"])
        defer { store.stopAll() }

        store.startGroup("  work ")

        let bothStarted = await waitUntil(seconds: 4) {
            store.phase(for: first) == .running
                && store.phase(for: second) == .running
        }
        XCTAssertTrue(bothStarted)
        XCTAssertEqual(store.phase(for: outside), .stopped)

        store.stopGroup("WORK")

        XCTAssertEqual(store.phase(for: first), .stopped)
        XCTAssertEqual(store.phase(for: second), .stopped)
        XCTAssertEqual(store.runningCount, 0)
    }

    /// Task 024. Membership is snapshotted when an action begins, so a member
    /// moved to another group beforehand is no longer targeted.
    func testGroupActionsResolveMembershipAtInvocation() async throws {
        let fixture = try makeFakeSSHFixture()
        defer { fixture.cleanup() }
        let store = makeFakeStore(fixture: fixture)
        let moved = makeGroupedProfile(name: "Moved", port: 43_260, group: "Work")
        let remaining = makeGroupedProfile(name: "Remaining", port: 43_261, group: "Work")
        store.add(moved)
        store.add(remaining)
        store.start(moved)
        store.start(remaining)
        let bothRunning = await waitUntil(seconds: 4) {
            store.phase(for: moved) == .running
                && store.phase(for: remaining) == .running
        }
        XCTAssertTrue(bothRunning)
        defer { store.stopAll() }

        store.move(moved, toGroup: "Personal")
        store.stopGroup("Work")

        XCTAssertEqual(store.phase(for: remaining), .stopped)
        XCTAssertEqual(store.phase(for: moved), .running)

        store.stopGroup("Personal")

        XCTAssertEqual(store.phase(for: moved), .stopped)
    }

    /// Task 024. One member failing its forwarding rules must not prevent an
    /// eligible peer from reaching Running in the same batch.
    func testStartAllKeepsIndependentOutcomesWhenOneMemberFailsItsRules() async throws {
        let failingSpec = "43271:127.0.0.1:80"
        let fixture = try makeFakeSSHFixture(
            overrides: ["RELAYBAR_FAKE_SSH_FAIL_SPEC": failingSpec]
        )
        defer { fixture.cleanup() }
        let store = makeFakeStore(
            fixture: fixture,
            maxRetryAttempts: 0
        )
        let healthy = makeGroupedProfile(name: "Healthy", port: 43_270, group: "Work")
        let failing = makeGroupedProfile(name: "Failing", port: 43_271, group: "Work")
        store.add(healthy)
        store.add(failing)
        defer { store.stopAll() }

        store.startGroup("Work")

        let outcomesSettled = await waitUntil(seconds: 4) {
            var didFail = false
            if case .failed = store.phase(for: failing) { didFail = true }
            return didFail && store.phase(for: healthy) == .running
        }
        XCTAssertTrue(outcomesSettled)
        guard case .failed(let message) = store.phase(for: failing) else {
            return XCTFail("Expected the failing member to surface its error.")
        }
        XCTAssertTrue(message.contains("fake forwarding failure"), message)
    }

    func testTagMutationKeepsAutomaticRuntimePortAndConnectionEditStillStops() async throws {
        let fixture = try makeFakeSSHFixture()
        defer { fixture.cleanup() }
        let store = makeFakeStore(fixture: fixture)
        let rule = ForwardingRule(
            kind: .remote,
            listen: .tcp(bindAddress: "localhost", port: 0),
            destination: .tcp(host: "localhost", port: 3_000)
        )
        let profile = Tunnel(
            name: "Automatic",
            sshHost: "server",
            rules: [rule]
        )
        store.add(profile)
        store.start(profile)
        let reachedRunning = await waitUntil(seconds: 4) {
            store.phase(for: profile) == .running
        }
        XCTAssertTrue(reachedRunning)
        let allocatedPorts = store.runtimePorts(for: profile)

        store.move(profile, toGroup: "Work")

        XCTAssertEqual(store.phase(for: profile), .running)
        XCTAssertEqual(store.runtimePorts(for: profile), allocatedPorts)

        var connectionEdit = store.tunnels[0]
        connectionEdit.sshHost = "replacement-server"
        store.update(connectionEdit)

        XCTAssertEqual(store.phase(for: profile), .stopped)
        XCTAssertTrue(store.runtimePorts(for: profile).isEmpty)
    }

    func testInstallsMixedRulesSeparatelyAndMapsAutomaticPorts() async throws {
        let fixture = try makeFakeSSHFixture()
        defer { fixture.cleanup() }
        let store = makeFakeStore(fixture: fixture)
        let firstAutomatic = ForwardingRule(
            kind: .remote,
            listen: .tcp(bindAddress: "localhost", port: 0),
            destination: .tcp(host: "localhost", port: 3000)
        )
        let secondAutomatic = ForwardingRule(
            kind: .remoteDynamic,
            listen: .tcp(bindAddress: "localhost", port: 0)
        )
        let profile = Tunnel(
            name: "Mixed",
            sshHost: "server",
            rules: [
                .localTCP(
                    bindAddress: "localhost",
                    port: 8080,
                    destinationHost: "web",
                    destinationPort: 80
                ),
                ForwardingRule(
                    kind: .localDynamic,
                    listen: .tcp(bindAddress: "localhost", port: 1080)
                ),
                firstAutomatic,
                secondAutomatic
            ],
            reverseSOCKSPolicy: .allow(["example.com:443"])
        )

        store.start(profile)
        defer { store.stop(profile) }
        let reachedRunning = await waitUntil(seconds: 4) {
            store.phase(for: profile) == .running
        }
        XCTAssertTrue(reachedRunning)

        XCTAssertEqual(
            store.runtimePorts(for: profile),
            [firstAutomatic.id: 47_000, secondAutomatic.id: 47_001]
        )

        let log = try String(contentsOf: fixture.logURL)
        let invocations = parsedInvocations(log)
        XCTAssertEqual(invocations.count, 5)
        XCTAssertTrue(invocations[0].contains("-M"))
        XCTAssertTrue(invocations[0].contains("ClearAllForwardings=yes"))
        XCTAssertTrue(
            invocations[0].contains(
                "PermitRemoteOpen=example.com:443"
            )
        )
        XCTAssertFalse(invocations[0].contains("-L"))
        XCTAssertTrue(invocations.contains { invocation in
            invocation.contains("-L")
                && invocation.contains("localhost:8080:web:80")
        })
        XCTAssertTrue(invocations.contains { invocation in
            invocation.contains("-D") && invocation.contains("localhost:1080")
        })
        XCTAssertTrue(invocations.contains { invocation in
            invocation.contains("-R")
                && invocation.contains("localhost:0:localhost:3000")
        })
        XCTAssertTrue(invocations.contains { invocation in
            invocation.contains("-R") && invocation.contains("localhost:0")
        })
        for helper in invocations.dropFirst() {
            XCTAssertTrue(helper.starts(with: ["-F", "none"]))
        }
    }

    /// The master requests the host fingerprint for a loopback forward. Its control socket sits in a fresh folder only
    /// this user can open, made as the remote-file session makes its own and removed when the tunnel stops (Task 115).
    func testMasterKeepsItsOptionsAndItsControlFolderIsFreshAndPrivate() async throws {
        let fixture = try makeFakeSSHFixture()
        defer { fixture.cleanup() }
        let store = makeFakeStore(fixture: fixture)
        let profile = Tunnel(
            name: "Options",
            sshHost: "server",
            additionalArguments: ["-p", "2200"],
            rules: [.localTCP(bindAddress: "localhost", port: 8080, destinationHost: "web", destinationPort: 80),
                    ForwardingRule(kind: .remoteDynamic, listen: .tcp(bindAddress: "localhost", port: 0))],
            reverseSOCKSPolicy: .allow(["example.com:443"])
        )
        store.start(profile)
        let reachedRunning = await waitUntil(seconds: 4) { store.phase(for: profile) == .running }
        XCTAssertTrue(reachedRunning)
        let master = try XCTUnwrap(parsedInvocations(try String(contentsOf: fixture.logURL)).first)
        let socket = try XCTUnwrap(master.firstIndex(of: "-S").map { master[$0 + 1] })
        XCTAssertEqual(master, [
            "-N", "-T", "-M", "-S", socket,
            "-o", "ControlPersist=no",
            "-o", "ClearAllForwardings=yes",
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=10",
            "-o", "ExitOnForwardFailure=yes",
            "-o", "ServerAliveInterval=30",
            "-o", "ServerAliveCountMax=3",
            "-o", "StreamLocalBindMask=\(profile.streamLocalSettings.bindMaskArgument)",
            "-o", "StreamLocalBindUnlink=no",
            "-o", "LogVerbose=sshconnect.c:verify_host_key():*",
            "-o", "PermitRemoteOpen=example.com:443",
            "-p", "2200",
            "server",
        ])
        let folder = URL(fileURLWithPath: socket).deletingLastPathComponent()
        XCTAssertTrue(folder.lastPathComponent.hasPrefix(SSHMaster.controlFolderPrefix), folder.lastPathComponent)
        XCTAssertEqual(URL(fileURLWithPath: socket).lastPathComponent, SSHMaster.controlSocketName)
        let attributes = try FileManager.default.attributesOfItem(atPath: folder.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o700)
        XCTAssertEqual((attributes[.ownerAccountID] as? NSNumber)?.uint32Value, getuid())
        XCTAssertEqual(attributes[.type] as? FileAttributeType, .typeDirectory)
        store.stop(profile)
        let removed = await waitUntil(seconds: 4) { !FileManager.default.fileExists(atPath: folder.path) }
        XCTAssertTrue(removed, "The folder goes when the tunnel stops")
    }

    func testRuleFailureRollsBackProfileAndStopsAfterConfiguredRetries() async throws {
        let fixture = try makeFakeSSHFixture(
            overrides: ["RELAYBAR_FAKE_SSH_FAIL_SPEC": "localhost:1080"]
        )
        defer { fixture.cleanup() }
        let store = makeFakeStore(
            fixture: fixture,
            maxRetryAttempts: 0
        )
        let profile = Tunnel(
            name: "Failure",
            sshHost: "server",
            rules: [
                .localTCP(
                    bindAddress: "localhost",
                    port: 8080,
                    destinationHost: "web",
                    destinationPort: 80
                ),
                ForwardingRule(
                    kind: .localDynamic,
                    listen: .tcp(bindAddress: "localhost", port: 1080)
                )
            ]
        )

        store.start(profile)

        let reachedFailure = await waitUntil(seconds: 4) {
            if case .failed = store.phase(for: profile) { return true }
            return false
        }
        XCTAssertTrue(reachedFailure)
        guard case .failed(let message) = store.phase(for: profile) else {
            return XCTFail("Expected a failed profile.")
        }
        XCTAssertTrue(message.contains("fake forwarding failure"))
        XCTAssertTrue(store.runtimePorts(for: profile).isEmpty)
        XCTAssertEqual(store.runningCount, 0)
    }

    func testHungControlOperationTimesOutAndRollsBackProfile() async throws {
        let fixture = try makeFakeSSHFixture(
            overrides: ["RELAYBAR_FAKE_SSH_DELAY_SPEC": "localhost:1080"]
        )
        defer { fixture.cleanup() }
        let store = makeFakeStore(
            fixture: fixture,
            maxRetryAttempts: 0,
            controlOperationTimeout: 0.1
        )
        let profile = Tunnel(
            name: "Hung helper",
            sshHost: "server",
            rules: [
                ForwardingRule(
                    kind: .localDynamic,
                    listen: .tcp(bindAddress: "localhost", port: 1080)
                )
            ]
        )

        store.start(profile)

        let reachedFailure = await waitUntil(seconds: 4) {
            if case .failed = store.phase(for: profile) { return true }
            return false
        }
        XCTAssertTrue(reachedFailure)
        guard case .failed(let message) = store.phase(for: profile) else {
            return XCTFail("Expected a failed profile.")
        }
        XCTAssertTrue(message.contains("timed out"))
        XCTAssertEqual(store.runningCount, 0)
    }

    func testAutomaticPortsClearOnStopAndChangeAfterRestart() async throws {
        let fixture = try makeFakeSSHFixture()
        defer { fixture.cleanup() }
        let store = makeFakeStore(fixture: fixture)
        let rule = ForwardingRule(
            kind: .remote,
            listen: .tcp(bindAddress: "localhost", port: 0),
            destination: .tcp(host: "localhost", port: 3000)
        )
        let profile = Tunnel(name: "Automatic", sshHost: "server", rules: [rule])

        store.start(profile)
        let firstStartRunning = await waitUntil(seconds: 4) {
            store.phase(for: profile) == .running
        }
        XCTAssertTrue(firstStartRunning)
        XCTAssertEqual(store.runtimePorts(for: profile)[rule.id], 47_000)

        store.stop(profile)
        XCTAssertTrue(store.runtimePorts(for: profile).isEmpty)
        XCTAssertEqual(store.phase(for: profile), .stopped)

        store.start(profile)
        defer { store.stop(profile) }
        let secondStartRunning = await waitUntil(seconds: 4) {
            store.phase(for: profile) == .running
        }
        XCTAssertTrue(secondStartRunning)
        XCTAssertEqual(store.runtimePorts(for: profile)[rule.id], 47_001)
    }

    /// Task 007. The stopped launch's control operation outlives `stop`, because
    /// the fixture ignores SIGTERM. Control state is scoped to the launch that
    /// owns it, so the replacement launch must not see a conflict.
    func testRestartIsNotBlockedByAStoppedLaunchesControlOperation() async throws {
        let rule = ForwardingRule(
            kind: .local,
            listen: .tcp(bindAddress: "localhost", port: 4_501),
            destination: .tcp(host: "localhost", port: 3_000)
        )
        let fixture = try makeFakeSSHFixture(
            overrides: ["RELAYBAR_FAKE_SSH_IGNORE_TERM_SPEC": rule.specification]
        )
        defer { fixture.cleanup() }
        let store = makeFakeStore(fixture: fixture)
        let profile = Tunnel(name: "Restart", sshHost: "server", rules: [rule])

        store.start(profile)
        let controlOperationStarted = await waitUntil(seconds: 4) {
            let log = (try? String(contentsOf: fixture.logURL, encoding: .utf8)) ?? ""
            return log.contains("ARG:forward")
        }
        XCTAssertTrue(controlOperationStarted)

        // Still in flight: stop and restart before it can be reaped.
        store.stop(profile)
        XCTAssertEqual(store.phase(for: profile), .stopped)
        XCTAssertEqual(store.terminatingSSHProcessCount, 2)
        store.start(profile)
        defer { store.stop(profile) }

        let restarted = await waitUntil(seconds: 8) {
            store.phase(for: profile) == .running
        }
        if case .failed(let message) = store.phase(for: profile) {
            XCTFail("Restart failed: \(message)")
        }
        XCTAssertTrue(restarted)
    }

    func testRefusesToReplaceExistingLocalSocketPath() throws {
        let fixture = try makeFakeSSHFixture()
        defer { fixture.cleanup() }
        let socketPath = "/tmp/RelayBarTest-\(UUID().uuidString.prefix(8)).sock"
        defer { try? FileManager.default.removeItem(atPath: socketPath) }
        try Data("not a socket".utf8).write(
            to: URL(fileURLWithPath: socketPath)
        )
        let store = makeFakeStore(fixture: fixture)
        let profile = Tunnel(
            name: "Socket",
            sshHost: "server",
            rules: [
                ForwardingRule(
                    kind: .local,
                    listen: .unix(path: socketPath),
                    destination: .tcp(host: "localhost", port: 3000)
                )
            ],
            streamLocalSettings: StreamLocalSettings(
                bindMask: 0o077,
                unlinkStaleSocket: true
            )
        )

        store.start(profile)

        guard case .failed(let message) = store.phase(for: profile) else {
            return XCTFail("Expected preflight failure.")
        }
        XCTAssertTrue(message.contains("will not replace"))
        XCTAssertEqual(
            try String(contentsOfFile: socketPath),
            "not a socket"
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.logURL.path))
    }

    func testUnexpectedExitRetriesUntilLimit() async throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = TunnelStore(
            defaults: defaults,
            sshExecutableURL: URL(fileURLWithPath: "/usr/bin/false"),
            maxRetryAttempts: 2,
            retryDelayProvider: { _ in 0.01 }
        )
        let tunnel = makeLocalProfile()
        store.add(tunnel)

        store.start(tunnel)

        let retriesExhausted = await waitUntil(seconds: 4) {
            if case .failed = store.phase(for: tunnel) { return true }
            return false
        }
        XCTAssertTrue(retriesExhausted)
        guard case .failed(let message) = store.phase(for: tunnel) else {
            return XCTFail("Expected retries to exhaust.")
        }
        XCTAssertTrue(message.contains("Automatic retry stopped after 2 attempts."))
        XCTAssertEqual(store.runningCount, 0)
    }

    func testRetryLimitPersistsIncludingZeroAndClampsInvalidValues() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = TunnelStore(defaults: defaults)
        XCTAssertEqual(store.maxRetryAttempts, 10)

        for (input, expected) in [(3, 3), (0, 0), (Int.min, 0), (Int.max, 100)] {
            store.setMaxRetryAttempts(input)
            XCTAssertEqual(store.maxRetryAttempts, expected)
            XCTAssertEqual(TunnelStore(defaults: defaults).maxRetryAttempts, expected)
        }
        defaults.set(-5, forKey: "sshRetryLimit.v1")
        XCTAssertEqual(TunnelStore(defaults: defaults).maxRetryAttempts, 0)
        defaults.set(101, forKey: "sshRetryLimit.v1")
        XCTAssertEqual(TunnelStore(defaults: defaults).maxRetryAttempts, 100)
    }

    func testSavedRetryLimitControlsExactMasterLaunchCount() async throws {
        for limit in [0, 1, 3] {
            let fixture = try makeFakeSSHFixture(
                overrides: ["RELAYBAR_FAKE_SSH_FAIL_MASTER": "1"]
            )
            defer { fixture.cleanup() }
            TunnelStore(defaults: fixture.defaults).setMaxRetryAttempts(limit)
            var scheduledAttempts: [Int] = []
            let store = TunnelStore(
                defaults: fixture.defaults,
                sshExecutableURL: fakeSSHURL,
                retryDelayProvider: { attempt in
                    scheduledAttempts.append(attempt)
                    return 0.01
                },
                processEnvironment: fixture.environment
            )
            let tunnel = makeLocalProfile()
            store.start(tunnel)
            defer { store.stop(tunnel) }
            let exhausted = await waitUntil(seconds: 4) {
                if case .failed = store.phase(for: tunnel) { return true }
                return false
            }
            XCTAssertTrue(exhausted)
            XCTAssertEqual(masterInvocationCount(try String(contentsOf: fixture.logURL)), limit + 1)
            XCTAssertEqual(scheduledAttempts, limit == 0 ? [] : Array(1...limit))
            XCTAssertEqual(store.runningCount, 0)
            if limit == 0 {
                guard case .failed(let message) = store.phase(for: tunnel) else {
                    return XCTFail("Expected an explicit disabled-retry failure.")
                }
                XCTAssertTrue(message.contains("Automatic retries are disabled."))
            }
        }
    }

    func testDisablingPendingRetryCancelsTimerAndRequiresManualStart() async throws {
        let fixture = try makeFakeSSHFixture(
            overrides: ["RELAYBAR_FAKE_SSH_FAIL_MASTER": "1"]
        )
        defer { fixture.cleanup() }
        let store = makeFakeStore(fixture: fixture, retryDelay: 0.2)
        let tunnel = makeLocalProfile()
        store.start(tunnel)
        defer { store.stop(tunnel) }
        let waiting = await waitUntil(seconds: 4) {
            if case .retrying = store.phase(for: tunnel) { return true }
            return false
        }
        XCTAssertTrue(waiting)
        store.setMaxRetryAttempts(0)
        guard case .failed(let message) = store.phase(for: tunnel) else {
            return XCTFail("Disabling retries must end a pending wait immediately.")
        }
        XCTAssertTrue(message.contains("Automatic retries are disabled."))
        store.setMaxRetryAttempts(2)
        // Wait beyond the cancelled timer to prove that it cannot launch SSH.
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertEqual(masterInvocationCount(try String(contentsOf: fixture.logURL)), 1)
        XCTAssertEqual(store.runningCount, 0)

        store.start(tunnel)
        let waitingAgain = await waitUntil(seconds: 4) {
            if case .retrying(let attempt, let maxAttempts, _, _) = store.phase(for: tunnel) {
                return attempt == 1 && maxAttempts == 2
            }
            return false
        }
        XCTAssertTrue(waitingAgain)
        XCTAssertEqual(masterInvocationCount(try String(contentsOf: fixture.logURL)), 2)
    }

    func testChangingLimitPreservesPendingDelayAndCancelsExcessAttempts() async throws {
        let fixture = try makeFakeSSHFixture(
            overrides: ["RELAYBAR_FAKE_SSH_FAIL_MASTER": "1"]
        )
        defer { fixture.cleanup() }
        var scheduledAttempts: [Int] = []
        let store = TunnelStore(
            defaults: fixture.defaults,
            sshExecutableURL: fakeSSHURL,
            maxRetryAttempts: 3,
            retryDelayProvider: { attempt in
                scheduledAttempts.append(attempt)
                return attempt == 1 ? 0.2 : 0.4
            },
            processEnvironment: fixture.environment
        )
        let tunnel = makeLocalProfile()
        store.start(tunnel)
        defer { store.stop(tunnel) }
        let waiting = await waitUntil(seconds: 4) {
            if case .retrying = store.phase(for: tunnel) { return true }
            return false
        }
        XCTAssertTrue(waiting)
        for limit in [2, 4] {
            store.setMaxRetryAttempts(limit)
            guard case .retrying(let attempt, let maximum, let delay, _) = store.phase(for: tunnel) else {
                return XCTFail("An allowed pending attempt should remain scheduled.")
            }
            XCTAssertEqual(attempt, 1)
            XCTAssertEqual(maximum, limit)
            XCTAssertEqual(delay, 0.2)
            XCTAssertEqual(scheduledAttempts, [1])
        }
        let secondWait = await waitUntil(seconds: 4) {
            if case .retrying(let attempt, _, _, _) = store.phase(for: tunnel) { return attempt == 2 }
            return false
        }
        XCTAssertTrue(secondWait)
        store.setMaxRetryAttempts(1)
        guard case .failed(let message) = store.phase(for: tunnel) else {
            return XCTFail("Lowering below the pending attempt should cancel it.")
        }
        XCTAssertTrue(message.contains("stopped after 1 attempt."))
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(masterInvocationCount(try String(contentsOf: fixture.logURL)), 2)
    }

    func testBriefReconnectsExhaustBudgetAndManualStartResetsIt() async throws {
        let fixture = try makeFakeSSHFixture()
        defer { fixture.cleanup() }
        var uptime: TimeInterval = 0
        var scheduledAttempts: [Int] = []
        let store = TunnelStore(
            defaults: fixture.defaults,
            sshExecutableURL: fakeSSHURL,
            maxRetryAttempts: 2,
            retryDelayProvider: { attempt in scheduledAttempts.append(attempt); return 0.01 },
            monotonicNow: { uptime },
            processEnvironment: fixture.environment
        )
        let tunnel = makeLocalProfile()
        store.start(tunnel)
        defer { store.stop(tunnel) }

        for expectedLaunches in 1...3 {
            let connected = await waitUntil(seconds: 4) {
                store.phase(for: tunnel) == .running
                    && self.masterInvocationCount((try? String(contentsOf: fixture.logURL)) ?? "") == expectedLaunches
            }
            XCTAssertTrue(connected)
            uptime += 59
            try terminateFakeMaster(fixture)
        }
        let exhausted = await waitUntil(seconds: 4) {
            if case .failed = store.phase(for: tunnel) { return true }
            return false
        }
        XCTAssertTrue(exhausted)
        XCTAssertEqual(scheduledAttempts, [1, 2])
        XCTAssertEqual(masterInvocationCount(try String(contentsOf: fixture.logURL)), 3)

        store.start(tunnel)
        let restarted = await waitUntil(seconds: 4) { store.phase(for: tunnel) == .running }
        XCTAssertTrue(restarted)
        try terminateFakeMaster(fixture)
        let retriedAgain = await waitUntil(seconds: 4) { scheduledAttempts.count == 3 }
        XCTAssertTrue(retriedAgain)
        XCTAssertEqual(scheduledAttempts, [1, 2, 1])
    }

    func testStableConnectionResetsBackoffAndZeroDoesNotStopRunningMaster() async throws {
        let fixture = try makeFakeSSHFixture()
        defer { fixture.cleanup() }
        var uptime: TimeInterval = 0
        var scheduledAttempts: [Int] = []
        let store = TunnelStore(
            defaults: fixture.defaults,
            sshExecutableURL: fakeSSHURL,
            maxRetryAttempts: 1,
            retryDelayProvider: { attempt in scheduledAttempts.append(attempt); return 0.01 },
            monotonicNow: { uptime },
            processEnvironment: fixture.environment
        )
        let tunnel = makeLocalProfile()
        store.start(tunnel)
        defer { store.stop(tunnel) }
        for expectedLaunches in 1...2 {
            let connected = await waitUntil(seconds: 4) {
                store.phase(for: tunnel) == .running
                    && self.masterInvocationCount((try? String(contentsOf: fixture.logURL)) ?? "") == expectedLaunches
            }
            XCTAssertTrue(connected)
            uptime += expectedLaunches == 1 ? 1 : 60
            try terminateFakeMaster(fixture)
        }
        let recovered = await waitUntil(seconds: 4) {
            store.phase(for: tunnel) == .running && scheduledAttempts.count == 2
        }
        XCTAssertTrue(recovered)
        XCTAssertEqual(scheduledAttempts, [1, 1])
        store.setMaxRetryAttempts(0)
        XCTAssertEqual(store.phase(for: tunnel), .running)
        try terminateFakeMaster(fixture)
        let exhausted = await waitUntil(seconds: 4) {
            if case .failed = store.phase(for: tunnel) { return true }
            return false
        }
        XCTAssertTrue(exhausted)
        XCTAssertEqual(masterInvocationCount(try String(contentsOf: fixture.logURL)), 3)
    }

    func testManualStopCancelsPendingRetry() async throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = TunnelStore(
            defaults: defaults,
            sshExecutableURL: URL(fileURLWithPath: "/usr/bin/false"),
            retryDelayProvider: { _ in 0.2 }
        )
        let tunnel = makeLocalProfile()
        store.start(tunnel)

        let enteredRetry = await waitUntil(seconds: 4) {
            if case .retrying = store.phase(for: tunnel) { return true }
            return false
        }
        XCTAssertTrue(enteredRetry)

        store.stop(tunnel)
        let stopped = await waitUntil(seconds: 5) {
            store.phase(for: tunnel) == .stopped && store.runningCount == 0
        }
        XCTAssertTrue(stopped)
        XCTAssertEqual(store.phase(for: tunnel), .stopped)
        XCTAssertEqual(store.runningCount, 0)
    }

    func testStopTracksMasterUntilItsTerminationCallbackArrives() async throws {
        let fixture = try makeFakeSSHFixture()
        defer { fixture.cleanup() }
        let store = makeFakeStore(fixture: fixture)
        let tunnel = makeLocalProfile()

        store.start(tunnel)
        let reachedRunning = await waitUntil(seconds: 4) {
            store.phase(for: tunnel) == .running
        }
        XCTAssertTrue(reachedRunning)

        store.stop(tunnel)
        XCTAssertEqual(store.phase(for: tunnel), .stopped)
        XCTAssertEqual(store.terminatingSSHProcessCount, 1)
        let processExited = await waitUntil(seconds: 4) {
            store.terminatingSSHProcessCount == 0
        }
        XCTAssertTrue(processExited)
    }

    func testStopForceKillsMasterThatIgnoresSIGTERM() async throws {
        let fixture = try makeFakeSSHFixture(
            overrides: ["RELAYBAR_FAKE_SSH_IGNORE_MASTER_TERM": "1"]
        )
        defer { fixture.cleanup() }
        let store = makeFakeStore(
            fixture: fixture,
            processTerminationGracePeriod: 0.1
        )
        let tunnel = makeLocalProfile()

        store.start(tunnel)
        let reachedRunning = await waitUntil(seconds: 4) {
            store.phase(for: tunnel) == .running
        }
        XCTAssertTrue(reachedRunning)

        store.stop(tunnel)
        XCTAssertEqual(store.terminatingSSHProcessCount, 1)
        let processExited = await waitUntil(seconds: 4) {
            store.terminatingSSHProcessCount == 0
        }
        XCTAssertTrue(processExited)
    }

    func testRetryDelayUsesExponentialBackoffWithCap() {
        XCTAssertEqual((1...10).map(TunnelStore.retryDelay(for:)), [5, 10, 20, 40, 80, 160, 300, 300, 300, 300])
        XCTAssertEqual(TunnelStore.retryDelay(for: Int.min), 5)
        XCTAssertEqual(TunnelStore.retryDelay(for: Int.max), 300)
    }

    func testSavedTunnelJSONWithTCPAndUnixEndpointsDecodesIntact() throws {
        let json = """
        {
          "id": "11111111-2222-3333-4444-555555555555",
          "name": "Saved",
          "sshHost": "user@example.com",
          "additionalArguments": ["-p", "2222"],
          "rules": [
            {
              "id": "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
              "kind": "local",
              "listen": { "kind": "tcp", "tcp": { "bindAddress": "127.0.0.1", "port": 8080 } },
              "destination": { "kind": "tcp", "tcp": { "host": "localhost", "port": 3000 } }
            },
            {
              "id": "ffffffff-bbbb-cccc-dddd-eeeeeeeeeeee",
              "kind": "local",
              "listen": { "kind": "unix", "path": "/tmp/relaybar-saved.sock" },
              "destination": { "kind": "unix", "path": "/var/run/app.sock" }
            }
          ]
        }
        """
        let decoded = try JSONDecoder().decode(Tunnel.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.rules.count, 2)
        XCTAssertEqual(decoded.rules[0].listen, .tcp(bindAddress: "127.0.0.1", port: 8080))
        XCTAssertEqual(decoded.rules[0].destination, .tcp(host: "localhost", port: 3000))
        XCTAssertEqual(decoded.rules[1].listen, .unix(path: "/tmp/relaybar-saved.sock"))
        XCTAssertEqual(decoded.rules[1].destination, .unix(path: "/var/run/app.sock"))
    }

    func testScreenConnectStartsOneSavedTunnelAndRejectsAStaleRule() async throws {
        let fixture = try makeFakeSSHFixture()
        defer { fixture.cleanup() }
        let store = makeFakeStore(fixture: fixture)
        let tunnel = makeLocalProfile()
        store.add(tunnel)
        let rule = try XCTUnwrap(tunnel.rules.first)
        try await ScreenRoute.prepare(tunnel, rule: rule, store: store)
        XCTAssertEqual(store.phase(for: tunnel), .running)
        try await ScreenRoute.prepare(tunnel, rule: rule, store: store)
        let log = try String(contentsOf: fixture.logURL, encoding: .utf8)
        XCTAssertEqual(masterInvocationCount(log), 1)
        store.delete(tunnel)
        do {
            try await ScreenRoute.prepare(tunnel, rule: rule, store: store)
            XCTFail("Removed route started")
        } catch is CancellationError {}
        await store.shutdown()
    }

    func testBrowserOpenWaitsUntilAllRulesAreInstalled() async throws {
        let fixture = try makeFakeSSHFixture()
        defer { fixture.cleanup() }
        var openedURLs: [URL] = []
        let store = makeFakeStore(
            fixture: fixture,
            browserOpener: { openedURLs.append($0) }
        )
        let tunnel = makeLocalProfile()

        store.openInBrowser(tunnel)

        let opened = await waitUntil(seconds: 4) { !openedURLs.isEmpty }
        XCTAssertTrue(opened)
        XCTAssertEqual(openedURLs, [try XCTUnwrap(tunnel.unambiguousBrowserURL)])
        XCTAssertEqual(store.phase(for: tunnel), .running)
        store.stop(tunnel)
    }

    func testDeletingAndReaddingProfileKeepsOldRetirementSeparateFromNewInstance() async throws {
        let fixture = try makeFakeSSHFixture(overrides: ["RELAYBAR_FAKE_SSH_IGNORE_MASTER_TERM": "1"])
        defer { fixture.cleanup() }
        let store = makeFakeStore(fixture: fixture, processTerminationGracePeriod: 0.2)
        let replaced = makeGroupedProfile(name: "Replaced", port: 43_250, group: "Work")
        let peer = makeGroupedProfile(name: "Peer", port: 43_251, group: "Work")
        store.add(replaced); store.add(peer)
        store.startGroup("Work")
        let running = await waitUntil(seconds: 4) { store.runningCount == 2 && store.phase(for: replaced) == .running && store.phase(for: peer) == .running }
        XCTAssertTrue(running)

        store.delete(replaced)
        XCTAssertNil(store.phases[replaced.id])
        XCTAssertEqual(store.terminatingSSHProcessCount, 1)
        XCTAssertEqual(store.phase(for: peer), .running)
        store.add(replaced); store.start(replaced)
        let replacedRunning = await waitUntil(seconds: 4) { store.phase(for: replaced) == .running && store.terminatingSSHProcessCount == 0 }
        XCTAssertTrue(replacedRunning)
        XCTAssertEqual(store.phase(for: peer), .running)
        XCTAssertEqual(store.runningCount, 2)
        let log = try String(contentsOf: fixture.logURL, encoding: .utf8)
        XCTAssertEqual(masterInvocationCount(log), 3, log)
        await store.shutdown()
        XCTAssertEqual(store.terminatingSSHProcessCount, 0)
    }

    func testControlTimeoutCannotBecomeSuccessfulWhenChildIgnoresTermination() async throws {
        let profile = makeLocalProfile()
        let fixture = try makeFakeSSHFixture(overrides: [
            "RELAYBAR_FAKE_SSH_IGNORE_TERM_SPEC": profile.rules[0].specification,
            "RELAYBAR_FAKE_SSH_IGNORE_MASTER_TERM": "1"
        ])
        defer { fixture.cleanup() }
        let store = makeFakeStore(fixture: fixture, maxRetryAttempts: 0,
            controlOperationTimeout: 0.1, processTerminationGracePeriod: 0.1)
        store.start(profile)
        let failed = await waitUntil(seconds: 4) {
            if case .failed = store.phase(for: profile) { return true }
            return false
        }
        XCTAssertTrue(failed)
        guard case .failed(let message) = store.phase(for: profile) else {
            await store.shutdown()
            return XCTFail("A timed-out control command must not activate the profile.")
        }
        XCTAssertTrue(message.contains("timed out"), message)
        await store.shutdown()
        XCTAssertEqual(store.runningCount, 0)
        XCTAssertEqual(store.terminatingSSHProcessCount, 0)
    }

    func testShutdownDrainsSupersededControlAndRejectsRetainedCommands() async throws {
        let profile = makeLocalProfile()
        let fixture = try makeFakeSSHFixture(overrides: [
            "RELAYBAR_FAKE_SSH_IGNORE_TERM_SPEC": profile.rules[0].specification,
            "RELAYBAR_FAKE_SSH_IGNORE_MASTER_TERM": "1"
        ])
        defer { fixture.cleanup() }
        let store = makeFakeStore(fixture: fixture, processTerminationGracePeriod: 0.1)
        store.add(profile); store.start(profile)
        let controlStarted = await waitUntil(seconds: 4) {
            ((try? String(contentsOf: fixture.logURL, encoding: .utf8)) ?? "").contains("ARG:forward")
        }
        XCTAssertTrue(controlStarted)
        store.stop(profile); store.start(profile)
        await store.shutdown()
        XCTAssertEqual(store.terminatingSSHProcessCount, 0)
        XCTAssertEqual(store.phase(for: profile), .stopped)
        let saved = fixture.defaults.data(forKey: "savedTunnels.v2")
        let log = try String(contentsOf: fixture.logURL, encoding: .utf8)
        store.start(profile); store.openInBrowser(profile)
        store.delete(profile); store.setMaxRetryAttempts(25)
        await store.shutdown()
        XCTAssertEqual(store.phase(for: profile), .stopped)
        XCTAssertEqual(store.tunnels, [profile])
        XCTAssertEqual(fixture.defaults.data(forKey: "savedTunnels.v2"), saved)
        XCTAssertEqual(try String(contentsOf: fixture.logURL, encoding: .utf8), log)
    }

    private func makeLocalProfile() -> Tunnel {
        Tunnel(
            name: "Web",
            localPort: 43_210,
            destinationHost: "127.0.0.1",
            destinationPort: 80,
            sshHost: "example.com"
        )
    }

    private func makeGroupedProfile(
        name: String,
        port: Int,
        group: String?,
        sshHost: String = "example.com"
    ) -> Tunnel {
        Tunnel(
            name: name,
            localPort: port,
            destinationHost: "127.0.0.1",
            destinationPort: 80,
            sshHost: sshHost,
            groupTag: group
        )
    }

    private func terminateFakeMaster(_ fixture: FakeSSHFixture) throws {
        let path = try XCTUnwrap(fixture.environment["RELAYBAR_FAKE_SSH_PID"])
        let pid = try XCTUnwrap(Int32(String(contentsOfFile: path).trimmingCharacters(in: .whitespacesAndNewlines)))
        XCTAssertGreaterThan(pid, 0)
        guard pid > 0 else { return }
        XCTAssertEqual(kill(pid, SIGTERM), 0)
    }
}

/// The fake SSH fixture and store builder, shared with the plugin tests.
extension XCTestCase {
    func makeIsolatedDefaults() -> (UserDefaults, String) {
        let suiteName = "RelayBarTests.\(UUID().uuidString)"
        return (UserDefaults(suiteName: suiteName)!, suiteName)
    }

    @MainActor
    func makeFakeStore(
        fixture: FakeSSHFixture,
        maxRetryAttempts: Int = 1,
        retryDelay: TimeInterval = 0.01,
        browserOpener: @escaping (URL) -> Void = { _ in },
        controlOperationTimeout: TimeInterval = 10,
        processTerminationGracePeriod: TimeInterval = 5,
        childOutputWasTaken: ChildOutput.TakeHook? = nil
    ) -> TunnelStore {
        TunnelStore(
            defaults: fixture.defaults,
            sshExecutableURL: fakeSSHURL,
            maxRetryAttempts: maxRetryAttempts,
            retryDelayProvider: { _ in retryDelay },
            browserOpener: browserOpener,
            processEnvironment: fixture.environment,
            controlOperationTimeout: controlOperationTimeout,
            processTerminationGracePeriod: processTerminationGracePeriod,
            childOutputWasTaken: childOutputWasTaken
        )
    }

    func masterInvocationCount(_ log: String) -> Int {
        parsedInvocations(log).count { $0.contains("-M") }
    }

    var fakeSSHURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/fake-ssh.sh")
    }

    func makeFakeSSHFixture(
        overrides: [String: String] = [:]
    ) throws -> FakeSSHFixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("RelayBarSSHTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        let logURL = directory.appendingPathComponent("ssh.log")
        let counterURL = directory.appendingPathComponent("counter")
        try Data("47000\n".utf8).write(to: counterURL)
        var environment = [
            "RELAYBAR_FAKE_SSH_LOG": logURL.path,
            "RELAYBAR_FAKE_SSH_PID": directory.appendingPathComponent("master.pid").path,
            "RELAYBAR_FAKE_SSH_COUNTER": counterURL.path
        ]
        environment.merge(overrides) { _, replacement in replacement }
        let (defaults, suiteName) = makeIsolatedDefaults()
        return FakeSSHFixture(
            directory: directory,
            logURL: logURL,
            environment: environment,
            defaults: defaults,
            suiteName: suiteName
        )
    }

    fileprivate func parsedInvocations(_ log: String) -> [[String]] {
        var invocations: [[String]] = []
        var current: [String]?
        for line in log.split(separator: "\n", omittingEmptySubsequences: false) {
            if line == "BEGIN" {
                current = []
            } else if line == "END" {
                if let current { invocations.append(current) }
                current = nil
            } else if line.hasPrefix("ARG:"), current != nil {
                current?.append(String(line.dropFirst(4)))
            }
        }
        return invocations
    }
}

/// One test's fake SSH directory and isolated defaults. The test still stops its own store.
/// Unchecked because `UserDefaults` is thread-safe and every other member is a value.
struct FakeSSHFixture: @unchecked Sendable {
    let directory: URL
    let logURL: URL
    let environment: [String: String]
    let defaults: UserDefaults
    let suiteName: String

    /// Removes the defaults domain before the directory.
    func cleanup() {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: directory)
    }
}

private struct LegacyTunnel: Codable {
    let id: UUID
    let name: String
    let localPort: Int
    let destinationHost: String
    let destinationPort: Int
    let sshHost: String
    let bindAddress: String?
    let additionalArguments: [String]
}
