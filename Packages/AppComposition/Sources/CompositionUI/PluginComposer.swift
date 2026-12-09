import Combine
import Composition
import Foundation

/// The state behind `PluginsWorkspace`: which plugins are on, the feature graph and the selection. It keeps no list
/// of plugins: the plugins it shows are those the tree places, as the runtime reports them and as the app's tree
/// function declares them.
@MainActor
public final class PluginComposer: ObservableObject {
    /// The full id of the selected feature, if any.
    @Published public var selection: String?
    /// The last failure to switch a plugin, shown once at the bottom of the plugin list.
    @Published public private(set) var errorMessage: String?
    @Published public private(set) var graph: FeatureGraph
    @Published private(set) var enabled: Set<String>
    /// Where the app's tree declares each plugin, read from its tree function without running it; added to the live
    /// graph's placements, so a plugin's place is known when no realm holding it is mounted.
    public let declaredPlacements: [PluginPlacement]

    private let runtime: FeatureRuntime?
    private let readEnabled: (@MainActor (PluginDescriptor) -> Bool)?
    private let writeEnabled: (@MainActor (PluginDescriptor, Bool) async throws -> Void)?
    private let fixedDependents: [String: [String]]
    private var globalChoice: (@MainActor (PluginDescriptor) -> Bool?)?
    private var readHost: (@MainActor (PluginDescriptor, String) -> PluginHostChoice)?
    private var writeHost: (@MainActor (PluginDescriptor, String, PluginHostChoice) async throws -> Void)?
    private struct PendingSwitch<Value> {
        let value: Value
        let revision: UUID
        let task: Task<Void, Never>

        /// Store successive edits to one switch in tap order across suspension points.
        @MainActor init(value: Value, after previous: Self?, store: @escaping @MainActor () async throws -> Void,
                        finished: @escaping @MainActor (UUID, String?) -> Void) {
            self.value = value
            let revision = UUID()
            self.revision = revision
            task = Task {
                await previous?.task.value
                do {
                    try await store()
                    finished(revision, nil)
                } catch {
                    finished(revision, error.localizedDescription)
                }
            }
        }
    }
    private var pendingGlobal: [String: PendingSwitch<Bool>] = [:]
    private struct HostSwitch: Hashable {
        let plugin: String
        let realm: String
    }
    private var pendingHosts: [HostSwitch: PendingSwitch<PluginHostChoice>] = [:]
    private var subscription: AnyCancellable?

    /// Live: follows a runtime. `setEnabled` stores the choice and applies the new tree.
    public init(runtime: FeatureRuntime, placements: [PluginPlacement] = [],
                isEnabled: @escaping @MainActor (PluginDescriptor) -> Bool,
                setEnabled: @escaping @MainActor (PluginDescriptor, Bool) async throws -> Void) {
        self.runtime = runtime
        declaredPlacements = placements
        readEnabled = isEnabled
        writeEnabled = setEnabled
        fixedDependents = [:]
        graph = runtime.graph
        plugins = Self.plugins(placed: runtime.graph.placements, declared: placements)
        enabled = Set(plugins.filter(isEnabled).map(\.id))
        subscription = runtime.$graph.dropFirst().sink { [weak self] graph in
            self?.follow(graph)
        }
    }

    /// A profile-backed composer. A nil global choice means the catalog default.
    public convenience init(runtime: FeatureRuntime, placements: [PluginPlacement] = [],
                            globalChoice: @escaping @MainActor (PluginDescriptor) -> Bool?,
                            setEnabled: @escaping @MainActor (PluginDescriptor, Bool) async throws -> Void,
                            hostChoice: @escaping @MainActor (PluginDescriptor, String) -> PluginHostChoice,
                            setHostChoice: @escaping @MainActor (PluginDescriptor, String, PluginHostChoice) async throws -> Void) {
        self.init(runtime: runtime, placements: placements,
                  isEnabled: { globalChoice($0) ?? $0.isOnByDefault }, setEnabled: setEnabled)
        self.globalChoice = globalChoice
        self.readHost = hostChoice
        self.writeHost = setHostChoice
    }

