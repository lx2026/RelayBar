import Composition
import ReaderCore

extension Plugin {
  /// Notebook Preview on mobile: the shared definition with the notebook kind, which needs the `preview.notebook`
  /// node that renders it. Off for a host, a notebook there has no preview; with the node down it still lists as a
  /// notebook and does not open, as it did when the plugin was on and its node failed.
  package static let notebookPreview = SharedPlugins.notebookPreview.adding(
    declares: BuiltInKinds.notebookExtension.declarations(kindsNeed: "preview.notebook"),
    parts: [BuiltInKinds.notebookExtension],
    nodes: [.at(MobileSites.AppFormats.self, format), .at(MobileSites.HostFormats.self, format)])

  private static func format(_ place: MobilePluginPlace) -> [FeatureNode] {
    [FeatureNode("preview.notebook") { PluginFormatFeature(format: .notebook, kinds: place.kinds) }]
  }
}
