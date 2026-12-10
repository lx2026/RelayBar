import Composition

extension PaperAppearance {
    /// Paper Appearance, in both apps' catalogs.
    public static let plugin = PluginDescriptor(
        id: "paper",
        title: "Paper Appearance",
        summary: "Uses warm paper colours in this app. Turn it off for standard system colours.",
        symbol: "paintpalette",
        isOnByDefault: true,
        group: .appearance,
        position: 10
    )
}

extension Plugin {
    /// Paper Appearance, one definition for both apps. It declares paper wherever it is on, which holds from the
    /// declaration alone: each app applies its palette, and draws each host's scenes, from what its tree declares
    /// (`PaperAppearance.form`). At the app's root its node also applies the palette, drawing standard colours as its
    /// fallback while it is off. In each host's realm its node is the plugin's place there, for the host's own choice;
    /// the host's scenes and documents read the form from the declaration, so they are right before it loads.
    public static let paperAppearance = Plugin(
        describedBy: PaperAppearance.plugin,
        declares: [.declare(PaperAppearance.Form.self, .paper)],
        nodes: [
            .at(PluginSites.AppRoot.self) { _ in
                FeatureNode("paper-appearance") { PaperPaletteFeature(form: .paper) }
            } fallback: { _ in
                FeatureNode("paper-appearance") { PaperPaletteFeature(form: .standard) }
            },
            .at(PluginSites.EachHost.self) { _ in
                FeatureNode("paper-appearance") { PaperAppearanceFeature() }
            }
        ])
}
