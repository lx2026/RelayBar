import Composition

/// The palette's form a place draws in, as Paper Appearance declares it (`Plugin.paperAppearance`).
public enum PaperAppearance {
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

    /// Draws, before the app's first window and ahead of the tree's first load, the form the tree's
    /// `paper-appearance` node will draw: read from where the tree places the plugin. Later changes come from the node.
    @MainActor
    public static func prepare(_ placements: [PluginPlacement]) {
        HousePalette.apply(form(placements))
    }
}

/// Paper Appearance for the whole app, in both apps: applies its form to `HousePalette`.
public struct PaperPaletteFeature: Feature {
    public let form: HouseForm
    public init(form: HouseForm) { self.form = form }
    public func run(_ context: FeatureContext) async throws { HousePalette.apply(form) }
}

/// Paper Appearance's node in one host's realm. What the host's scenes and documents draw in is read from what the
/// plugin declares there (`PaperAppearance.form`), so it is right on the first paint, before this node loads, and
/// stays while it has failed; the node is the plugin's place in the host, which the Plugins screens show there.
public struct PaperAppearanceFeature: Feature {
    public init() {}
    public func run(_ context: FeatureContext) async throws {}
}
