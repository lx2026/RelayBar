import Combine
import Foundation

public enum FeaturePhase: Equatable, Sendable {
    /// Wanted but not running; the text says what it is waiting for.
    case pending(String)
    case loading
    case active
    /// Withdrawn; waiting for the features that used it to finish unloading.
    case draining
    case unloading
    case failed(String)
    /// A load or cleanup passed its deadline. It is still running, reported, and no longer holds others up.
    case stuck(String)

    var inTransition: Bool {
        switch self {
        case .loading, .draining, .unloading: return true
        default: return false
        }
    }
}

public struct FeatureStatus: Identifiable, Equatable, Sendable {
    public let id: String
    public let phase: FeaturePhase
    /// Increases each time the feature loads.
    public let generation: UInt64
    public var isActive: Bool { phase == .active }
}

/// The shell's typed, observable view of one service. `nil` means it is not available right now.
@MainActor
public final class ServicePort<Value>: ObservableObject {
    @Published public fileprivate(set) var value: Value?
    /// Changes whenever a different binding is published, including a replacement with an equal value.
    @Published public fileprivate(set) var generation = 0
    fileprivate var identity: ObjectIdentifier?
}

/// Converges the running features toward the latest tree. Everything runs on the main actor;
/// concurrency comes from each feature owning its own load or cleanup task.
@MainActor
public final class FeatureRuntime: ObservableObject {
    struct SlotID: Hashable { let realm: String?; let key: ObjectIdentifier }

    final class Binding {
        let slot: SlotID, name: String, owner: String, value: Any
        var live = false
        init(slot: SlotID, name: String, owner: String, value: Any) {
            self.slot = slot; self.name = name; self.owner = owner; self.value = value
        }
    }

    struct Requirement {
        let slot: SlotID; let key: ObjectIdentifier; let name: String
        /// For a contribution key: whether collectors also see enclosing realms' entries.
        var inherits = false
        /// For a contribution key: whether claims are compared with those of realms seen beside this one.
        var acrossRealms = false
    }

    struct Plan {
        let id: String
        let node: FeatureNode
        let template: any Feature
        let parent: String?
        /// The isolation sets of this node and its ancestors, nearest first.
        let isolation: [Set<ObjectIdentifier>]
        /// The plugin whose node this is, or below one of whose nodes it sits.
        var plugin: String?
        /// The plugin this node stands in for while that plugin is off.
        var fallbackOf: String?
        /// The place of the mounted subtree this node came from ("" for one at the root); nil for the owner's own.
        var mount: String?
        /// The realm the node sits in; nil outside every realm.
        var realm: String?
        var needs: [Requirement] = []
        var optionals: [Requirement] = []
        var offers: [Requirement] = []
        var contributes: [Requirement] = []
        var collects: [Requirement] = []
        /// The declaration keys it reads (`@Declared`).
        var declared: [ObjectIdentifier] = []
    }

    /// What an entry says about an enclosing realm's entry of the same id.
    struct Replacing { let replacesOuter: Bool; let replaceableBy: Set<String> }

    /// One entry a feature gave a contribution key.
    final class Entry {
        let slot: SlotID, id: String, order: Int, owner: String, value: Any
        /// The plugin of the feature that gave it; nil for the app's own.
        var plugin: String?
        var replacing = Replacing(replacesOuter: false, replaceableBy: [])
        /// Its id and what the key says it claims; no two standing entries of one slot share one.
        let claims: Set<String>
        var live = false
        var leases = 0
        var waiters: [CheckedContinuation<Void, Never>] = []
        var effect: UUID?
        init(slot: SlotID, id: String, order: Int, owner: String, claims: Set<String>, value: Any) {
            self.slot = slot; self.id = id; self.order = order; self.owner = owner; self.value = value
            self.claims = Set(claims.map { "claim:" + $0 }).union(["id:" + id])
        }
    }

    /// What an optional need was loaded against: the provider the tree named and the binding it had then.
    struct OptionalDependency { let slot: SlotID; let provider: String?; let binding: Binding? }

    struct Failure {
        let template: any Feature
        let against: [ObjectIdentifier?]
        /// For a feature refused an entry: the slot and the feature that gave the entry first. It is tried again once
        /// that feature no longer stands there.
        var rival: Refusal?
    }

    /// Why a feature's entry was refused: the technical reason, the slot, the feature whose entry stands, and the facts a
    /// screen words in plain language (the key's name and plain name, and the refused entry's id).
    struct Refusal {
        let reason: String, slot: SlotID, rival: String, key: String, plainName: String, entry: String
        /// The claims both entries made, as a person reads them, when the key says its refusals name them.
        let shared: [String]
    }

    final class Fiber {
        let id: String
        var phase: FeaturePhase = .pending("Not loaded yet")
        var generation: UInt64 = 0
        var loaded: Plan?
        var context: FeatureContext?
        var deps: [Binding] = []
        var optionals: [OptionalDependency] = []
        var offered: [ObjectIdentifier: Binding] = [:]
        var contributed: [Entry] = []
        var task: Task<Void, Never>?
        var cancelled = false
        var failure: Failure?
        var retryRequested = false
        /// Why an entry this load gave was refused, and to whom; the load fails with it.
        var refusal: Refusal?
        /// The mounted subtree the feature belongs to, as its plan last said.
        var mount: String?
        /// Set while a load waits for an optional need's provider: which wait, and whether it is over.
        var wait: (token: UUID, over: Bool)?
        /// The values each `@Declared` key had in its realm when it loaded.
        var declared: [ObjectIdentifier: [AnyHashable]] = [:]
        init(id: String) { self.id = id }
    }

    private final class Gate {
        private var used = false
        func open() -> Bool { if used { return false }; used = true; return true }
    }

    private var fibers: [String: Fiber] = [:]
    private var plans: [String: Plan] = [:]
    private var order: [String] = []
    private var providers: [SlotID: String] = [:]
    private var table: [SlotID: Binding] = [:]
    private var ports: [SlotID: (owner: AnyObject, refresh: () -> Void)] = [:]
    private var collections: [SlotID: (owner: AnyObject, refresh: () -> Void)] = [:]
    /// The slots code outside the features has asked for (`service`, `port`, `contributions`), with the key's name,
    /// for a contribution key whether its collectors see enclosing realms, and the modules whose code asked.
    private var outsideSlots: [SlotID: (name: String, contribution: Bool, inherits: Bool, modules: Set<String>)] = [:]