    public var supportsHostChoices: Bool { writeHost != nil }

    public func hostChoice(for plugin: PluginDescriptor, in realm: String) -> PluginHostChoice {
        let key = HostSwitch(plugin: plugin.id, realm: realm)
        return pendingHosts[key]?.value ?? readHost?(plugin, realm) ?? .inherit
    }

    /// Reads committed choices so a tree rebuild cannot consume an edit still being stored.
    public func effectiveState(for plugin: PluginDescriptor, in realm: String?) -> PluginEffectiveState {
        if let realm {
            let choice = readHost?(plugin, realm) ?? .inherit
            if choice != .inherit { return .init(isEnabled: choice == .on, source: .host) }
        }
        if let on = globalChoice?(plugin) {
            return .init(isEnabled: on, source: .global)
        }
        // The original initializer supplies only the resolved Boolean, without storage provenance.
        if globalChoice == nil {
            let on = readEnabled?(plugin) ?? isEnabled(plugin)
            if on != plugin.isOnByDefault { return .init(isEnabled: on, source: .global) }
        }
        return .init(isEnabled: plugin.isOnByDefault, source: .pluginDefault)
    }

    /// Stores through the profile owner, which applies the resulting tree.
    public func setHostChoice(_ choice: PluginHostChoice, for plugin: PluginDescriptor, in realm: String) async {
        guard let writeHost else { return }
        let key = HostSwitch(plugin: plugin.id, realm: realm)
        let update = PendingSwitch(value: choice, after: pendingHosts[key]) {
            try await writeHost(plugin, realm, choice)
        } finished: { [self] revision, failure in
            guard pendingHosts[key]?.revision == revision else { return }
            pendingHosts[key] = nil
            errorMessage = failure
        }
        objectWillChange.send()
        pendingHosts[key] = update
        await update.task.value
    }

    /// Static: for previews and snapshots. `enabled` holds plugin ids; `dependents` is keyed by feature id. The plugins
    /// shown are those the graph's placements and `placements` place.
    public init(graph: FeatureGraph, enabled: Set<String>, dependents: [String: [String]] = [:],
                placements: [PluginPlacement] = []) {
        runtime = nil
        declaredPlacements = placements
        plugins = Self.plugins(placed: graph.placements, declared: placements)
        readEnabled = nil
        writeEnabled = nil
        fixedDependents = dependents
        self.graph = graph
        self.enabled = enabled
    }

    /// Every plugin the tree places, each once, in the order the plugins declare: by their heading's position, then by
    /// their own position within it. Read from the placements and from nothing else, so a plugin mounted through an
    /// app's plugins input is shown without a change to any screen, and moving a node in the tree never moves a row.
    public private(set) var plugins: [PluginDescriptor]

    static func plugins(placed: [PluginPlacement], declared: [PluginPlacement]) -> [PluginDescriptor] {
        var seen = Set<String>()
        return (declared + placed).map(\.plugin).filter { seen.insert($0.id).inserted }.sorted(by: declaredOrder)
    }

    /// The declared order: the heading's position, then the plugin's; a tie, which no app's plugins have, by title.
    static func declaredOrder(_ a: PluginDescriptor, _ b: PluginDescriptor) -> Bool {
        (a.group.position, a.group.title, a.position, a.title) < (b.group.position, b.group.title, b.position, b.title)
    }

    /// The plugins under their headings, in the declared order.
    public var groups: [PluginGroup] {
        var order: [PluginHeading] = []
        var members: [PluginHeading: [PluginDescriptor]] = [:]
        for plugin in plugins {
            if members[plugin.group] == nil { order.append(plugin.group) }
            members[plugin.group, default: []].append(plugin)
        }
        return order.map { PluginGroup(title: $0.title, plugins: members[$0] ?? []) }
    }

    public func isEnabled(_ plugin: PluginDescriptor) -> Bool {
        enabled.contains(plugin.id)
    }

