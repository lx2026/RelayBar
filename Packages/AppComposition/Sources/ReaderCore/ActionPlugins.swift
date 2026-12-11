import Composition

/// The actions a built-in plugin gives, declared once as data without spawning a runtime fiber per action group.
public struct PluginActions: PluginPart {
    public let actions: [FileActionContribution]
    public init(_ actions: [FileActionContribution]) { self.actions = actions }
}

/// The namespaces of the actions, each extended in its own plugin's file: the actions both apps give, RelayBar's own
/// and the mobile app's own.
public enum BuiltInActions {}

public extension Plugin {
    /// A static built-in plugin that declares `actions` directly (keys included) with no runtime fiber.
    static func actions(_ id: String, _ actions: FileActionContribution...) -> Plugin { Self.actions(id, actions) }

    static func actions(_ id: String, _ actions: [FileActionContribution]) -> Plugin {
        Plugin(builtIn: id, parts: [PluginActions(actions)])
    }
}

public extension Array where Element == Plugin {
    /// Every static built-in action the plugins declare, in list order.
    var declaredActions: [FileActionContribution] { flatMap { $0.parts(PluginActions.self) }.flatMap(\.actions) }

    /// Registers static built-in actions (from non-switchable plugins) on `runtime` without spawning fibers.
    /// Switchable plugins contribute their actions dynamically from their own nodes.
    @MainActor
    func registerStaticActions(in runtime: FeatureRuntime) {
        let builtIn = filter { $0.descriptor == nil }.declaredActions
        runtime.registerStatic(ReaderKeys.FileActions.self, builtIn.map { ($0.id, $0, 0) })
    }
}
