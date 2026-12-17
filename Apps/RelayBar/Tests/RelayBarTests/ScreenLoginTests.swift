import Foundation
import ServerViewers
import XCTest
@testable import RelayBar

@MainActor
final class ScreenLoginTests: XCTestCase {
    func testRunningForwardSuppliesTheSameHostKeyAfterRestart() async throws {
        guard let host = ProcessInfo.processInfo.environment["RELAYBAR_SCREEN_TEST_HOST"], !host.isEmpty
        else { throw XCTSkip("Set RELAYBAR_SCREEN_TEST_HOST to test a real SSH master.") }
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store = TunnelStore(defaults: defaults, maxRetryAttempts: 0)
        let tunnel = Tunnel(name: "Temporary test", localPort: Int.random(in: 49152...59999),
                            destinationHost: "localhost", destinationPort: 5900, sshHost: host,
                            bindAddress: "127.0.0.1")
        store.add(tunnel)
        addTeardownBlock {
            await store.shutdown()
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        let route = ScreenRoute(tunnel: tunnel, rule: tunnel.rules[0])
        let logins = ScreenLogins(route: route, hostKey: { store.hostKey(for: tunnel) })
        defer { store.delete(tunnel) }
        let account = ScreenAccount(username: "fixture")
        let secret = UUID().uuidString
        XCTAssertNil(store.screenSocket(for: route))
        try await ScreenRoute.prepare(tunnel, rule: route.rule, store: store)
        XCTAssertNotNil(store.hostKey(for: tunnel))
        let firstSocket = try XCTUnwrap(store.screenSocket(for: route))
        XCTAssertTrue(FileManager.default.fileExists(atPath: firstSocket.path))
        let otherRule = ForwardingRule.localTCP(port: 15901, destinationHost: "localhost", destinationPort: 5901)
        XCTAssertNil(store.screenSocket(for: ScreenRoute(tunnel: tunnel, rule: otherRule)))
        try logins.save(secret, for: account)
        store.stop(tunnel)
        XCTAssertNil(store.screenSocket(for: route))
        XCTAssertThrowsError(try logins.password(for: account))
        try await ScreenRoute.prepare(tunnel, rule: route.rule, store: store)
        XCTAssertNotEqual(try XCTUnwrap(store.screenSocket(for: route)), firstSocket)
        XCTAssertTrue(try logins.password(for: account) == secret)
    }

    func testOpenSSHHostKeyMustBeUnambiguous() {
        let fingerprint = String(Data(repeating: 7, count: 32).base64EncodedString().dropLast())
        let prefix = "debug1: sshconnect.c:verify_host_key():1721 (bin=/usr/bin/ssh, pid=1234): "
        let key = "Server host key: ssh-ed25519 SHA256:" + fingerprint
        XCTAssertEqual(TunnelProfileRuntime.hostFingerprint(in: "notice\n\(prefix)\(key)\r\n"), fingerprint)
        XCTAssertNil(TunnelProfileRuntime.hostFingerprint(in: key))
        XCTAssertNil(TunnelProfileRuntime.hostFingerprint(in: prefix + key.dropLast()))
        XCTAssertNil(TunnelProfileRuntime.hostFingerprint(in: prefix + key + "\n" + prefix + key))
        XCTAssertNil(TunnelProfileRuntime.hostFingerprint(in: ""))
    }

    func testLoginKeychainRoundTripAndRouteChanges() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = TunnelStore(defaults: defaults)
        var tunnel = Tunnel(name: "Fixture", localPort: 15901, destinationHost: "localhost",
                            destinationPort: 5900, sshHost: "fixture.invalid")
        store.add(tunnel)
        func logins(_ profile: Tunnel, key: String? = "host-key") -> ScreenLogins {
            ScreenLogins(route: ScreenRoute(tunnel: profile, rule: profile.rules[0]), hostKey: { key })
        }
        let first = logins(tunnel)
        let mac = ScreenAccount(username: "test-account")
        let vnc = ScreenAccount(username: nil)
        let secret = UUID().uuidString
        defer { ScreenLogins.remove(for: first.route) }
        XCTAssertNil(try first.savedAccount(macUser: true))
        XCTAssertThrowsError(try logins(tunnel, key: nil).save(secret, for: mac))
        try first.save(secret, for: mac)
        XCTAssertEqual(try logins(tunnel, key: nil).savedAccount(macUser: true), mac)
        XCTAssertTrue(try logins(tunnel).password(for: mac) == secret)
        XCTAssertThrowsError(try logins(tunnel, key: nil).password(for: mac))
        XCTAssertThrowsError(try logins(tunnel, key: "new-key").password(for: mac))
        XCTAssertThrowsError(try first.password(for: ScreenAccount(username: "other")))
        XCTAssertNil(try first.savedAccount(macUser: false))
        try first.save("classic", for: vnc)
        try first.save("new", for: mac)
        XCTAssertEqual(try first.password(for: vnc), "classic")
        XCTAssertEqual(try first.password(for: mac), "new")
        try first.forget(macUser: true)
        XCTAssertNil(try first.savedAccount(macUser: true))
        XCTAssertEqual(try first.password(for: vnc), "classic")
        try first.save(secret, for: mac)
        let data = try XCTUnwrap(defaults.data(forKey: "savedTunnels.v2"))
        XCTAssertNil(data.range(of: Data(secret.utf8)))
        tunnel.name = "Renamed"
        store.update(tunnel)
        XCTAssertTrue(try logins(tunnel).password(for: mac) == secret)
        for change: (inout Tunnel) -> Void in [
            { $0.sshHost = "another.invalid" }, { $0.additionalArguments = ["-p", "2222"] },
            { $0.id = UUID() }, { $0.rules[0].id = UUID() },
            { $0.rules[0].destination = .tcp(host: "different", port: 5900) }
        ] {
            var other = tunnel
            change(&other)
            XCTAssertNil(try logins(other).savedAccount(macUser: true))
            XCTAssertNil(try logins(other).savedAccount(macUser: false))
        }
        tunnel.rules[0].destination = .tcp(host: "localhost", port: 5902)
        store.update(tunnel)
        XCTAssertNil(try first.savedAccount(macUser: true))
        XCTAssertNil(try first.savedAccount(macUser: false))
        let changed = logins(tunnel)
        defer { ScreenLogins.remove(for: changed.route) }
        try changed.save(secret, for: mac)
        store.delete(tunnel)
        XCTAssertNil(try changed.savedAccount(macUser: true))
    }
}
