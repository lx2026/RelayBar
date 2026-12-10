import Foundation
import XCTest
@testable import RelayBar

/// An environment RelayBar's root site builds its plugins' nodes from; nothing runs them.
enum PluginTestEnvironment {
    @MainActor
    static func make() throws -> RelayBarEnvironment {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "PluginTestEnvironment-\(UUID().uuidString)"))
        return RelayBarEnvironment(
            defaults: defaults, catalog: RemoteServerCatalog(defaults: defaults, sshConfigURL: URL(fileURLWithPath: "/nonexistent")),
            makeTunnels: { TunnelStore(defaults: defaults, persistsRetryLimit: false) },
            makeUpdates: { _ in UnavailableUpdateService() }, loginService: LoginItemServiceSpy(status: .notRegistered),
            showsWindows: false, recoveryEvents: NoEvents(), recoveryDebounce: { try await Task.sleep(for: .milliseconds(50)) },
            serviceProbe: NoProbe())
    }
}

private struct NoEvents: RecoveryEvents { func events() -> AsyncStream<Void> { AsyncStream { $0.finish() } } }
private struct NoProbe: ServiceProbing { func probe(_ url: URL) async -> ServiceLabel { ServiceLabel(name: nil, isResponding: false) } }
