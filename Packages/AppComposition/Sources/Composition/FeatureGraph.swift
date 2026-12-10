import Foundation

/// A description of the wanted tree: one node per feature and one edge per need or contribution.
/// The runtime publishes it; a view draws it without reaching into the runtime.
public struct FeatureGraph: Equatable, Sendable {
    /// One wanted feature.
    public struct Node: Identifiable, Equatable, Sendable {
        /// The full path id, such as `remote/thumbnails`.
        public let id: String
        /// The last path component.
        public let name: String
        /// The full id of the parent node, if any.
        public let parent: String?
        /// The id of the nearest ancestor realm or group container; `nil` at the root.
        public let container: String?
        /// True for a realm or group node, which has no behaviour of its own.
        public let isContainer: Bool
        public let phase: FeaturePhase
        /// Increases each time the feature loads.
        public let generation: UInt64
        /// Names of the services it needs, in declaration order.
        public let needs: [String]
        /// Names of the services it may offer, in declaration order.
        public let offers: [String]
        /// Names of the services it uses when they are there.
        public let optionalNeeds: [String]
        /// Names of the contribution keys it gives entries to.
        public let contributes: [String]
        /// Names of the contribution keys it collects.
        public let collects: [String]
        /// The plugin the runtime stamped on this node: it is one of the plugin's nodes, or below one.
        public let plugin: String?
        /// The plugin this node stands in for while that plugin is off.
        public let fallbackOf: String?
        /// For a feature that failed because an entry it gave was refused: the feature whose entry stands in its place.
        /// The runtime tries it again once that feature no longer stands there.
        public var refusedBy: String? { refusal?.by }
        /// For a feature that failed because an entry it gave was refused: the facts of the refusal.
        public let refusal: Refusal?

        /// Describes a node directly, for previews and fixtures.
        public init(id: String, name: String, parent: String?, container: String?, isContainer: Bool,
                    phase: FeaturePhase, generation: UInt64, needs: [String], offers: [String],
                    optionalNeeds: [String] = [], contributes: [String] = [], collects: [String] = [],
                    plugin: String? = nil, fallbackOf: String? = nil, refusal: Refusal? = nil) {
            self.id = id
            self.name = name
            self.parent = parent
            self.container = container
            self.isContainer = isContainer
            self.phase = phase
            self.generation = generation
            self.needs = needs
            self.offers = offers
            self.optionalNeeds = optionalNeeds
            self.contributes = contributes
            self.collects = collects
            self.plugin = plugin
            self.fallbackOf = fallbackOf
            self.refusal = refusal
        }
    }

    /// Why a feature's entry was refused, as facts a screen words in plain language: whose entry stands, and what kind
    /// of thing both gave. The technical sentence is the feature's failure reason.
    public struct Refusal: Equatable, Sendable {
        /// The full id of the feature whose entry stands.
        public let by: String
        /// The plugin that feature belongs to, as the runtime stamped it; nil for the app's own.
        public let byPlugin: String?
        /// The key's name, such as `TypingFields`.
        public let key: String
        /// What the key's entries are, in plain words, such as "file action" (`CompositionKey.plainName`).
        public let plainName: String
        /// The refused entry's id.
        public let entry: String
        /// The claims both entries made, as a person reads them, such as ⌘Q, when the key says its refusals name them
        /// (`ContributionKey.refusalNamesClaims`); empty otherwise.
        public let shared: [String]

        public init(by: String, byPlugin: String?, key: String, plainName: String, entry: String, shared: [String] = []) {
            self.by = by; self.byPlugin = byPlugin; self.key = key; self.plainName = plainName; self.entry = entry
            self.shared = shared
        }
    }

    /// One need of one feature, or one contributor feeding one collector.
    public struct Edge: Identifiable, Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            /// The consumer cannot load without the provider.
            case need
            /// The consumer loads either way and reloads when the provider comes or goes.
            case optional
            /// The provider gives entries to a key the consumer collects.
            case contribution
        }
        public let service: String
        /// The feature that offers the service, or contributes to the key, in the consumer's view; `nil` when none does.
        public let provider: String?
        public let consumer: String
        /// True when the consumer currently holds, or could now get, a live value; for a contribution, when the
        /// contributor has a live entry; for an optional need, also when nothing is named to provide it.
        public let isSatisfied: Bool
        public let kind: Kind
        public var id: String { "\(provider ?? "-")>\(consumer):\(service)" }

        /// Describes an edge directly, for previews and fixtures.
        public init(service: String, provider: String?, consumer: String, isSatisfied: Bool, kind: Kind = .need) {
            self.service = service
            self.provider = provider
            self.consumer = consumer
            self.isSatisfied = isSatisfied
            self.kind = kind
        }
    }

    /// Every wanted feature, in tree order.
    public let nodes: [Node]
    /// Every need, ordered by consumer in tree order and then by declaration: required, optional, then collected.
    public let edges: [Edge]
    /// Each place the tree declares a plugin, on or off, in tree order.
    public let placements: [PluginPlacement]

    /// Describes a graph directly, for previews and fixtures.
    public init(nodes: [Node], edges: [Edge], placements: [PluginPlacement] = []) {
        self.nodes = nodes
        self.edges = edges
        self.placements = placements
    }
}

