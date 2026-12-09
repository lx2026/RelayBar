import Foundation

/// Settings a plugin (or another part of an app, such as one preview format) owns: one `Codable` value under the
/// owner's id, app-wide or for one scope such as a host. Only a value that differs from its default is stored.
public protocol PluginSettingsKey {
    associatedtype Value: Codable & Equatable & Sendable
    /// The owner's id: a plugin's id, or the id of the part of the app that owns the value.
    static var owner: String { get }
    static var defaultValue: Value { get }
}

/// Every plugin's settings in one preference document: `shared` app-wide, `scoped` per host (or other scope).
/// Forgetting a scope forgets every plugin's settings for it at once.
public struct PluginSettings: Codable, Equatable, Sendable {
    public private(set) var shared: [String: SettingsValue] { didSet { decoded = Decoded() } }
    public private(set) var scoped: [String: [String: SettingsValue]] { didSet { decoded = Decoded() } }
    /// Each value as read once, so a read decodes the stored JSON only the first time. Copies share it until one of
    /// them changes, which gives that copy an empty one.
    private var decoded = Decoded()

    public init() { shared = [:]; scoped = [:] }

    public static func == (lhs: PluginSettings, rhs: PluginSettings) -> Bool {
        lhs.shared == rhs.shared && lhs.scoped == rhs.scoped
    }

    /// How many values have been decoded from their stored JSON since this copy last changed.
    var decodeCount: Int { decoded.count }

    public var isEmpty: Bool { shared.isEmpty && scoped.isEmpty }

    public subscript<K: PluginSettingsKey>(_ key: K.Type) -> K.Value {
        get { decoded.value(K.Value.self, owner: K.owner, scope: nil, from: shared[K.owner]) ?? K.defaultValue }
        set { shared[K.owner] = Self.stored(newValue, default: K.defaultValue) }
    }

    public subscript<K: PluginSettingsKey>(_ key: K.Type, scope scope: String) -> K.Value {
        get { decoded.value(K.Value.self, owner: K.owner, scope: scope, from: scoped[scope]?[K.owner]) ?? K.defaultValue }
        set {
            var values = scoped[scope] ?? [:]
            values[K.owner] = Self.stored(newValue, default: K.defaultValue)
            scoped[scope] = values.isEmpty ? nil : values
        }
    }

    /// The value an owner named at run time keeps, such as one preview format of several: app-wide, or for `scope`.
    public func value<V: Codable & Equatable>(owner: String, scope: String? = nil, default fallback: V) -> V {
        let stored = scope.map { scoped[$0]?[owner] } ?? shared[owner]
        return decoded.value(V.self, owner: owner, scope: scope, from: stored) ?? fallback
    }

    /// Stores an owner's value; its default is not stored.
    public mutating func set<V: Codable & Equatable>(_ value: V, owner: String, scope: String? = nil, default fallback: V) {
        let stored = Self.stored(value, default: fallback)
        guard let scope else { shared[owner] = stored; return }
        var values = scoped[scope] ?? [:]
        values[owner] = stored
        scoped[scope] = values.isEmpty ? nil : values
    }

    /// The owners with an app-wide value.
    public var owners: [String] { shared.keys.sorted() }

    /// Every scope that holds a value for `key`, with that value.
    public func scopes<K: PluginSettingsKey>(_ key: K.Type) -> [String: K.Value] {
        var found: [String: K.Value] = [:]
        for (scope, values) in scoped {
            found[scope] = decoded.value(K.Value.self, owner: K.owner, scope: scope, from: values[K.owner])
        }
        return found
    }

    /// Forgets every plugin's settings for one scope.
    public mutating func forget(scope: String) { scoped[scope] = nil }

    /// Forgets one owner's settings everywhere, such as a plugin that no longer exists.
    public mutating func forget(owner: String) {
        shared[owner] = nil
        scoped = scoped.compactMapValues { values in
            var values = values
            values[owner] = nil
            return values.isEmpty ? nil : values
        }
    }

    private static func stored<V: Codable & Equatable>(_ value: V, default: V) -> SettingsValue? {
        value == `default` ? nil : try? SettingsValue(value)
    }

    private enum CodingKeys: String, CodingKey { case shared, scoped }

    /// The values decoded so far, by scope, owner and type. A lock keeps it safe to read from any thread.
    private final class Decoded: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String: Any] = [:]
        var count: Int { lock.withLock { values.count } }

        func value<V: Decodable>(_ type: V.Type, owner: String, scope: String?, from stored: SettingsValue?) -> V? {
            guard let stored else { return nil }
            let key = (scope ?? "") + "\u{0}" + owner + "\u{0}" + String(reflecting: V.self)
            if let found = lock.withLock({ values[key] }) { return found as? V }
            let value = try? stored.decode(V.self)
            lock.withLock { values[key] = value as Any }
            return value
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        shared = try container.decodeIfPresent([String: SettingsValue].self, forKey: .shared) ?? [:]
        scoped = try container.decodeIfPresent([String: [String: SettingsValue]].self, forKey: .scoped) ?? [:]
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if !shared.isEmpty { try container.encode(shared, forKey: .shared) }
        if !scoped.isEmpty { try container.encode(scoped, forKey: .scoped) }
    }
}

/// One stored value, kept as the JSON it encodes to, so the document compares and saves without knowing its type.
public enum SettingsValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    /// A whole number, kept exactly: a byte limit may be as large as `Int64.max`.
    case integer(Int64)
    case number(Double)
    case string(String)
    case array([SettingsValue])
    case object([String: SettingsValue])

    init<V: Encodable>(_ value: V) throws {
        self = try JSONDecoder().decode(SettingsValue.self, from: JSONEncoder().encode(value))
    }

    func decode<V: Decodable>(_ type: V.Type) throws -> V {
        try JSONDecoder().decode(V.self, from: JSONEncoder().encode(self))
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Int64.self) { self = .integer(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([SettingsValue].self) { self = .array(value) }
        else { self = .object(try container.decode([String: SettingsValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .integer(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}

/// A preference document that holds plugin settings.
public protocol PluginSettingsDocument {
    var pluginSettings: PluginSettings { get set }
}

extension PreferenceStore where Value: PluginSettingsDocument {
    /// A plugin's settings, app-wide or for one scope.
    public func settings<K: PluginSettingsKey>(_ key: K.Type, scope: String? = nil) -> K.Value {
        scope.map { value.pluginSettings[key, scope: $0] } ?? value.pluginSettings[key]
    }

    /// Changes a plugin's settings, validated and written as every edit is.
    public func update<K: PluginSettingsKey>(_ key: K.Type, scope: String? = nil,
                                             _ change: (inout K.Value) throws -> Void) throws {
        try update { document in
            var current = scope.map { document.pluginSettings[key, scope: $0] } ?? document.pluginSettings[key]
            try change(&current)
            if let scope { document.pluginSettings[key, scope: scope] = current } else { document.pluginSettings[key] = current }
        }
    }
}
