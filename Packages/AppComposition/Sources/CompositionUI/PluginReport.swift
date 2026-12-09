import Composition
import Foundation

/// What a Plugins screen says one plugin is doing, per place. It is read from the runtime's own placements, the same
/// catalog each place's behaviour reads (`PlaceDeclarations`), and from the runtime's statuses of the plugin's nodes, so
/// it cannot say a plugin is off or failed while it acts, or running while part of it failed.
///
/// "In effect" and a node's status are separate facts: a plugin's declarations count while its nodes are mounted,
/// whatever phase they are in, so a plugin whose node failed can still be acting through what it declares. The report
/// says so (`isFailingWhileInEffect`) and gives both.
public struct PluginReport: Equatable, Sendable {
    /// One declaration that counts in a place now.
    public struct Effect: Hashable, Sendable {
        /// The declaration key's name, such as `SavesData`.
        public let key: String
        /// What it does, in the words a person reads, such as "Saves data".
        public let text: String
        public init(key: String, text: String) { self.key = key; self.text = text }
    }

    /// One of the plugin's nodes, with the word and reason a person is shown.
    public struct NodeState: Equatable, Sendable {
        public enum State: String, Sendable { case running, waiting, changing, failed, stuck }
        /// The node's full id.
        public let id: String
        public let state: State
        /// "Running", "Waiting", "Changing", "Failed" or "Stuck".
        public let word: String
        public let reason: String?
        /// Whether the screen offers Retry for it: it has failed.
        public var canRetry: Bool { state == .failed }
        /// Whether it is not doing its work: it failed or is stuck.
        public var isFailing: Bool { state == .failed || state == .stuck }
    }

    /// One thing the plugin's nodes offer or contribute, with how many features read it.
    public struct Offer: Hashable, Sendable {
        public let provider: String
        public let service: String
        public let readers: Int
    }

    /// The plugin in one place: app-wide (`realm` nil) or one host's realm.
    public struct Place: Equatable, Sendable {
        /// The realm's full id; nil outside every realm.
        public let realm: String?
        /// The plugin's choice there.
        public let isEnabled: Bool
        /// Its nodes are mounted there: it is enabled, and so is every plugin it requires.
        public let isMounted: Bool
        /// Its declarations that count there now, read from the same catalog the place's behaviour reads.
        public let inEffect: [Effect]
        /// Its nodes there, each with its status and reason, in tree order.
        public let nodes: [NodeState]
        /// The nodes that failed or are stuck.
        public var failing: [NodeState] { nodes.filter(\.isFailing) }
    }

    public let plugin: PluginDescriptor
    /// Each place the live tree declares the plugin, in tree order.
    public let places: [Place]
    /// What its nodes offer, everywhere, in tree order.
    public let offers: [Offer]

    /// Every declaration that counts somewhere, without repeats, in place order.
    public var inEffect: [Effect] {
        var seen = Set<Effect>()
        return places.flatMap(\.inEffect).filter { seen.insert($0).inserted }
    }

    /// Every node that failed or is stuck, in place order.
    public var failing: [NodeState] { places.flatMap(\.failing) }

    /// A node of the plugin failed or is stuck in a place where its declarations still count: what it is still doing
    /// must be said beside the failure.
    public var isFailingWhileInEffect: Bool {
        places.contains { !$0.failing.isEmpty && !$0.inEffect.isEmpty }
    }

    /// The line a screen shows under a failure while the plugin still acts, such as "Still in effect: Saves data";
    /// nil otherwise.
    public var stillInEffect: String? {
        guard isFailingWhileInEffect else { return nil }
        let effects = places.filter { !$0.failing.isEmpty }.flatMap(\.inEffect)
        var seen = Set<Effect>()
        return "Still in effect: " + effects.filter { seen.insert($0).inserted }.map(\.text).joined(separator: ", ")
    }
}

extension PluginComposer {
    /// What the plugin is doing, per place: what it declares that counts there and each of its nodes' status, read
    /// from the live runtime's placements and graph.
    public func report(of plugin: PluginDescriptor) -> PluginReport {
        let members = members(of: plugin)
        let places = graph.placements.filter { $0.plugin.id == plugin.id }.map { placement in
            let effects = graph.placements.declarations(in: placement.realm).inEffect(of: plugin)
                .map { PluginReport.Effect(key: $0.name, text: $0.text) }
            let nodes = members.filter { !$0.isContainer && $0.container == placement.realm }.map(PluginReport.NodeState.init)
            return PluginReport.Place(realm: placement.realm, isEnabled: placement.isEnabled,
                                      isMounted: placement.isActive, inEffect: Self.unique(effects), nodes: nodes)
        }
        let offers = offers(of: members).map {
            PluginReport.Offer(provider: $0.provider, service: $0.service, readers: $0.consumers)
        }
        return PluginReport(plugin: plugin, places: Self.unique(places), offers: offers)
    }

    /// The Mac window's line under a plugin in trouble: the word and reason and, when the plugin still acts while a
    /// node failed or is stuck, what is still in effect.
    func troubleMessage(_ node: FeatureGraph.Node, of plugin: PluginDescriptor) -> String {
        let line = "\(node.phase.kind.word): \(node.phase.reason ?? "")"
        guard node.phase.kind == .failed || node.phase.kind == .stuck, let effects = report(of: plugin).stillInEffect else {
            return line
        }
        return line + "\n" + effects
    }

    private static func unique<T: Equatable>(_ items: [T]) -> [T] {
        items.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}

extension PluginReport.NodeState {
    init(_ node: FeatureGraph.Node) {
        id = node.id
        word = node.phase.kind.word
        reason = node.phase.reason
        switch node.phase.kind {
        case .running: state = .running
        case .waiting: state = .waiting
        case .changing: state = .changing
        case .failed: state = .failed
        case .stuck: state = .stuck
        }
    }
}