extension FeatureGraph {
    /// The feature whose entry stands, while this one has failed because its own entry was refused.
    static func refusal(_ fiber: FeatureRuntime.Fiber, plans: [String: FeatureRuntime.Plan]) -> Refusal? {
        guard case .failed = fiber.phase, let rival = fiber.failure?.rival else { return nil }
        return Refusal(by: rival.rival, byPlugin: plans[rival.rival]?.plugin, key: rival.key, plainName: rival.plainName,
                       entry: rival.entry, shared: rival.shared)
    }

    /// Reads the runtime's own bookkeeping; nothing here is tracked separately.
    init(order: [String], plans: [String: FeatureRuntime.Plan], fibers: [String: FeatureRuntime.Fiber],
         providers: [FeatureRuntime.SlotID: String], table: [FeatureRuntime.SlotID: FeatureRuntime.Binding],
         placements: [PluginPlacement]) {
        var nodes: [Node] = []
        var edges: [Edge] = []
        let contributors = Self.contributors(order: order, plans: plans)
        for id in order {
            guard let plan = plans[id] else { continue }
            var container = plan.parent
            while let ancestor = container, let above = plans[ancestor], !above.node.isRealm {
                container = above.parent
            }
            let fiber = fibers[id]
            nodes.append(Node(id: id, name: plan.node.id, parent: plan.parent, container: container,
                              isContainer: plan.node.isRealm,
                              phase: fiber?.phase ?? .pending("Not loaded yet"), generation: fiber?.generation ?? 0,
                              needs: plan.needs.map(\.name), offers: plan.offers.map(\.name),
                              optionalNeeds: plan.optionals.map(\.name), contributes: plan.contributes.map(\.name),
                              collects: plan.collects.map(\.name), plugin: plan.plugin, fallbackOf: plan.fallbackOf,
                              refusal: fiber.flatMap { Self.refusal($0, plans: plans) }))
            for need in plan.needs {
                edges.append(Edge(service: need.name, provider: providers[need.slot], consumer: id,
                                  isSatisfied: table[need.slot]?.live == true))
            }
            for need in plan.optionals {
                let provider = providers[need.slot]
                edges.append(Edge(service: need.name, provider: provider, consumer: id,
                                  isSatisfied: provider == nil || table[need.slot]?.live == true, kind: .optional))
            }
            for collect in plan.collects {
                for provider in Self.feeding(collect, plans: plans, contributors: contributors) {
                    let live = fibers[provider]?.contributed.contains { $0.live && $0.slot.key == collect.key } == true
                    edges.append(Edge(service: collect.name, provider: provider, consumer: id, isSatisfied: live,
                                      kind: .contribution))
                }
            }
        }
        self.init(nodes: nodes, edges: edges, placements: placements)
    }

    /// For each contribution slot, the features that contribute to it, in tree order.
    static func contributors(order: [String], plans: [String: FeatureRuntime.Plan]) -> [FeatureRuntime.SlotID: [String]] {
        var result: [FeatureRuntime.SlotID: [String]] = [:]
        for id in order {
            for contribute in plans[id]?.contributes ?? [] { result[contribute.slot, default: []].append(id) }
        }
        return result
    }

    /// The contributors a collector sees: its realm's, then each enclosing realm's while the key inherits.
    static func feeding(_ collect: FeatureRuntime.Requirement, plans: [String: FeatureRuntime.Plan],
                        contributors: [FeatureRuntime.SlotID: [String]]) -> [String] {
        let chain = collect.inherits ? FeatureRuntime.chain(collect.slot, plans: plans) : [collect.slot]
        return chain.flatMap { contributors[$0] ?? [] }
    }

    /// Every wanted feature that would unload if `id` were removed: its descendants and the consumers
    /// of anything it offers, required or optional, transitively, in tree order and without `id` itself; then the
    /// collectors that would lose an entry one of them gave. A collector stays loaded, so nothing is followed past it.
    static func dependents(of id: String, order: [String], plans: [String: FeatureRuntime.Plan],
                           providers: [FeatureRuntime.SlotID: String], collectors: Bool = false,
                           declares: (String) -> Set<ObjectIdentifier> = { _ in [] }) -> [String] {
        guard let removedPlan = plans[id] else { return [] }
        // A feature that reads what the removed node's plugin declares in its realm reloads with it.
        let keys = declares(id)
        var removed: Set<String> = [id]
        var changed = true
        while changed {
            changed = false
            for other in order where !removed.contains(other) {
                guard let plan = plans[other] else { continue }
                let orphaned = plan.parent.map { removed.contains($0) } ?? false
                let starved = (plan.needs + plan.optionals).contains { need in
                    providers[need.slot].map { removed.contains($0) } ?? false
                }
                let rereads = !keys.isEmpty && plan.realm == removedPlan.realm && !keys.isDisjoint(with: plan.declared)
                if orphaned || starved || rereads {
                    removed.insert(other)
                    changed = true
                }
            }
        }
        let contributors = Self.contributors(order: order, plans: plans)
        var affected = removed
        for other in order where collectors && !removed.contains(other) {
            let collects = plans[other]?.collects ?? []
            if collects.contains(where: { feeding($0, plans: plans, contributors: contributors).contains(where: removed.contains) }) {
                affected.insert(other)
            }
        }
        return order.filter { $0 != id && affected.contains($0) }
    }
}
