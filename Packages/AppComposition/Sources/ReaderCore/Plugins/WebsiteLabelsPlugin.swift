import Composition
import PreviewSupport

extension PreviewPlugins {
    /// Website Labels, in both apps under one id. RelayBar stored it as `services` before Task 120.
    public static let websiteLabels = PluginDescriptor(
        id: "service-labels", title: "Website Labels",
        summary: "Show the product name or page title of a website.", symbol: "tag", isOnByDefault: false,
        group: .network, position: 40, formerIDs: ["services"])
}

extension SharedPlugins {
    /// Website Labels, as both apps describe it, with what it does, which needs its `service-labels` node. The node is
    /// each app's own: RelayBar probes its tunnels' websites, the mobile app names a host's websites by their titles
    /// (`Plugin.websiteLabels` in each app).
    public static let websiteLabels = Plugin(describedBy: PreviewPlugins.websiteLabels, declares: [
        .declare(PluginEffect.self, "Names websites", needs: "service-labels"),
    ])
}