    /// Notes that code in the module of `file` (a `#fileID`) asked for `slot`.
    private func noteOutside(_ slot: SlotID, name: String, contribution: Bool, inherits: Bool, file: String) {
        let module = String(file.prefix { $0 != "/" })
        outsideSlots[slot, default: (name, contribution, inherits, [])].modules.insert(module)
    }
    private var positions: [String: Int] = [:]
    /// Each place the tree declares a plugin, with what it declares there, as of the tree last set: changed the moment
    /// the tree is planned, before any feature loads.
    @Published public private(set) var placements: [PluginPlacement] = []
    /// The tree the owner set, before any mounted subtree is grafted onto it.
    private var ownerTree: [FeatureNode] = []
    /// Mounted subtrees by the full id of the node they hang from ("" for the root), with the handle that owns each.
    private var mounted: [String: (owner: SubtreeMount, nodes: [FeatureNode])] = [:]
    private var scheduled = false
    /// The plugins the app's check refused at launch, by id, with the reason: refused wherever they are placed.
    private var refusedPlugins: [String: String] = [:]
    /// The refusals already written to `diagnostics`, so planning again does not repeat one.
    private var noted: Set<String> = []
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var passWaiters: [CheckedContinuation<Void, Never>] = []

    /// How long one feature's load cancellation or cleanup may take before it is reported as stuck.
    public var deadline: Duration
    /// How long a feature with an optional need waits for the provider the tree names before it loads without it. It
    /// loads again with the value once the provider offers it; a failed or stuck provider is not waited for at all.
    public var optionalWait: Duration = .seconds(2)
    /// How the runtime waits out `optionalWait`. Tests replace it so no outcome depends on how busy the machine is.
    public var sleep: @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    @Published public private(set) var statuses: [FeatureStatus] = []
    /// The wanted tree with each feature's phase and its needs, refreshed with `statuses`.
    @Published public private(set) var graph = FeatureGraph(nodes: [], edges: [])
    /// Stuck features, late completions and rejected offers, oldest first.
    @Published public private(set) var diagnostics: [String] = []

    public init(deadline: Duration = .seconds(20)) { self.deadline = deadline }

    // MARK: Desired state

    /// Says what should exist. Synchronous and idempotent: the runtime converges on the latest tree and
    /// skips intermediate ones. An invalid tree is rejected and the current one stays in force. Subtrees mounted with
    /// `mount(at:)` are kept where they hang.
    public func set(_ tree: [FeatureNode]) throws {
        try plan(tree, mounted)
        ownerTree = tree
    }

    /// Grafts each mounted subtree under its node and plans the whole. Throws without changing anything.
    func plan(_ tree: [FeatureNode], _ mounts: [String: (owner: SubtreeMount, nodes: [FeatureNode])]) throws {
        func tagged(_ nodes: [FeatureNode], _ place: String) -> [FeatureNode] {
            nodes.map { node in var node = node; node.mount = place; return node }
        }
        func graft(_ nodes: [FeatureNode], parent: String?) -> [FeatureNode] {
            nodes.map { node in
                var node = node
                if node.pluginKind != nil {
                    node.children = graft(node.children, parent: parent)
                    return node
                }
                let id = parent.map { "\($0)/\(node.id)" } ?? node.id
                node.children = graft(node.children, parent: id) + tagged(mounts[id]?.nodes ?? [], id)
                return node
            }
        }
        let grafted = graft(tree, parent: nil) + tagged(mounts[""]?.nodes ?? [], "")
        // A plugin refused where it is placed: everywhere when the app's check found it faulty at launch
        // (`refusePlugins`), or in one place where a need names a node it does not bring there. It is refused by
        // itself: its nodes there give way to one node that fails with the reason, so its row on the Plugins screens
        // reads Failed with it, and every other plugin, the tree and the change that planned it go on.
        var refusedHere: [String: String] = [:]
        var whole = Self.refusing(grafted, everywhere: refusedPlugins, here: refusedHere)
        var layout = PluginLayout(whole)

        var nextPlans: [String: Plan] = [:], nextOrder: [String] = []
        // What each plugin brings and what its declarations need, per realm, whether it is on or off there: each node a
        // declaration needs must be one the plugin brings in that place. A place where the plugin brings no node at all
        // (its node is made only while something is open, as Comments' is while the reader runs) is not checked: a need
        // there is simply not met, and the Plugins screens say so; the name is checked wherever the node can be.
        var brought: [String: (plugin: PluginDescriptor, realm: String?, ids: Set<String>, needs: [PluginDeclaration])] = [:]
        func members(_ nodes: [FeatureNode]) -> Set<String> {
            Set(nodes.flatMap { node in (node.pluginKind == nil ? [node.id] : []) + members(node.children) })
        }
        func visit(_ nodes: [FeatureNode], parent: String?, isolation: [Set<ObjectIdentifier>], realm: String?,
                   stamp: (plugin: String?, fallbackOf: String?), mount: String?, depth: Int) throws {
            guard depth < 32 else { throw CompositionError("Feature tree is deeper than 32 levels.") }
            for node in nodes {
                if let (plugin, _) = node.pluginKind {
                    let key = PluginLayout.key(plugin.id, realm)
                    if refusedPlugins[plugin.id] == nil, refusedHere[key] == nil {
                        var entry = brought[key] ?? (plugin, realm, [], [])
                        entry.ids.formUnion(members(node.children.filter { $0.role == .member }))
                        entry.needs += node.pluginDeclarations.filter { $0.needs != nil }
                        brought[key] = entry
                    }
                    let active = layout.isActive(plugin, in: realm)
                    for child in node.children where (child.role == .member) == active {
                        let mark: (plugin: String?, fallbackOf: String?) =
                            child.role == .member ? (plugin.id, nil) : (stamp.plugin, plugin.id)
                        try visit([child], parent: parent, isolation: isolation, realm: realm, stamp: mark,
                                  mount: node.mount ?? mount, depth: depth)
                    }
                    continue
                }
                guard !node.id.isEmpty, !node.id.contains("/"), !node.id.hasPrefix("#") else {
                    throw CompositionError("Invalid feature id “\(node.id)”.")
                }
                let id = parent.map { "\($0)/\(node.id)" } ?? node.id
                guard nextPlans[id] == nil else { throw CompositionError("Duplicate feature \(id).") }
                let levels = [node.isolates] + isolation
                var plan = Plan(id: id, node: node, template: node.make(), parent: parent, isolation: levels)
                plan.plugin = stamp.plugin; plan.fallbackOf = stamp.fallbackOf
                plan.mount = node.mount ?? mount
                plan.realm = realm
                nextPlans[id] = plan
                nextOrder.append(id)
                // Below a plugin's node everything is the plugin's, and below a fallback's node the fallback's.
                try visit(node.children, parent: id, isolation: levels, realm: node.isRealm ? id : realm,
                          stamp: stamp, mount: plan.mount, depth: depth + 1)
            }
        }
        while true {
            try visit(whole, parent: nil, isolation: [], realm: nil, stamp: (nil, nil), mount: nil, depth: 0)
            var found = false
            for entry in brought.values.sorted(by: { ($0.realm ?? "", $0.plugin.id) < ($1.realm ?? "", $1.plugin.id) }) {
                guard let declaration = entry.needs.first(where: { !entry.ids.isEmpty && !entry.ids.contains($0.needs ?? "") })
                else { continue }
                refusedHere[PluginLayout.key(entry.plugin.id, entry.realm)] = Self.unbrought(declaration, realm: entry.realm)
                found = true
            }
            guard found else { break }
            // Plan again with each plugin found faulty refused where it was found; each pass refuses at least one more,
            // so this ends.
            whole = Self.refusing(grafted, everywhere: refusedPlugins, here: refusedHere)
            layout = PluginLayout(whole)
            nextPlans = [:]; nextOrder = []; brought = [:]
        }

        var nextProviders: [SlotID: String] = [:]
        for id in nextOrder {
            guard let base = nextPlans[id] else { continue }
            let children = Mirror(reflecting: base.template).children.map(\.value)
            func requirement(_ key: ObjectIdentifier, _ name: String, inherits: Bool = false) -> Requirement {
                Requirement(slot: Self.slot(key, for: base, in: nextPlans), key: key, name: name, inherits: inherits)
            }
            var plan = base
            plan.needs = children.compactMap { ($0 as? AnyNeed).map { requirement($0.key, $0.name) } }
            plan.optionals = children.compactMap { ($0 as? AnyOptionalNeed).map { requirement($0.key, $0.name) } }
            plan.offers = children.compactMap { ($0 as? AnyOffer).map { requirement($0.key, $0.name) } }
            plan.contributes = children.compactMap { child -> Requirement? in
                guard let contribute = child as? AnyContribute else { return nil }
                var needed = requirement(contribute.key, contribute.name, inherits: contribute.inherits)
                needed.acrossRealms = contribute.claimsAcrossRealms
                return needed
            }
            plan.collects = children.compactMap {
                ($0 as? AnyCollect).map { requirement($0.key, $0.name, inherits: $0.inherits) }
            }
            plan.declared = children.compactMap { ($0 as? AnyDeclared)?.key }
            for offer in plan.offers {
                if let other = nextProviders[offer.slot] {
                    throw CompositionError("Conflicting providers \(other) and \(id) for \(offer.name).")
                }
                nextProviders[offer.slot] = id
            }
            nextPlans[id] = plan
        }

        plans = nextPlans; order = nextOrder; providers = nextProviders
        for (key, reason) in refusedHere.sorted(by: { $0.key < $1.key }) where !noted.contains(key + reason) {
            noted.insert(key + reason); note("Plugin \(key) is refused: \(reason)")
        }
        positions = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        let nextPlacements = layout.placements
        if nextPlacements != placements { placements = nextPlacements }
        for id in order where fibers[id] == nil { fibers[id] = Fiber(id: id) }
        for id in order { fibers[id]?.mount = plans[id]?.mount }
        schedule()
    }

