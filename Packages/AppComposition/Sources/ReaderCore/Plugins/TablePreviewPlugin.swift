import Composition
import PreviewSupport

extension PreviewPlugins {
    /// A CSV or TSV file as a table; off, it reads as text.
    public static let table = PluginDescriptor(
        id: "table-preview", title: "Table Preview", summary: "Read delimited files as tables.",
        symbol: "tablecells", isOnByDefault: true, group: .previews, position: 20)
}

extension PreviewPlugins {
    /// What Table Preview gives, as both apps' Plugins screens word it, whatever each declares it under.
    public static let tableEffect = "Shows table files"
}

extension SharedPlugins {
    /// Table Preview, as both apps describe it. What it declares and the node that renders a table are still each app's
    /// own until the viewer stage gives both one table kind and viewer (`Plugin.tablePreview` in each app).
    public static let tablePreview = Plugin(describedBy: PreviewPlugins.table)
}
