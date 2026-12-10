import Composition

/// Where each app gives the reader's file actions, once: RelayBar at the reader's root on this Mac, which its remote
/// realm sees after its own, and mobile at the app's root, which every host sees after its own. An action plugin's
/// nodes go here, so one plugin value gives its actions in both apps.
public enum ReaderActionSite: PluginSite { public typealias Environment = Void }

/// The actions a plugin gives, as it declares them before any node loads: what RelayBar's menu bar reads before the
/// reader starts.
public struct PluginActions: PluginPart {
    public let actions: [FileActionContribution]
    public init(_ actions: [FileActionContribution]) { self.actions = actions }
}

/// The namespaces of the actions, each extended in its own plugin's file: the actions both apps give, RelayBar's own
/// and the mobile app's own.
public enum BuiltInActions {}

public extension Plugin {
    /// A built-in plugin that gives `actions` where each app gives the reader's actions, declaring them, keys included.
    static func actions(_ id: String, _ actions: FileActionContribution...) -> Plugin { Self.actions(id, actions) }

    static func actions(_ id: String, _ actions: [FileActionContribution]) -> Plugin {
        Plugin(builtIn: id, parts: [PluginActions(actions)], nodes: [
            .at(ReaderActionSite.self) { _ in FeatureNode("actions.\(id)") { GiveActions(actions: actions) } },
        ])
    }
}

public extension Array where Element == Plugin {
    /// Every action the plugins declare, in list order.
    var declaredActions: [FileActionContribution] { flatMap { $0.parts(PluginActions.self) }.flatMap(\.actions) }

    /// What each app places where it gives the reader's actions: each plugin's actions, in list order.
    @MainActor
    func actionNodes(enabled: (PluginDescriptor) -> Bool) -> [FeatureNode] {
        place(.site(ReaderActionSite.self), enabled: enabled)
    }
}

/// Gives a plugin's actions for as long as its node runs.
struct GiveActions: Feature {
    @Constant var actions: [FileActionContribution]
    @Contribute(ReaderKeys.FileActions.self) var given
    func run(_ context: FeatureContext) async throws {
        for action in actions { try given.add(action.offered(by: context)) }
    }
}
