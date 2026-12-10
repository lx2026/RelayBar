import Combine
import Foundation

/// A key many features contribute to and others collect from, such as the file actions a host offers. A realm can
/// isolate it, as it isolates a service; a collector inside sees its realm's entries first and, while the key
/// `inherits`, those of each enclosing realm after them.
public protocol ContributionKey: CompositionKey {
    associatedtype Entry
    /// Whether a collector also sees what enclosing realms were given. True unless the key says otherwise.
    static var inherits: Bool { get }
    /// What an entry claims besides its id, such as the file extensions a preview format serves. Two entries of one
    /// realm may not share an id or a claim: the one whose feature comes later in the tree is refused and that feature
    /// fails, saying which feature gave the entry first. A claim may end in finer detail after a unit separator
    /// (U+001F), which the reason leaves out. Nothing by default.
    static func claims(of entry: Entry) -> Set<String>
    /// Whether claims are also compared across realms: when true and the key inherits, an entry may not share a claim
    /// with one of another id in an enclosing realm or a realm inside, which a collector sees beside it, by the same
    /// rule. False unless the key says otherwise, so an inner realm may claim on its own.
    static var claimsAcrossRealms: Bool { get }
    /// Why an entry cannot be given at all, whatever else is given, such as a button with no picture; nil to take it.
    /// The feature that gives it fails with the reason. Nothing is refused by default.
    static func refusal(of entry: Entry) -> String?
    /// Why an entry cannot be given by a switchable plugin, though the app itself may give it, such as a shortcut only
    /// the app's own menu bar carries; nil to take it. The plugin's feature fails with the reason, which its Plugins
    /// screen shows. Nothing is refused by default.
    static func refusalFromAPlugin(of entry: Entry) -> String?
    /// Whether a refusal over shared claims is said by the claims themselves, such as a key a person presses (⌘Q),
    /// rather than by the kind of entry (`plainName`). False unless the key says otherwise.
    static var refusalNamesClaims: Bool { get }
}

public extension ContributionKey {
    static var inherits: Bool { true }
    static var claimsAcrossRealms: Bool { false }
    static func claims(of entry: Entry) -> Set<String> { [] }
    static func refusal(of entry: Entry) -> String? { nil }
    static func refusalFromAPlugin(of entry: Entry) -> String? { nil }
    static var refusalNamesClaims: Bool { false }
}

/// An entry that says what it claims, so every key of it refuses a second entry with the same claim.
public protocol ClaimingEntry {
    var claims: Set<String> { get }
    /// Why the entry cannot be given at all; nil by default.
    var refusal: String? { get }
    /// Why a switchable plugin cannot give the entry, though the app itself may; nil by default.
    var refusalFromAPlugin: String? { get }
}

public extension ClaimingEntry {
    var refusal: String? { nil }
    var refusalFromAPlugin: String? { nil }
}

public extension ContributionKey where Entry: ClaimingEntry {
    static func claims(of entry: Entry) -> Set<String> { entry.claims }
    static func refusal(of entry: Entry) -> String? { entry.refusal }
    static func refusalFromAPlugin(of entry: Entry) -> String? { entry.refusalFromAPlugin }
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
/// Released when the holder lets go of it, if not before.
@MainActor
public final class ContributionLease {
    private var end: (@MainActor () -> Void)?
    init(_ end: @escaping @MainActor () -> Void) { self.end = end }
    /// Lets go. Later calls do nothing.
    public func release() { end?(); end = nil }
    isolated deinit { end?() }
}

/// Ends an observation of a collection. Cancelled when the holder lets go of it, if not before.
@MainActor
public final class ContributionObservation {
    private var end: (@MainActor () -> Void)?
    init(_ end: @escaping @MainActor () -> Void) { self.end = end }
    public func cancel() { end?(); end = nil }
    isolated deinit { end?() }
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

