import Composition
import PreviewSupport
import ReaderCore

extension Plugin {
  /// Notebook Preview on mobile: the shared definition with the notebook kind, which needs the `preview.notebook`
  /// node that renders it. Off for a host, a notebook there has no preview; with the node down it still lists as a
  /// notebook and does not open, as it did when the plugin was on and its node failed.
  package static let notebookPreview = SharedPlugins.notebookPreview.adding(
    declares: BuiltInKinds.notebookExtension.declarations(kindsNeed: "preview.notebook")
      .map { $0.worded(PreviewPlugins.notebookEffect) },
    parts: [BuiltInKinds.notebookExtension],
    nodes: [.at(MobileSites.AppFormats.self, format), .at(MobileSites.HostFormats.self, format)])

  private static func format(_ place: MobilePluginPlace) -> [FeatureNode] {
    [FeatureNode("preview.notebook") { PluginFormatFeature(format: .notebook, kinds: place.kinds) }]
  }
}

extension BuiltInKinds {
  // The notebook kind and its reader part.
  /// Read rendered while Notebook Preview is on for the host; off, it has no preview there.
  static let notebook = page(
    "notebook", PreviewFileTypes.notebook, title: "Notebook", typeName: "Notebook", glyph: "doc", group: .other,
    fallback: .file)
  package static let notebookExtension = ReaderExtension(id: "notebook", kinds: [notebook])
}
