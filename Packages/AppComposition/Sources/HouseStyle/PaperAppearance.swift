import Composition

/// The plugin that chooses the palette's form, in both apps' catalogs.
public enum PaperAppearance {
    public static let plugin = PluginDescriptor(
        id: "paper",
        title: "Paper Appearance",
        summary: "Uses warm paper colours in this app. Turn it off for standard system colours.",
        symbol: "paintpalette",
        isOnByDefault: true,
        group: .appearance,
        position: 10
    )

    /// The form a place draws in, declared where the plugin is placed: known when the tree is planned.
    public enum Form: DeclarationKey {
        public typealias Value = HouseForm
        public static func describe(_ value: HouseForm) -> String { value == .paper ? "Paper colours" : "Standard colours" }
    }

    /// The form a place's declarations give: paper where a plugin placed there declares it, standard otherwise.
    public static func form(_ declarations: PlaceDeclarations) -> HouseForm {
        declarations.values(Form.self).first ?? .standard
    }

    /// The form outside every realm, as the tree places the plugin.
    public static func form(_ placements: [PluginPlacement]) -> HouseForm { form(placements.declarations(in: nil)) }

    /// The app's Paper Appearance in its tree: `paper-appearance`, drawing paper while the plugin is on and, as its
    /// fallback, standard colours while it is off. The node applies the palette when it loads, so a switch redraws
    /// every window once the tree has changed. It offers nothing: what the app draws in is the palette.
    @MainActor
    public static func node(enabled: Bool) -> FeatureNode {
        .plugin(plugin, enabled: enabled, declares: [.declare(Form.self, .paper)]) {
            FeatureNode("paper-appearance") { PaperPaletteFeature(form: .paper) }
        } fallback: {
            FeatureNode("paper-appearance") { PaperPaletteFeature(form: .standard) }
        }
    }

    /// The choice for one host's scenes, inside that host's realm: offers paper to them while it is on. The app's
    /// palette is left alone.
    @MainActor
    public static func hostNode(enabled: Bool) -> FeatureNode {
        .plugin(plugin, enabled: enabled, declares: [.declare(Form.self, .paper)]) {
            FeatureNode("paper-appearance") { PaperAppearanceFeature(form: .paper, appliesPalette: false) }
        }
    }

    /// Draws, before the app's first window and ahead of the tree's first load, the form the tree's
    /// `paper-appearance` node will draw: read from where the tree places the plugin. Later changes come from the node.
    @MainActor
    public static func prepare(_ placements: [PluginPlacement]) {
        HousePalette.apply(form(placements))
    }
}

/// The form a scene draws in, offered where Paper Appearance is on.
public enum PaperSurface: ServiceKey { public typealias Value = HouseForm }

/// Paper Appearance for the whole app, in both apps: applies its form to `HousePalette`.
public struct PaperPaletteFeature: Feature {
    public let form: HouseForm
    public init(form: HouseForm) { self.form = form }
    public func run(_ context: FeatureContext) async throws { HousePalette.apply(form) }
}

/// Paper Appearance for one host's scenes: offers its form to them. (`appliesPalette` also applies it to the app's
/// palette, for a tree that places it outside every realm.)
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
