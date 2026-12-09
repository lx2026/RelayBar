import Combine
import Composition
import Foundation

// The one place ReaderCore meets the kernel's contributions. The kernel's key that many features provide to and one
// collects from (Task 120, item 1) is being built beside this target; until it lands, ReaderCore declares its keys
// against `ReaderContributionKey` and collects through `ReaderContributions`, both here. When the kernel lands, this file
// alone changes: the key becomes the kernel's, and the collector its port.

/// A kind of entry the reader's extensions contribute and the reader collects, such as file kinds or page tools.
public protocol ReaderContributionKey {
    associatedtype Entry: Identifiable
    static var name: String { get }
}

public extension ReaderContributionKey {
    static var name: String { String(describing: Self.self) }
}

/// What a collector offers its readers: the entries in contribution order, and a signal when they change.
@MainActor
public protocol ReaderContributionPort<Entry>: AnyObject {
    associatedtype Entry: Identifiable
    var entries: [Entry] { get }
    var changes: AnyPublisher<Void, Never> { get }
}

/// Collects the entries of one key. Each entry lives exactly as long as the feature that gave it: it is withdrawn when
/// that feature's scope closes. A second entry with an id already present is refused, as the preview registry refuses
/// a second format of the same id, so the second feature fails to load with the reason.
@MainActor
public final class ReaderContributions<Key: ReaderContributionKey>: ObservableObject, ReaderContributionPort {
    public typealias Entry = Key.Entry
    private struct Held { let token: UUID; let owner: String; let entry: Entry }
    private var held: [Held] = [] { didSet { objectWillChange.send(); subject.send() } }
    private let subject = PassthroughSubject<Void, Never>()

    public init() {}

    public var entries: [Entry] { held.map(\.entry) }
    public var changes: AnyPublisher<Void, Never> { subject.eraseToAnyPublisher() }
    /// The feature that gave each entry, by entry id: the edge the Feature Map draws.
    public var owners: [Entry.ID: String] { Dictionary(held.map { ($0.entry.id, $0.owner) }, uniquingKeysWith: { a, _ in a }) }

    /// Adds `entry` for as long as `context`'s feature runs.
    public func add(_ entry: Entry, in context: FeatureContext) throws {
        guard !held.contains(where: { $0.entry.id == entry.id }) else {
            throw CompositionError("\(Key.name): \(entry.id) is already contributed.")
        }
        let token = UUID()
        held.append(Held(token: token, owner: context.id, entry: entry))
        do {
            try context.effect("\(Key.name) \(entry.id)", cancel: { [weak self] in self?.remove(token) }) { [weak self] in
                self?.remove(token)
            }
        } catch { remove(token); throw error }
    }

    private func remove(_ token: UUID) {
        guard held.contains(where: { $0.token == token }) else { return }
        held.removeAll { $0.token == token }
    }
}
