import Composition

/// The plugin that chooses the palette's form, in both apps' catalogs.
public enum PaperAppearance {
    public static let plugin = PluginDescriptor(
        id: "paper",
        title: "Paper Appearance",
        summary: "Uses warm paper colours in this app. Turn it off for standard system colours.",
        symbol: "paintpalette",
        isOnByDefault: true,
        group: "Appearance"
    )

    /// Paper while the plugin is on, standard otherwise.
    public static func form(_ choices: PluginChoices) -> HouseForm {
        choices.isEnabled(plugin) ? .paper : .standard
    }

    /// The app's Paper Appearance in its tree: `paper-appearance`, drawing paper while the plugin is on and, as its
    /// fallback, standard colours while it is off. The node applies the palette when it loads, so a switch redraws
    /// every window once the tree has changed.
    @MainActor
    public static func node(enabled: Bool) -> FeatureNode {
        .plugin(plugin, enabled: enabled) {
            FeatureNode("paper-appearance") { PaperAppearanceFeature(form: .paper, appliesPalette: true) }
        } fallback: {
            FeatureNode("paper-appearance") { PaperAppearanceFeature(form: .standard, appliesPalette: true) }
        }
    }

    /// The choice for one host's scenes, inside that host's realm: offers paper to them while it is on. The app's
    /// palette is left alone.
    @MainActor
    public static func hostNode(enabled: Bool) -> FeatureNode {
        .plugin(plugin, enabled: enabled) {
            FeatureNode("paper-appearance") { PaperAppearanceFeature(form: .paper, appliesPalette: false) }
        }
    }

    /// Draws the saved choice before the app's first window, ahead of the tree's first load. Later changes come
    /// from the `paper-appearance` node.
    @MainActor
    public static func prepare(_ choices: PluginChoices) {
        HousePalette.apply(form(choices))
    }
}

/// The form a scene draws in, offered where Paper Appearance is on.
public enum PaperSurface: ServiceKey { public typealias Value = HouseForm }

/// Paper Appearance's one feature, in both apps: offers its form and, for the whole app, applies it to `HousePalette`.
public struct PaperAppearanceFeature: Feature {
    public let form: HouseForm
    public let appliesPalette: Bool
    @Offer(PaperSurface.self) var surface

    public init(form: HouseForm, appliesPalette: Bool) {
        self.form = form
        self.appliesPalette = appliesPalette
    }

    public func run(_ context: FeatureContext) async throws {
        if appliesPalette { HousePalette.apply(form) }
        surface.set(form)
    }
}
