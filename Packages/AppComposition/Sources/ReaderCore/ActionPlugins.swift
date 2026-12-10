import Composition

/// Where each app gives the reader's file actions, once: RelayBar at the reader's root on this Mac, which its remote
/// realm sees after its own, and mobile at the app's root, which every host sees after its own. An action plugin's
/// nodes go here, so one plugin value gives its actions in both apps.
public enum ReaderActionSite: PluginSite { public typealias Environment = Void }

/// The actions a plugin gives, as it declares them before any node loads: what an app reads for the keys it keeps
/// from every other plugin (`[Plugin].reservedKeys`).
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

    /// The keys an app keeps from any plugin not its own: the table of keys answered outside any plugin (`AppKeys`) and
    /// the keys every switchable plugin of the list declares, whether it is on or off, less the keys of its built-in
    /// plugins' actions, which hold their own.
    var reservedKeys: Set<String> {
        let builtIn = filter { $0.descriptor == nil }.declaredActions.flatMap(\.claims)
        let switchable = filter { $0.descriptor != nil }.declaredActions.flatMap(\.claims)
        return AppKeys.claims.union(switchable).subtracting(builtIn)
    }

    /// What each app places where it gives the reader's actions: the keys it keeps, ahead of every plugin, then each
    /// plugin's actions, in list order.
    @MainActor @FeatureTreeBuilder
    func actionNodes(enabled: (PluginDescriptor) -> Bool) -> [FeatureNode] {
        FeatureNode("app-keys") { [reserved = reservedKeys] in GiveActions(actions: [.appKeys(reserved)]) }
        place(.site(ReaderActionSite.self), enabled: enabled)
    }
}

/// Gives a plugin's actions for as long as its node runs.
struct GiveActions: Feature {
    @Constant var actions: [FileActionContribution]
    @Contribute(ReaderKeys.FileActions.self) var given
    func run(_ context: FeatureContext) async throws {
        for action in actions { try given.add(action.isReservation ? action : action.offered(by: context)) }
    }
}
