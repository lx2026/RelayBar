import Foundation

/// Anything a realm can isolate: a service key or a contribution key. Named by its type.
public protocol CompositionKey {
    static var name: String { get }
    /// What one of its values or entries is, in the words a person reads, without an article: "file type", "tool on a
    /// page", "file action", "search source". A Plugins screen words a refusal with it, never with `name`.
    static var plainName: String { get }
}

public extension CompositionKey {
    static var name: String { String(describing: Self.self) }
    static var plainName: String { "entry" }
}

/// A service is named by a type, like a SwiftUI `EnvironmentKey`. One feature offers it in a realm.
public protocol ServiceKey: CompositionKey {
    associatedtype Value
}

/// A feature is a value. Its stored properties are its whole contract: `@Need` is what it
/// requires, `@Offer` is what it may publish, `@Constant` is supplied by the composition root,
/// and anything else is configuration. A feature reloads when its value changes; the wrappers
/// always compare equal, so the synthesized `==` sees configuration only.
///
/// Initializers must be free of side effects: the runtime builds a value to compare and to
/// read the contract before it decides to load anything.
public protocol Feature: Equatable {
    @MainActor func run(_ context: FeatureContext) async throws
}

extension Feature {
    func isEqual(to other: any Feature) -> Bool { (other as? Self) == self }
}

public struct CompositionError: LocalizedError, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

protocol AnyNeed {
    var key: ObjectIdentifier { get }
    var name: String { get }
    func fill(_ value: Any)
}

/// A required service. Readable once the feature has loaded, and still readable during its cleanup.
@propertyWrapper
public struct Need<K: ServiceKey>: Equatable, AnyNeed {
    private final class Box { var value: K.Value? }
    private let box = Box()
    public init(_ key: K.Type) {}
    public var wrappedValue: K.Value {
        guard let value = box.value else { preconditionFailure("\(K.name) was read before its feature loaded.") }
        return value
    }
    public static func == (lhs: Need, rhs: Need) -> Bool { true }
    var key: ObjectIdentifier { ObjectIdentifier(K.self) }
    var name: String { K.name }
    func fill(_ value: Any) { box.value = (value as! K.Value) }
}

protocol AnyOptionalNeed {
    var key: ObjectIdentifier { get }
    var name: String { get }
    func fill(_ value: Any?)
}

/// A service a feature uses when it is there and does without when it is not. The feature loads either way, but while
/// the tree names a provider in its realm it waits for that provider, and it loads again whenever the provider is added
/// to the tree, removed from it or replaces its value. The edge is on the map like a need's.
@propertyWrapper
public struct OptionalNeed<K: ServiceKey>: Equatable, AnyOptionalNeed {
    private final class Box { var value: K.Value? }
    private let box = Box()
    public init(_ key: K.Type) {}
    /// Nil when nothing offered the service as the feature loaded.
    public var wrappedValue: K.Value? { box.value }
    public static func == (lhs: OptionalNeed, rhs: OptionalNeed) -> Bool { true }
    var key: ObjectIdentifier { ObjectIdentifier(K.self) }
    var name: String { K.name }
    func fill(_ value: Any?) { box.value = value.map { $0 as! K.Value } }
}

/// A place a running feature can fill and empty at any time. Dependents load and unload to follow it.
public final class Slot<Value> {
    let key: ObjectIdentifier
    let name: String
    weak var runtime: FeatureRuntime?
    var owner: String?
    var generation: UInt64 = 0
    init(key: ObjectIdentifier, name: String) { self.key = key; self.name = name }

    /// Publishes a value. A different value replaces the binding, so consumers of the old one reload.
    @MainActor public func set(_ value: Value) {
        runtime?.publish(owner: owner, generation: generation, key: key, name: name, value: value)
    }

    /// Withdraws the value. Dependents stop admitting work before this returns; their cleanup follows.
    @MainActor public func clear() {
        runtime?.withdraw(owner: owner, generation: generation, key: key)
    }

    /// Waits until no dependent still holds a value this slot offered and later withdrew or replaced,
    /// so the owner can release that value's resources.
    @MainActor public func drained() async {
        await runtime?.drained(owner: owner, key: key)
    }
}

protocol AnyOffer {
    var key: ObjectIdentifier { get }
    var name: String { get }
    @MainActor func attach(_ runtime: FeatureRuntime, owner: String, generation: UInt64)
}

@propertyWrapper
public struct Offer<K: ServiceKey>: Equatable, AnyOffer {
    private let slot: Slot<K.Value>
    public init(_ key: K.Type) { slot = Slot(key: ObjectIdentifier(K.self), name: K.name) }
    public var wrappedValue: Slot<K.Value> { slot }
    public static func == (lhs: Offer, rhs: Offer) -> Bool { true }
    var key: ObjectIdentifier { ObjectIdentifier(K.self) }
    var name: String { K.name }
    @MainActor func attach(_ runtime: FeatureRuntime, owner: String, generation: UInt64) {
        slot.runtime = runtime; slot.owner = owner; slot.generation = generation
    }
}

