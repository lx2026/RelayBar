import Combine
import Foundation

/// A key many features contribute to and others collect from, such as the file actions a host offers. A realm can
/// isolate it, as it isolates a service; a collector inside sees its realm's entries first and, while the key
/// `inherits`, those of each enclosing realm after them.
public protocol ContributionKey: CompositionKey {
    associatedtype Entry
    /// Whether a collector also sees what enclosing realms were given. True unless the key says otherwise.
    static var inherits: Bool { get }
}

public extension ContributionKey {
    static var inherits: Bool { true }
}

/// One entry as a collector sees it.
public struct Contribution<Entry>: Identifiable {
    /// Unique among the entries one feature gives a key; a nearer realm's entry hides an enclosing one's of the same id.
    public let id: String
    public let value: Entry
    /// Earlier first, within one realm.
    public let order: Int
    /// The full id of the feature that gave it.
    public let contributor: String
}

/// Keeps an entry's contributor from finishing its unload until the holder has let go of what it made from the entry.
@MainActor
public final class ContributionLease {
    private var end: (@MainActor () -> Void)?
    init(_ end: @escaping @MainActor () -> Void) { self.end = end }
    /// Lets go. Later calls do nothing.
    public func release() { end?(); end = nil }
}

/// Ends an observation of a collection.
@MainActor
public final class ContributionObservation {
    private var end: (@MainActor () -> Void)?
    init(_ end: @escaping @MainActor () -> Void) { self.end = end }
    public func cancel() { end?(); end = nil }
}

/// The entries a collector can see, in a stable order, kept current by the runtime. Changes are published
/// synchronously: by the time a contributor's withdrawal returns, every observer has been told.
@MainActor
public final class Contributions<Entry>: ObservableObject {
    @Published public private(set) var all: [Contribution<Entry>] = []
    public var entries: [Entry] { all.map(\.value) }
    public subscript(id: String) -> Entry? { all.first { $0.id == id }?.value }

    private var observers: [UUID: @MainActor ([Contribution<Entry>]) -> Void] = [:]
    var leaseEntry: ((String) -> ContributionLease?)?
    var identities: [ObjectIdentifier] = []

    init() {}

    /// Calls `changed` with the current entries now and again each time they change, until the observation is cancelled.
    public func observe(_ changed: @escaping @MainActor ([Contribution<Entry>]) -> Void) -> ContributionObservation {
        let token = UUID()
        observers[token] = changed
        changed(all)
        return ContributionObservation { [weak self] in self?.observers[token] = nil }
    }

    /// Holds the entry's contributor open until `release`: its unload waits for the lease. Nil when the entry is gone.
    public func lease(_ id: String) -> ContributionLease? { leaseEntry?(id) }

    func publish(_ next: [Contribution<Entry>], identities: [ObjectIdentifier]) {
        guard identities != self.identities else { return }
        self.identities = identities
        all = next
        for observer in Array(observers.values) { observer(next) }
    }
}

/// What a running feature uses to give entries to a key. Each entry lives as long as the feature's load: it is
/// revoked when the feature is withdrawn, and the feature does not finish unloading while a lease on it is held.
public final class Contributor<Entry> {
    let key: ObjectIdentifier
    let name: String
    weak var runtime: FeatureRuntime?
    var owner: String?
    var generation: UInt64 = 0
    init(key: ObjectIdentifier, name: String) { self.key = key; self.name = name }

    /// Gives an entry. Throws when the feature is not running or has already given an entry with this id.
    @MainActor public func add(_ value: Entry, id: String, order: Int = 0) throws {
        guard let runtime else { throw CompositionError("\(name) was given an entry before its feature loaded.") }
        try runtime.contribute(owner: owner, generation: generation, key: key, name: name, id: id, order: order,
                               value: value)
    }

    /// Takes an entry back at once.
    @MainActor public func remove(_ id: String) {
        runtime?.withdrawContribution(owner: owner, generation: generation, key: key, id: id)
    }
}

extension Contributor where Entry: Identifiable, Entry.ID == String {
    /// Gives an entry under its own id.
    @MainActor public func add(_ value: Entry, order: Int = 0) throws { try add(value, id: value.id, order: order) }
}

protocol AnyContribute {
    var key: ObjectIdentifier { get }
    var name: String { get }
    var inherits: Bool { get }
    @MainActor func attach(_ runtime: FeatureRuntime, owner: String, generation: UInt64)
}

/// What a feature gives to a contribution key. Its entries go into the realm that isolates the key, or the root.
@propertyWrapper
public struct Contribute<K: ContributionKey>: Equatable, AnyContribute {
    private let contributor: Contributor<K.Entry>
    public init(_ key: K.Type) { contributor = Contributor(key: ObjectIdentifier(K.self), name: K.name) }
    public var wrappedValue: Contributor<K.Entry> { contributor }
    public static func == (lhs: Contribute, rhs: Contribute) -> Bool { true }
    var key: ObjectIdentifier { ObjectIdentifier(K.self) }
    var name: String { K.name }
    var inherits: Bool { K.inherits }
    @MainActor func attach(_ runtime: FeatureRuntime, owner: String, generation: UInt64) {
        contributor.runtime = runtime; contributor.owner = owner; contributor.generation = generation
    }
}

protocol AnyCollect {
    var key: ObjectIdentifier { get }
    var name: String { get }
    var inherits: Bool { get }
    @MainActor func fill(_ runtime: FeatureRuntime, slot: FeatureRuntime.SlotID)
}

/// What a feature collects from a contribution key. A collector never waits for entries: it loads at once and sees them
/// come and go through `Contributions`.
@propertyWrapper
public struct Collect<K: ContributionKey>: Equatable, AnyCollect {
    private final class Box { var value: Contributions<K.Entry>? }
    private let box = Box()
    public init(_ key: K.Type) {}
    public var wrappedValue: Contributions<K.Entry> {
        guard let value = box.value else { preconditionFailure("\(K.name) was read before its feature loaded.") }
        return value
    }
    public static func == (lhs: Collect, rhs: Collect) -> Bool { true }
    var key: ObjectIdentifier { ObjectIdentifier(K.self) }
    var name: String { K.name }
    var inherits: Bool { K.inherits }
    @MainActor func fill(_ runtime: FeatureRuntime, slot: FeatureRuntime.SlotID) {
        box.value = runtime.collection(K.self, slot: slot)
    }
}
