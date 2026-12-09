import Composition

extension Plugin {
  /// The reader's file actions every host offers, as a built-in plugin at the app's root; every host's realm sees them
  /// after its own.
  package static let fileActions = Plugin(builtIn: "file-actions", nodes: [
    .at(PluginSites.AppRoot.self) { _ in [FeatureNode("file-actions") { ReaderActionsFeature() }] }
  ])
}
