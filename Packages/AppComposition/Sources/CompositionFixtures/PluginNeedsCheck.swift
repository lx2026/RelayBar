import Composition

/// For each app's test of its check at launch (`[Plugin].refusals(at:)`): the sites a plugin of `plugins` brings nodes
/// to that `sites` does not give, as "plugin at Site". The check is whole only when this is empty.
@MainActor
public func sitesNotGiven(_ plugins: [Plugin], at sites: [PluginSiteEnvironment]) -> [String] {
    plugins.flatMap { plugin in plugin.nodeIDs(at: sites).unbuilt.map { "\(plugin.id) at \($0)" } }
}