    /// Shows the new state at once and reverts it if storing the choice fails.
    public func setEnabled(_ plugin: PluginDescriptor, _ on: Bool) {
        if on {
            enabled.insert(plugin.id)
        } else {
            enabled.remove(plugin.id)
        }
        guard let writeEnabled else { return }
        pendingGlobal[plugin.id] = PendingSwitch(value: on, after: pendingGlobal[plugin.id]) {
            try await writeEnabled(plugin, on)
        } finished: { [self] revision, failure in
            guard pendingGlobal[plugin.id]?.revision == revision else { return }
            pendingGlobal[plugin.id] = nil
            errorMessage = failure
            refreshEnabled()
        }
    }

    public func retry(_ id: String) {
        runtime?.retry(id)
    }

    public func dependents(of id: String) -> [String] {
        runtime?.dependents(of: id) ?? fixedDependents[id] ?? []
    }

    /// What turning off the plugin that owns a feature also unloads, as told for that one feature: what depends on it,
    /// and the features the plugin reloads in the same realm with what depends on them.
    public func alsoUnloads(withFeature id: String) -> [String] {
        guard let node = node(id), let plugin = plugin(owning: node) else { return dependents(of: id) }
        let reloaded = fallbacks(of: plugin).filter { $0.container == node.container }.map(\.id)
        let others = Set(dependents(of: id) + reloaded + reloaded.flatMap { dependents(of: $0) }).subtracting([id])
        return graph.nodes.map(\.id).filter(others.contains)
    }

    public func node(_ id: String?) -> FeatureGraph.Node? {
        id.flatMap { id in graph.nodes.first { $0.id == id } }
    }

    /// The plugin whose node this is, as the runtime stamped it.
    public func plugin(owning node: FeatureGraph.Node) -> PluginDescriptor? {
        node.plugin.flatMap { id in plugins.first { $0.id == id } }
    }

    /// Whether a feature on the map is one of the plugin's nodes, or below one: the runtime's stamp, nothing else.
    public func owns(_ plugin: PluginDescriptor, _ node: FeatureGraph.Node) -> Bool {
        node.plugin == plugin.id
    }

    /// Every place the app's tree declares the plugin: the live graph's and those read from the tree function.
    public func placements(of plugin: PluginDescriptor) -> [PluginPlacement] {
        (graph.placements + declaredPlacements).filter { $0.plugin.id == plugin.id }
    }

    /// Whether the plugin has a place in the tree, so that it has something to show on the map.
    public func isOnMap(_ plugin: PluginDescriptor) -> Bool {
        !placements(of: plugin).isEmpty
    }

    /// Whether the plugin can be chosen for each host: the app keeps host choices and the tree places the plugin
    /// inside a host's realm.
    public func isChosenPerHost(_ plugin: PluginDescriptor) -> Bool {
        supportsHostChoices && placements(of: plugin).contains { $0.realm != nil }
    }

    /// The hosts' realms in which the plugin is shown: every realm for a plugin chosen per host, otherwise the
    /// realms that hold one of its features or a place for it.
    public func hostRealms(of plugin: PluginDescriptor) -> [FeatureGraph.Node] {
        let present = members(of: plugin)
        let placed = Set(placements(of: plugin).compactMap(\.realm))
        return graph.nodes.filter { node in
            node.isContainer && (isChosenPerHost(plugin) || present.contains { $0.container == node.id }
                || placed.contains(node.id))
        }
    }

    /// Every feature a switch of the plugin's global choice changes, in map order: its own and each one that unloads
    /// with them, leaving out hosts whose own choice wins.
    public func changes(switching plugin: PluginDescriptor) -> [String] {
        let own = Set(members(of: plugin).filter { followsGlobalChoice(plugin, $0) }.map(\.id))
            .union(alsoUnloads(with: plugin))
        return graph.nodes.map(\.id).filter(own.contains)
    }