/// A value handed in by the composition root (a factory, a store, a test double).
/// It never takes part in the comparison that decides whether a feature reloads.
@propertyWrapper
public struct Constant<Value>: Equatable {
    public var wrappedValue: Value
    public init(wrappedValue: Value) { self.wrappedValue = wrappedValue }
    public static func == (lhs: Constant, rhs: Constant) -> Bool { true }
}

/// One entry of the feature tree. The tree is rebuilt from state whenever state changes;
/// a feature that should not exist is simply not returned.
public struct FeatureNode {
    enum Kind {
        case feature
        /// A plugin's place in the tree: its children are its own nodes and its fallback's, and the runtime
        /// keeps one set or the other. It is not a node of its own.
        case plugin(PluginDescriptor, enabled: Bool, declarations: [PluginDeclaration])
    }
    enum Role { case member, fallback }

    public let id: String
    let make: @MainActor () -> any Feature
    let isolates: Set<ObjectIdentifier>
    let isRealm: Bool
    let kind: Kind
    /// Under a plugin node: whether this child belongs to the plugin or to its fallback.
    var role: Role?
    /// Set by the runtime on the top nodes of a mounted subtree: the place it hangs from ("" at the root).
    var mount: String?
    var children: [FeatureNode]

    public init<F: Feature>(_ id: String, isolating: [any CompositionKey.Type] = [],
                            _ make: @escaping @MainActor () -> F,
                            @FeatureTreeBuilder children: () -> [FeatureNode] = { [] }) {
        self.id = id
        isRealm = F.self == RealmFeature.self
        self.make = { make() }
        isolates = Set(isolating.map { ObjectIdentifier($0) })
        kind = .feature
        self.children = children()
    }

    private init(plugin: PluginDescriptor, enabled: Bool, declarations: [PluginDeclaration], children: [FeatureNode]) {
        id = "#" + plugin.id
        make = { RealmFeature() }
        isolates = []
        isRealm = false
        kind = .plugin(plugin, enabled: enabled, declarations: declarations)
        self.children = children
    }

    /// A subtree with its own private copy of the listed services and contributions.
    public static func realm(_ id: String, isolating: [any CompositionKey.Type] = [],
                             @FeatureTreeBuilder _ children: () -> [FeatureNode]) -> FeatureNode {
        FeatureNode(id, isolating: isolating, { RealmFeature() }, children: children)
    }

    /// A plugin's nodes, where they sit in the tree. While the plugin is enabled, and every plugin it `requires` is
    /// enabled here or in an enclosing realm, the runtime mounts `build` and stamps each of its nodes, and the nodes
    /// below them, with the plugin's id; otherwise it mounts `fallback`, stamped as the plugin's fallback. Either way the
    /// place is recorded, so the composer knows where the plugin could be without a list of names. `declares` are the
    /// facts the plugin states about itself in this place, known from the moment the tree is planned and answered
    /// while its nodes are mounted (`PlaceDeclarations`).
    public static func plugin(_ plugin: PluginDescriptor, enabled: Bool, declares: [PluginDeclaration] = [],
                              @FeatureTreeBuilder build: () -> [FeatureNode],
                              @FeatureTreeBuilder fallback: () -> [FeatureNode] = { [] }) -> FeatureNode {
        let members = build().map { node -> FeatureNode in var node = node; node.role = .member; return node }
        let others = fallback().map { node -> FeatureNode in var node = node; node.role = .fallback; return node }
        return FeatureNode(plugin: plugin, enabled: enabled, declarations: declares, children: members + others)
    }

    var pluginKind: (plugin: PluginDescriptor, enabled: Bool)? {
        if case .plugin(let plugin, let enabled, _) = kind { return (plugin, enabled) }
        return nil
    }

    var pluginDeclarations: [PluginDeclaration] {
        if case .plugin(_, _, let declarations) = kind { return declarations }
        return []
    }
}

/// Where a tree declares a plugin: the enclosing realm (its full id, nil outside every realm) and whether its nodes,
/// rather than its fallback's, are mounted there.
public struct PluginPlacement: Equatable, Sendable {
    public let plugin: PluginDescriptor
    public let realm: String?
    /// The plugin's own choice here.
    public let isEnabled: Bool
    /// True when it is enabled and so is every plugin it requires: its nodes are mounted.
    public let isActive: Bool
    /// What the plugin declares about itself here, answered while it is active.
    public let declarations: [PluginDeclaration]

