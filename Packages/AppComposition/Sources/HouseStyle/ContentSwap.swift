import Combine
import SwiftUI
import Foundation

/// One file replacing another in a viewer (Task 119). What was on show stays until the new content can be shown, and
/// then the two cross-fade; only when the new content is not ready after `Motion.spinnerDelay` does the old content go
/// and the spinner come. A quick load never shows a spinner and never leaves the viewer empty.
///
/// The viewer says which content it wants (`show`) and when that content can be drawn (`ready`); it draws the content
/// it was given in `shown` while `phase` is `.holding`, the spinner while `.waiting`, and the wanted content once
/// `.shown`. How each part fades is the viewer's: the swap only says which part is on show.
@MainActor public final class ContentSwap<ID: Hashable>: ObservableObject {
    public enum Phase: Equatable, Sendable {
        /// The wanted content is on show.
        case shown
        /// The wanted content is loading; what was on show before stays, without a spinner.
        case holding
        /// The wanted content has taken longer than the wait; the spinner is on show.
        case waiting
    }

    @Published public private(set) var phase: Phase = .shown
    /// The content the viewer wants on show.
    @Published public private(set) var wanted: ID?
    /// The content last made ready: the wanted content once `.shown`, the old content while `.holding`.
    @Published public private(set) var shown: ID?
    private let delay: TimeInterval
    private let sleep: @Sendable (TimeInterval) async throws -> Void
    private var timer: Task<Void, Never>?

    /// `delay` is how long the old content may stay before the spinner; `sleep` waits it out, and tests end it at will.
    public init(delay: TimeInterval = Motion.spinnerDelay,
                sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Motion.spinnerWait($0) }) {
        self.delay = delay; self.sleep = sleep
    }

    /// The viewer wants `id` on show. `ready` says it can be drawn at once, as for content already loaded.
    public func show(_ id: ID?, ready: Bool = false) {
        guard id != wanted || (ready && phase != .shown) else { return }
        wanted = id
        timer?.cancel(); timer = nil
        if ready || id == nil {
            reveal()
            return
        }
        // Nothing to keep on show: the viewer waits without a spinner, then shows the spinner, as with old content.
        phase = .holding
        let delay = delay, sleep = sleep
        timer = Task { [weak self] in
            try? await sleep(delay)
            guard !Task.isCancelled, let self, phase == .holding else { return }
            phase = .waiting
        }
    }

    /// `id` can now be drawn. Ignored unless it is the content wanted.
    public func ready(_ id: ID) {
        guard id == wanted, phase != .shown || shown != id else { return }
        reveal()
    }

    /// The wanted content went away without being drawn, as after a failure: the old content is no longer kept.
    public func abandon() {
        guard phase != .shown else { return }
        timer?.cancel(); timer = nil
        shown = nil
        if phase == .holding { phase = .waiting }
    }

    private func reveal() {
        timer?.cancel(); timer = nil
        shown = wanted
        phase = .shown
    }

    /// Resolve this before SwiftUI diffs the layers. During A → B → C, A is
    /// still the last drawn page until either replacement reports ready.
    public func predecessor(for next: ID) -> ID? {
        guard phase != .waiting, shown != next else { return nil }
        return shown
    }

    /// Whether the old content is still on show in place of the wanted one.
    public var isHolding: Bool { phase == .holding && shown != nil }
}

/// What a page shown through `HeldSwap` uses to say it can be drawn.
public struct ContentSwapSlot {
    public var ready: @MainActor () -> Void
    public init(ready: @escaping @MainActor () -> Void) { self.ready = ready }
}

public extension EnvironmentValues {
    /// Set by `HeldSwap` for the page it is waiting on; elsewhere it does nothing.
    @Entry var contentSwap = ContentSwapSlot(ready: {})
}

/// Pages that replace each other in one place, such as the iPad reader's files: the page before stays until the next
/// says it is ready through `contentSwap`, then the next fades in over it. If that takes longer than
/// `Motion.spinnerDelay`, the page before fades out and the next shows its own loading state. `waits` says which pages
/// report; any other is shown at once.
public struct HeldSwap<ID: Hashable, Content: View>: View {
    let id: ID
    let waits: (ID) -> Bool
    let drawsWhileHeld: (ID) -> Bool
    let content: (ID) -> Content
    @StateObject private var swap = ContentSwap<ID>()
    @State private var outgoing: ID?

    /// `drawsWhileHeld` names the pages that must be drawn while they are still held under the page before, as a PDF,
    /// whose view draws its pages only once they are rendered: such a page is held at `heldOpacity`, too faint to see,
    /// rather than not rendered at all, so it is drawn by the time it shows.
    public init(id: ID, waits: @escaping (ID) -> Bool, drawsWhileHeld: @escaping (ID) -> Bool = { _ in false },
                @ViewBuilder content: @escaping (ID) -> Content) {
        self.id = id; self.waits = waits; self.drawsWhileHeld = drawsWhileHeld; self.content = content
    }

    /// The opacity of a page held under the page before when it must be drawn meanwhile: under half a level of an
    /// 8-bit channel at any contrast, so nothing of it can be seen, yet above zero, so it is rendered.
    public static var heldOpacity: Double { 0.0015 }

    /// The opacity of a layer: the new page is hidden while the page before is held over it (faintly there if it must
    /// draw meanwhile); the page before goes once the spinner's wait is over.
    public static func layerOpacity(isNew: Bool, holding: Bool, waiting: Bool, drawsWhileHeld: Bool) -> Double {
        if isNew { return holding ? (drawsWhileHeld ? heldOpacity : 0) : 1 }
        return waiting ? 0 : 1
    }

    public var body: some View {
        let changing = id != swap.wanted
        let prior = changing ? (waits(id) ? swap.predecessor(for: id) : nil) : outgoing
        let holding = prior != nil && (changing || swap.isHolding)
        let layers = [prior, id].compactMap { $0 }
        ZStack {
            ForEach(layers, id: \.self) { layer in
                let isNew = layer == id
                content(layer)
                    // The new page fades in over the page before, which stays whole beneath it until it goes.
                    .opacity(Self.layerOpacity(isNew: isNew, holding: holding,
                                               waiting: swap.phase == .waiting, drawsWhileHeld: drawsWhileHeld(layer)))
                    .allowsHitTesting(isNew && !holding)
                    .accessibilityHidden(!isNew || holding)
                    .environment(\.contentSwap, ContentSwapSlot { if isNew { swap.ready(layer) } })
            }
        }
        .animation(Motion.fade(Motion.content, .arrive), value: swap.phase)
        .onAppear { swap.show(id, ready: true) }
        .onChange(of: id) { _, new in
            outgoing = prior
            swap.show(new, ready: !waits(new) || (swap.shown == new && swap.isHolding))
        }
        .task(id: swap.phase) {
            guard swap.phase != .holding, let outgoing else { return }
            if !Motion.isOff { try? await Task.sleep(for: .seconds(Motion.content)) }
            if !Task.isCancelled && self.outgoing == outgoing { self.outgoing = nil }
        }
    }
}

/// A loading indicator that shows only once a load has taken `Motion.spinnerDelay`, and then fades in: a quicker load
/// never shows it.
public struct AfterLoadingWait<Content: View>: View {
    let content: Content
    @State private var due = false
    public init(@ViewBuilder content: () -> Content) { self.content = content() }
    public var body: some View {
        ZStack { if due { content.transition(Motion.appearing) } }
            .task {
                try? await Motion.spinnerWait(Motion.spinnerDelay)
                if !Task.isCancelled { due = true }
            }
    }
}
