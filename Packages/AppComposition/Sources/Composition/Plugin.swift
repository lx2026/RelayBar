import Foundation

/// One place an app's tree puts plugin nodes, with what a node placed there is built from. A site names a place, not a
/// plugin: an app's tree places, at each of its sites, the nodes every plugin in its list brings for that site, in
/// list order, and names no plugin while it does.
///
/// A site belongs to whoever builds the tree that has it: the shared ones below to both apps, the reader's to the
/// reader, each app's to that app. A plugin's file says at which sites its nodes go (`PluginNodes.at`).
public protocol PluginSite {
    /// What the tree hands a plugin's nodes at this site: the place they are built for and what they are built from.
    associatedtype Environment
}

/// The sites every app's tree has.
public enum PluginSites {
    /// The app's root: RelayBar's root on the Mac, the app's root on iPhone and iPad.
    public enum AppRoot: PluginSite { public typealias Environment = Void }
    /// Each host's realm, on iPhone and iPad; given the host's id. The Mac has no realm per host.
    public enum EachHost: PluginSite { public typealias Environment = UUID }
}

/// A static part of a plugin that something other than the tree reads before any node loads, such as what the plugin
/// adds to the reader (its kinds and kind additions). The kernel only carries it; the part's owner reads it.
public protocol PluginPart: Sendable {}

/// The nodes a plugin brings to one site, and the nodes standing in for them while the plugin is off there.
public struct PluginNodes: Sendable {
    let site: ObjectIdentifier
    /// The site's name, for a record and a failure's reason.
    public let siteName: String
    let build: @MainActor @Sendable (Any) -> [FeatureNode]
    let fallback: @MainActor @Sendable (Any) -> [FeatureNode]

    /// The nodes the plugin brings to `site`, built from the site's environment, and any standing in for them while the
    /// plugin is off. The tree hands each set only its own site's environment, made by `PluginSiteEnvironment.site`
    /// for the same `S`, so the environment is always of `S`'s type.
    public static func at<S: PluginSite>(
        _ site: S.Type,
        @FeatureTreeBuilder _ build: @escaping @MainActor @Sendable (S.Environment) -> [FeatureNode],
        @FeatureTreeBuilder fallback: @escaping @MainActor @Sendable (S.Environment) -> [FeatureNode] = { _ in [] }
    ) -> PluginNodes {
        PluginNodes(site: ObjectIdentifier(S.self), siteName: String(describing: S.self),
                    build: { ($0 as? S.Environment).map(build) ?? [] },
                    fallback: { ($0 as? S.Environment).map(fallback) ?? [] })
    }

    /// The same nodes with the one the plugin calls `id` replaced by a node of that id that fails with `reason`: for a
    /// check that what a Plugins screen says about the plugin with that node down is what the app does.
    func failing(_ id: String, reason: String) -> PluginNodes {
        let build = build, fallback = fallback
        return PluginNodes(site: site, siteName: siteName, build: { environment in
            build(environment).map { $0.id == id ? FeatureNode(id) { FailingFeature(reason: reason) } : $0 }
        }, fallback: fallback)
    }
}

/// A node standing in for one of a plugin's nodes that cannot run.
struct FailingFeature: Feature {
    @Constant var reason: String
    func run(_ context: FeatureContext) async throws { throw CompositionError(reason) }
}

/// One plugin, the same shape in both apps: everything about it in one value, written in its own file.
///
/// - its description (`descriptor`: id, former ids, title, summary, symbol, group and position), or none when it is
///   built in and not listed on a Plugins screen;
/// - its declarations, each saying whether its effect holds from the declaration alone or needs a named node;
/// - its static parts, read before any node loads, such as what it adds to the reader;
/// - the owners of the settings it keeps;
/// - its nodes, each set at the site where it goes.
///
/// A plugin both apps have is one definition in the shared package; a part still separate per app is added in that
/// app's file beside it (`adding`), giving the same type. Each app keeps one list of the plugins it mounts, and its
/// trees place each plugin's nodes at the sites the plugin names.
public struct Plugin: Sendable, Identifiable {
    public let id: String
    /// Switchable on the Plugins screens; nil when built in.
    public let descriptor: PluginDescriptor?
    /// What the plugin states about itself wherever it is placed, known before any of its nodes loads.
    public let declarations: [PluginDeclaration]
    /// The owners of the settings it keeps (`PluginSettingsKey.owner`), each its own id.
    public let settings: [String]
    /// Its static parts, in the order given.
    public let parts: [any PluginPart]
    /// Its nodes, each set at its site.
    public let nodes: [PluginNodes]

