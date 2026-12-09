import Composition
import PreviewSupport
import ReaderCore

extension Plugin {
  /// Table Preview on mobile: the shared definition with the table kind, which needs the `preview.table` node that
  /// renders it. Off for a host, a table there reads as text; with the node down it still lists as a table and does
  /// not open, as it did when the plugin was on and its node failed.
  package static let tablePreview = SharedPlugins.tablePreview.adding(
    declares: BuiltInKinds.tableExtension.declarations(kindsNeed: "preview.table")
      .map { $0.worded(PreviewPlugins.tableEffect) },
    parts: [BuiltInKinds.tableExtension],
    nodes: [.at(MobileSites.AppFormats.self, format), .at(MobileSites.HostFormats.self, format)])

  private static func format(_ place: MobilePluginPlace) -> [FeatureNode] {
    [FeatureNode("preview.table") { PluginFormatFeature(format: .table, kinds: place.kinds) }]
  }
}

extension BuiltInKinds {
  // The table kind and its reader part.
  /// Read as a table while Table Preview is on for the host; off, it reads as text.
  static let table = page("table", PreviewFileTypes.table, title: "Table", typeName: "Table", glyph: "doc", group: .other,
                          fallback: "text")
  package static let tableExtension = ReaderExtension(id: "table", kinds: [table])
}
