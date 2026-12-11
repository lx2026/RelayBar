import Composition

/// Plugins with one node made to fail, for checks that what a Plugins screen says while that node is down is what the
/// app does. Only tests can reach these: the kernel keeps the means `package`, and no app's production code links this
/// module.
public extension Plugin {
    /// The same plugin with its node `id`, wherever it goes, replaced by one that fails with `reason`.
    func failing(node id: String, reason: String = "Failed for this check.") -> Plugin {
        replacingNode(id, failingWith: reason)
    }
}

public extension Array where Element == Plugin {
    /// The same list with `descriptor`'s node `id` failing with `reason`.
    func failing(_ descriptor: PluginDescriptor, node id: String, reason: String = "Failed for this check.") -> [Plugin] {
        replacingNode(id, of: descriptor, failingWith: reason)
    }
}
