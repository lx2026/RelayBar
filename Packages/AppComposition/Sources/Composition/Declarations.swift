import Foundation

/// A fact a plugin states about itself that needs nothing loaded: a kind of file it adds, that a place saves data, the
/// palette a place draws with, a page it gives. It is known the moment the tree is planned, before any feature loads,
/// so a screen that asks it is right on its first paint and never waits for a node.
///
/// A key names a capability, not a plugin: any plugin may declare it, and code that reads it gets the same answer
/// whichever plugin gave it. While a plugin's nodes are mounted its declarations count, whatever phase those nodes are
/// in, and the Plugins screens report them as in effect beside each node's status (`PluginReport`).
public protocol DeclarationKey: CompositionKey {
    associatedtype Value: Hashable & Sendable
    /// What a declared value does, in a few words a person reads on a Plugins screen, such as "Saves data".
    static func describe(_ value: Value) -> String
}

public extension DeclarationKey {
    static func describe(_ value: Value) -> String { "\(name): \(value)" }
}

/// Something a person can do through a plugin that no code reads as a declared value, in the plugin's own words, such
/// as "Deletes files with Undo": declared with the node it needs, so that while that node is down the Plugins screens
/// say it is not working, as they do for every effect a plugin declares.
public enum PluginEffect: DeclarationKey {
    public typealias Value = String
    public static func describe(_ value: String) -> String { value }
}

/// One value a plugin declares under a key, given where the tree places the plugin
/// (`FeatureNode.plugin(_:enabled:declares:build:fallback:)`), and whether what it does holds from the declaration
/// alone or needs one of the plugin's nodes to run.
public struct PluginDeclaration: Hashable, @unchecked Sendable {
    let key: ObjectIdentifier
    /// The key's name, such as `SavesData`.
    public let name: String
    /// Always a `Sendable` value: `declare` takes only `K.Value`.
    let value: AnyHashable
    /// What it does, as the key describes the value.
    public let text: String
    /// The id the plugin gives the node its effect needs, such as `preview.notebook`; nil when the effect holds from the
    /// declaration alone. While that node of the plugin, in the same place, is not running (it failed, is stuck or is
    /// still loading), the effect is not working, and the Plugins screens say so with the node's reason.
    public let needs: String?

    /// Declares `value` under `key`, its effect holding from the declaration alone: what reads it acts on it whatever
    /// phase the plugin's nodes are in.
    public static func declare<K: DeclarationKey>(_ key: K.Type, _ value: K.Value) -> PluginDeclaration {
        PluginDeclaration(key: ObjectIdentifier(K.self), name: K.name, value: AnyHashable(value), text: K.describe(value),
                          needs: nil)
    }

    /// Declares `value` under `key`, its effect needing the plugin's node `node` (the id the plugin gives it) to run in
    /// the same place.
    public static func declare<K: DeclarationKey>(_ key: K.Type, _ value: K.Value, needs node: String) -> PluginDeclaration {
        PluginDeclaration(key: ObjectIdentifier(K.self), name: K.name, value: AnyHashable(value), text: K.describe(value),
                          needs: node)
    }

    /// The same declaration, described as `text`: where two apps declare one effect under different keys (the Mac a
    /// notebook's extension it renders, mobile the notebook kind), the shared plugin gives both one wording.
    public func worded(_ text: String) -> PluginDeclaration {
        PluginDeclaration(key: key, name: name, value: value, text: text, needs: needs)
    }

    /// Declares `value` under `key` with words of its own for what it does, where the key's `describe` would have only
    /// the value and a person knows the thing by something else, such as the extensions a kind addition adds.
    public static func declare<K: DeclarationKey>(_ key: K.Type, _ value: K.Value, describedAs text: String,
                                                  needs node: String? = nil) -> PluginDeclaration {
        PluginDeclaration(key: ObjectIdentifier(K.self), name: K.name, value: AnyHashable(value), text: text, needs: node)
    }

    /// Whether it is a value of `key`.
    public func isDeclared<K: DeclarationKey>(under key: K.Type) -> Bool { self.key == ObjectIdentifier(K.self) }

    /// The value, if it was declared under `key`.
    public func value<K: DeclarationKey>(_ key: K.Type) -> K.Value? {
        guard self.key == ObjectIdentifier(K.self) else { return nil }
        return value.base as? K.Value
    }
}

/// What the plugins the tree places in one place declare: the realm's own placements (nil for outside every realm).
/// A screen asks this, "what kind is this file", "does this place save data", and gets the same answer whichever
/// plugin gave it; it never names a plugin and never waits for one to load.
public struct PlaceDeclarations: Equatable, Sendable {
    public let realm: String?
    /// The placements in this realm, in tree order.
    let placements: [PluginPlacement]

    public init(realm: String?, placements: [PluginPlacement]) {
        self.realm = realm
        self.placements = placements.filter { $0.realm == realm }
    }

    /// True when the tree places no plugin here.
    public var isEmpty: Bool { placements.isEmpty }