    /// A plugin a person can switch.
    public init(describedBy descriptor: PluginDescriptor, declares declarations: [PluginDeclaration] = [],
                settings: [any PluginSettingsKey.Type] = [], parts: [any PluginPart] = [], nodes: [PluginNodes] = []) {
        self.init(id: descriptor.id, descriptor: descriptor, declarations: declarations, settings: settings.map { $0.owner },
                  parts: parts, nodes: nodes)
    }

    /// A built-in part of an app written as a plugin: always on, and not listed on a Plugins screen. It declares
    /// nothing, since nothing switches it.
    public init(builtIn id: String, settings: [any PluginSettingsKey.Type] = [], parts: [any PluginPart] = [],
                nodes: [PluginNodes] = []) {
        self.init(id: id, descriptor: nil, declarations: [], settings: settings.map { $0.owner }, parts: parts, nodes: nodes)
    }

    private init(id: String, descriptor: PluginDescriptor?, declarations: [PluginDeclaration], settings: [String],
                 parts: [any PluginPart], nodes: [PluginNodes]) {
        self.id = id; self.descriptor = descriptor; self.declarations = declarations; self.settings = settings
        self.parts = parts; self.nodes = nodes
    }

    /// The same plugin with what one app adds to a shared definition: declarations, settings, parts and nodes that are
    /// still that app's own. Written in the app's file beside the plugin.
    public func adding(declares declarations: [PluginDeclaration] = [], settings: [any PluginSettingsKey.Type] = [],
                       parts: [any PluginPart] = [], nodes: [PluginNodes] = []) -> Plugin {
        Plugin(id: id, descriptor: descriptor, declarations: self.declarations + declarations,
               settings: self.settings + settings.map { $0.owner }, parts: self.parts + parts, nodes: self.nodes + nodes)
    }

    /// Its parts of one type, in order.
    public func parts<P: PluginPart>(_ type: P.Type) -> [P] { parts.compactMap { $0 as? P } }

    /// Whether it brings nodes to `site`.
    public func places<S: PluginSite>(at site: S.Type) -> Bool { nodes.contains { $0.site == ObjectIdentifier(S.self) } }

    /// The ids of the nodes it brings to `sites`, built from each site's environment, its fallbacks' and the nodes below
    /// them included; and the names of the sites it brings nodes to that `sites` does not give. For a check that finds
    /// code naming a plugin by its node ids, which must be given every site the plugin uses.
    @MainActor
    package func nodeIDs(at sites: [PluginSiteEnvironment]) -> (ids: Set<String>, unbuilt: [String]) {
        var ids: Set<String> = [], unbuilt: [String] = []
        func collect(_ nodes: [FeatureNode]) {
            for node in nodes {
                if node.pluginKind == nil { ids.insert(node.id) }
                collect(node.children)
            }
        }
        for set in nodes {
            guard let site = sites.first(where: { $0.site == set.site }) else { unbuilt.append(set.siteName); continue }
            collect(set.build(site.environment) + set.fallback(site.environment))
        }
        return (ids, unbuilt)
    }

    /// The ids of the nodes the plugin itself brings to `sites`, and the nodes below them; not its fallbacks'.
    @MainActor
    func memberIDs(at sites: [PluginSiteEnvironment]) -> Set<String> {
        var ids: Set<String> = []
        func collect(_ nodes: [FeatureNode]) {
            for node in nodes {
                if node.pluginKind == nil { ids.insert(node.id) }
                collect(node.children)
            }
        }
        for set in nodes { for site in sites where site.site == set.site { collect(set.build(site.environment)) } }
        return ids
    }

    /// The same plugin with its node `id`, wherever it goes, replaced by one that fails with `reason`: for checks that a
    /// Plugins screen says what the app does while that node is down. Not public: no app's production code can make a
    /// plugin fail; tests reach it through `CompositionFixtures`.
    package func replacingNode(_ id: String, failingWith reason: String) -> Plugin {
        Plugin(id: self.id, descriptor: descriptor, declarations: declarations, settings: settings, parts: parts,
               nodes: nodes.map { $0.failing(id, reason: reason) })
    }
}

/// One site of a tree with the environment it hands the nodes placed there.
public struct PluginSiteEnvironment {
    let site: ObjectIdentifier
    let environment: Any

    public static func site<S: PluginSite>(_ site: S.Type, _ environment: S.Environment) -> PluginSiteEnvironment {
        PluginSiteEnvironment(site: ObjectIdentifier(S.self), environment: environment)
    }