    public init(plugin: PluginDescriptor, realm: String?, isEnabled: Bool, isActive: Bool,
                declarations: [PluginDeclaration] = []) {
        self.plugin = plugin; self.realm = realm; self.isEnabled = isEnabled; self.isActive = isActive
        self.declarations = declarations
    }
}

extension Array where Element == PluginPlacement {
    /// Whether these placements mount the plugin's nodes in `realm` (nil outside every realm).
    public func isActive(_ plugin: PluginDescriptor, in realm: String?) -> Bool {
        contains { $0.plugin.id == plugin.id && $0.realm == realm && $0.isActive }
    }
}

extension Array where Element == FeatureNode {
    /// The same tree without the named features (full path ids) and everything below them.
    public func excluding(_ ids: Set<String>) -> [FeatureNode] {
        guard !ids.isEmpty else { return self }
        func prune(_ nodes: [FeatureNode], parent: String?) -> [FeatureNode] {
            nodes.compactMap { node in
                if node.pluginKind != nil {
                    var kept = node
                    kept.children = prune(node.children, parent: parent)
                    return kept
                }
                let id = parent.map { "\($0)/\(node.id)" } ?? node.id
                guard !ids.contains(id) else { return nil }
                var kept = node
                kept.children = prune(node.children, parent: id)
                return kept
            }
        }
        return prune(self, parent: nil)
    }

    /// Every place this tree declares a plugin, in tree order, read without running anything. A plugin that requires
    /// another is active only where that one is active in the same realm or an enclosing one.
    public var pluginPlacements: [PluginPlacement] { PluginLayout(self).placements }
}

/// Reads where plugins are declared and which are active, before anything is planned.
struct PluginLayout {
    struct Declared {
        let plugin: PluginDescriptor; let realm: String?; let enclosing: [String?]; let enabled: Bool
        let declarations: [PluginDeclaration]
    }
    private(set) var declared: [Declared] = []
    private(set) var active: Set<String> = []

    init(_ tree: [FeatureNode], root: String? = nil, realm: String? = nil, enclosing: [String?] = [nil]) {
        func visit(_ nodes: [FeatureNode], parent: String?, realm: String?, enclosing: [String?]) {
            for node in nodes {
                if let (plugin, enabled) = node.pluginKind {
                    declared.append(Declared(plugin: plugin, realm: realm, enclosing: enclosing, enabled: enabled,
                                             declarations: node.pluginDeclarations))
                    visit(node.children, parent: parent, realm: realm, enclosing: enclosing)
                    continue
                }
                let id = parent.map { "\($0)/\(node.id)" } ?? node.id
                let inner = node.isRealm ? id : realm
                visit(node.children, parent: id, realm: inner, enclosing: node.isRealm ? [id] + enclosing : enclosing)
            }
        }
        visit(tree, parent: root, realm: realm, enclosing: enclosing)
        // A plugin is active where it is enabled and each plugin it requires is active in its realm or one enclosing it.
        var changed = true
        var on = Set<String>()
        while changed {
            changed = false
            for item in declared where item.enabled && !on.contains(Self.key(item.plugin.id, item.realm)) {
                let met = item.plugin.requires.allSatisfy { required in
                    item.enclosing.contains { on.contains(Self.key(required, $0)) }
                }
                if met { on.insert(Self.key(item.plugin.id, item.realm)); changed = true }
            }
        }
        active = on
    }

    static func key(_ plugin: String, _ realm: String?) -> String { (realm ?? "") + "#" + plugin }

    func isActive(_ plugin: PluginDescriptor, in realm: String?) -> Bool { active.contains(Self.key(plugin.id, realm)) }

    var placements: [PluginPlacement] {
        declared.map {
            PluginPlacement(plugin: $0.plugin, realm: $0.realm, isEnabled: $0.enabled, isActive: isActive($0.plugin, in: $0.realm),
                            declarations: $0.declarations)
        }
    }
}

struct RealmFeature: Feature {
    @MainActor func run(_ context: FeatureContext) async throws {}
}

@resultBuilder
public enum FeatureTreeBuilder {
    public static func buildExpression(_ node: FeatureNode) -> [FeatureNode] { [node] }
    public static func buildExpression(_ nodes: [FeatureNode]) -> [FeatureNode] { nodes }
    public static func buildBlock(_ parts: [FeatureNode]...) -> [FeatureNode] { parts.flatMap { $0 } }
    public static func buildOptional(_ part: [FeatureNode]?) -> [FeatureNode] { part ?? [] }
    public static func buildEither(first: [FeatureNode]) -> [FeatureNode] { first }
    public static func buildEither(second: [FeatureNode]) -> [FeatureNode] { second }
    public static func buildArray(_ parts: [[FeatureNode]]) -> [FeatureNode] { parts.flatMap { $0 } }
}