    /// How many observations are open; a holder that loads again must not leave its old one behind.
    var observerCount: Int { observers.count }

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
    let plainName: String
    let claims: (Entry) -> Set<String>
    let refusal: (Entry) -> String?
    let refusalFromAPlugin: (Entry) -> String?
    let namesClaims: Bool
    weak var runtime: FeatureRuntime?
    var owner: String?
    var generation: UInt64 = 0
    init(key: ObjectIdentifier, name: String, plainName: String, claims: @escaping (Entry) -> Set<String>,
         refusal: @escaping (Entry) -> String? = { _ in nil }, refusalFromAPlugin: @escaping (Entry) -> String? = { _ in nil },
         namesClaims: Bool = false) {
        self.key = key; self.name = name; self.plainName = plainName; self.claims = claims; self.refusal = refusal
        self.refusalFromAPlugin = refusalFromAPlugin; self.namesClaims = namesClaims
    }

    /// Gives an entry. A collector lists entries by `order`, then by id. Throws when the feature is not running, or
    /// when the entry's id or a claim is already given in this realm by this feature or by one earlier in the tree;
    /// the feature then fails with that reason. A feature later in the tree that gave it first fails instead.
    ///
    /// Across realms, an entry may not take the id of one an enclosing realm's collectors also see, unless it says
    /// so: `replacesOuter` hides the enclosing entry of the same id, and only when both come from the same plugin (or
    /// both from the app itself) or the enclosing entry's `replaceableBy` names this entry's plugin. Any other such
    /// clash fails the nearer entry's feature, with its reason, as a clash within a realm does.
    @MainActor public func add(_ value: Entry, id: String, order: Int = 0, replacesOuter: Bool = false,
                               replaceableBy: Set<String> = []) throws {
        guard let runtime else { throw CompositionError("\(name) was given an entry before its feature loaded.") }
        if let reason = refusal(value) { throw CompositionError("\(name) entry \(id) is refused: \(reason)") }
        try runtime.contribute(owner: owner, generation: generation, key: key, name: name, plainName: plainName,
                               id: id, order: order,
                               claims: claims(value), value: value,
                               replacing: .init(replacesOuter: replacesOuter, replaceableBy: replaceableBy),
                               refusedFromAPlugin: refusalFromAPlugin(value), namesClaims: namesClaims)
    }

    /// Takes an entry back at once.
    @MainActor public func remove(_ id: String) {
        runtime?.withdrawContribution(owner: owner, generation: generation, key: key, id: id)
    }
}

extension Contributor where Entry: Identifiable, Entry.ID == String {
    /// Gives an entry under its own id.
    @MainActor public func add(_ value: Entry, order: Int = 0, replacesOuter: Bool = false,
                               replaceableBy: Set<String> = []) throws {
        try add(value, id: value.id, order: order, replacesOuter: replacesOuter, replaceableBy: replaceableBy)
    }
}

protocol AnyContribute {
    var key: ObjectIdentifier { get }
    var name: String { get }
    var inherits: Bool { get }
    var claimsAcrossRealms: Bool { get }
    @MainActor func attach(_ runtime: FeatureRuntime, owner: String, generation: UInt64)
}

/// What a feature gives to a contribution key. Its entries go into the realm that isolates the key, or the root.
@propertyWrapper
public struct Contribute<K: ContributionKey>: Equatable, AnyContribute {
    private let contributor: Contributor<K.Entry>
    public init(_ key: K.Type) {
        contributor = Contributor(key: ObjectIdentifier(K.self), name: K.name, plainName: K.plainName,
                                  claims: { K.claims(of: $0) }, refusal: { K.refusal(of: $0) },
                                  refusalFromAPlugin: { K.refusalFromAPlugin(of: $0) }, namesClaims: K.refusalNamesClaims)
    }
    public var wrappedValue: Contributor<K.Entry> { contributor }
    public static func == (lhs: Contribute, rhs: Contribute) -> Bool { true }
    var key: ObjectIdentifier { ObjectIdentifier(K.self) }
    var name: String { K.name }
    var inherits: Bool { K.inherits }
    var claimsAcrossRealms: Bool { K.claimsAcrossRealms }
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