    /// The placements whose declarations count here: each plugin whose nodes are mounted, whatever phase its nodes are
    /// in. Every answer below, and what a Plugins screen reports as in effect, is read from these.
    private var inForce: [PluginPlacement] { placements.filter(\.isActive) }

    /// Every value of `key` that the plugins whose nodes are mounted here declare, in tree order.
    public func values<K: DeclarationKey>(_ key: K.Type) -> [K.Value] {
        inForce.flatMap { $0.declarations.compactMap { $0.value(K.self) } }
    }

    /// What `plugin` declares that counts here now: the same declarations every answer of this place reads. Empty
    /// while its nodes are not mounted here.
    public func inEffect(of plugin: PluginDescriptor) -> [PluginDeclaration] {
        inForce.filter { $0.plugin.id == plugin.id }.flatMap(\.declarations)
    }

    /// The plugins whose declarations under `key` count here, in tree order: who is in effect for a capability.
    public func plugins<K: DeclarationKey>(declaring key: K.Type) -> [PluginDescriptor] {
        inForce.filter { $0.declarations.contains { $0.isDeclared(under: key) } }.map(\.plugin)
    }

    /// The plugins whose declarations under the same key as `declaration` count here, in tree order.
    public func plugins(declaringKeyOf declaration: PluginDeclaration) -> [PluginDescriptor] {
        inForce.filter { $0.declarations.contains { $0.key == declaration.key } }.map(\.plugin)
    }

    /// Every value of `key` that a plugin placed here declares, mounted or not: what this place could have.
    public func placed<K: DeclarationKey>(_ key: K.Type) -> [K.Value] {
        placements.flatMap { $0.declarations.compactMap { $0.value(K.self) } }
    }

    /// Whether a plugin whose nodes are mounted here declares `value` under `key`.
    public func contains<K: DeclarationKey>(_ key: K.Type, _ value: K.Value) -> Bool { values(key).contains(value) }

    /// Whether a plugin whose nodes are mounted here declares anything under `key`.
    public func declares<K: DeclarationKey>(_ key: K.Type) -> Bool { !values(key).isEmpty }

    /// The plugin placed here that declares `value` under `key`: which plugin gives it in this place. One whose nodes
    /// are mounted comes first; otherwise the first placed, mounted or not.
    public func declaring<K: DeclarationKey>(_ key: K.Type, _ value: K.Value) -> PluginDescriptor? {
        let giving = placements.filter { $0.declarations.contains { $0.value(K.self) == value } }
        return (giving.first(where: \.isActive) ?? giving.first)?.plugin
    }

    /// The plugin placed here, but not mounted, that would declare `value` under `key` if it were: what a notice
    /// names while it is off. Nil when one that is mounted declares it, or none placed here would.
    public func missing<K: DeclarationKey>(_ key: K.Type, _ value: K.Value) -> PluginDescriptor? {
        guard !contains(key, value) else { return nil }
        return placements.first { placement in
            !placement.isActive && placement.declarations.contains { $0.value(K.self) == value }
        }?.plugin
    }
}

extension Array where Element == PluginPlacement {
    /// What the plugins placed in `realm` declare.
    public func declarations(in realm: String?) -> PlaceDeclarations { PlaceDeclarations(realm: realm, placements: self) }
}

extension Array where Element == FeatureNode {
    /// What the plugins this tree places in `realm` declare, read without running anything: for a place whose tree is
    /// not set yet.
    public func declarations(in realm: String?) -> PlaceDeclarations { pluginPlacements.declarations(in: realm) }
}

protocol AnyDeclared {
    var key: ObjectIdentifier { get }
    func fill(_ values: [AnyHashable])
}

/// What the plugins mounted in a feature's own realm declare under a key, read as the feature loads. It is known when
/// the tree is planned, so the feature never waits for those plugins' nodes, and it loads again only when a new tree
/// changes what is declared there, as when a person switches a plugin.
@propertyWrapper
public struct Declared<K: DeclarationKey>: Equatable, AnyDeclared {
    private final class Box { var values: [K.Value]? }
    private let box = Box()
    public init(_ key: K.Type) {}
    /// In tree order.
    public var wrappedValue: [K.Value] {
        guard let values = box.values else { preconditionFailure("\(K.name) was read before its feature loaded.") }
        return values
    }
    public static func == (lhs: Declared, rhs: Declared) -> Bool { true }
    var key: ObjectIdentifier { ObjectIdentifier(K.self) }
    func fill(_ values: [AnyHashable]) { box.values = values.compactMap { $0.base as? K.Value } }
}

extension Array where Element == PluginPlacement {
    /// The values declared under `key` by the plugins mounted in `realm`, in tree order, unwrapped from no type.
    func declaredValues(_ key: ObjectIdentifier, in realm: String?) -> [AnyHashable] {
        filter { $0.realm == realm && $0.isActive }.flatMap { $0.declarations.filter { $0.key == key }.map(\.value) }
    }
}