    /// The feature to report under an enabled plugin's row: a failure, then a stuck feature, and a waiting
    /// one only while none of the plugin's features is running.
    public func trouble(of plugin: PluginDescriptor) -> FeatureGraph.Node? {
        guard isEnabled(plugin) else { return nil }
        return trouble(in: members(of: plugin))
    }

    func trouble(in present: [FeatureGraph.Node]) -> FeatureGraph.Node? {
        if let failed = present.first(where: { $0.phase.kind == .failed }) {
            return failed
        }
        if let stuck = present.first(where: { $0.phase.kind == .stuck }) {
            return stuck
        }
        guard !present.contains(where: { $0.phase.kind == .running }) else { return nil }
        return present.first { $0.phase.kind == .waiting }
    }

    /// Selects the plugin's first feature when it is on the map.
    public func reveal(_ plugin: PluginDescriptor) {
        if let first = graph.nodes.first(where: { !$0.isContainer && owns(plugin, $0) }) {
            selection = first.id
        }
    }

    private func follow(_ next: FeatureGraph) {
        plugins = Self.plugins(placed: next.placements, declared: declaredPlacements)
        graph = next
        refreshEnabled()
        if let selection, !next.nodes.contains(where: { $0.id == selection }) {
            self.selection = nil
        }
    }

    private func refreshEnabled() {
        guard let readEnabled else { return }
        enabled = Set(plugins.filter { pendingGlobal[$0.id]?.value ?? readEnabled($0) }.map(\.id))
    }
}

/// The states a person is shown, each with its own mark: the runtime's five, and Refused, a failure because an entry
/// the feature gave is already given by another, which the runtime tries again by itself once that one goes.
enum PhaseKind: CaseIterable {
    case running
    case waiting
    case changing
    case failed
    case refused
    case stuck

    var word: String {
        switch self {
        case .running: return "Running"
        case .waiting: return "Waiting"
        case .changing: return "Changing"
        case .failed: return "Failed"
        case .refused: return "Refused"
        case .stuck: return "Stuck"
        }
    }
}

extension FeatureGraph.Node {
    /// Its state as a person is shown it: the phase's, or Refused when it failed because its entry was refused.
    var kind: PhaseKind { refusal == nil ? phase.kind : .refused }
}

extension FeaturePhase {
    var kind: PhaseKind {
        switch self {
        case .active: return .running
        case .pending: return .waiting
        case .loading, .draining, .unloading: return .changing
        case .failed: return .failed
        case .stuck: return .stuck
        }
    }

    var reason: String? {
        switch self {
        case .pending(let text), .failed(let text), .stuck(let text): return text
        case .active, .loading, .draining, .unloading: return nil
        }
    }
}

extension FeatureGraph {
    /// The selected feature, everything it depends on and everything that depends on it, transitively,
    /// with the need edges along those paths. A feature parent counts as a dependency of its children.
    func neighbourhood(of id: String) -> (nodes: Set<String>, edges: Set<String>) {
        let byID = Dictionary(nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func featureParent(_ node: Node?) -> String? {
            guard let parent = node?.parent, byID[parent]?.isContainer == false else { return nil }
            return parent
        }
        func reach(_ next: (String) -> [String]) -> Set<String> {
            var seen: Set<String> = [id]
            var queue = [id]
            while let current = queue.popLast() {
                for other in next(current) where seen.insert(other).inserted {
                    queue.append(other)
                }
            }
            return seen
        }
        let upstream = reach { current in
            edges.filter { $0.consumer == current }.compactMap(\.provider) + [featureParent(byID[current])].compactMap { $0 }
        }
        let downstream = reach { current in
            edges.filter { $0.provider == current }.map(\.consumer) + nodes.filter { featureParent($0) == current }.map(\.id)
        }
        let path = edges.filter { edge in
            guard let provider = edge.provider else { return false }
            let up = upstream.contains(provider) && upstream.contains(edge.consumer)
            let down = downstream.contains(provider) && downstream.contains(edge.consumer)
            return up || down
        }
        return (upstream.union(downstream), Set(path.map(\.id)))
    }
}
