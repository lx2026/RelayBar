import CompositionFixtures
import XCTest
@testable import ReaderCore

/// What a plugin's keys get in each app, from what each app gives: its reservation (`FileActionContribution.appKeys`)
/// less the keys its own shipped plugins hold, and those plugins' actions, which hold them.
@MainActor
final class PluginKeysTests: XCTestCase {
    /// The keys an app's own actions hold: its shipped plugins' declared keys, and on mobile Open, which the app gives
    /// outside any plugin.
    private func held(by app: PluginKeys.App) -> Set<String> {
        PluginKeys.shippedClaims(by: app).union(app == .mobile ? BuiltInActions.open.claims : [])
    }

    /// Whether a plugin claiming `claims` is refused in `app`: by the app's reservation, which leaves out what its own
    /// actions hold, or by those actions.
    private func refused(_ claims: Set<String>, in app: PluginKeys.App) -> Bool {
        let reservation = FileActionContribution.appKeys(besides: []).claims.subtracting(held(by: app))
        return !claims.isDisjoint(with: reservation.union(held(by: app)))
    }

    /// A sample of plugin declarations gets the same accept or refuse answer in both apps: the probes both apps' tests
    /// give as plugins, and for each key a plugin either app ships declares, a plugin asking for that key, which a
    /// plugin shipped by the other app alone holds there.
    func testASampleOfPluginsGetsTheSameAnswerInBothApps() {
        var sample = KeyProbe.allCases.filter { $0.action.refusal == nil }.map { ($0.rawValue, $0.action.claims) }
        for declaration in PluginKeys.shipped {
            for (index, claim) in declaration.claims.sorted().enumerated() where index % 7 == 0 {
                sample.append(("\(declaration.app) \(declaration.plugin) \(claim)", [claim]))
            }
        }
        XCTAssertGreaterThan(sample.count, 20)
        for (name, claims) in sample {
            XCTAssertEqual(refused(claims, in: .relayBar), refused(claims, in: .mobile), name)
        }
        for probe in KeyProbe.allCases where probe.action.refusal == nil {
            XCTAssertEqual(refused(probe.action.claims, in: .relayBar), probe.refused, "\(probe)")
        }
    }

    /// Each app's shipped plugins declare keys only once each: no two declarations of one app share a key, as two of
    /// its plugins would then refuse each other.
    func testNoTwoPluginsOneAppShipsDeclareTheSameKey() {
        for app in PluginKeys.App.allCases {
            let declarations = PluginKeys.shipped.filter { $0.app == app }
            for (index, one) in declarations.enumerated() {
                for other in declarations.dropFirst(index + 1) {
                    XCTAssertTrue(one.claims.isDisjoint(with: other.claims), "\(one.plugin) and \(other.plugin)")
                }
            }
        }
    }
}
