import Composition

extension RelayPlugins {
    static let recovery = PluginDescriptor(
        id: "recovery",
        title: "Reconnect on Wake",
        summary: "Retries waiting tunnels as soon as the Mac wakes or the network returns.",
        symbol: "arrow.clockwise.circle",
        isOnByDefault: true,
        group: .network,
        position: 30
    )
}

extension Plugin {
    /// Reconnect on Wake: waiting tunnels retry when the Mac wakes or the network returns.
    static let reconnectOnWake = Plugin(describedBy: RelayPlugins.recovery, declares: [
        .declare(PluginEffect.self, "Retries waiting tunnels on wake", needs: "recovery"),
    ], nodes: [
        .at(RelayBarSites.Root.self) { environment in
            FeatureNode("recovery") {
                RecoveryFeature(debounce: environment.recoveryDebounce, events: environment.recoveryEvents)
            }
        }
    ])
}
