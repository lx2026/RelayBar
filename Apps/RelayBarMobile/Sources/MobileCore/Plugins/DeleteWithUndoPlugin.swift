import Composition
import ReaderCore

package let deletePlugin = PluginDescriptor(
  id: "delete-undo", title: "Delete with Undo",
  summary: "Delete a file with five seconds to undo.", symbol: "trash", isOnByDefault: false,
  group: .files, position: 10)

extension Plugin {
  /// Delete with Undo: a file menu item that deletes with five seconds to undo.
  package static let deleteWithUndo = Plugin(describedBy: deletePlugin, declares: [
    .declare(PluginEffect.self, "Deletes files with Undo", needs: "actions.remove"),
  ], parts: [PluginActions([BuiltInActions.delete])], nodes: [
    .at(MobileSites.HostFormats.self) { _ in [FeatureNode("actions.remove") { DeleteFeature() }] }
  ])
}

/// Delete with Undo: the shared Delete action, which the screen asks about first and gives five seconds to undo. The
/// removal checks that this feature still runs once the wait is over, so a plugin turned off in the meantime removes
/// nothing. Its keys are at the window and the file list, places mobile does not have (`KeyPlace`): the app's keys
/// (`[Plugin].reservedKeys`) hold them whether or not this plugin is on, so it gives Delete without them.
struct DeleteFeature: Feature {
  @Contribute(ReaderKeys.FileActions.self) var actions
  @Need(Files.self) var files
  func run(_ context: FeatureContext) async throws {
    try actions.add(BuiltInActions.delete.withoutKeys().offered(by: context))
  }
}
