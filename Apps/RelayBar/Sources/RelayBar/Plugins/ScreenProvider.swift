import Composition
import ServerViewers
import SwiftUI

/// Screen owns navigation. Providers own their destinations, drafts and connection lifecycle.
struct ScreenProvider: PluginPart, Identifiable {
    let id: String
    let title: String
    let symbol: String
    let action: String
    var canStart = false
    var suggests: @Sendable (ForwardingRule) -> Bool = { _ in false }
    let make: @MainActor @Sendable (ScreenContext) -> any ScreenSource
}

extension Array where Element == Plugin {
    /// Shared stream viewers use the Mac forward adapter. Mac launchers such as DCV
    /// supply their own provider. Keep stream viewers first for the initial selection.
    var screenProviders: [ScreenProvider] {
        let streams = serverViewers.map(ScreenProvider.stream)
        let launchers = filter { $0.descriptor == nil }.flatMap { $0.parts(ScreenProvider.self) }
        return streams + launchers
    }
}

struct ScreenContext {
    let store: TunnelStore
    let defaults: UserDefaults
    let openURL: @MainActor (URL) -> Bool
}

struct ScreenDesktop: Identifiable {
    let id: String
    let name: String
    let subtitle: String
    let address: String
    let symbol: String
    let tint: Color
}

enum ScreenTarget {
    case new, saved(String), forward(ScreenRoute)
}

@MainActor
protocol ScreenSource: AnyObject {
    var desktops: [ScreenDesktop] { get }
    var selectedID: String? { get }
    var isNew: Bool { get }
    func select(_ target: ScreenTarget)
    func detail() -> AnyView
}