    public func set(@FeatureTreeBuilder _ tree: () -> [FeatureNode]) throws { try set(tree()) }

    /// Refuses each plugin in `refusals` (an id with its reason, as `[Plugin].refusals(at:)` finds them) wherever a tree
    /// places it, from the tree in force on: its nodes give way to one that fails with the reason, and nothing else
    /// changes. Each app calls it once, at launch, before it sets its first tree.
    public func refusePlugins(_ refusals: [String: String]) throws {
        refusedPlugins = refusals
        for (id, reason) in refusals.sorted(by: { $0.key < $1.key }) where !noted.contains(id + reason) {
            noted.insert(id + reason); note("Plugin \(id) is refused: \(reason)")
        }
        try plan(ownerTree, mounted)
    }

    /// Why a plugin is refused in a place where `declaration` needs a node it does not bring there.
    static func unbrought(_ declaration: PluginDeclaration, realm: String?) -> String {
        "“\(declaration.text)” needs the plugin's node “\(declaration.needs ?? "")”, which it does not bring "
            + (realm.map { "in \($0)" } ?? "at the app's root") + "."
    }

    /// `tree` with each plugin refused everywhere (`everywhere`, by id) or in one place (`here`, by plugin and realm)
    /// placed as a failing node in its nodes' stead: one per parent, named for the plugin, so its row says why. Its
    /// declarations stay placed, and what needs its nodes reads as not working. A plugin refused everywhere fails
    /// wherever it is placed, also where it brings no node at the moment (a setting off), so its row says why from
    /// launch; one refused in one place is refused only where it brings nodes.
    static func refusing(_ tree: [FeatureNode], everywhere: [String: String], here: [String: String]) -> [FeatureNode] {
        guard !everywhere.isEmpty || !here.isEmpty else { return tree }
        func walk(_ nodes: [FeatureNode], parent: String?, realm: String?) -> [FeatureNode] {
            var given = Set<String>()
            return nodes.map { node in
                var node = node
                if let (plugin, _) = node.pluginKind {
                    let reason = everywhere[plugin.id] ?? here[PluginLayout.key(plugin.id, realm)]
                    if let reason, everywhere[plugin.id] != nil || node.children.contains(where: { $0.role == .member }) {
                        let id = "refused." + plugin.id.replacingOccurrences(of: "/", with: ".")
                        var failing = FeatureNode(id) { FailingFeature(reason: reason) }
                        failing.role = .member
                        node.children = (given.insert(id).inserted ? [failing] : [])
                            + node.children.filter { $0.role == .fallback }
                    } else {
                        node.children = walk(node.children, parent: parent, realm: realm)
                    }
                    return node
                }
                let id = parent.map { "\($0)/\(node.id)" } ?? node.id
                node.children = walk(node.children, parent: id, realm: node.isRealm ? id : realm)
                return node
            }
        }
        return walk(tree, parent: nil, realm: nil)
    }

    /// Gives a failed feature another attempt without waiting for its inputs to change.
    public func retry(_ id: String) {
        fibers[id]?.retryRequested = true
        schedule()
    }

