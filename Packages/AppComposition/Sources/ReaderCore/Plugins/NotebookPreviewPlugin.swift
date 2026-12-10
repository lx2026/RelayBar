import Composition
import PreviewSupport

extension PreviewPlugins {
    /// A notebook's cells and saved output, rendered; off, the file reads as text on the Mac.
    public static let notebook = PluginDescriptor(
        id: "notebook-preview", title: "Notebook Preview",
        summary: "Read notebook cells and saved output.", symbol: "book", isOnByDefault: true, group: .previews, position: 10)
}

extension PreviewPlugins {
    /// What Notebook Preview gives, as both apps' Plugins screens word it, whatever each declares it under.
    public static let notebookEffect = "Shows notebook files"
}

extension SharedPlugins {
    /// Notebook Preview, as both apps describe it. What it declares and the node that renders a notebook are still each
    /// app's own until the viewer stage gives both one notebook kind and viewer (`Plugin.notebookPreview` in each app).
    public static let notebookPreview = Plugin(describedBy: PreviewPlugins.notebook)
}
