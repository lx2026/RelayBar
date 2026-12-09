import Foundation

/// A fact a plugin states about itself that needs nothing loaded: a kind of file it adds, that a place saves data, the
/// palette a place draws with, a page it gives. It is known the moment the tree is planned, before any feature loads,
/// so a screen that asks it is right on its first paint and never waits for a node.
public protocol DeclarationKey: CompositionKey {
    associatedtype Value: Hashable & Sendable
}

/// One value a plugin declares under a key, given where the tree places the plugin
/// (`FeatureNode.plugin(_:enabled:declares:build:fallback:)`).
public struct PluginDeclaration: Hashable, @unchecked Sendable {
    let key: ObjectIdentifier
    let name: String
    /// Always a `Sendable` value: `declare` takes only `K.Value`.
    let value: AnyHashable

    /// Declares `value` under `key`.
    public static func declare<K: DeclarationKey>(_ key: K.Type, _ value: K.Value) -> PluginDeclaration {
        PluginDeclaration(key: ObjectIdentifier(K.self), name: K.name, value: AnyHashable(value))
    }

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

    /// Every value of `key` that the plugins whose nodes are mounted here declare, in tree order.
    public func values<K: DeclarationKey>(_ key: K.Type) -> [K.Value] {
        placements.filter(\.isActive).flatMap { $0.declarations.compactMap { $0.value(K.self) } }
    }

    /// Every value of `key` that a plugin placed here declares, mounted or not: what this place could have.
    public func placed<K: DeclarationKey>(_ key: K.Type) -> [K.Value] {
        placements.flatMap { $0.declarations.compactMap { $0.value(K.self) } }
    }

    /// Whether a plugin whose nodes are mounted here declares `value` under `key`.
    public func contains<K: DeclarationKey>(_ key: K.Type, _ value: K.Value) -> Bool { values(key).contains(value) }

    /// Whether a plugin whose nodes are mounted here declares anything under `key`.
    public func declares<K: DeclarationKey>(_ key: K.Type) -> Bool { !values(key).isEmpty }

    /// The plugin placed here, mounted or not, that declares `value` under `key`: which plugin gives it in this place.
    public func declaring<K: DeclarationKey>(_ key: K.Type, _ value: K.Value) -> PluginDescriptor? {
        placements.first { $0.declarations.contains { $0.value(K.self) == value } }?.plugin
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