    /// A site whose nodes take nothing.
    public static func site<S: PluginSite>(_ site: S.Type) -> PluginSiteEnvironment where S.Environment == Void {
        PluginSiteEnvironment(site: ObjectIdentifier(S.self), environment: ())
    }
}

public extension Array where Element == Plugin {
    /// The plugins a person can switch, in list order: what the Plugins screens and saved choices know.
    var descriptors: [PluginDescriptor] { compactMap(\.descriptor) }

    /// The plugin described by `descriptor`.
    func plugin(_ descriptor: PluginDescriptor) -> Plugin? { first { $0.id == descriptor.id } }

    /// What the tree puts at one place: for each plugin in list order that brings nodes to any of `sites`, those nodes,
    /// built from each site's environment. A switchable plugin's nodes are placed with its declarations, mounted while
    /// `enabled` says it is on and standing aside for its fallback's otherwise; a built-in plugin's are mounted as they
    /// are. The same rule for every plugin: the tree names none.
    @MainActor
    func place(_ sites: PluginSiteEnvironment..., enabled: (PluginDescriptor) -> Bool) -> [FeatureNode] {
        place(sites, enabled: enabled)
    }

    @MainActor
    func place(_ sites: [PluginSiteEnvironment], enabled: (PluginDescriptor) -> Bool) -> [FeatureNode] {
        var placed: [FeatureNode] = []
        for plugin in self {
            let sets = plugin.nodes.compactMap { set in sites.first { $0.site == set.site }.map { (set, $0.environment) } }
            guard !sets.isEmpty else { continue }
            let members = sets.flatMap { $0.0.build($0.1) }
            guard let descriptor = plugin.descriptor else { placed += members; continue }
            let fallback = sets.flatMap { $0.0.fallback($0.1) }
            placed.append(.plugin(descriptor, enabled: enabled(descriptor), declares: plugin.declarations) {
                members
            } fallback: {
                fallback
            })
        }
        return placed
    }

    /// Each plugin with a declaration whose `needs` names no node the plugin can bring, by id with the reason: checked
    /// once, when the app first plans its list, against the nodes each plugin brings at `sites`, every site its trees
    /// have, each built as it is with every setting on, so a wrong name behind a setting that is off is found at launch
    /// rather than when a person turns the setting on. The app hands the answer to `FeatureRuntime.refusePlugins`,
    /// which refuses each such plugin by itself.
    @MainActor
    func refusals(at sites: [PluginSiteEnvironment]) -> [String: String] {
        var refusals: [String: String] = [:]
        for plugin in self {
            let needs = plugin.declarations.filter { $0.needs != nil }
            guard !needs.isEmpty else { continue }
            let brought = plugin.memberIDs(at: sites)
            if let declaration = needs.first(where: { !brought.contains($0.needs ?? "") }) {
                refusals[plugin.id] = "“\(declaration.text)” needs the plugin's node “\(declaration.needs ?? "")”, "
                    + "which it brings at none of its sites."
            }
        }
        return refusals
    }

    /// The same list with `plugin`'s node `id` failing with `reason`, for checks; tests reach it through
    /// `CompositionFixtures`.
    package func replacingNode(_ id: String, of descriptor: PluginDescriptor, failingWith reason: String) -> [Plugin] {
        map { $0.id == descriptor.id ? $0.replacingNode(id, failingWith: reason) : $0 }
    }
}

extension FeatureGraph {
    /// The node a plugin's declared effect needs in `realm`, when that node is not running there: failed, stuck, still
    /// loading or not mounted. Nil when the effect holds from the declaration alone or its node runs. A plugin whose
    /// nodes are not mounted in `realm` has no effects there at all, which `PlaceDeclarations` answers.
    public func blocking(_ declaration: PluginDeclaration, of plugin: PluginDescriptor, in realm: String?) -> Node? {
        guard let needed = declaration.needs else { return nil }
        let node = nodes.first { $0.plugin == plugin.id && $0.name == needed && $0.container == realm && $0.fallbackOf == nil }
        if let node, node.phase == .active { return nil }
        return node ?? Node(id: needed, name: needed, parent: nil, container: realm, isContainer: false,
                            phase: .pending("Not mounted"), generation: 0, needs: [], offers: [], plugin: plugin.id)
    }

    /// Whether a plugin's declared effect is working in `realm`: the plugin's nodes are mounted there, it declares the
    /// effect there, and any node the effect needs is running.
    public func isWorking(_ declaration: PluginDeclaration, of plugin: PluginDescriptor, in realm: String?) -> Bool {
        placements.declarations(in: realm).inEffect(of: plugin).contains(declaration)
            && blocking(declaration, of: plugin, in: realm) == nil
    }
}
