import Combine
import Foundation

/// A subtree one part of an app sets by itself inside another part's runtime, such as the reader's features under
/// RelayBar's `reader` node. The owner sets its own tree and never rebuilds this one; the subtree is planned with it,
/// hangs under the node at `path` whenever that node is in the owner's tree, and is ignored while it is not.
@MainActor
public final class SubtreeMount {
    public let path: String?
    private weak var runtime: FeatureRuntime?

    init(runtime: FeatureRuntime, path: String?) { self.runtime = runtime; self.path = path }

    /// The runtime this subtree runs in.
    public var featureRuntime: FeatureRuntime? { runtime }

    /// A feature id relative to the subtree as the runtime knows it.
    public func id(_ relative: String) -> String { path.map { "\($0)/\(relative)" } ?? relative }

    /// A realm id relative to the subtree as the runtime knows it.
    public func realm(_ relative: String) -> String { id(relative) }

    /// Replaces the subtree. An invalid tree is rejected and the current one stays in force.
    public func set(_ nodes: [FeatureNode]) throws {
        guard let runtime else { throw CompositionError("The runtime has gone.") }
        try runtime.setMounted(self, nodes)
    }

    public func set(@FeatureTreeBuilder _ nodes: () -> [FeatureNode]) throws { try set(nodes()) }

    /// The status of every feature this subtree set: not the owner's nodes at its place, nor a nested subtree's. Empty
    /// once a later mount at the same place has replaced this one.
    public var statuses: [FeatureStatus] {
        guard let runtime, runtime.isCurrent(self) else { return [] }
        return runtime.statuses(ofMount: path ?? "")
    }

    /// Reports each failed or stuck feature of the subtree once, with its reason, until it recovers.
    public func reportFailures(_ report: @escaping @MainActor (_ id: String, _ reason: String) -> Void) -> AnyCancellable {
        runtime?.reportFailures(ofMount: path ?? "", report) ?? AnyCancellable {}
    }

    /// Takes the subtree out and waits for it to unload, never longer than `deadline`. Returns what did not finish. A
    /// subtree a later mount replaced has nothing of its own left, and returns nothing.
    @discardableResult
    public func unmount(within deadline: Duration = .seconds(20)) async -> [FeatureStatus] {
        guard let runtime, runtime.isCurrent(self) else { return [] }
        do { try set([]) } catch { return statuses }
        await runtime.settled(ofMount: path ?? "", within: deadline)
        return statuses.filter { if case .pending = $0.phase { return false }; return true }
    }
}