    /// Returns when no feature is loading or unloading. Never call this from work a feature owns:
    /// that work is joined before its feature can finish unloading.
    public func settled() async {
        guard isBusy else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    /// Unloads everything, but never waits longer than `deadline`. Returns whatever did not finish, and why.
    @discardableResult
    public func shutdown(deadline: Duration = .seconds(20)) async -> [FeatureStatus] {
        // Mounted subtrees go too, the one at the root included; their handles stay, empty, and may set them again.
        let emptied = mounted.mapValues { (owner: $0.owner, nodes: [FeatureNode]()) }
        if (try? plan([], emptied)) != nil { mounted = emptied; ownerTree = [] }
        _ = await settled(within: deadline)
        return statuses.filter { if case .pending = $0.phase { return false }; return true }
    }

    /// Waits as `settled()` does, but never longer than `deadline`. True when the runtime came to rest in time.
    /// Lets the owner of one subtree wait for its own removal under the same bound as `shutdown`.
    @discardableResult
    public func settled(within deadline: Duration) async -> Bool {
        await within(deadline) { await self.settled() }
    }

    /// What the plugins the tree places in `realm` (nil outside every realm) declare, from the moment the tree is set,
    /// loaded or not: the one catalog a screen asks for a place. It names no plugin and waits for none.
    public func declarations(in realm: String?) -> PlaceDeclarations { placements.declarations(in: realm) }

    public func status(_ id: String) -> FeatureStatus? {
        fibers[id].map { FeatureStatus(id: id, phase: $0.phase, generation: $0.generation) }
    }

    /// How many resources a running feature currently owns. Lets a test show that repeated work returns to baseline.
    public func resources(_ id: String) -> Int { fibers[id]?.context?.effects.count ?? 0 }

    /// Every wanted feature that would unload if `id` were removed from the tree: its descendants and
    /// the consumers of anything it offers, transitively, in tree order and without `id` itself.
    /// A feature that reads a key its plugin declares in its realm (`@Declared`) reloads when the plugin is switched,
    /// so it is counted with the plugin's nodes.
    public func dependents(of id: String) -> [String] {
        FeatureGraph.dependents(of: id, order: order, plans: plans, providers: providers, declares: declaredKeys)
    }

    /// The features that use what `id` gives: its dependents and, without reloading, every feature that collects
    /// what it or they contribute. The edges a map draws from it.
    public func consumers(of id: String) -> [String] {
        FeatureGraph.dependents(of: id, order: order, plans: plans, providers: providers, collectors: true,
                                declares: declaredKeys)
    }

    /// The declaration keys the plugin of a node declares in the node's realm.
    private func declaredKeys(_ id: String) -> Set<ObjectIdentifier> {
        guard let plan = plans[id], let plugin = plan.plugin else { return [] }
        return Set(placements.filter { $0.plugin.id == plugin && $0.realm == plan.realm }
            .flatMap { $0.declarations.map(\.key) })
    }

    /// Wanted features that are not running, with the reason for each.
    public var unavailable: [FeatureStatus] { statuses.filter { $0.phase != .active } }

    /// The current value of a service, for the composition root. `realm` is the id of the isolating node.
    public func service<K: ServiceKey>(_ key: K.Type, realm: String? = nil, file: String = #fileID) -> K.Value? {
        let slot = SlotID(realm: realm, key: ObjectIdentifier(K.self))
        noteOutside(slot, name: K.name, contribution: false, inherits: false, file: file)
        return table[slot]?.value as? K.Value
    }

    /// One thing code outside the features resolves through the runtime: the node that provides it and the key's
    /// name, as the Plugins screens name an offer.
    public struct OutsideRead: Hashable, Sendable {
        public let provider: String
        public let service: String
        public init(provider: String, service: String) { self.provider = provider; self.service = service }
    }

    /// Who resolves what for code outside the features: for each slot such code has asked for through `service`,
    /// `port` or `contributions`, the node that provides the service there now, or each node whose entry it sees. An
    /// offer a screen reads appears here only if the screen asked where the offer can be seen.
    public var outsideReads: Set<OutsideRead> { outsideReads(byModulesOtherThan: []) }

    /// `outsideReads`, counting only what code in a module other than `excluded` asked for: a check passes its own
    /// test module so that nothing a test or its helpers asked for on the app's behalf counts as the app reading it.
    public func outsideReads(byModulesOtherThan excluded: Set<String>) -> Set<OutsideRead> {
        reads { !$0.subtracting(excluded).isEmpty }
    }

    /// `outsideReads`, counting only what code in one of `modules` asked for: a check passes the modules its app ships,
    /// so a read made by a gallery, a preview or a test, which the app does not ship, is not the app reading.
    public func outsideReads(byModules modules: Set<String>) -> Set<OutsideRead> {
        reads { !$0.isDisjoint(with: modules) }
    }

    private func reads(by counts: (Set<String>) -> Bool) -> Set<OutsideRead> {
        Set(outsideSlots.filter { counts($0.value.modules) }.flatMap { slot, read -> [OutsideRead] in
            read.contribution
                ? visible(slot, inherits: read.inherits).map { OutsideRead(provider: $0.owner, service: read.name) }
                : table[slot].map { [OutsideRead(provider: $0.owner, service: read.name)] } ?? []
        })
    }

    public func port<K: ServiceKey>(_ key: K.Type, realm: String? = nil, file: String = #fileID) -> ServicePort<K.Value> {
        let slot = SlotID(realm: realm, key: ObjectIdentifier(K.self))
        noteOutside(slot, name: K.name, contribution: false, inherits: false, file: file)
        if let existing = ports[slot]?.owner as? ServicePort<K.Value> { return existing }
        let port = ServicePort<K.Value>()
        let refresh = { [weak self, weak port] in
            guard let self, let port else { return }
            let binding = self.table[slot], identity = binding.map { ObjectIdentifier($0) }
            guard port.identity != identity else { return }
            port.identity = identity
            port.value = binding?.value as? K.Value
            port.generation += 1
        }
        ports[slot] = (port, refresh)
        refresh()
        return port
    }

    /// Lets go of the ports and collections kept for `realm`, when its isolating node is gone for good. Whoever still
    /// holds one keeps it; it no longer follows the slot, and asking for it again makes a new one.
    public func forgetPorts(realm: String) {
        ports = ports.filter { $0.key.realm != realm }
        collections = collections.filter { $0.key.realm != realm }
    }

    /// What a collector in `realm` sees of a contribution key, for the shell. `realm` is the id of the isolating node.
    public func contributions<K: ContributionKey>(_ key: K.Type, realm: String? = nil,
                                                  file: String = #fileID) -> Contributions<K.Entry> {
        let slot = SlotID(realm: realm, key: ObjectIdentifier(K.self))
        noteOutside(slot, name: K.name, contribution: true, inherits: K.inherits, file: file)
        return collection(key, slot: slot)
    }

    func collection<K: ContributionKey>(_ key: K.Type, slot: SlotID) -> Contributions<K.Entry> {
        if let existing = collections[slot]?.owner as? Contributions<K.Entry> { return existing }
        let collection = Contributions<K.Entry>()
        collection.leaseEntry = { [weak self, weak collection] id in
            guard let self, let collection, collection.all.contains(where: { $0.id == id }) else { return nil }
            return self.lease(self.visible(slot, inherits: K.inherits).first { $0.id == id })
        }
        let refresh = { [weak self, weak collection] in
            guard let self, let collection else { return }
            let entries = self.visible(slot, inherits: K.inherits)
            collection.publish(entries.map {
                Contribution(id: $0.id, value: $0.value as! K.Entry, order: $0.order, contributor: $0.owner)
            }, identities: entries.map { ObjectIdentifier($0) })
        }
        collections[slot] = (collection, refresh)
        refresh()
        return collection
    }

    /// The live entries a collector at `slot` sees: its realm's, then each enclosing realm's while the key inherits,
    /// each realm's by the order its entries declare and then by id, so neither where a contributor sits in the tree nor
    /// when it loaded changes a list; a nearer realm's entry replaces a farther one's of the same id in that realm.
    private func visible(_ slot: SlotID, inherits: Bool) -> [Entry] {
        let chain = inherits ? Self.chain(slot, plans: plans) : [slot]
        var seen = Set<String>(), result: [Entry] = []
        for level in chain {
            let here = fibers.values.flatMap { $0.contributed.filter { $0.live && $0.slot == level } }.sorted {
                ($0.order, $0.id) < ($1.order, $1.id)
            }
            for entry in here where seen.insert(entry.id).inserted { result.append(entry) }
        }
        return result
    }

    /// The slot itself and the slots of the same key in each enclosing realm that isolates it, ending at the root.
    nonisolated static func chain(_ slot: SlotID, plans: [String: Plan]) -> [SlotID] {
        guard let realm = slot.realm, let plan = plans[realm] else { return slot.realm == nil ? [slot] : [slot, SlotID(realm: nil, key: slot.key)] }
        var result = [slot]
        var id = plan.parent
        for level in plan.isolation.dropFirst() {
            if level.contains(slot.key), let id { result.append(SlotID(realm: id, key: slot.key)) }
            id = id.flatMap { plans[$0]?.parent }
        }
        result.append(SlotID(realm: nil, key: slot.key))
        return result
    }

    private func lease(_ entry: Entry?) -> ContributionLease? {
        guard let entry, entry.live else { return nil }
        entry.leases += 1
        return ContributionLease { [weak entry] in
            guard let entry else { return }
            entry.leases -= 1
            if entry.leases == 0 {
                let waiters = entry.waiters
                entry.waiters = []
                for waiter in waiters { waiter.resume() }
            }
        }
    }

    private func refreshCollections() {
        for collection in collections.values { collection.refresh() }
    }

    // MARK: Mounts

    /// A subtree another part of the app sets by itself, hung under the node at `path` of the owner's tree (the root for
    /// nil). A second mount at the same place replaces the first, whose later changes are refused.
    public func mount(at path: String?) -> SubtreeMount {
        let place = path ?? ""
        let mount = SubtreeMount(runtime: self, path: path)
        mounted[place] = (mount, mounted[place]?.nodes ?? [])
        return mount
    }

    func setMounted(_ mount: SubtreeMount, _ nodes: [FeatureNode]) throws {
        let place = mount.path ?? ""
        guard mounted[place]?.owner === mount else { throw CompositionError("This subtree was replaced.") }
        var next = mounted
        next[place] = (mount, nodes)
        try plan(ownerTree, next)
        mounted = next
    }

    /// Returns once no feature of the subtree mounted at `place` is loading or unloading, never later than `deadline`,
    /// whatever the owner's own features are doing.
    func settled(ofMount place: String, within deadline: Duration) async {
        _ = await within(deadline) {
            while self.scheduled || self.fibers.values.contains(where: { $0.mount == place && $0.phase.inTransition }) {
                await withCheckedContinuation { self.passWaiters.append($0) }
            }
        }
    }

    /// Whether `mount` is still the subtree hung at its place, rather than one a later `mount(at:)` replaced.
    func isCurrent(_ mount: SubtreeMount) -> Bool { mounted[mount.path ?? ""]?.owner === mount }

    /// Statuses of the features a mounted subtree set, at `place` ("" for the root): never the owner's own nodes at
    /// that place, nor another subtree's.
    func statuses(ofMount place: String) -> [FeatureStatus] {
        statuses.filter { fibers[$0.id]?.mount == place }
    }

    /// Reports each failed or stuck feature once, with its reason, until it recovers: those of the subtree mounted at
    /// `mount` ("" for the root), or with nil, the owner's own features. The handler is not called after the returned
    /// value is released.
    public func reportFailures(ofMount mount: String? = nil,
                               _ report: @escaping @MainActor (_ id: String, _ reason: String) -> Void) -> AnyCancellable {
        var reported = Set<String>()
        return $statuses.sink { [weak self] statuses in
            guard let self else { return }
            for status in statuses {
                guard self.fibers[status.id]?.mount == mount else { continue }
                let reason: String
                switch status.phase {
                case .failed(let message), .stuck(let message): reason = message
                default: reported.remove(status.id); continue
                }
                if reported.insert(status.id).inserted { report(status.id, reason) }
            }
        }
    }

    // MARK: Contributions

    func contribute(owner: String?, generation: UInt64, key: ObjectIdentifier, name: String, plainName: String,
                    id: String, order: Int,
                    claims: Set<String>, value: Any, replacing: Replacing, refusedFromAPlugin: String? = nil,
                    namesClaims: Bool = false) throws {
        guard let owner, let fiber = fibers[owner], fiber.generation == generation, !fiber.cancelled,
              let plan = fiber.loaded, let context = fiber.context, context.isActive,
              let declared = plan.contributes.first(where: { $0.key == key }) else {
            throw CompositionError("\(name) can only be given entries by a running feature that contributes to it.")
        }
        if let refusal = fiber.refusal { throw CompositionError(refusal.reason) }
        if plan.plugin != nil, let refusedFromAPlugin {
            throw CompositionError("\(name) entry \(id) is refused: \(refusedFromAPlugin)")
        }
        let entry = Entry(slot: declared.slot, id: id, order: order, owner: owner, claims: claims, value: value)
        entry.plugin = plan.plugin; entry.replacing = replacing
        // One rule, whenever each entry was given: of two entries of a realm that share an id or a claim, the one whose
        // feature comes first in the tree stands, and the other feature fails, saying why.
        if let own = fiber.contributed.first(where: { $0.slot == declared.slot && !$0.claims.isDisjoint(with: entry.claims) }) {
            throw CompositionError(Self.words("\(name) entry \(id)", Self.overlap(own, entry), "is given twice by \(owner)."))
        }
        func refusal(_ reason: String, _ slot: SlotID, by rival: String, entry: String, shared: [String] = []) -> Refusal {
            Refusal(reason: reason, slot: slot, rival: rival, key: name, plainName: plainName, entry: entry,
                    shared: namesClaims ? shared : [])
        }
        let rivals = standing(declared.slot).filter { $0.owner != owner && !$0.claims.isDisjoint(with: entry.claims) }
            + seenBeside(declared).filter { $0.owner != owner && $0.id != id && Self.sharesClaim($0, entry) }
        let place = positions[owner] ?? .max
        if let first = rivals.first(where: { (positions[$0.owner] ?? .max) < place }) {
            let reason = Self.words("\(name) entry \(id)", Self.overlap(first, entry), "is already given by \(first.owner).")
            refuse(fiber, refusal(reason, first.slot, by: first.owner, entry: id, shared: Self.sharedClaims(first, entry)))
            throw CompositionError(reason)
        }
        for rival in rivals {
            guard let other = fibers[rival.owner], other.refusal == nil else { continue }
            refuse(other, refusal(Self.words("\(name) entry \(rival.id)", Self.overlap(rival, entry),
                                             "is also given by \(owner), which comes first."),
                                  declared.slot, by: owner, entry: rival.id, shared: Self.sharedClaims(rival, entry)))
        }
        // Across realms, for a key whose collectors see enclosing realms: a nearer entry with an enclosing one's id
        // hides it only where it says it replaces it and may; otherwise the nearer entry's feature fails.
        if declared.inherits {
            let enclosing = Set(Self.chain(declared.slot, plans: plans).dropFirst())
            for outer in allStanding(key) where enclosing.contains(outer.slot) && outer.id == id && !Self.mayReplace(entry, outer) {
                let reason = "\(name) entry \(id) is already given by \(outer.owner) in an enclosing place."
                refuse(fiber, refusal(reason, outer.slot, by: outer.owner, entry: id))
                throw CompositionError(reason)
            }
            for inner in allStanding(key) where inner.slot != declared.slot && inner.id == id
                && Self.chain(inner.slot, plans: plans).dropFirst().contains(declared.slot) && !Self.mayReplace(inner, entry) {
                guard let other = fibers[inner.owner], other.refusal == nil else { continue }
                refuse(other, refusal("\(name) entry \(id) is already given by \(owner) in an enclosing place.",
                                      declared.slot, by: owner, entry: id))
            }
        }
        entry.effect = try context.effect("\(name) \(id)", cancel: { [weak self] in self?.revoke(entry) }) {
            while entry.leases > 0 { await withCheckedContinuation { entry.waiters.append($0) } }
        }
        fiber.contributed.append(entry)
        // An entry given while loading becomes visible when its feature becomes active.
        if fiber.phase == .active { entry.live = true; refreshCollections(); schedule() }
    }

    func withdrawContribution(owner: String?, generation: UInt64, key: ObjectIdentifier, id: String) {
        guard let owner, let fiber = fibers[owner], fiber.generation == generation,
              let index = fiber.contributed.firstIndex(where: { $0.slot.key == key && $0.id == id }) else { return }
        let entry = fiber.contributed.remove(at: index)
        revoke(entry)
        if let effect = entry.effect, let context = fiber.context {
            Task { @MainActor in await context.effects.release(effect) }
        }
    }

    private func revoke(_ entry: Entry) {
        guard entry.live else { return }
        entry.live = false
        refreshCollections()
        schedule()
    }

    /// The entries that hold their place in a slot: live ones, and those a loading feature gave that will be live once
    /// it lands. A refused feature's entries hold none.
    private func standing(_ slot: SlotID) -> [Entry] {
        fibers.values.flatMap { fiber -> [Entry] in
            guard fiber.refusal == nil else { return [] }
            let landing = fiber.phase == .loading && !fiber.cancelled
            return fiber.contributed.filter { $0.slot == slot && ($0.live || landing) }
        }
    }

    /// Every standing entry of a key, in any realm.
    private func allStanding(_ key: ObjectIdentifier) -> [Entry] {
        fibers.values.flatMap { fiber -> [Entry] in
            guard fiber.refusal == nil else { return [] }
            let landing = fiber.phase == .loading && !fiber.cancelled
            return fiber.contributed.filter { $0.slot.key == key && ($0.live || landing) }
        }
    }

    /// Whether `nearer` may hide `outer`, an enclosing realm's entry of the same id: it says it replaces it, and both
    /// come from one plugin (or both from the app), or `outer` names `nearer`'s plugin as one that may.
    private static func mayReplace(_ nearer: Entry, _ outer: Entry) -> Bool {
        guard nearer.replacing.replacesOuter else { return false }
        return nearer.plugin == outer.plugin || nearer.plugin.map(outer.replacing.replaceableBy.contains) == true
    }

    /// Words joined by single spaces, leaving out an empty part.
    private static func words(_ parts: String...) -> String { parts.filter { !$0.isEmpty }.joined(separator: " ") }

    /// The standing entries of the same key in other realms whose collectors see this slot's entries or whose entries
    /// this slot's collectors see: the enclosing realms' and the realms inside it, while the key inherits and compares
    /// claims across realms. Their claims
    /// are compared with an entry's, as a person meets both in one place; an entry of the same id there is not a
    /// rival, as the nearer one replaces the other.
    private func seenBeside(_ declared: Requirement) -> [Entry] {
        guard declared.inherits, declared.acrossRealms else { return [] }
        let slot = declared.slot
        return fibers.values.flatMap { fiber -> [Entry] in
            guard fiber.refusal == nil else { return [] }
            let landing = fiber.phase == .loading && !fiber.cancelled
            return fiber.contributed.filter { other in
                other.slot != slot && other.slot.key == slot.key && (other.live || landing)
                    && (Self.chain(slot, plans: plans).contains(other.slot) || Self.chain(other.slot, plans: plans).contains(slot))
            }
        }
    }

    private static func sharesClaim(_ held: Entry, _ given: Entry) -> Bool {
        !held.claims.intersection(given.claims).filter { $0.hasPrefix("claim:") }.isEmpty
    }

    /// The claims two entries share, as a reason says them: a claim may end in what it says more finely after a unit
    /// separator (U+001F), which the reason leaves out, naming each shared claim once.
    private static func overlap(_ held: Entry, _ given: Entry) -> String {
        let named = sharedClaims(held, given)
        return named.isEmpty ? "" : "(claiming \(named.joined(separator: ", ")))"
    }

    /// The claims two entries share, each once, without what it says more finely after a unit separator.
    private static func sharedClaims(_ held: Entry, _ given: Entry) -> [String] {
        let shared = held.claims.intersection(given.claims).filter { $0.hasPrefix("claim:") }
            .map { String($0.dropFirst(6).split(separator: "\u{1F}", omittingEmptySubsequences: false).first ?? "") }
        return Array(Set(shared)).sorted()
    }

    /// Fails a feature whose entry gave way to an earlier feature's: a loading one when it lands, a running one now.
    /// Its entries and offers go at once, as on any withdrawal.
    private func refuse(_ fiber: Fiber, _ refusal: Refusal) {
        guard fiber.refusal == nil else { return }
        fiber.refusal = refusal
        for entry in fiber.contributed where entry.live { entry.live = false }
        if fiber.phase == .active {
            retire(fiber)
            withdrawDependents()
        } else {
            refreshCollections()
        }
        schedule()
    }


    // MARK: Slots

    func publish(owner: String?, generation: UInt64, key: ObjectIdentifier, name: String, value: Any) {
        guard let owner, let fiber = fibers[owner], fiber.generation == generation, !fiber.cancelled,
              let plan = fiber.loaded, fiber.context?.isActive == true,
              let offer = plan.offers.first(where: { $0.key == key }) else { return }
        let replaced = fiber.offered[key]
        if let replaced { revoke(replaced) }
        let binding = Binding(slot: offer.slot, name: name, owner: owner, value: value)
        fiber.offered[key] = binding
        // An offer made while loading becomes visible when its feature becomes active.
        if fiber.phase == .active { install(binding) }
        if replaced != nil { withdrawDependents() }
        schedule()
    }

    func withdraw(owner: String?, generation: UInt64, key: ObjectIdentifier) {
        guard let owner, let fiber = fibers[owner], fiber.generation == generation,
              let old = fiber.offered.removeValue(forKey: key) else { return }
        revoke(old)
        withdrawDependents()
        schedule()
    }

    /// Returns once nothing still holds a value this slot offered earlier and has since withdrawn.
    func drained(owner: String?, key: ObjectIdentifier) async {
        guard let owner else { return }
        while fibers.values.contains(where: { other in
            other.id != owner && (other.phase == .active || other.phase.inTransition)
                && other.deps.contains { $0.owner == owner && $0.slot.key == key && !$0.live }
        }) {
            await withCheckedContinuation { passWaiters.append($0) }
        }
    }

    /// Withdrawal is synchronous: by the time a slot's `clear` returns, every feature that depended
    /// on it has stopped admitting work and the shell's ports no longer show it. Cleanup follows.
    private func withdrawDependents() {
        var changed = true
        while changed {
            changed = false
            for fiber in fibers.values where isRunning(fiber) && isStale(fiber) {
                retire(fiber)
                changed = true
            }
        }
        for port in ports.values { port.refresh() }
        refreshCollections()
    }

    private func install(_ binding: Binding) {
        if let existing = table[binding.slot], existing !== binding, existing.live {
            note("\(binding.owner) and \(existing.owner) both offered \(binding.name); kept \(existing.owner)")
            return
        }
        binding.live = true
        table[binding.slot] = binding
    }

    private func revoke(_ binding: Binding) {
        binding.live = false
        if table[binding.slot] === binding { table[binding.slot] = nil }
    }

    private static func slot(_ key: ObjectIdentifier, for plan: Plan, in plans: [String: Plan]) -> SlotID {
        // Walk from this node outward to the nearest one that isolates the key.
        var id: String? = plan.id
        for level in plan.isolation {
            if level.contains(key) { return SlotID(realm: id, key: key) }
            id = id.flatMap { plans[$0]?.parent }
        }
        return SlotID(realm: nil, key: key)
    }

    // MARK: Convergence

    private var isBusy: Bool { scheduled || fibers.values.contains { $0.phase.inTransition } }

    private func schedule() {
        guard !scheduled else { return }
        scheduled = true
        Task { @MainActor in self.step() }
    }

    /// One synchronous pass. A feature already in a transition is left alone and calls back here when it lands.
    private func step() {
        scheduled = false

        // 1. Withdraw, synchronously, everything that should no longer be running. Withdrawal cascades.
        withdrawDependents()

        // 2. Clean up each withdrawn feature once nothing that used it is still alive. Unrelated ones overlap. A feature
        //    refused an entry ends failed, with the reason.
        for fiber in fibers.values where fiber.phase == .draining && !hasDependents(fiber) {
            if let refusal = fiber.refusal, let plan = fiber.loaded, plans[fiber.id] != nil {
                fiber.failure = Failure(template: plan.template, against: against(plan),
                                        rival: refusal)
                unload(fiber, then: .failed(refusal.reason))
            } else {
                unload(fiber, then: .pending("Unloaded"))
            }
        }

        // 3. A failed feature is retried only when what it failed against has changed, or on request.
        for fiber in fibers.values {
            if case .failed = fiber.phase, shouldRetry(fiber) {
                fiber.failure = nil; fiber.retryRequested = false; fiber.phase = .pending("Retrying")
            }
        }

        // 4. Load whatever is wanted and satisfiable, in tree order. Each load is its own task.
        for id in order {
            if let fiber = fibers[id], case .pending = fiber.phase, let plan = plans[id] { load(fiber, plan) }
        }

        // 5. Forget removed features that are at rest.
        for (id, fiber) in fibers where plans[id] == nil {
            switch fiber.phase {
            case .pending, .failed: fibers[id] = nil
            default: break
            }
        }

        explainCycles()
        let next = (order + fibers.keys.filter { plans[$0] == nil }.sorted()).compactMap(status)
        if next != statuses { statuses = next }
        let nextGraph = FeatureGraph(order: order, plans: plans, fibers: fibers, providers: providers, table: table,
                                     placements: placements)
        if nextGraph != graph { graph = nextGraph }
        for port in ports.values { port.refresh() }
        refreshCollections()
        let passed = passWaiters
        passWaiters = []
        for waiter in passed { waiter.resume() }
        if !isBusy {
            let resumed = waiters
            waiters = []
            for waiter in resumed { waiter.resume() }
        }
    }

    private func isRunning(_ fiber: Fiber) -> Bool {
        fiber.phase == .active || (fiber.phase == .loading && !fiber.cancelled)
    }

    private func isStale(_ fiber: Fiber) -> Bool {
        guard let loaded = fiber.loaded else { return false }
        guard let plan = plans[fiber.id] else { return true }
        if plan.isolation != loaded.isolation || !loaded.template.isEqual(to: plan.template) { return true }
        if let parent = plan.parent, fibers[parent]?.phase != .active { return true }
        // What it read of its realm's declarations changed: a person switched a plugin there.
        for (key, values) in fiber.declared where placements.declaredValues(key, in: loaded.realm) != values { return true }
        // An optional need is stale when the tree names another provider, or a value appeared, went or was replaced.
        for optional in fiber.optionals {
            if providers[optional.slot] != optional.provider { return true }
            let current = table[optional.slot].flatMap { $0.live ? $0 : nil }
            if current !== optional.binding { return true }
        }
        return fiber.deps.contains { !$0.live }
    }

    private func retire(_ fiber: Fiber) {
        for binding in fiber.offered.values { revoke(binding) }
        for entry in fiber.contributed { entry.live = false }
        if fiber.phase == .active {
            fiber.context?.effects.invalidate()
            fiber.phase = .draining
            return
        }
        // A load cannot be interrupted, only asked to stop. Report it if it does not.
        fiber.cancelled = true
        fiber.context?.withdrawnWhileLoading = true
        fiber.task?.cancel()
        let generation = fiber.generation, limit = deadline
        Task { @MainActor [weak self, weak fiber] in
            try? await Task.sleep(for: limit)
            guard let self, let fiber, fiber.generation == generation, fiber.phase == .loading, fiber.cancelled else { return }
            fiber.phase = .stuck("Load did not stop within \(limit)")
            self.note("\(fiber.id): load did not stop within \(limit)")
            self.schedule()
        }
    }

    private func hasDependents(_ fiber: Fiber) -> Bool {
        fibers.values.contains { other in
            guard other !== fiber, other.phase == .active || other.phase.inTransition else { return false }
            return other.loaded?.parent == fiber.id || other.deps.contains { $0.owner == fiber.id }
        }
    }

    private func shouldRetry(_ fiber: Fiber) -> Bool {
        guard let failure = fiber.failure, let plan = plans[fiber.id] else { return false }
        if fiber.retryRequested || !failure.template.isEqual(to: plan.template) { return true }
        if let rival = failure.rival, !standing(rival.slot).contains(where: { $0.owner == rival.rival }) { return true }
        return against(plan) != failure.against
    }

    /// The bindings a feature's needs, required and optional, would get now; what a failure is compared against.
    private func against(_ plan: Plan) -> [ObjectIdentifier?] {
        (plan.needs + plan.optionals).map { table[$0.slot].map { ObjectIdentifier($0) } }
    }

    private func load(_ fiber: Fiber, _ plan: Plan) {
        if let parent = plan.parent, fibers[parent]?.phase != .active {
            fiber.phase = .pending("Waiting for \(parent)")
            return
        }
        var deps: [ObjectIdentifier: Binding] = [:]
        for need in plan.needs {
            guard let binding = table[need.slot], binding.live else {
                let source = providers[need.slot].map { "from \($0)" } ?? "which no feature offers"
                fiber.phase = .pending("Needs \(need.name) \(source)")
                return
            }
            deps[need.key] = binding
        }
        var optionals: [ObjectIdentifier: OptionalDependency] = [:]
        for need in plan.optionals {
            let provider = providers[need.slot]
            let binding = table[need.slot].flatMap { $0.live ? $0 : nil }
            // Wait for a provider the tree names, so the feature does not load once without it and again with it; but
            // not for one that failed or is stuck, and never longer than `optionalWait`. A provider that offers later
            // reloads the feature with its value.
            if binding == nil, let provider, provider != fiber.id, waitsFor(provider, fiber) {
                fiber.phase = .pending("Waits for \(need.name) from \(provider)")
                return
            }
            optionals[need.key] = OptionalDependency(slot: need.slot, provider: provider, binding: binding)
        }
        fiber.wait = nil
        fiber.refusal = nil
        let feature = plan.node.make()
        fiber.generation += 1
        let children = Mirror(reflecting: feature).children.map(\.value)
        for case let need as AnyNeed in children { deps[need.key].map { need.fill($0.value) } }
        for case let need as AnyOptionalNeed in children { need.fill(optionals[need.key]?.binding?.value) }
        var declared: [ObjectIdentifier: [AnyHashable]] = [:]
        for case let reader as AnyDeclared in children {
            let values = placements.declaredValues(reader.key, in: plan.realm)
            declared[reader.key] = values
            reader.fill(values)
        }
        fiber.declared = declared
        for case let offer as AnyOffer in children {
            offer.attach(self, owner: fiber.id, generation: fiber.generation)
        }
        for case let contribute as AnyContribute in children {
            contribute.attach(self, owner: fiber.id, generation: fiber.generation)
        }
        for case let collect as AnyCollect in children {
            if let slot = plan.collects.first(where: { $0.key == collect.key })?.slot { collect.fill(self, slot: slot) }
        }
        let context = FeatureContext(id: plan.id, generation: fiber.generation)
        fiber.loaded = plan; fiber.context = context
        fiber.deps = Array(deps.values) + optionals.values.compactMap(\.binding)
        fiber.optionals = Array(optionals.values)
        fiber.offered = [:]; fiber.contributed = []; fiber.cancelled = false; fiber.phase = .loading
        fiber.task = Task { @MainActor in
            var failure: String?
            do { try await feature.run(context) } catch { failure = error.localizedDescription }
            self.landed(fiber, plan: plan, failure: failure)
        }
    }

    /// Whether a load still waits for an optional need's provider: one that is neither failed nor stuck, until
    /// `optionalWait` has passed, as `sleep` measures it, since this load began waiting.
    private func waitsFor(_ provider: String, _ fiber: Fiber) -> Bool {
        switch fibers[provider]?.phase {
        case .failed?, .stuck?: return false
        default: break
        }
        if let wait = fiber.wait { return !wait.over }
        let token = UUID()
        fiber.wait = (token, false)
        let limit = optionalWait, sleep = sleep
        Task { @MainActor [weak self, weak fiber] in
            await sleep(limit)
            guard let fiber, fiber.wait?.token == token else { return }
            fiber.wait = (token, true)
            self?.schedule()
        }
        return true
    }

    private func landed(_ fiber: Fiber, plan: Plan, failure: String?) {
        // An entry the load gave was refused: it fails with that reason, even if it went on without the entry.
        let failure = failure ?? (fiber.cancelled ? nil : fiber.refusal?.reason)
        if failure == nil, !fiber.cancelled {
            fiber.phase = .active
            for binding in fiber.offered.values { install(binding) }
            for entry in fiber.contributed { entry.live = true }
            refreshCollections()
            schedule()
            return
        }
        for binding in fiber.offered.values { revoke(binding) }
        for entry in fiber.contributed { entry.live = false }
        if let failure, !fiber.cancelled {
            fiber.failure = Failure(template: plan.template, against: against(plan),
                                    rival: fiber.refusal)
            unload(fiber, then: .failed(failure))
        } else {
            unload(fiber, then: .pending("Cancelled while loading"))
        }
    }

    private func unload(_ fiber: Fiber, then rest: FeaturePhase) {
        guard let context = fiber.context else { settle(fiber, rest); return }
        fiber.phase = .unloading
        schedule()
        Task { @MainActor in
            let limit = self.deadline
            if await self.within(limit, { await context.effects.dispose() }) {
                self.settle(fiber, rest)
                return
            }
            // Contained, reported, and no longer holding anything else up. The cleanup itself keeps running.
            let label = context.effects.waitingOn ?? "unknown"
            fiber.phase = .stuck("Cleanup passed \(limit); still waiting on \(label)")
            self.note("\(fiber.id): cleanup passed \(limit); still waiting on \(label)")
            self.schedule()
            await context.effects.dispose()
            self.note("\(fiber.id): late cleanup finished")
            self.settle(fiber, rest)
        }
    }

    private func settle(_ fiber: Fiber, _ rest: FeaturePhase) {
        fiber.context = nil; fiber.loaded = nil; fiber.deps = []; fiber.optionals = []; fiber.offered = [:]
        fiber.declared = [:]
        fiber.contributed = []
        fiber.task = nil; fiber.cancelled = false
        fiber.phase = rest
        schedule()
    }

    /// A dependency cycle can never load. Say so instead of leaving a generic reason.
    private func explainCycles() {
        func walk(_ id: String, path: [String]) {
            if let start = path.firstIndex(of: id) {
                let cycle = Array(path[start...]) + [id]
                for member in cycle { fibers[member]?.phase = .pending("Dependency cycle: " + cycle.joined(separator: " → ")) }
                return
            }
            guard let fiber = fibers[id], case .pending = fiber.phase, let plan = plans[id] else { return }
            for need in plan.needs + plan.optionals where table[need.slot]?.live != true {
                if let provider = providers[need.slot] { walk(provider, path: path + [id]) }
            }
        }
        for id in order { walk(id, path: []) }
    }

    private func note(_ line: String) {
        diagnostics.append(line)
        if diagnostics.count > 200 { diagnostics.removeFirst(diagnostics.count - 200) }
    }

    private func within(_ limit: Duration, _ operation: @escaping @MainActor () async -> Void) async -> Bool {
        await withCheckedContinuation { continuation in
            let gate = Gate()
            let timer = Task { @MainActor in
                try? await Task.sleep(for: limit)
                if gate.open() { continuation.resume(returning: false) }
            }
            Task { @MainActor in
                await operation()
                timer.cancel()
                if gate.open() { continuation.resume(returning: true) }
            }
        }
    }
}
