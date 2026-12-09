import Composition

package let deletePlugin = PluginDescriptor(
  id: "delete-undo", title: "Delete with Undo",
  summary: "Delete a file with five seconds to undo.", symbol: "trash", isOnByDefault: false,
  group: .files, position: 10)

extension Plugin {
  /// Delete with Undo: a file menu item that deletes with five seconds to undo.
  package static let deleteWithUndo = Plugin(describedBy: deletePlugin, nodes: [
    .at(MobileSites.HostFormats.self) { _ in [FeatureNode("actions.remove") { DeleteFeature() }] }
  ])
}
